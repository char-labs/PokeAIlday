#!/usr/bin/env python3
"""Copy staged HGSS artwork for species 152-251 into an app resources folder (private-assets or the app checkout).

Only files missing from the target are copied; a picture that already exists is kept even when the bytes differ.
JSON files present on both sides are merged: existing entries win, new entries are added (a differing
recorded hash is ignored only when the old hash is that of the file the target keeps). Every file is checked and
every merge is built before anything is written, so a conflict (`ValueError`) leaves the target untouched.

Run with `python3 scripts/install-johto-assets.py --staged build/gen2-assets/Resources --target <Resources>`.
"""
import argparse
import hashlib
import json
import shutil
from pathlib import Path

# Staged entries that re-record a picture the app already keeps under another manifest: (manifest, owner manifest).
SKIPPED_ENTRIES = {'ItemSprites/HGSSRevivalItemSprites.json': ('ItemSprites/HGSSAdditionalItemSprites.json',
                                                               {'kings-rock', 'sun-stone'})}
LIST_KEYS = {'files': 'file', 'images': 'image'}  # lists merged by the named field of each item


def file_sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None


def merge(old, new, name='', key=None, kept=lambda parent, key, value: False, parent=None):
    """`kept(parent, key, value)` says whether `value` is the hash of a file the target keeps."""
    if isinstance(old, dict) and isinstance(new, dict):
        merged = dict(old)
        for k, value in new.items():
            merged[k] = merge(old[k], value, f'{name}/{k}', k, kept, old) if k in old else value
        return merged
    if isinstance(old, list) and isinstance(new, list) and key in LIST_KEYS:
        field = LIST_KEYS[key]
        by_key = {item[field]: item for item in old}
        merged = list(old)
        for item in new:
            if item[field] not in by_key:
                merged.append(item)
            elif merge(by_key[item[field]], item, f'{name}[{item[field]}]', None, kept) != by_key[item[field]]:
                raise ValueError(f'{name}[{item[field]}] differs')
        return merged
    if old != new and not (isinstance(old, str) and kept(parent, key, old)):
        raise ValueError(f'{name} differs')
    return old


def dump(old_text, data):
    """Serialise `data` in the layout of `old_text` (compact or indented, sorted or not) so the diff stays additive."""
    old = json.loads(old_text)
    lines = old_text.split('\n')
    indent = len(lines[1]) - len(lines[1].lstrip()) if len(lines) > 2 else None
    for sort_keys in (False, True):
        for ascii_only in (False, True):
            options = dict(indent=indent, sort_keys=sort_keys, ensure_ascii=ascii_only,
                           separators=(',', ':') if indent is None else None)
            if json.dumps(old, **options) + '\n' == old_text:
                return json.dumps(data, **options) + '\n'
    raise ValueError('unrecognised JSON layout')


def kept_hash(target, manifest_dir):
    """True when a recorded hash is that of a file the target keeps: the entry's `image`/`file`, or the path used as key."""
    def kept(parent, key, value):
        names = [key] + [parent[f] for f in ('image', 'file') if parent and isinstance(parent.get(f), str)]
        return any(file_sha256(base / n) == value for n in names for base in (target, target / manifest_dir))
    return kept


def check_skipped(relative, staged_data, target):
    """Drop staged entries the owner manifest already records; they must name the same source resources."""
    owner_path, names = SKIPPED_ENTRIES[relative]
    owner = json.loads((target / owner_path).read_text())['resources']
    for skipped in names:
        entry = staged_data['resources'].pop(skipped, None)
        if entry is None:
            continue
        sources = [source['path'] for source in entry['sources']]
        if skipped not in owner or sources != owner[skipped]['sources'] \
                or entry['image'] != Path(owner[skipped]['image']).name:
            raise ValueError(f'{relative}/{skipped} does not match {owner_path}')


def plan(staged, target):
    writes = {}
    for source in sorted(p for p in staged.rglob('*') if p.is_file()):
        relative = source.relative_to(staged)
        dest = target / relative
        if not dest.exists():
            writes[dest] = source
        elif source.suffix == '.json':
            old_text = dest.read_text()
            try:
                staged_data = json.loads(source.read_text())
                if str(relative) in SKIPPED_ENTRIES:
                    check_skipped(str(relative), staged_data, target)
                merged = merge(json.loads(old_text), staged_data, str(relative),
                               kept=kept_hash(target, relative.parent))
            except KeyError as missing:
                raise ValueError(f'{relative}: missing expected key {missing}') from missing
            if merged != json.loads(old_text):
                writes[dest] = dump(old_text, merged)
    return writes


def install(staged, target):
    writes = plan(Path(staged), Path(target))
    for dest, content in writes.items():
        dest.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(content, Path):
            shutil.copyfile(content, dest)
        else:
            dest.write_text(content)
    return list(writes)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--staged', type=Path, default=Path('build/gen2-assets/Resources'))
    parser.add_argument('--target', type=Path, required=True)
    args = parser.parse_args()
    changed = install(args.staged, args.target)
    print(f'{len(changed)} files changed in {args.target}')


if __name__ == '__main__': main()
