#!/usr/bin/env python3
"""Checks a macOS release can be built before bumping, building or publishing anything.

Catches what was found by hand before: artwork restored from an older private-assets pin, a build
with in-app updates switched off, a version without what's-new notes or their English text, a version
without Lounge TV news (no numbers, English text), feed notes longer than the app accepts, and a notary keychain profile that is missing
(POKEAILDAY_NOTARY_PROFILE, default "pokeailday").

    python3 scripts/release-preflight.py
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import List

PROJECT = "apps/macos/Projects/App/Project.swift"
NOTICE = "apps/macos/Projects/Domains/Pet/Domain/Sources/AppVersionNotice.swift"
ENGLISH = "apps/macos/Projects/Domains/Pet/Domain/Resources/localization-en.json"
ASSETS = "private-assets"
FEED = "apps/web/public/releases/latest.json"
# StaticReleaseFeed.maximumNotesLength: a longer note makes every app reject the whole feed.
FEED_NOTES_LIMIT = 500


def git(root: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True).stdout.strip()


def is_repository_file(name: str) -> bool:
    """The asset repository's own guide and GitHub templates are not artwork (same rule in prepare-private-assets.py)."""
    return name == "CONTRIBUTING.md" or name.startswith(".github/")


def stale_assets(root: Path, files: List[str]) -> List[str]:
    """Pinned artwork files whose restored copy is missing or differs (make private-assets refuses to overwrite)."""
    return [name for name in files if not is_repository_file(name) and (
            not (root / name).is_file() or (root / name).read_bytes() != (root / ASSETS / name).read_bytes())]


def updates_disabled(root: Path) -> bool:
    return '"POKEAILDAY_UPDATES_ENABLED": "YES"' not in (root / PROJECT).read_text()


def marketing_version(root: Path) -> str:
    match = re.search(r'"MARKETING_VERSION":\s*"([^"]+)"', (root / PROJECT).read_text())
    return match.group(1) if match else ""


def version_notice_missing(root: Path) -> List[str]:
    version = marketing_version(root)
    notice = (root / NOTICE).read_text()
    case = re.search(rf'case "{re.escape(version)}":(.*?)(?:\n\s*case "|\n\s*default:|\Z)', notice, re.DOTALL)
    if not case:
        return [f'AppVersionNotice.notes(for:) has no case "{version}" (add what\'s-new lines for this version)']
    english = json.loads((root / ENGLISH).read_text())
    lines = re.findall(r'L10n\.t\("((?:[^"\\]|\\.)*)"', case.group(1))
    if not lines:
        return [f'case "{version}" has no L10n.t lines']
    return [f"no English text in localization-en.json for: {line}" for line in lines if line not in english]


def version_news_missing(root: Path) -> List[str]:
    """The Lounge TV tells each version's changes as news (spec 2026-12-01-lounge-interactions-and-news): without an
    entry for this version it keeps showing the previous version's news."""
    version = marketing_version(root)
    table = re.search(r"newsByVersion: \[String: \[String\]\] \{(.*?)\n    \}", (root / NOTICE).read_text(), re.DOTALL)
    entry = table and re.search(rf'"{re.escape(version)}": \[(.*?)\n\s*\],', table.group(1), re.DOTALL)
    if not entry:
        return [f'AppVersionNotice.newsByVersion has no "{version}" entry (add Lounge TV news for this version)']
    english = json.loads((root / ENGLISH).read_text())
    problems = []
    for line in re.findall(r'L10n\.t\("((?:[^"\\]|\\.)*)"', entry.group(1)):
        text = line.replace("\\n", "\n").replace('\\"', '"')
        if text not in english:
            problems.append(f"no English text in localization-en.json for the TV news: {line}")
        elif re.search(r"\d", text + english[text]):
            problems.append(f"the TV news tells no numbers: {line}")
    return problems or ([] if "L10n.t" in entry.group(1) else [f'newsByVersion "{version}" has no L10n.t lines'])


def feed_notes_too_long(root: Path) -> List[str]:
    notes = json.loads((root / FEED).read_text(encoding="utf-8")).get("notes", {})
    return [f"{FEED}: {language} notes are {len(text)} characters; apps reject the feed over {FEED_NOTES_LIMIT}"
            for language, text in notes.items() if len(text) > FEED_NOTES_LIMIT]


def web_version_stale(root: Path) -> List[str]:
    """The landing page's version note is hand-written; 0.4.0 and 0.4.1 shipped while it still said v0.3.17."""
    version = marketing_version(root)
    path = "apps/web/src/app/messages.ts"
    notes = re.findall(r'downloadAvailableNote: "v([^ "]+)', (root / path).read_text())
    return [f"{path}: downloadAvailableNote says v{note}, not v{version}" for note in notes if note != version]


def notary_profile_missing(profile: str, run=subprocess.run) -> List[str]:
    """build-dmg.sh notarizes with this keychain profile; a deleted profile otherwise fails only after the build."""
    result = run(["xcrun", "notarytool", "history", "--keychain-profile", profile], capture_output=True, text=True)
    if result.returncode == 0:
        return []
    output = (result.stderr or result.stdout).strip()
    reason = output.splitlines()[0] if output else "unknown error"
    return [f'notary profile "{profile}" is unusable ({reason}); save it from Terminal.app with '
            f"xcrun notarytool store-credentials {profile} --apple-id <Apple ID> --team-id <team>"]


GITHUB_CLIENT_ID = re.compile(r"^\s*POKEAILDAY_GITHUB_APP_CLIENT_ID\s*=\s*\S", re.MULTILINE)


def github_client_id_missing(root: Path, home: Path = Path.home()) -> List[str]:
    """The release build's GitHub App Client ID, from the file build-dmg.sh hands to xcodebuild.
    build/owner-build.xcconfig does not count: local-save-key.swift rewrites it on every DMG build."""
    local = root / "build/analytics.xcconfig"
    path = local if local.is_file() else home / "Library/Application Support/PokeAIlday-release/analytics.xcconfig"
    if path.is_file() and GITHUB_CLIENT_ID.search(path.read_text()):
        return []
    return ["POKEAILDAY_GITHUB_APP_CLIENT_ID is empty (set it in build/analytics.xcconfig or "
            "~/Library/Application Support/PokeAIlday-release/analytics.xcconfig; the GitHub profile pet would be off)"]


def check(root: Path) -> List[str]:
    problems = []
    if git(root, "-C", ASSETS, "rev-parse", "HEAD") != git(root, "rev-parse", ":" + ASSETS):
        problems.append("private-assets is not at the pinned commit (git submodule update --init private-assets)")
    else:
        files = [name for name in git(root, "-C", ASSETS, "ls-files").splitlines() if name]
        problems += [f"restored artwork differs from private-assets: {name} (move it aside, then make private-assets)"
                     for name in stale_assets(root, files)]
    if updates_disabled(root):
        problems.append(f'{PROJECT}: POKEAILDAY_UPDATES_ENABLED is not "YES" (in-app updates would be off)')
    problems += version_notice_missing(root)
    problems += version_news_missing(root)
    problems += feed_notes_too_long(root)
    problems += web_version_stale(root)
    problems += github_client_id_missing(root)
    problems += notary_profile_missing(os.environ.get("POKEAILDAY_NOTARY_PROFILE", "pokeailday"))
    if git(root, "status", "--porcelain"):
        problems.append("working tree has uncommitted changes")
    return problems


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    problems = check(root)
    for problem in problems:
        print(f"release-preflight: {problem}")
    print(f"release-preflight: {'통과' if not problems else f'{len(problems)}건 실패'} (version {marketing_version(root)})")
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main())
