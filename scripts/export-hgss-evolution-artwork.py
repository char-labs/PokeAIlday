#!/usr/bin/env python3
"""Export the original HGSS evolution scene from pret/pokeheartgold at the pinned commit.

Sources (asm/unk_020755E8.s sub_02076E64 / sub_02075E14, identical to pokeplatinum src/evolution.c):
- files/a/1/1/9 member 0: the evolution SPA, 13 emitters and 5 textures (NARC 0x77).
- files/a/1/1/5 members 0/1/8: BG3 character, screen and palette (NARC 0x73, two 16-colour banks).
- files/a/0/3/8: user window frame 0 (char 2, palette 26) around the message window at tiles
  (2, 19) 27x4, filled with colour 15 of font palette 8 (files/graphic/font member 8).
"""

import hashlib
import json
import runpy
import sys
import tempfile
from pathlib import Path
from urllib.request import urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).parent))
naming = runpy.run_path(str(Path(__file__).with_name('export-hgss-naming-artwork.py')))
helper = naming['helper']
PIN = helper['PIN']
RAW = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/'
CACHE = ROOT / 'build/hgss-original-animations/evolution'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSEvolutionArtwork'
WINDOW = (2, 19, 27, 4)  # AddWindowParameterized(bg 1, x 2, y 19, width 27, height 4, palette 11)


def fetch(path, name):
    target = CACHE / name
    if not target.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        target.write_bytes(urlopen(RAW + path, timeout=60).read())
    return target.read_bytes()


def particle_program(spa):
    """Reuses the move-effect SPA decoder; its module body past the helpers exports every move."""
    source = Path(__file__).with_name('export-hgss-move-effects.py').read_text().split('\nOUT.mkdir')[0]
    moves = {}
    exec(compile(source, 'export-hgss-move-effects.py', 'exec'), moves)
    with tempfile.TemporaryDirectory() as scratch:
        moves['OUT'] = Path(scratch)
        names = []
        for number, name in enumerate(moves['textures'](spa, 0)):
            target = f'hgss-evolution-spa-{number:02}'
            (OUT / f'{target}.png').write_bytes((Path(scratch) / f'{name}.png').read_bytes())
            names.append(target)
    return dict(textures=names, textureParameters=moves['texture_parameters'](spa), emitters=moves['emitters'](spa))


def background(archive):
    banks = helper['palette'](archive[8])
    layer = naming['screen'](helper['decompress'](archive[0]), helper['decompress'](archive[1]), banks)
    image = Image.new('RGBA', (256, 192), naming['rgb'](banks[0][0]))
    image.alpha_composite(layer.crop((0, 0, 256, 192)))
    return image


def message_window():
    winframe = helper['archive'](fetch('files/a/0/3/8', 'winframe-038.narc'))
    pixels = helper['character'](winframe[2])['data']
    colors = next(iter(helper['palette'](winframe[26]).values()))
    font = next(iter(helper['palette'](fetch('files/graphic/font/font_00000008.bin', 'font-palette-8.bin')).values()))
    wx, wy, ww, wh = WINDOW
    top = wy - 1
    image = Image.new('RGBA', (256, (wh + 2) * 8))
    out = image.load()
    placements = [(0, wx - 2, wy - 1, 1, 1), (1, wx - 1, wy - 1, 1, 1), (2, wx, wy - 1, ww, 1), (3, wx + ww, wy - 1, 1, 1),
                  (4, wx + ww + 1, wy - 1, 1, 1), (5, wx + ww + 2, wy - 1, 1, 1), (6, wx - 2, wy, 1, wh), (7, wx - 1, wy, 1, wh),
                  (9, wx + ww, wy, 1, wh), (10, wx + ww + 1, wy, 1, wh), (11, wx + ww + 2, wy, 1, wh),
                  (12, wx - 2, wy + wh, 1, 1), (13, wx - 1, wy + wh, 1, 1), (14, wx, wy + wh, ww, 1),
                  (15, wx + ww, wy + wh, 1, 1), (16, wx + ww + 1, wy + wh, 1, 1), (17, wx + ww + 2, wy + wh, 1, 1)]
    for tile, x0, y0, w, h in placements:
        for ty in range(y0, y0 + h):
            for tx in range(x0, x0 + w):
                for y in range(8):
                    for x in range(8):
                        value = (pixels[tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15
                        if value:
                            out[tx * 8 + x, (ty - top) * 8 + y] = naming['rgb'](colors[value])
    for y in range(8, (wh + 1) * 8):
        for x in range(wx * 8, (wx + ww) * 8):
            out[x, y] = naming['rgb'](font[15])
    return image, font


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    spa = helper['archive'](fetch('files/a/1/1/9', 'shinka-particle.narc'))[0]
    program = particle_program(spa)
    assert len(program['emitters']) == 13 and len(program['textures']) == 5
    window, font = message_window()
    images = {'evolution-background': background(helper['archive'](fetch('files/a/1/1/5', 'shinka-background.narc'))),
              'evolution-message-window': window}
    for name, image in images.items():
        image.save(OUT / f'{name}.png')
    files = sorted(path for path in OUT.glob('*.png'))
    manifest = dict(
        version=1, sourceCommit=PIN,
        source='files/a/1/1/9 (SPA), files/a/1/1/5 (BG3), files/a/0/3/8 (user frame 0), files/graphic/font palette 8',
        program=program,
        textColors=dict(messageForeground=list(naming['rgb'](font[1])[:3]), messageShadow=list(naming['rgb'](font[2])[:3])),
        images=[dict(name=path.stem, sha256=hashlib.sha256(path.read_bytes()).hexdigest()) for path in files])
    (OUT / 'HGSSEvolutionEffects.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print(len(files), 'images,', len(program['emitters']), 'emitters')


if __name__ == '__main__':
    main()
