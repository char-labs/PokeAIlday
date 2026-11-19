#!/usr/bin/env python3
"""Run only the render and geometry tests that cover the macOS UI files changed since origin/main.

Changed files are the unpushed commits (origin/main...HEAD) plus the working tree. Presentation sources
select the PetPresentation test files that mention a type they declare, plus HGSSVisualAuditTests;
DesktopPetWindow and TokenUsageTracking sources select their whole test scheme. Prints the PNGs the
run wrote under docs/generated/ so they can be looked at right away.

    make ui-check
"""
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Dict, List

PRESENTATION = "apps/macos/Projects/Domains/Pet/Presentation/"
WHOLE_SCHEMES = {
    "apps/macos/Projects/Platform/DesktopPetWindow/": "DesktopPetWindow",
    "apps/macos/Projects/Platform/TokenUsageTracking/": "TokenUsageTracking",
}
AUDIT_SUITE = "PetPresentationTests/HGSSVisualAuditTests"
DECLARATION = re.compile(r"^\s*(?:(?:public|internal|fileprivate|private|final)\s+)*"
                         r"(?:struct|class|enum|actor|protocol|extension)\s+([A-Z]\w*)", re.MULTILINE)


def git_lines(root: Path, *args: str) -> List[str]:
    result = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True)
    return [line for line in result.stdout.splitlines() if line] if result.returncode == 0 else []


def changed_files(root: Path) -> List[str]:
    files = set(git_lines(root, "diff", "--name-only", "HEAD"))
    files.update(git_lines(root, "ls-files", "--others", "--exclude-standard"))
    if git_lines(root, "rev-parse", "--verify", "--quiet", "origin/main"):
        files.update(git_lines(root, "diff", "--name-only", "origin/main...HEAD"))
    return sorted(files)


def select_suites(changed: List[str], root: Path) -> Dict[str, List[str]]:
    selected: Dict[str, set] = {}
    tests = sorted((root / PRESENTATION / "Tests").glob("*.swift"))
    for path in changed:
        if not path.endswith(".swift"):
            continue
        for prefix, scheme in WHOLE_SCHEMES.items():
            if path.startswith(prefix):
                selected.setdefault(scheme, set())
        if path.startswith(PRESENTATION + "Tests/"):
            selected.setdefault("PetPresentation", set()).add(f"PetPresentationTests/{Path(path).stem}")
        elif path.startswith(PRESENTATION + "Sources/"):
            suites = selected.setdefault("PetPresentation", set())
            suites.add(AUDIT_SUITE)
            source = root / path
            names = set(DECLARATION.findall(source.read_text())) if source.is_file() else set()
            for test in tests:
                text = test.read_text()
                if any(re.search(rf"\b{name}\b", text) for name in names):
                    suites.add(f"PetPresentationTests/{test.stem}")
    return {scheme: sorted(suites) for scheme, suites in selected.items()}


def run_scheme(root: Path, scheme: str, suites: List[str], log: Path) -> bool:
    command = ["xcodebuild", "-workspace", "PokeAIlday.xcworkspace", "-scheme", scheme,
               "-destination", "platform=macOS", *[f"-only-testing:{suite}" for suite in suites], "test"]
    print(f"ui-check: {scheme} {' '.join(suites) or '(all tests)'}", flush=True)
    with log.open("w") as output:
        result = subprocess.run(command, cwd=root / "apps/macos", stdout=output, stderr=subprocess.STDOUT)
    summary = [line for line in log.read_text().splitlines()
               if re.search(r"Test run with|TEST (SUCCEEDED|FAILED)|error:|✘", line) and "[Connection]" not in line]
    print("\n".join(summary[-12:]))
    return result.returncode == 0


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    selected = select_suites(changed_files(root), root)
    if not selected:
        print("ui-check: 해당 없음 (UI 소스 변경 없음)")
        return 0
    if not (root / "apps/macos/PokeAIlday.xcworkspace").exists():
        subprocess.run(["tuist", "generate", "--no-open"], cwd=root / "apps/macos", check=True)
    started = time.time()
    logs = root / "apps/macos/build/ui-check"
    logs.mkdir(parents=True, exist_ok=True)
    passed = all([run_scheme(root, scheme, suites, logs / f"{scheme}.log") for scheme, suites in selected.items()])
    images = sorted(p for p in (root / "docs/generated").glob("hgss-audit*/*.png") if p.stat().st_mtime >= started)
    listing = logs / "png.txt"
    listing.write_text("".join(f"{image.relative_to(root)}\n" for image in images))
    print(f"ui-check: PNG {len(images)}개, 목록 {listing.relative_to(root)} (바뀐 화면 이름으로 골라 규칙 체크리스트로 확인)")
    print(f"ui-check: {'통과' if passed else '실패'} (로그 {logs.relative_to(root)})")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
