#!/usr/bin/env python3
"""Export the HGSS mart touch screen (overlay 31, NARC graphic/shop_gra) at original DS pixel size.

Members (from the ov31 loader calls and resdat 64..67/88): sub BG char 16 + palette 15 with
screen 17 (product list), 18 (the six product plates, copied per offered item), 19 (quantity)
and 20 (confirmation); OBJ char 23 + cells 24 + palette 22 hold the red cursors, page arrows,
quantity arrows and the A/B buttons (their A/B glyphs are cleared: the app has no such buttons
and draws Enter/Esc key caps there). The YES/NO touch buttons are system/touch_subwindow
(char 1, screens 2..5, palette 0 with one bank per button); their baked English lettering is
cleared so the app can draw the localized label. Window and sprite coordinates are listed in
docs/specs/2026-11-15-shop-quantity.md.
"""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
box = runpy.run_path(str(Path(__file__).with_name('export-hgss-box-artwork.py')))
helper = box['helper']
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSShopArtwork'
SHOP = 'files/graphic/shop_gra'
SHOP_MEMBERS = {15: 'NCLR', 16: 'NCGR', 17: 'NSCR', 18: 'NSCR', 19: 'NSCR', 20: 'NSCR', 22: 'NCLR', 23: 'NCGR', 24: 'NCER'}
PROMPT = 'files/system/touch_subwindow.narc'
CELLS = {0: 'shop-cursor-slot', 4: 'shop-cursor-page', 7: 'shop-cursor-back', 2: 'shop-page-left',
         3: 'shop-page-right', 6: 'shop-back', 22: 'shop-back-b', 12: 'shop-up', 13: 'shop-up-pressed',
         14: 'shop-down', 15: 'shop-down-pressed', 20: 'shop-buy'}


def fetch(path):
    cache = CACHE / ('shop-' + path.rsplit('/', 1)[1])
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}').read())
    return cache.read_bytes()


def blank_label(image):
    """Replace the lettering (the dark outline and its white fill, columns 8..39) with each row's face colour."""
    out = image.copy()
    for y in range(4, image.height - 4):
        face = image.getpixel((5, y))
        for x in range(8, image.width - 8):
            out.putpixel((x, y), face)
    return out


def blank_glyph(image):
    """Clear the round A/B glyph at the left of a button (columns 3..18) with each row's face colour."""
    out = image.copy()
    for y in range(image.height):
        face = image.getpixel((image.width // 2, y))
        if image.getpixel((3, y)) == image.getpixel((1, y)) or face[3] == 0:
            continue  # outline rows
        for x in range(3, 19):
            out.putpixel((x, y), face)
    return out


def main():
    members = {number: fetch(f'{SHOP}/shop_gra_{number:05d}.{kind}') for number, kind in SHOP_MEMBERS.items()}
    images, anchors = {}, {}
    for screen, name in [(17, 'shop-list'), (19, 'shop-quantity'), (20, 'shop-confirm')]:
        images[name] = box['background'](members, 16, screen, 15).crop((0, 0, 256, 192))
    plates = box['background'](members, 16, 18, 15).crop((0, 32, 128, 76))
    images['shop-slot'] = plates.crop(plates.getbbox())
    anchors['shop-slot'] = [plates.getbbox()[0], 32 + plates.getbbox()[1]]
    pixels = helper['character'](members[23])
    mapping, cells = helper['cells'](members[24])
    banks = helper['palette'](members[22])
    for cell, name in CELLS.items():
        images[name], left, top = helper['render_cell'](cells[cell], mapping, pixels, banks)
        anchors[name] = [left, top]
    for name in ['shop-buy', 'shop-back-b']:
        images[name] = blank_glyph(images[name])
    prompt = [helper['decompress'](member) if member[:1] == b'\x10' else member for member in helper['archive'](fetch(PROMPT))]
    colors = helper['palette'](prompt[0])
    for screen, bank, name in [(2, 0, 'shop-yes'), (3, 0, 'shop-yes-selected'), (4, 1, 'shop-no'), (5, 1, 'shop-no-selected')]:
        # YesNoPromptButton_Draw assigns palette slot + button index to the whole button.
        shifted = dict(colors)
        shifted[0] = colors[bank]
        image = background_with(prompt, shifted, screen)
        images[name] = blank_label(image)
    OUT.mkdir(parents=True, exist_ok=True)
    exported = []
    for name, image in images.items():
        target = OUT / f'{name}.png'
        image.save(target)
        exported.append(dict(name=name, size=list(image.size), anchor=anchors.get(name),
                             sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'shop-artwork-manifest.json').write_text(json.dumps(dict(
        source=f'pret/pokeheartgold@{PIN} {SHOP}, {PROMPT}', images=exported), indent=1) + '\n')
    for item in exported:
        print(item['name'], item['size'], item['anchor'])


def background_with(members, banks, screen):
    original = helper['palette']
    helper_palette = box['background'].__globals__['helper']
    helper_palette['palette'] = lambda _: banks
    try:
        return box['background'](members, 1, screen, 0)
    finally:
        helper_palette['palette'] = original


if __name__ == '__main__':
    main()
