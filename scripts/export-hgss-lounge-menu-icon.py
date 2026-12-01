#!/usr/bin/env python3
"""Export the Lounge's main-menu icon: the Pokémon Center floor emblem on the empty HGSS menu button.

HGSS has no start-menu button for a Pokémon Center, so the Lounge uses the Center's floor emblem
`pc_room7` (room texture bank a/0/4/4 member 26, as scripts/export-hgss-lounge-artwork.py exports it). The 50-pixel
emblem is reduced to 20 pixels with its own four colours and centred inside the button's border (x 2…37, y 2…23), as
the Pokémon button's ball is. Run with the Lounge tools environment (ndspy):

    build/lounge-tools/bin/python scripts/export-hgss-lounge-menu-icon.py
"""
import hashlib
import json
import runpy
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'private-assets/apps/macos/Projects/App/Resources/HGSSLoungeArtwork'
OUT = ROOT / 'apps/macos/Projects/App/Resources/MenuUIIcons'
SIZE = 20
# The border's inside on the 40×32 button (rows 24…31 are below the button).
INSIDE = (2, 2, 38, 24)


def main():
    converter = runpy.run_path(str(Path(__file__).with_name('convert-hgss-lounge-scenes.py')))
    bank = ART / json.loads((ART / 'manifest.json').read_text())['rooms']['pokemon-center']['roomTexture']
    textures = converter['load_textures'](bank)
    emblem = textures['textures']['pc_room7'].renderAsImage(textures['palettes']['pc_room7_pl']).convert('RGBA')
    emblem = emblem.crop(emblem.getbbox())
    colors = sorted({pixel[:3] for pixel in emblem.getdata() if pixel[3]})
    assert len(colors) == 4, colors
    small = emblem.resize((SIZE, SIZE), Image.Resampling.BOX)
    for y in range(SIZE):
        for x in range(SIZE):
            r, g, b, a = small.getpixel((x, y))
            nearest = min(colors, key=lambda c: (c[0] - r) ** 2 + (c[1] - g) ** 2 + (c[2] - b) ** 2)
            small.putpixel((x, y), (*nearest, 255) if a >= 128 else (0, 0, 0, 0))
    # The empty button: the Pokémon button with its ball painted over, as scripts/import-hgss-menu-icons.py does.
    button = Image.open(OUT / 'hgss-menu-pokemon.png').convert('RGBA')
    for x in range(5, 35):
        for y in range(32):
            button.putpixel((x, y), button.getpixel((5, y)))
    left, top, right, bottom = INSIDE
    button.alpha_composite(small, (left + (right - left - SIZE) // 2, top + (bottom - top - SIZE) // 2))
    button.save(OUT / 'hgss-menu-lounge.png')
    manifest = dict(version=1, sourceCommit=json.loads((ART / 'manifest.json').read_text())['revision'],
                    source='files/a/0/4/4 member 26 (texture pc_room7, palette pc_room7_pl)',
                    sourceSHA256=hashlib.sha256(bank.read_bytes()).hexdigest(), size=SIZE,
                    sha256=hashlib.sha256((OUT / 'hgss-menu-lounge.png').read_bytes()).hexdigest())
    (OUT / 'HGSSLoungeMenuIcon.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print('Exported the Lounge menu icon')


if __name__ == '__main__':
    main()
