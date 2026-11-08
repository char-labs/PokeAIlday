#!/usr/bin/env python3
"""Decode original HGSS ball OBJ cells (NARC8) for native capture playback."""
import hashlib
import json
import runpy
import sys
from pathlib import Path
from urllib.request import urlopen

sys.path.insert(0, str(Path(__file__).parent))
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
ROOT = Path(__file__).resolve().parents[1]
PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
OUT = ROOT / 'apps/macos/Projects/App/Resources/CaptureBalls'
CACHE = ROOT / 'build/hgss-status-reference/ball-graphics.narc'


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    if not CACHE.exists():
        CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/0/8', timeout=30).read())
    raw = CACHE.read_bytes()
    archive = HELPER['archive'](raw)
    balls = {}
    # ov07_022375BC: NCGR, NCLR, NCER, NANR; ball IDs2/3/4 index ID-1.
    for name, char, palette, cell, animation in [('ultraBall', 264, 84, 263, 262), ('greatBall', 267, 85, 266, 265), ('pokeBall', 270, 86, 269, 268)]:
        pixels = HELPER['character'](archive[char])
        banks = HELPER['palette'](archive[palette])
        mapping, objects = HELPER['cells'](archive[cell])
        frames = []
        for index, oams in enumerate(objects):
            image, x, y = HELPER['render_cell'](oams, mapping, pixels, banks)
            filename = f'capture-{name}-{index:02}.png'
            image.save(OUT / filename)
            frames.append(dict(image=filename[:-4], originX=x, originY=y, width=image.width, height=image.height, sha256=hashlib.sha256((OUT / filename).read_bytes()).hexdigest()))
        balls[name] = dict(resourceIDs=[char, palette, cell, animation], cells=frames, sequences=HELPER['sequences'](archive[animation]))
    (OUT / 'HGSSCaptureBalls.json').write_text(json.dumps(dict(sourceCommit=PIN, source='files/a/0/0/8', sha256=hashlib.sha256(raw).hexdigest(), balls=balls), indent=2) + '\n')
    print('Exported30 original ball cells and their native animation sequences')


if __name__ == '__main__':
    main()
