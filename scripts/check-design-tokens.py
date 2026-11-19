#!/usr/bin/env python3
"""Fails when a design token in HGSSInterface.swift is not named in docs/design/design-system.md.

Tokens are the `static let` / `static func` names declared inside `enum HGSS` and `extension HGSS`.
The document must mention each one inside backticks (for example `HGSS.Metrics.inset`), so a new
token cannot land without its design-system entry.

    python3 scripts/check-design-tokens.py
"""
import re
import sys
from pathlib import Path
from typing import List

ROOT = Path(__file__).resolve().parent.parent
SWIFT = ROOT / "apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSInterface.swift"
DOCUMENT = ROOT / "docs/design/design-system.md"
HGSS_BLOCK = re.compile(r"^(enum HGSS|extension HGSS)\s*\{")
DECLARATION = re.compile(r"\bstatic (?:let|func) (\w+)")


def tokens(swift: str) -> List[str]:
    names: List[str] = []
    depth = 0
    for line in swift.splitlines():
        if depth == 0 and not HGSS_BLOCK.match(line):
            continue
        match = DECLARATION.search(line)
        if match:
            names.append(match.group(1))
        depth += line.count("{") - line.count("}")
    return names


def missing(swift: str, document: str) -> List[str]:
    quoted = " ".join(re.findall(r"`([^`]+)`", document))
    return [name for name in tokens(swift) if not re.search(rf"\b{name}\b", quoted)]


def main() -> int:
    absent = missing(SWIFT.read_text(), DOCUMENT.read_text())
    if absent:
        print(f"{DOCUMENT.relative_to(ROOT)} does not name these HGSS tokens: {', '.join(absent)}")
        return 1
    print(f"Design tokens documented ({len(tokens(SWIFT.read_text()))}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
