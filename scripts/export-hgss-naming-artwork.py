#!/usr/bin/env python3
"""Export the HGSS naming screen (src/naming_screen.c, NARC data/namein) at original DS pixel size.

Main engine (touch screen): BG2 = namein 2/4 frame, BG1/BG0 = keyboard boards 6..9 scrolled to
(-11, -80) with windows 0/1 at tiles (2, 1) 26x12 (checker cells 16x19, sKeyboardFrameColors /
sKeyboardFillValues in BG palette bank 1), OBJ = namein 10/12/14 with palette 1.
Sub engine (top screen): black backdrop and the user-frame message box (winframe a/0/3/8,
frame 0: char 2, palette 26) around window 9 at tiles (2, 19) 27x4.
Text uses the original system font (graphic/font 0, 2bpp 16x16, glyph id = character code).
The app composes these layers with the coordinates recorded in the manifest.
"""
import hashlib
import json
import re
import runpy
import struct
import sys
from pathlib import Path
from urllib.request import urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).parent))
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
PIN = helper['PIN']
RAW = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/'
CACHE = ROOT / 'build/hgss-original-animations/namein'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSNamingArtwork'

KEYBOARD_FRAME_COLORS = [0x04, 0x07, 0x0D, 0x0A]  # sKeyboardFrameColors
KEYBOARD_FILL_VALUES = [0x03, 0x06, 0x0C, 0x09]   # sKeyboardFillValues
PAGES = ['upper', 'lower', 'others']  # boards 6, 7, 8 (salmon, orange, blue); 9 is the unused JP page
# (sequence, name) for the OBJ animations the screen uses (sUISpritesParam, cursor, entry, icon).
SEQUENCES = [
    (0, 'tab-upper-on'), (3, 'tab-upper-off'), (5, 'tab-lower-on'), (8, 'tab-lower-off'),
    (10, 'tab-others-on'), (13, 'tab-others-off'), (23, 'back'), (24, 'back-press'),
    (25, 'ok'), (26, 'ok-press'), (37, 'panel'), (39, 'cursor-key'), (40, 'cursor-tab'),
    (41, 'cursor-button'), (43, 'entry-slot'), (44, 'entry-slot-current'), (45, 'gender-male'),
    (46, 'gender-female'), (60, 'press'),
]
GLOW = (1, 13)  # NamingScreen_PaletteGlowEffect animates OBJ palette word 0x3A/2 = bank 1, colour 13
PAGE_ARRAYS = ['Upper', 'Lower', 'Symbols']


def fetch(path, name):
    target = CACHE / name
    if not target.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        target.write_bytes(urlopen(RAW + path, timeout=60).read())
    return target.read_bytes()


def namein(index, kind):
    return fetch(f'files/data/namein/namein_{index:08d}.{kind}', f'namein_{index:08d}.{kind}')


def rgb(color, alpha=255):
    return tuple(round(((color >> shift) & 31) * 255 / 31) for shift in (0, 5, 10)) + (alpha,)


def screen(char, scrn, banks):
    pixels = helper['character'](char)['data']
    payload = helper['sections'](scrn, b'RCSN')[b'NRCS']
    width, height, _, _, length = struct.unpack_from('<HHHHI', payload)
    entries = struct.unpack_from('<' + 'H' * (length // 2), payload, 12)
    image = Image.new('RGBA', (width, height))
    out = image.load()
    for ty in range(height // 8):
        for tx in range(width // 8):
            entry = entries[ty * (width // 8) + tx]
            colors = banks[entry >> 12]
            for y in range(8):
                for x in range(8):
                    sx, sy = (7 - x if entry & 1024 else x), (7 - y if entry & 2048 else y)
                    value = (pixels[(entry & 1023) * 32 + sy * 4 + sx // 2] >> (4 * (sx % 2))) & 15
                    if value:
                        out[tx * 8 + x, ty * 8 + y] = rgb(colors[value])
    return image


def board(page, banks):
    """Keyboard board as shown: page screen with window 0/1 (bg tiles 2,1 26x12) filled like
    NamingScreen_DrawKeyboardOnWindow, before the characters are printed."""
    image = screen(namein(2, 'NCGR'), namein(6 + page, 'NSCR'), banks)
    base, alternate = rgb(banks[1][KEYBOARD_FRAME_COLORS[page]]), rgb(banks[1][KEYBOARD_FILL_VALUES[page]])
    out = image.load()
    for y in range(96):
        for x in range(208):
            column, row = x // 16, y // 19
            odd = row < 5 and (column % 2 == 1) == (row % 2 == 0)
            out[16 + x, 8 + y] = alternate if odd else base
    return image


def sequences(data):
    payload = helper['sections'](data, b'RNAN')[b'KNBA']
    count, _, sequence_offset, frame_offset, value_offset = struct.unpack_from('<HHIII', payload)
    result = []
    for number in range(count):
        frames, loop_start, kind, play_mode, relative = struct.unpack_from('<HHIII', payload, sequence_offset + number * 16)
        assert kind in (0x10000, 0x10002), kind
        values = []
        for frame in range(frames):
            value, duration, _ = struct.unpack_from('<IHH', payload, frame_offset + relative + frame * 8)
            if kind == 0x10002:
                cell, _, x, y = struct.unpack_from('<HHhh', payload, value_offset + value)
            else:
                cell, x, y = struct.unpack_from('<H', payload, value_offset + value)[0], 0, 0
            values.append(dict(cell=cell, duration=duration, x=x, y=y))
        result.append(dict(loopStart=loop_start, playMode=play_mode, frames=values))
    return result


def glow_mask(objects, mapping, pixels, left, top, size):
    """White where an OBJ uses the glowing palette colour, so the app can tint it per frame."""
    mask = Image.new('RGBA', size)
    raw = pixels['data']
    for obj in objects:
        if obj['palette'] != GLOW[0]:
            continue
        for y in range(obj['height']):
            for x in range(obj['width']):
                tile = (y // 8) * (obj['width'] // 8) + x // 8
                position = obj['partition'] + obj['tile'] * (32 << mapping) + tile * 32 + (y % 8) * 4 + (x % 8) // 2
                value = (raw[position] >> ((x % 2) * 4)) & 15
                if value != GLOW[1]:
                    continue
                px = obj['width'] - 1 - x if obj['flipX'] else x
                py = obj['height'] - 1 - y if obj['flipY'] else y
                mask.putpixel((obj['x'] - left + px, obj['y'] - top + py), (255, 255, 255, 255))
    return mask if mask.getbbox() else None


def font_glyphs(codes, fg, shadow):
    data = fetch('files/graphic/font/font_00000000.bin', 'font-system.bin')
    header_size, width_start, count, _, _, tiles_wide, tiles_high = struct.unpack_from('<IIIBBBB', data)
    size = 16 * tiles_wide * tiles_high
    glyphs = {}
    for code in codes:
        glyph = code - 1 if code <= count else 427
        image = Image.new('RGBA', (8 * tiles_wide, 8 * tiles_high))
        base = header_size + glyph * size
        for tile in range(tiles_wide * tiles_high):
            for y in range(8):
                row = struct.unpack_from('<H', data, base + tile * 16 + y * 2)[0]
                for x in range(8):
                    value = (row >> (14 - 2 * x)) & 3
                    if value in (1, 2):
                        image.putpixel(((tile % tiles_wide) * 8 + x, (tile // tiles_wide) * 8 + y), fg if value == 1 else shadow)
        glyphs[code] = (image, data[width_start + glyph])
    return glyphs


def keyboard_pages(source, charcodes):
    pages = []
    for name in PAGE_ARRAYS:
        rows = []
        for row in range(1, 6):
            match = re.search(rf'sKeyboardRow_{name}_{row}\[\] = {{([^}}]*)}}', source)
            rows.append([charcodes[token.strip()] for token in match.group(1).split(',') if token.strip() != 'EOS'])
        pages.append(rows)
    return pages


# Korean-version labels (Bulbapedia "Nicknaming_Korean_IV": tabs 가 / ABC / 1/?, buttons DEL / END) drawn in
# the US sprites' own label styles: tab letters 6 px tall, button letters 7 px tall, outlined by the colour the
# original uses next to each letter pixel (orthogonal and diagonal neighbours differ).
TAB_FONT = {
    'A': ['.##.', '#..#', '#..#', '####', '#..#', '#..#'],
    'B': ['###.', '#..#', '###.', '#..#', '#..#', '###.'],
    'C': ['.##.', '#..#', '#...', '#...', '#..#', '.##.'],
    '1': ['.#.', '##.', '.#.', '.#.', '.#.', '###'],
    '/': ['...#', '..#.', '..#.', '.#..', '.#..', '#...'],
    '?': ['.##.', '#..#', '..#.', '.#..', '....', '.#..'],
    '가': ['####.#.', '...#.#.', '...#.##', '...#.#.', '..#..#.', '##...#.'],
}
BUTTON_FONT = {
    'D': ['####.', '#...#', '#...#', '#...#', '#...#', '#...#', '####.'],
    'E': ['#####', '#....', '#....', '####.', '#....', '#....', '#####'],
    'L': ['#....', '#....', '#....', '#....', '#....', '#....', '#####'],
    'N': ['#...#', '##..#', '#.#.#', '#.#.#', '#..##', '#...#', '#...#'],
}
LABELS = [('tab-upper-on', 'tab-hangul-on', '가'), ('tab-upper-off', 'tab-hangul-off', '가'),
          ('tab-lower-on', 'tab-latin-on', 'ABC'), ('tab-lower-off', 'tab-latin-off', 'ABC'),
          ('tab-others-on', 'tab-symbols-on', '1/?'), ('tab-others-off', 'tab-symbols-off', '1/?'),
          ('back', 'del', 'DEL'), ('back-press', 'del-press', 'DEL'), ('ok', 'end', 'END'), ('ok-press', 'end-press', 'END')]


def neighbours(points, x, y, steps):
    return any((x + dx, y + dy) in points for dx, dy in steps)


ORTHOGONAL = [(1, 0), (-1, 0), (0, 1), (0, -1)]
DIAGONAL = [(1, 1), (1, -1), (-1, 1), (-1, -1)]


def relabel(image, text, font, label=None, box=None):
    """Erase the label (the most common colour of the text rows that is surrounded on both sides by
    outline colours) and draw `text` in the same colours, centred on the old label."""
    image = image.copy()
    pixels = image.load()
    width, height = image.size
    faces = {}
    for y in range(height):
        for x in range(width):
            if pixels[x, y][3]:
                faces[pixels[x, y]] = faces.get(pixels[x, y], 0) + 1
    # Label colour: the brightest colour whose pixels form a band 6..8 rows tall in the middle of the sprite.
    # Tabs share their label colour with the tab's inner ring, so they pass the colour and the inner box.
    if label is not None:
        x0, y0, x1, y1 = box
        letters = {(x, y) for y in range(y0, y1) for x in range(x0, x1) if pixels[x, y] == label}
        rows = sorted({y for _, y in letters})
        return redraw(image, pixels, letters, label, rows, text, font)
    candidates = []
    for color in faces:
        rows = sorted({y for y in range(height) for x in range(width) if pixels[x, y] == color})
        if 5 <= rows[-1] - rows[0] <= 8 and rows[0] > 12:
            candidates.append((sum(color[:3]), color, rows))
    _, label, rows = max(candidates)
    letters = {(x, y) for y in range(height) for x in range(width) if pixels[x, y] == label}
    return redraw(image, pixels, letters, label, rows, text, font)


def redraw(image, pixels, letters, label, rows, text, font):
    columns = [x for x, _ in letters]
    left, right, top = min(columns), max(columns), rows[0]
    ortho, diag, face = {}, {}, {}
    for y in range(top - 1, rows[-1] + 2):
        for x in range(left - 1, right + 2):
            if (x, y) in letters:
                continue
            bucket = ortho if neighbours(letters, x, y, ORTHOGONAL) else diag if neighbours(letters, x, y, DIAGONAL) else face
            bucket[pixels[x, y]] = bucket.get(pixels[x, y], 0) + 1
    ortho, face = max(ortho, key=ortho.get), max(face, key=face.get)
    diag = max(diag, key=diag.get) if diag else face
    for y in range(top - 1, rows[-1] + 2):
        for x in range(left - 1, right + 2):
            pixels[x, y] = face
    glyphs = [font[character] for character in text]
    total = sum(len(glyph[0]) for glyph in glyphs) + len(glyphs) - 1
    x0 = (left + right + 1 - total) // 2
    new = set()
    for glyph in glyphs:
        for gy, line in enumerate(glyph):
            for gx, bit in enumerate(line):
                if bit == '#':
                    new.add((x0 + gx, top + gy))
        x0 += len(glyph[0]) + 1
    for y in range(top - 1, top + len(glyphs[0]) + 1):
        for x in range(min(p[0] for p in new) - 1, max(p[0] for p in new) + 2):
            if (x, y) in new:
                pixels[x, y] = label
            elif neighbours(new, x, y, ORTHOGONAL):
                pixels[x, y] = ortho
            elif neighbours(new, x, y, DIAGONAL):
                pixels[x, y] = diag
    return image


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    source = fetch('src/naming_screen.c', 'naming_screen.c').decode()
    charcodes = {m.group(1): int(m.group(2), 0) for m in re.finditer(r'#define (CHAR_\w+)\s+(0x[0-9A-Fa-f]+|\d+)',
                                                                     fetch('include/constants/charcode.h', 'charcode.h').decode())}
    charmap = {}
    for line in fetch('tools/msgenc/charmap.txt', 'charmap.txt').decode().splitlines():
        if re.match(r'^[0-9A-F]{4}=.$', line):
            charmap.setdefault(int(line[:4], 16), line[5])
    bg_banks = helper['palette'](namein(0, 'NCLR'))
    images, records = {}, {}

    frame = screen(namein(2, 'NCGR'), namein(4, 'NSCR'), bg_banks)
    backdrop = Image.new('RGBA', frame.size, rgb(bg_banks[0][0]))
    backdrop.alpha_composite(frame)
    images['naming-frame'] = backdrop
    for page, name in enumerate(PAGES):
        images[f'naming-board-{name}'] = board(page, bg_banks)

    # Top screen: user frame 0 (winframe char 2, palette 26) around window 9 (2, 19, 27x4), filled with colour 15.
    winframe = helper['archive'](fetch('files/a/0/3/8', 'winframe-038.narc'))
    frame_pixels = helper['character'](winframe[2])['data']
    frame_colors = next(iter(helper['palette'](winframe[26]).values()))
    font_colors = next(iter(helper['palette'](fetch('files/graphic/font/font_00000008.bin', 'font-palette-8.bin')).values()))
    top = Image.new('RGBA', (256, 192), (0, 0, 0, 255))
    wx, wy, ww, wh = 2, 19, 27, 4
    placements = [(0, wx - 2, wy - 1, 1, 1), (1, wx - 1, wy - 1, 1, 1), (2, wx, wy - 1, ww, 1), (3, wx + ww, wy - 1, 1, 1),
                  (4, wx + ww + 1, wy - 1, 1, 1), (5, wx + ww + 2, wy - 1, 1, 1), (6, wx - 2, wy, 1, wh), (7, wx - 1, wy, 1, wh),
                  (9, wx + ww, wy, 1, wh), (10, wx + ww + 1, wy, 1, wh), (11, wx + ww + 2, wy, 1, wh),
                  (12, wx - 2, wy + wh, 1, 1), (13, wx - 1, wy + wh, 1, 1), (14, wx, wy + wh, ww, 1),
                  (15, wx + ww, wy + wh, 1, 1), (16, wx + ww + 1, wy + wh, 1, 1), (17, wx + ww + 2, wy + wh, 1, 1)]
    out = top.load()
    for tile, x0, y0, w, h in placements:
        for ty in range(y0, y0 + h):
            for tx in range(x0, x0 + w):
                for y in range(8):
                    for x in range(8):
                        value = (frame_pixels[tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15
                        if value:
                            out[tx * 8 + x, ty * 8 + y] = rgb(frame_colors[value])
    for y in range(wy * 8, (wy + wh) * 8):
        for x in range(wx * 8, (wx + ww) * 8):
            out[x, y] = rgb(font_colors[15])
    images['naming-top'] = top

    pixels = helper['character'](namein(10, 'NCGR'))
    obj_banks = helper['palette'](namein(1, 'NCLR'))
    mapping, cells = helper['cells'](namein(12, 'NCER'))
    animations = sequences(namein(14, 'NANR'))
    for number, name in SEQUENCES:
        frames = []
        for index, frame_info in enumerate(animations[number]['frames']):
            objects = cells[frame_info['cell']]
            image, left, top_offset = helper['render_cell'](objects, mapping, pixels, obj_banks)
            key = f'naming-{name}-{index}'
            images[key] = image
            mask = glow_mask(objects, mapping, pixels, left, top_offset, image.size) if objects else None
            if mask:
                images[key + '-glow'] = mask
            frames.append(dict(image=key, glow=bool(mask), x=left + frame_info['x'], y=top_offset + frame_info['y'],
                               duration=frame_info['duration'], empty=not objects))
        records[name] = dict(sequence=number, loopStart=animations[number]['loopStart'],
                             loops=animations[number]['playMode'] == 2, frames=frames)

    for original, name, text in LABELS:
        source_record = records[original]
        frames = []
        for index, frame_info in enumerate(source_record['frames']):
            key = f'naming-{name}-{index}'
            if name.startswith('tab'):
                color = (230, 230, 230, 255) if name.endswith('-on') else (206, 173, 66, 255)
                images[key] = relabel(images[frame_info['image']], text, TAB_FONT, color, (2, 10, 28, 28))
            else:
                images[key] = relabel(images[frame_info['image']], text, BUTTON_FONT)
            if frame_info['glow']:
                images[key + '-glow'] = images[frame_info['image'] + '-glow']
            frames.append(dict(frame_info, image=key))
        records[name] = dict(source_record, frames=frames)
    layouts = keyboard_pages(source, charcodes)
    codes = sorted({code for page in layouts for row in page for code in row if code != charcodes['CHAR_SPACE']})
    glyph_sets = {
        'keyboard': font_glyphs(codes, rgb(bg_banks[1][14]), rgb(bg_banks[1][15])),
        'entry': font_glyphs(codes, rgb(bg_banks[0][14]), rgb(bg_banks[0][15])),
    }
    glyph_records = []
    for scheme, glyphs in glyph_sets.items():
        atlas = Image.new('RGBA', (16 * 16, 16 * ((len(codes) + 15) // 16)))
        for index, code in enumerate(codes):
            atlas.alpha_composite(glyphs[code][0], ((index % 16) * 16, (index // 16) * 16))
        images[f'naming-glyphs-{scheme}'] = atlas
    for index, code in enumerate(codes):
        glyph_records.append(dict(character=charmap[code], code=code, index=index, width=glyph_sets['keyboard'][code][1]))
    space = charmap[charcodes['CHAR_SPACE']]
    pages = [[''.join(charmap[code] for code in row).replace(space, ' ') for row in page] for page in layouts]

    exported = []
    for name, image in sorted(images.items()):
        target = OUT / f'{name}.png'
        image.save(target)
        exported.append(dict(name=name, size=list(image.size), sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    manifest = dict(
        source=f'pret/pokeheartgold@{PIN} files/data/namein, files/a/0/3/8 (user frame 0), files/graphic/font (system font, palette 8), src/naming_screen.c',
        pages=dict(zip(PAGE_ARRAYS, pages)), glyphs=glyph_records,
        # Text colours: top-screen message (font palette 8: 1/2), keys (BG bank 1: 14/15), entry (BG bank 0: 14/15).
        textColors=dict(messageForeground=list(rgb(font_colors[1])[:3]), messageShadow=list(rgb(font_colors[2])[:3]),
                        keyboardForeground=list(rgb(bg_banks[1][14])[:3]), keyboardShadow=list(rgb(bg_banks[1][15])[:3]),
                        entryForeground=list(rgb(bg_banks[0][14])[:3]), entryShadow=list(rgb(bg_banks[0][15])[:3])),
        glow=dict(red=29, greenCentre=15, greenAmplitude=10, degreesPerFrame=20),
        sequences=records, images=exported)
    (OUT / 'naming-artwork-manifest.json').write_text(json.dumps(manifest, indent=1, ensure_ascii=False) + '\n')
    print(len(exported), 'images;', ', '.join(f'{k}: {len(v["frames"])}' for k, v in records.items()))


if __name__ == '__main__':
    main()
