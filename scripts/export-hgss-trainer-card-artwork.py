#!/usr/bin/env python3
"""Export the HGSS Trainer Card screens and the intro trainer pictures at original DS pixel size.

Trainer Card: NARC a/0/4/9 (NarcId 49, loaded by asm/overlay_trainer_card_main.s).
  palettes 0..5 card colour for 0..5 stars (256 colours), 28 lower-screen BG (16 banks)
  char 41 (8bpp) + screen 47 card front, screen 48 card back (white box = signature)
  char 43 (4bpp) + screen 50 lower background, 51 badge case (Johto only), 52 badge case (Johto + Kanto)
  char 44 (8bpp) + screen 54 male trainer, 55 female trainer, drawn over the card's picture frame
Every screen is exported as a full 256x192 layer so the original positions are kept.

Intro (files/demo/intro/intro, loose files): char 13 + palette 16 male, char 18 + palette 21 female (64x128),
char 10 + palette 11 Professor Oak (two 64x64 frames).

Not exported: the badge objects (char 46, cells 58, palette 30 plus members 32..39). Their per-badge palette
selection is not decoded yet.
"""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
tilemap = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-party-artwork.py')))['tilemap']
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork'
CARD = 'files/a/0/4/9'
INTRO = 'files/demo/intro/intro/intro_{:08d}.{}'


def download(path, name):
    cache = CACHE / name
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}').read())
    return cache.read_bytes()


def color(value):
    return tuple(round(((value >> shift) & 31) * 255 / 31) for shift in (0, 5, 10))


def pixel(char, tile, x, y):
    if char['depth'] == 8:
        return char['data'][tile * 64 + y * 8 + x]
    return (char['data'][tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15


def raster(char, banks, screen):
    """Text BG, 4bpp (palette bank in bits 12..15) or 8bpp (one 256-colour palette); colour 0 transparent."""
    width, height, entries = screen
    image = Image.new('RGBA', (width, height))
    pixels = image.load()
    for ty in range(height // 8):
        for tx in range(width // 8):
            entry = entries[ty * (width // 8) + tx]
            colors = banks[0] if char['depth'] == 8 else banks.get(entry >> 12, [0] * 16)
            for y in range(8):
                for x in range(8):
                    index = pixel(char, entry & 1023, 7 - x if entry & 1024 else x, 7 - y if entry & 2048 else y)
                    pixels[tx * 8 + x, ty * 8 + y] = color(colors[index]) + (255 if index else 0,)
    return image.crop((0, 0, 256, 192))


def tiles(char, colors, box):
    """A 2D-mapped character sheet region in tile order."""
    left, top, right, bottom = box
    width = char['width'] if char['width'] != 65535 else 16  # sheets without a size are 16 tiles wide
    image = Image.new('RGBA', (right - left, bottom - top))
    pixels = image.load()
    for y in range(top, bottom):
        for x in range(left, right):
            index = pixel(char, (y // 8) * width + x // 8, x % 8, y % 8)
            pixels[x - left, y - top] = color(colors[index]) + (255 if index else 0,)
    return image


def main():
    members = helper['archive'](download(CARD, 'trainer-card-049.narc'))
    character, palette = helper['character'], helper['palette']
    card, lower, trainer = character(members[41]), character(members[43]), character(members[44])
    images = {}
    for stars in range(6):
        images[f'card-front-{stars}'] = raster(card, palette(members[stars]), tilemap(members[47]))
        images[f'card-back-{stars}'] = raster(card, palette(members[stars]), tilemap(members[48]))
    lower_palette = palette(members[28])
    images['lower-background'] = raster(lower, lower_palette, tilemap(members[50]))
    images['badge-case-johto'] = raster(lower, lower_palette, tilemap(members[51]))
    images['badge-case-johto-kanto'] = raster(lower, lower_palette, tilemap(members[52]))
    images['card-trainer-male'] = raster(trainer, palette(members[0]), tilemap(members[54]))
    images['card-trainer-female'] = raster(trainer, palette(members[0]), tilemap(members[55]))

    def intro(number, extension):
        return download(INTRO.format(number, extension), f'intro-{number:02d}.{extension}')

    def first_bank(number):
        banks = palette(intro(number, 'NCLR'))
        return banks[min(banks)]

    images['intro-male'] = tiles(character(intro(13, 'NCGR')), first_bank(16), (0, 0, 64, 128))
    images['intro-female'] = tiles(character(intro(18, 'NCGR')), first_bank(21), (0, 0, 64, 128))
    oak = character(intro(10, 'NCGR'))
    for frame in range(2):
        images[f'intro-oak-{frame}'] = tiles(oak, first_bank(11), (frame * 64, 0, frame * 64 + 64, 64))

    OUT.mkdir(parents=True, exist_ok=True)
    exported = []
    for name, image in images.items():
        target = OUT / f'{name}.png'
        image.save(target)
        exported.append(dict(name=name, size=list(image.size), sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'trainer-card-artwork-manifest.json').write_text(json.dumps(dict(
        source=f'pret/pokeheartgold@{PIN} {CARD} (palettes 0..5 and 28, chars 41/43/44, screens 47/48/50/51/52/54/55); '
               'files/demo/intro/intro (chars 10/13/18, palettes 11/16/21)',
        images=exported), indent=1) + '\n')
    for item in exported:
        print(item['name'], item['size'])


if __name__ == '__main__':
    main()
