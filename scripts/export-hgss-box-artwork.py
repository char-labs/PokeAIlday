#!/usr/bin/env python3
"""Export the HGSS PC box (overlay 14, NARC a/0/1/9) artwork at original DS pixel size.

Members (from ov14 loader calls): BG2 char 3 + screen 2 + palette 4 is the box frame,
sub BG char 6 + screen 5 + palette 7 is the Pokemon info panel (screen 0 the ruled move paper), char 14 + screens 8/11
are the party tray and message window, wallpapers are chars 16..31 with palettes 40..55,
OBJ char 66 + cells 67 + palette 69 hold the hand cursor, box arrows and the red tab cursor,
and char 64 + palette 65 is the nine-slice menu button. Text windows (ov14_021F84B4) are
listed in docs/specs/2026-11-15-pc-storage.md.
"""
import hashlib
import json
import runpy
import struct
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations/box-019.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSBoxArtwork'
TYPE_CACHE = ROOT / 'build/hgss-original-animations/type-icons-008.narc'
FONT = ROOT / 'apps/macos/Projects/App/Resources/Fonts/Galmuri9.ttf'
# TypeIconGfx (unk_02077678.s): NARC a/0/0/8, palette 74, char ids and palette bank per type id.
TYPE_CHARS = [234, 225, 227, 235, 229, 237, 231, 228, 238, 236, 226, 241, 233, 222, 223, 230, 221, 224]
TYPE_BANKS = [0, 0, 1, 1, 0, 0, 2, 1, 0, 2, 0, 1, 2, 0, 1, 1, 2, 0]
# Type 9 is TYPE_MYSTERY (???), the type of Curse.
TYPES = ['normal', 'fighting', 'flying', 'poison', 'ground', 'rock', 'bug', 'ghost', 'steel', 'unknown',
         'fire', 'water', 'grass', 'electric', 'psychic', 'ice', 'dragon', 'dark']
KOREAN_TYPES = dict(normal='노말', fighting='격투', flying='비행', poison='독', ground='땅', rock='바위',
                    bug='벌레', ghost='고스트', steel='강철', fire='불꽃', water='물', grass='풀',
                    electric='전기', psychic='에스퍼', ice='얼음', dragon='드래곤', dark='악')
WALLPAPERS = ['forest', 'city', 'desert', 'savanna', 'crag', 'volcano', 'snow', 'cave',
              'beach', 'seafloor', 'river', 'sky', 'pokecenter', 'machine', 'checks', 'simple']


def rgb(color, alpha=255):
    return tuple(round(((color >> shift) & 31) * 255 / 31) for shift in (0, 5, 10)) + (alpha,)


def background(members, char, screen, pal):
    pixels = helper['character'](members[char])
    banks = helper['palette'](members[pal])
    payload = helper['sections'](members[screen], b'RCSN')[b'NRCS']
    width, height, _, _, length = struct.unpack_from('<HHHHI', payload)
    entries = struct.unpack_from('<' + 'H' * (length // 2), payload, 12)
    image = Image.new('RGBA', (width, height))
    out = image.load()
    for ty in range(height // 8):
        for tx in range(width // 8):
            index = ((ty // 32) * (width // 256) + tx // 32) * 1024 + (ty % 32) * 32 + tx % 32 if width > 256 else ty * (width // 8) + tx
            entry = entries[index]
            colors = banks[entry >> 12]
            for y in range(8):
                for x in range(8):
                    sx, sy = (7 - x if entry & 1024 else x), (7 - y if entry & 2048 else y)
                    value = (pixels['data'][(entry & 1023) * 32 + sy * 4 + sx // 2] >> (4 * (sx % 2))) & 15
                    out[tx * 8 + x, ty * 8 + y] = rgb(colors[value], 255 if value else 0)
    return image


def wallpaper(members, index):
    pixels = helper['character'](members[16 + index])
    colors = next(iter(helper['palette'](members[40 + index]).values()))
    width, height = pixels['width'], pixels['height']
    image = Image.new('RGBA', (width * 8, height * 8))
    out = image.load()
    for tile in range(width * height):
        for y in range(8):
            for x in range(8):
                value = (pixels['data'][tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15
                out[(tile % width) * 8 + x, (tile // width) * 8 + y] = rgb(colors[value])
    return image


def ruled_every_other(image):
    """The paper is ruled every 8 px (y 7, 15, ...) but a move line is 16 px tall, so a rule would
    cross every label. Keep the rules under each line (y 15, 31, 47, 63) and fill the others."""
    out = image.copy()
    fill = image.getpixel((0, 0))
    for y in range(7, image.height, 16):
        for x in range(image.width):
            out.putpixel((x, y), fill)
    return out


def tiles(members, char, pal, bank, columns, rows):
    """A raw tile grid (member 64 is a 3x4 nine-slice button frame, normal then pressed)."""
    pixels = helper['character'](members[char])
    colors = list(helper['palette'](members[pal]).values())[bank]
    image = Image.new('RGBA', (columns * 8, rows * 8))
    out = image.load()
    for tile in range(columns * rows):
        for y in range(8):
            for x in range(8):
                value = (pixels['data'][tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15
                out[(tile % columns) * 8 + x, (tile // columns) * 8 + y] = rgb(colors[value], 255 if value else 0)
    return image


def type_icons():
    """32x16 original (US) type icons, plus Korean ones: same frame, the English lettering
    (the two ink colours on the fill, rows 3..12) cleared and Galmuri9 Hangul drawn in those colours."""
    from PIL import ImageDraw, ImageFont
    if not TYPE_CACHE.exists():
        TYPE_CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/0/8').read())
    members = helper['archive'](TYPE_CACHE.read_bytes())
    banks = list(helper['palette'](members[74]).values())
    font = ImageFont.truetype(str(FONT), 10)
    images = {}
    for index, name in enumerate(TYPES):
        if name is None:
            continue
        pixels = helper['character'](members[TYPE_CHARS[index]])
        colors = banks[TYPE_BANKS[index]]
        values = [[(pixels['data'][((y // 8) * 4 + x // 8) * 32 + (y % 8) * 4 + (x % 8) // 2] >> (4 * (x % 2))) & 15
                   for x in range(32)] for y in range(16)]
        def paint(grid):
            image = Image.new('RGBA', (32, 16))
            for y in range(16):
                for x in range(32):
                    image.putpixel((x, y), rgb(colors[grid[y][x]], 255 if grid[y][x] else 0))
            return image
        images[f'pc-type-{name}'] = paint(values)
        if name == 'unknown':
            # "???" needs no translation: the Korean badge keeps the original lettering.
            images[f'pc-type-{name}-ko'] = images[f'pc-type-{name}']
            continue
        from collections import Counter
        fill = values[3][1]
        inks = Counter(v for row in values[4:12] for v in row[1:31] if v != fill).most_common(2)
        ink, shade = sorted((v for v, _ in inks), key=lambda v: -sum(rgb(colors[v])[:3]))
        blank = [[fill if 3 <= y <= 12 else v for v in row] for y, row in enumerate(values)]
        # Centre the drawn ink, not textbbox (whose advance box sat the lettering 1-2 px left).
        # An odd spare pixel goes left: the drop shadow already weights the right side.
        label = KOREAN_TYPES[name]
        drawn = Image.new('1', (64, 32))
        draw = ImageDraw.Draw(drawn)
        draw.fontmode = '1'
        draw.text((16, 8), label, fill=1, font=font)
        left, top, right, bottom = drawn.getbbox()
        x, y = (33 - (right - left)) // 2 - left, 3 + (9 - (bottom - top)) // 2 - top
        mask = Image.new('1', (32, 16))
        mask.paste(drawn, (x, y))
        for py in range(16):
            for px in range(32):
                if mask.getpixel((px, py)):
                    if py + 1 <= 12 and px + 1 < 31 and blank[py + 1][px + 1] == fill:
                        blank[py + 1][px + 1] = shade
            for px in range(32):
                if mask.getpixel((px, py)):
                    blank[py][px] = ink
        images[f'pc-type-{name}-ko'] = paint(blank)
    return images


def main():
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/1/9').read())
    members = helper['archive'](CACHE.read_bytes())
    OUT.mkdir(parents=True, exist_ok=True)
    images = {
        'pc-box-frame': background(members, 3, 2, 4),
        'pc-info-panel': background(members, 6, 5, 7),
        'pc-party-tray': background(members, 14, 8, 4),
        'pc-message': background(members, 14, 11, 4),
        # Sub BG2 ruled paper behind the four move lines (window 9..16, 11 tiles wide).
        'pc-moves-paper': ruled_every_other(background(members, 6, 0, 7).crop((0, 0, 88, 64))),
        'pc-button': tiles(members, 64, 65, 0, 3, 4),
        'pc-button-pressed': tiles(members, 64, 65, 1, 3, 4),
    }
    # The selected command button is red with white text (HGSS box menu): the button frame with
    # its cream face and lower band swapped for the tray header reds of palette 4.
    red = {rgb(0x6fdf): (230, 123, 132, 255), rgb(0x5f3a): (230, 123, 132, 255), rgb(0x4e94): (189, 82, 90, 255)}
    selected = images['pc-button'].copy()
    selected.putdata([red.get(pixel, pixel) for pixel in selected.getdata()])
    images['pc-button-selected'] = selected
    images.update(type_icons())
    for index, name in enumerate(WALLPAPERS):
        images[f'pc-wallpaper-{index:02d}'] = wallpaper(members, index)
    pixels = helper['character'](members[66])
    mapping, cells = helper['cells'](members[67])
    banks = helper['palette'](members[69])
    anchors = {}
    for cell, name in [(0, 'pc-arrow-left'), (2, 'pc-arrow-right'), (4, 'pc-slot-select'),
                       (8, 'pc-hand-open'), (11, 'pc-hand-grab'), (12, 'pc-hand-shadow'),
                       (5, 'pc-tab-cursor')]:
        image, left, top = helper['render_cell'](cells[cell], mapping, pixels, banks)
        images[name] = image
        anchors[name] = [left, top]
    exported = []
    for name, image in images.items():
        target = OUT / f'{name}.png'
        image.save(target)
        exported.append(dict(name=name, size=list(image.size), anchor=anchors.get(name),
                             sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'box-artwork-manifest.json').write_text(json.dumps(dict(source=f'pret/pokeheartgold@{PIN} files/a/0/1/9, a/0/0/8 (type icons)',
                                                       wallpapers=WALLPAPERS, images=exported), indent=1) + '\n')
    for item in exported:
        print(item['name'], item['size'], item['anchor'])


if __name__ == '__main__':
    main()
