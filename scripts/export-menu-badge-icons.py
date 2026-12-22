#!/usr/bin/env python3
"""Compose the main menu's badge icons (docs/specs/2026-12-01-menu-badge-icon-and-wild-title.md).

Each Kanto or Johto badge is the PokeAPI badge picture the Trainer Card already uses (MenuUIIcons/gym-badge-*.png), reduced to
fit 20 pixels, on the empty HGSS menu button; the crown, shown once Green and Red are beaten, is the app's own pixel
art. The ribbon, shown once Lance is beaten, is the HGSS Champion Ribbon (`src/ribbon.c`: a/0/3/9 member 72, palette 136). Every picture is centred inside the button's border (x 2…37, y 2…23).

    python3 scripts/export-menu-badge-icons.py
"""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen

from PIL import Image

OUT = Path(__file__).resolve().parents[1] / 'apps/macos/Projects/App/Resources/MenuUIIcons'
BADGES = ['boulder', 'cascade', 'thunder', 'rainbow', 'soul', 'marsh', 'volcano', 'earth',
          # Johto: not shown by the app yet (stage 1 of docs/specs/2026-12-17-johto-generation.md).
          'zephyr', 'hive', 'plain', 'fog', 'storm', 'mineral', 'glacier', 'rising']
SIZE = 20
INSIDE = (2, 2, 38, 24)
# The crown's left half; the right half mirrors it with Red's jewel in place of Green's. A Poké Ball tops it.
CROWN = [
    "........KK",
    ".......KRR",
    ".K.....KKW",
    "KYK....KWW",
    "KYK.....KK",
    "KYYK...KYY",
    "KYLYK.KYLY",
    "KYLYYKYLYY",
    "KYLYYYYLYY",
    "KYYYYYYYYY",
    "KKKKKKKKKK",
    "KLLLLLLLLL",
    "KYYGGYYYYY",
    "KYYGGYYYYY",
    "KSSSSSSSSS",
    "KKKKKKKKKK",
]
COLORS = dict(K=(56, 40, 24), Y=(248, 192, 40), L=(255, 240, 144), S=(200, 128, 24), R=(232, 40, 40),
              G=(40, 184, 72), W=(248, 248, 248))


def empty_button():
    """The Pokémon button with its ball painted over, as scripts/import-hgss-menu-icons.py does."""
    button = Image.open(OUT / 'hgss-menu-pokemon.png').convert('RGBA')
    for x in range(5, 35):
        for y in range(32):
            button.putpixel((x, y), button.getpixel((5, y)))
    return button


def crown():
    rows = [half + half[::-1].replace('G', 'R') for half in CROWN]
    image = Image.new('RGBA', (len(rows[0]), len(rows)))
    for y, row in enumerate(rows):
        for x, key in enumerate(row):
            if key != '.':
                image.putpixel((x, y), (*COLORS[key], 255))
    return image


def badge(name):
    image = Image.open(OUT / f'gym-badge-{name}.png').convert('RGBA')
    image = image.crop(image.getbbox())
    scale = SIZE / max(image.size)
    return image.resize((round(image.width * scale), round(image.height * scale)), Image.Resampling.LANCZOS)


def ribbon():
    helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-backgrounds.py')))
    cache = Path(__file__).resolve().parents[1] / 'build/hgss-original-animations/summary-objects-039.narc'
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{helper["PIN"]}/files/a/0/3/9').read())
    members = helper['archive'](cache.read_bytes())
    tiles, colors = helper['character'](members[72])['data'], helper['palette'](members[136])[0]
    image = Image.new('RGBA', (32, 32))
    for y in range(32):
        for x in range(32):
            index = tiles[(y // 8 * 4 + x // 8) * 32 + y % 8 * 4 + x % 8 // 2] >> 4 * (x % 2) & 15
            if index:
                image.putpixel((x, y), (*(round((colors[index] >> shift & 31) * 255 / 31) for shift in (0, 5, 10)), 255))
    image = image.crop(image.getbbox())
    height = INSIDE[3] - INSIDE[1]
    return image.resize((round(image.width * height / image.height), height), Image.Resampling.LANCZOS)


def main():
    left, top, right, bottom = INSIDE
    pictures = {f'hgss-menu-badge-{name}.png': badge(name) for name in BADGES}
    pictures['hgss-menu-badge-crown.png'] = crown()
    pictures['hgss-menu-badge-champion.png'] = ribbon()
    hashes = {}
    for name, picture in pictures.items():
        button = empty_button()
        button.alpha_composite(picture, (left + (right - left - picture.width) // 2,
                                         top + (bottom - top - picture.height) // 2))
        button.save(OUT / name)
        hashes[name] = hashlib.sha256((OUT / name).read_bytes()).hexdigest()
    (OUT / 'MenuBadgeIcons.json').write_text(json.dumps(dict(
        version=1, badges='MenuUIIcons/gym-badge-*.png (GymBadgeIcons.json)', crown='app pixel art in this script',
        champion='HGSS Champion Ribbon, a/0/3/9 member 72, palette 136',
        sha256=hashes), indent=1) + '\n')
    print('Composed', len(hashes), 'menu badge icons')


if __name__ == '__main__':
    main()
