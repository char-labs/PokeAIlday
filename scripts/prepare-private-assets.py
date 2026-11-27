#!/usr/bin/env python3
"""Restore the pinned internal artwork to the paths used by Tuist and Next.js."""
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "private-assets"
APP = Path("apps/macos/Projects/App/Resources")
WEB = Path("apps/web/public/sprites")
ICON = Path("docs/design/assets/app-icon/pixel-pokeball-v1.png")


def git(*args):
    return subprocess.check_output(["git", "-C", str(MODULE), *args])


def managed(path):
    if path.is_relative_to(APP):
        return not any(path.is_relative_to(APP / directory) for directory in ("Fonts", "EvolutionStoneIcons")) and path.name not in {
            "BattleAnimationCatalog.json", "ASSET_SOURCES.md"
        }
    return (path.is_relative_to(WEB) and path.name != "ATTRIBUTION.md") or path == ICON


def main():
    if (ROOT / "PUBLIC-SOURCE.json").exists():
        raise ValueError("Private artwork cannot be installed into a public source snapshot.")
    if not (MODULE / ".git").exists():
        raise ValueError("Initialize the private-assets submodule with git submodule update --init private-assets.")
    if (ROOT / ".git").exists():
        pinned = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", ":private-assets"]).strip()
        if git("rev-parse", "HEAD").strip() != pinned:
            raise ValueError("The private-assets checkout differs from the pinned commit. Run git submodule update --init private-assets.")
    if git("status", "--porcelain"):
        raise ValueError("The private-assets checkout has local changes.")
    pending = []
    for name in filter(None, git("ls-files", "-z").decode().split("\0")):
        path = Path(name)
        # The asset repository's own guide and GitHub templates stay there (same rule in release-preflight.py).
        if name == "CONTRIBUTING.md" or name.startswith(".github/"):
            continue
        source, target = MODULE / path, ROOT / path
        if not managed(path) or source.resolve() != source or not source.is_file() or target.resolve() != target:
            raise ValueError(f"Unexpected private asset path: {path}")
        if target.exists():
            if not target.is_file() or target.read_bytes() != source.read_bytes():
                raise ValueError(f"Move the conflicting local file aside before restoring: {path}")
        else:
            pending.append((source, target))
    for source, target in pending:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    print(f"Restored {len(pending)} private asset files.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
