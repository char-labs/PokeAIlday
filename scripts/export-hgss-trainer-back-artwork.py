#!/usr/bin/env python3
"""Export the HGSS player back pictures (the battle-start throw) at original DS pixel size.

NARC a/0/0/6 (NARC_a_0_0_6, chosen by sub_02070D3C in src/pokemon.c): five files per back picture,
NCGR, NCLR, NCER, NANR, NCBR. TrainerClassToBackpicID gives Ethan 0 and Lyra 1, so files 0..4 and 5..9.
Each picture has eight 80x80 cells. Sequence 0 is the standing pose; sequence 1 is the throw that
Task_ThrowTrainerBall starts (ov12_0225D138 in asm/overlay_12_battle_controller_opponent.s).
"""
import hashlib
import json
import runpy
import sys
from pathlib import Path
from urllib.request import urlopen

sys.path.insert(0, str(Path(__file__).parent))
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
ROOT = Path(__file__).resolve().parents[1]
PIN = HELPER['PIN']
SOURCE = 'files/a/0/0/6'
CACHE = ROOT / 'build/hgss-original-animations/trainer-back-006.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSTrainerBackArtwork'
PICTURES = [('male', 0), ('female', 1)]


def main():
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{SOURCE}', timeout=30).read())
    raw = CACHE.read_bytes()
    archive = HELPER['archive'](raw)
    OUT.mkdir(parents=True, exist_ok=True)
    pictures = {}
    for appearance, backpic in PICTURES:
        base = backpic * 5
        pixels = HELPER['character'](archive[base])
        banks = HELPER['palette'](archive[base + 1])
        mapping, objects = HELPER['cells'](archive[base + 2])
        cells = []
        for index, oams in enumerate(objects):
            image, x, y = HELPER['render_cell'](oams, mapping, pixels, banks)
            name = f'trainer-back-{appearance}-{index}'
            image.save(OUT / f'{name}.png')
            cells.append(dict(image=name, originX=x, originY=y, width=image.width, height=image.height,
                              sha256=hashlib.sha256((OUT / f'{name}.png').read_bytes()).hexdigest()))
        pictures[appearance] = dict(backpic=backpic, resourceIDs=list(range(base, base + 5)), cells=cells,
                                    sequences=HELPER['sequences'](archive[base + 3]))
    manifest = dict(sourceCommit=PIN, source=SOURCE, sha256=hashlib.sha256(raw).hexdigest(), pictures=pictures)
    (OUT / 'trainer-back-artwork-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'Exported {sum(len(p["cells"]) for p in pictures.values())} trainer back cells')


if __name__ == '__main__':
    main()
