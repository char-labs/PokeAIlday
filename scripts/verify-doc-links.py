#!/usr/bin/env python3
"""Check repository-local Markdown file targets; does not check URL/heading validity."""
from pathlib import Path
import re
import subprocess
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]


def targets(text):
    # Ignore fenced examples and template placeholders. This is a path guard,
    # not a full Markdown parser or a semantic/freshness check.
    text = re.sub(r'(?ms)^```[^\n]*\n.*?^```\s*$', '', text)
    for match in re.finditer(r'\]\(([^\n)]+)\)', text):
        target = match.group(1).strip()
        if '<' in target or ' ' in target or target.startswith('#') or urlsplit(target).scheme:
            continue
        path = unquote(target.split('#', 1)[0])
        if path.endswith('.md'):
            yield path


def main():
    assert list(targets('[ok](a.md#section) [web](https://example.com/a.md) [template](<name>.md)')) == ['a.md']
    names = subprocess.check_output(
        ['git', 'ls-files', '--cached', '--others', '--exclude-standard', '*.md'],
        cwd=ROOT, text=True,
    ).splitlines()
    failures = []
    checked = 0
    for name in names:
        source = ROOT / name
        if not source.is_file():
            continue
        for target in targets(source.read_text(encoding='utf-8')):
            checked += 1
            if not (source.parent / target).is_file():
                failures.append(name + ': ' + target)
    if failures:
        raise SystemExit('Broken Markdown file links:\n' + '\n'.join(failures))
    print('Markdown file links passed (' + str(checked) + ' targets; headings/URLs not checked).')


if __name__ == '__main__':
    main()
