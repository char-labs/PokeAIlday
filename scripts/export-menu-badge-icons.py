#!/usr/bin/env python3
"""Compose the main menu's badge icons (docs/specs/2026-12-01-menu-badge-icon-and-wild-title.md).

Each Kanto or Johto badge is the PokeAPI badge picture the Trainer Card already uses (MenuUIIcons/gym-badge-*.png), reduced to
fit 20 pixels, on the empty HGSS menu button; the crown, shown once Green and Red are beaten, is the app's own pixel
art. Every picture is centred inside the button's border (x 2…37, y 2…23).

    python3 scripts/export-menu-badge-icons.py
"""
import hashlib
import json
from pathlib import Path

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


def main():
    left, top, right, bottom = INSIDE
    pictures = {f'hgss-menu-badge-{name}.png': badge(name) for name in BADGES}
    pictures['hgss-menu-badge-crown.png'] = crown()
    hashes = {}
    for name, picture in pictures.items():
        button = empty_button()
        button.alpha_composite(picture, (left + (right - left - picture.width) // 2,
                                         top + (bottom - top - picture.height) // 2))
        button.save(OUT / name)
        hashes[name] = hashlib.sha256((OUT / name).read_bytes()).hexdigest()
    (OUT / 'MenuBadgeIcons.json').write_text(json.dumps(dict(
        version=1, badges='MenuUIIcons/gym-badge-*.png (GymBadgeIcons.json)', crown='app pixel art in this script',
        sha256=hashes), indent=1) + '\n')
    print('Composed', len(hashes), 'menu badge icons')


if __name__ == '__main__':
    main()
