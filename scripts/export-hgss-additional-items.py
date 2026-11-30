#!/usr/bin/env python3
"""Pre-extract 16 original HGSS icons; does not register items in the app.

Uses the standard library. Run: python3 scripts/export-hgss-additional-items.py
"""
import argparse
import csv
import hashlib
import io
import json
from pathlib import Path
import re
import struct
from urllib.request import urlopen
import zlib

PIN = '8946577385ef0e3b1a29f2f56c03db20fd675cb0'
ROOT = Path(__file__).resolve().parents[1]
RESOURCES = Path('apps/macos/Projects/App/Resources')
ITEMS = {
    'lucky-egg': 'LUCKY_EGG', 'exp-share': 'EXP__SHARE',
    'rare-candy': 'RARE_CANDY', 'leftovers': 'LEFTOVERS',
    'kings-rock': 'KINGS_ROCK', 'nugget': 'NUGGET',
    'max-revive': 'MAX_REVIVE', 'full-restore': 'FULL_RESTORE',
    'elixir': 'ELIXIR', 'max-elixir': 'MAX_ELIXIR',
    'iron-ball': 'IRON_BALL', 'repel': 'REPEL',
    'escape-rope': 'ESCAPE_ROPE', 'sun-stone': 'SUN_STONE',
    'tm56': 'TM56', 'tm86': 'TM86',
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def section(data, magic, kind):
    # These item resources are uncompressed Nitro files, just like existing item icons.
    if data[:4] != magic or struct.unpack_from('<I', data, 8)[0] != len(data):
        raise ValueError('Unexpected Nitro envelope')
    pos = struct.unpack_from('<H', data, 12)[0]
    for _ in range(struct.unpack_from('<H', data, 14)[0]):
        tag, size = struct.unpack_from('<4sI', data, pos)
        if size < 8 or pos + size > len(data):
            raise ValueError('Invalid Nitro section')
        if tag == kind:
            return data[pos + 8:pos + size]
        pos += size
    raise ValueError(f'Missing section {kind!r}')


def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))


def render(character, palette):
    char = section(character, b'RGCN', b'RAHC')
    _, _, depth, _, layout, size, offset = struct.unpack_from('<HHIIIII', char)
    assert depth == 3 and layout & 255 == 0 and size == 512
    pixels = char[offset:offset + size]
    assert len(pixels) == size
    pal = section(palette, b'RLCN', b'TTLP')
    pal_depth, _, pal_size, pal_offset = struct.unpack_from('<IIII', pal)
    assert pal_depth == 3 and pal_size >= 32
    colors = struct.unpack_from('<16H', pal, pal_offset)
    rows = []
    for y in range(32):
        row = bytearray([0])
        for x in range(32):
            tile = (y // 8) * 4 + x // 8
            packed = pixels[tile * 32 + y % 8 * 4 + x % 8 // 2]
            index = (packed >> (4 * (x % 2))) & 15
            color = colors[index]
            # Match export-hgss-revival-items.py and export-hgss-bag-artwork.py.
            row.extend([round(((color >> shift) & 31) * 255 / 31) for shift in (0, 5, 10)]
                       + [255 if index else 0])
        rows.append(row)
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>2I5B', 32, 32, 8, 6, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(b''.join(rows))) + chunk(b'IEND', b''))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path, default=ROOT / 'build/additional-item-source')
    parser.add_argument('--output-root', type=Path, default=ROOT)
    args = parser.parse_args()
    sources = {}

    def fetch(path):
        cached = args.cache / path
        if not cached.exists():
            cached.parent.mkdir(parents=True, exist_ok=True)
            data = urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}', timeout=30).read()
            cached.write_bytes(data)
        data = cached.read_bytes()
        sources[path] = digest(data)
        return data

    table = fetch('src/item.c').decode()
    data_table = fetch('files/itemtool/itemdata/item_data.csv').decode()
    pockets = {row['item']: row['fieldPocket'] for row in csv.DictReader(io.StringIO(data_table))}
    records = {}
    for name, constant in ITEMS.items():
        match = re.search(r'\[ITEM_' + constant + r'\] = \{ [^,]+, NARC_item_icon_item_icon_(\d+)_NCGR, NARC_item_icon_item_icon_(\d+)_NCLR', table)
        if match is None:
            raise ValueError(f'Missing item mapping: {constant}')
        char_id, pal_id = map(int, match.groups())
        char_path = f'files/itemtool/itemdata/item_icon/item_icon_{char_id:03}.NCGR'
        pal_path = f'files/itemtool/itemdata/item_icon/item_icon_{pal_id:03}.NCLR'
        png = render(fetch(char_path), fetch(pal_path))
        folder = 'HGSSBagArtwork' if name in ('tm56', 'tm86') else 'ItemSprites'
        relative = RESOURCES / folder / f'item-{name}.png'
        output = args.output_root / relative
        if output.exists() and output.read_bytes() != png:
            raise ValueError(f'Refusing to replace existing asset: {relative}')
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(png)
        records[name] = dict(constant=f'ITEM_{constant}', character=char_id, palette=pal_id,
                             sources=[char_path, pal_path], fieldPocket=pockets[f'ITEM_{constant}'],
                             image=str(relative), sha256=digest(png))
        print(f'{name}: NCGR {char_id}, NCLR {pal_id} -> {relative}')
    manifest = dict(repository='https://github.com/pret/pokeheartgold', revision=PIN,
                    script='scripts/export-hgss-additional-items.py', size=[32, 32],
                    derivation='Original 4bpp OBJ, 4 tiles per row; index 0 transparent; RGB5 rounded to 8-bit as in existing item exporters. No redraw, crop or resize.',
                    scope='Asset preparation only. No item registration, effects, availability or save changes.',
                    sourceSHA256=dict(sorted(sources.items())), resources=records)
    path = args.output_root / RESOURCES / 'ItemSprites/HGSSAdditionalItemSprites.json'
    path.write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'Exported {len(records)} original 32x32 icons')


if __name__ == '__main__':
    main()
