#!/usr/bin/env python3
"""Export the HGSS move relearner screens (overlay 68, NARC a/1/1/0) at original DS pixel size (requires Pillow).

Members (BgConfig_LoadAssetFromOpenNarc in ov68_021E5D24): char 1 + palette 0 with screen 4 on the top
screen (main BG 3) and screen 2 on the touch screen (sub BG 7). Screen 3 holds the tile variants the overlay
copies into the touch screen: an empty (grey) move row at y 32 and the bottom strip with the TEACH button
at y 96. OBJ char 6 + cells 7 + palette 5 hold the page arrows (cells 0..5: down/up, pressed, disabled)
and the red cursor (cells 6..8: move row, small, button). Window, sprite and touch coordinates are listed
in docs/specs/2026-11-26-heart-scale-move-relearner.md (decision C2).
"""
import hashlib
import json
import runpy
import sys
from pathlib import Path
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).parent))
box = runpy.run_path(str(Path(__file__).with_name('export-hgss-box-artwork.py')))
helper = box['helper']
PIN = helper['PIN']
SOURCE = 'files/a/1/1/0'
CACHE = ROOT / 'build/hgss-original-animations/move-relearner-a110.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSMoveRelearnerArtwork'
CELLS = {0: 'relearner-arrow-down', 2: 'relearner-arrow-down-pressed', 4: 'relearner-arrow-down-disabled',
         1: 'relearner-arrow-up', 3: 'relearner-arrow-up-pressed', 5: 'relearner-arrow-up-disabled',
         6: 'relearner-cursor-move', 7: 'relearner-cursor-small', 8: 'relearner-cursor-button'}


def fetch():
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{SOURCE}', timeout=60).read())
    return CACHE.read_bytes()


def main():
    data = fetch()
    members = {number: helper['decompress'](member) if member[:1] == b'\x10' else member
               for number, member in enumerate(helper['archive'](data))}
    images, anchors = {}, {}
    images['relearner-top'] = box['background'](members, 1, 4, 0).crop((0, 0, 256, 192))
    images['relearner-bottom'] = box['background'](members, 1, 2, 0).crop((0, 0, 256, 192))
    variants = box['background'](members, 1, 3, 0)
    images['relearner-row-empty'] = variants.crop((0, 32, 128, 64))
    images['relearner-teach-plate'] = variants.crop((64, 96, 128, 128))
    anchors['relearner-teach-plate'] = [120, 160]
    pixels = helper['character'](members[6])
    mapping, cells = helper['cells'](members[7])
    banks = helper['palette'](members[5])
    for cell, name in CELLS.items():
        images[name], left, top = helper['render_cell'](cells[cell], mapping, pixels, banks)
        anchors[name] = [left, top]
    OUT.mkdir(parents=True, exist_ok=True)
    hashes = {}
    for name, image in sorted(images.items()):
        path = OUT / f'{name}.png'
        helper['save_png_if_changed'](image, path)
        hashes[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    manifest = {'source': f'pret/pokeheartgold@{PIN}', 'sources': [{'path': SOURCE, 'sha256': hashlib.sha256(data).hexdigest()}],
                'anchors': anchors, 'images': hashes}
    (OUT / 'move-relearner-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'Exported {len(images)} original HGSS move relearner images')


if __name__ == '__main__':
    main()
