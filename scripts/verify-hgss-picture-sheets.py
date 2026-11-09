#!/usr/bin/env python3
"""Compare exported entry sheets against original ROM NCGR pixels, not rendered edges.
Run with uv --with ndspy --with pillow. No ROM content is written to the repository.
"""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
import struct
import sys
from PIL import Image
from ndspy.rom import NintendoDSRom


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ['rom', 'resources', 'output']:
        parser.add_argument('--' + name, type=Path, required=True)
    args = parser.parse_args()
    assert not args.output.exists(), 'Preserve prior evidence'
    sys.path.insert(0, str(Path(__file__).parent))
    helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
    rom = NintendoDSRom.fromFile(str(args.rom))
    archive_raw = rom.getFileByName('a/0/0/4')
    archive = helper['archive'](archive_raw)
    catalog = json.loads((args.resources / 'HGSSPokemonEntry.json').read_text())
    records = []
    for species, sides in catalog['records'].items():
        if not 1 <= int(species) <= 151: continue
        for side, definition in sides.items():
            for name in sorted(set(definition['sheets'].values())):
                member = int(species) * 6 + (2 if side == 'front' else 0) + int(name.endswith('-male'))
                data = helper['sections'](archive[member], b'RGCN')[b'RAHC']
                length, offset = struct.unpack_from('<II', data, 16)
                raw = bytearray(data[offset:offset + length])
                assert len(raw) == 6400, (name, len(raw))
                seed = struct.unpack_from('<H', raw)[0]
                # pokepic.c UnscanPokepic_PtHGSS, not a guessed decryption key.
                for i in range(3200):
                    value = struct.unpack_from('<H', raw, i * 2)[0] ^ (seed & 65535)
                    struct.pack_into('<H', raw, i * 2, value)
                    seed = (seed * 1103515245 + 24691) & 0xffffffff
                palette = helper['sections'](archive[int(species) * 6 + 4], b'RLCN')[b'TTLP']
                palette_offset = struct.unpack_from('<I', palette, 12)[0]
                colors = struct.unpack_from('<16H', palette, palette_offset)
                image_path = args.resources / (name + '.png')
                image = Image.open(image_path).convert('RGBA')
                assert image.size == (160, 80)
                pixels = list(image.get_flattened_data())
                mask_differences = rgb_differences = 0
                for i, pixel in enumerate(pixels):
                    index = (raw[i // 2] >> ((i & 1) * 4)) & 15
                    mask_differences += (pixel[3] > 0) != (index != 0)
                    if index and pixel[3]:
                        rgb = tuple(((colors[index] >> shift) & 31) * 255 // 31 for shift in [0, 5, 10])
                        rgb_differences += pixel[:3] != rgb
                records.append(dict(sheet=name, member=member, maskDifferences=mask_differences,
                    opaqueRGBDifferences=rgb_differences, pngSHA256=hashlib.sha256(image_path.read_bytes()).hexdigest()))
    assert records
    result = dict(kind='source sheet pixels only; not rasterizer/perspective/AA parity',
        romSHA1=hashlib.sha1(args.rom.read_bytes()).hexdigest(), archiveSHA256=hashlib.sha256(archive_raw).hexdigest(),
        records=records)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    failures = [r for r in records if r['maskDifferences'] or r['opaqueRGBDifferences']]
    print(f'{len(records)} sheets compared; {len(failures)} mismatching sheets')
    assert not failures, failures[:8]


if __name__ == '__main__':
    main()
