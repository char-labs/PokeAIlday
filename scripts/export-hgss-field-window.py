#!/usr/bin/env python3
"""Export the HGSS field menu window frame from pret/pokeheartgold at the pinned commit.

Field menus, YES/NO and the money box call LoadUserFrameGfx1(bg, 3, 0x3D9, palette 11, frame 0)
(src/scrcmd_c.c, overlay_01 FieldSystem_ShowMoneyBox), which loads files/a/0/3/8 member 0
(nine 4bpp tiles) with palette member 25. DrawFrameAndWindow1 puts tile 0/1/2 above the window,
3/5 beside it and 6/7/8 below; tile 4 is the white window fill (colour 15 of the font palette).
"""
import hashlib
import json
import runpy
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).parent))
evolution = runpy.run_path(str(Path(__file__).with_name('export-hgss-evolution-artwork.py')))
naming, helper = evolution['naming'], evolution['helper']
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSFieldWindowArtwork'


def main():
    data = evolution['fetch']('files/a/0/3/8', 'winframe-038.narc')
    winframe = helper['archive'](data)
    pixels = helper['character'](winframe[0])['data']
    colors = next(iter(helper['palette'](winframe[25]).values()))
    image = Image.new('RGBA', (24, 24))
    out = image.load()
    for tile in range(9):
        for y in range(8):
            for x in range(8):
                value = (pixels[tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15
                if value:
                    out[(tile % 3) * 8 + x, (tile // 3) * 8 + y] = naming['rgb'](colors[value])
    OUT.mkdir(parents=True, exist_ok=True)
    image.save(OUT / 'field-window.png')
    manifest = dict(version=1, sourceCommit=helper['PIN'], sourceSHA256=hashlib.sha256(data).hexdigest(),
                    source='files/a/0/3/8 member 0 (character), member 25 (palette)', tile=8, image='field-window')
    (OUT / 'HGSSFieldWindowArtwork.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print('Exported the HGSS field menu window frame')


if __name__ == '__main__':
    main()
