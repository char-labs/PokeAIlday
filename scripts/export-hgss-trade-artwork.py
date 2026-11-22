#!/usr/bin/env python3
"""Export the HGSS trade sequence artwork at original DS pixel size.

Source: NARC a/0/8/9 (NarcId 89, loaded by overlay 71 TradeSequence). It is byte-identical to pokeplatinum's
res/prebuilt/graphic/demo_trade.narc, whose decompiled src/cutscenes/trade_sequence/*.c gives the member use:
  0/1  affine 1024x1024 maps (send / receive): DS icon and the blue pillar, char 2, palette 3
       (colours 16..47 are replaced per time of day from colour index 16 / 48 / 80).
       The DS icon is redrawn as a MacBook-like laptop (`laptop`): this is a Mac app, so the trade leaves from and
       arrives on a Mac. Same two colours; the display is centred where the sequence zooms
       (the lower screen when sending, the upper one when receiving).
  4    ring map, char 5 (8bpp): the pixel's palette index is the ring's order from the centre
  15   sky and clouds 256x512, char 16, palette 17 (16 colours per time of day): rows 0..191 upper, 256..447 lower
  18   wormhole light pillar, char 19, palette 20
  7/8  cells and animations, char 9, palette 10: light orb 0..6, shadow 7, Poké Ball 8, sparkle 10..14
  11   blue streak, char 13, palette 14
  27   the 3D ball model `trade_psel` (NSBMD: one node, material `op_mb` with a 64x64 16-colour texture, one shape
       of 24 triangles and 120 quads, position scale 2.0 so the ball's radius is 9.6 units)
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
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSTradeArtwork'
SOURCE = 'files/a/0/8/9'
TIMES = ['day', 'evening', 'night']
# The original console: both halves x 56..199, y 16..175; each screen is 60x48 at x 98, y 32 (upper) or 112 (lower).
CONSOLE = (56, 16, 199, 175)


def laptop(image, screen_top):
    """Replaces the console with a MacBook-like laptop seen from the front: a thin-bezel display with a notch and
    a slim base with the lid scoop. Flat, in the backdrop's two colours. The display is centred on the original
    screen at `screen_top` and is larger than the 72x54 the sequence's closest zoom shows, so the zoom starts
    inside it."""
    from PIL import ImageDraw
    backdrop, body = image.getpixel((0, 0)), image.getpixel((57, 60))
    draw = ImageDraw.Draw(image)
    draw.rectangle(CONSOLE, fill=backdrop)
    top = screen_top - 8                                                        # the display's lid
    draw.rounded_rectangle((78, top, 177, top + 65), radius=5, fill=body)
    draw.rounded_rectangle((81, top + 3, 174, top + 61), radius=2, fill=backdrop)
    draw.rounded_rectangle((120, top + 3, 135, top + 6), radius=1, fill=body)   # notch
    draw.rectangle((120, top + 3, 135, top + 4), fill=body)
    base = top + 67                                                             # the base, wider than the lid
    draw.rounded_rectangle((64, base, 191, base + 5), radius=2, fill=body)
    draw.rectangle((64, base, 191, base + 2), fill=body)
    draw.rounded_rectangle((114, base, 141, base + 2), radius=1, fill=backdrop)  # lid scoop
    draw.rectangle((114, base, 141, base + 1), fill=backdrop)
    return image


def rgb(value):
    return tuple(round(((value >> shift) & 31) * 255 / 31) for shift in (0, 5, 10))


GX_PARAMETERS = {0x00: 0, 0x10: 1, 0x11: 0, 0x12: 1, 0x13: 1, 0x14: 1, 0x15: 0, 0x16: 16, 0x17: 12, 0x18: 16, 0x19: 12, 0x1A: 9,
                 0x1B: 3, 0x1C: 3, 0x20: 1, 0x21: 1, 0x22: 1, 0x23: 2, 0x24: 1, 0x25: 1, 0x26: 1, 0x27: 1, 0x28: 1, 0x29: 1,
                 0x2A: 1, 0x2B: 1, 0x30: 1, 0x31: 1, 0x32: 1, 0x33: 1, 0x34: 32, 0x40: 1, 0x41: 0, 0x50: 1, 0x60: 1,
                 0x70: 3, 0x71: 2, 0x72: 1}


def dictionary(data, base):
    """An NNS name dictionary: [(name, entry bytes)]."""
    count = data[base + 1]
    cursor = base + 12 + 4 * count
    size = struct.unpack_from('<H', data, cursor)[0]
    cursor += 4
    entries = [data[cursor + index * size:cursor + (index + 1) * size] for index in range(count)]
    cursor += size * count
    return [(data[cursor + index * 16:cursor + (index + 1) * 16].split(b'\0')[0].decode(), entry) for index, entry in enumerate(entries)]


def ball_model(data):
    """The single shape of the NSBMD as flat triangles (positions in model units, unit normals, 0..1 texture coordinates)
    and its texture. Display-list positions are 4.12 fixed point times the model's position scale."""
    assert data[:4] == b'BMD0'
    sections = {}
    for index in range(struct.unpack_from('<H', data, 14)[0]):
        offset = struct.unpack_from('<I', data, 16 + 4 * index)[0]
        sections[data[offset:offset + 4]] = offset
    models = dictionary(data, sections[b'MDL0'] + 8)
    model = sections[b'MDL0'] + struct.unpack('<I', models[0][1])[0]
    _, _, material_offset, shape_offset = struct.unpack_from('<4I', data, model)
    scale = struct.unpack_from('<i', data, model + 28)[0] / 4096
    materials = dictionary(data, model + material_offset + 4)
    material = model + material_offset + struct.unpack('<I', materials[0][1])[0]
    width, height = struct.unpack_from('<HH', data, material + 32)
    shape = model + shape_offset + struct.unpack('<I', dictionary(data, model + shape_offset)[0][1])[0]
    list_offset, list_size = struct.unpack_from('<II', data, shape + 8)
    cursor, end = shape + list_offset, shape + list_offset + list_size

    def signed(value, bits):
        return value - (1 << bits) if value & (1 << (bits - 1)) else value

    position, normal, uv = [0, 0, 0], (0.0, 0.0, 1.0), (0.0, 0.0)
    primitive, pending, triangles = None, [], []

    def emit():
        vertex = dict(p=[c / 4096 * scale for c in position], n=list(normal), t=list(uv))
        pending.append(vertex)
        if primitive == 0 and len(pending) == 3:
            triangles.extend(pending); pending.clear()
        elif primitive == 1 and len(pending) == 4:
            a, b, c, d = pending
            triangles.extend([a, b, c, a, c, d]); pending.clear()
        elif primitive == 2 and len(pending) >= 3:
            a, b, c = pending[-3:]
            triangles.extend([a, b, c] if len(pending) % 2 else [b, a, c])
        elif primitive == 3 and len(pending) >= 4 and len(pending) % 2 == 0:
            a, b, c, d = pending[-4:]
            triangles.extend([a, b, d, a, d, c])

    while cursor < end:
        commands = data[cursor:cursor + 4]
        cursor += 4
        for command in commands:
            count = GX_PARAMETERS[command]
            values = struct.unpack_from('<' + 'I' * count, data, cursor)
            cursor += 4 * count
            if command == 0x40:
                primitive, pending = values[0] & 3, []
            elif command == 0x21:
                normal = tuple(signed((values[0] >> shift) & 1023, 10) / 512 for shift in (0, 10, 20))
            elif command == 0x22:
                uv = (signed(values[0] & 0xFFFF, 16) / 16 / width, signed(values[0] >> 16, 16) / 16 / height)
            elif command == 0x23:
                position = [signed(values[0] & 0xFFFF, 16), signed(values[0] >> 16, 16), signed(values[1] & 0xFFFF, 16)]; emit()
            elif command == 0x24:
                position = [signed((values[0] >> shift) & 1023, 10) << 6 for shift in (0, 10, 20)]; emit()
            elif command == 0x25:
                position = [signed(values[0] & 0xFFFF, 16), signed(values[0] >> 16, 16), position[2]]; emit()
            elif command == 0x26:
                position = [signed(values[0] & 0xFFFF, 16), position[1], signed(values[0] >> 16, 16)]; emit()
            elif command == 0x27:
                position = [position[0], signed(values[0] & 0xFFFF, 16), signed(values[0] >> 16, 16)]; emit()
            elif command == 0x28:
                position = [position[axis] + signed((values[0] >> (10 * axis)) & 1023, 10) for axis in range(3)]; emit()

    texture = sections[b'TEX0']
    info_offset, data_offset = struct.unpack_from('<H', data, texture + 14)[0], struct.unpack_from('<I', data, texture + 20)[0]
    palette_offset = struct.unpack_from('<I', data, texture + 56)[0]
    entry = dictionary(data, texture + info_offset)[0][1]
    pixel_offset, parameters = struct.unpack_from('<HH', entry)
    assert (parameters >> 10) & 7 == 3, 'the ball texture is 16-colour'
    transparent = (parameters >> 13) & 1
    colors = struct.unpack_from('<16H', data, texture + palette_offset)
    pixels = data[texture + data_offset + pixel_offset * 8:]
    image = Image.new('RGBA', (width, height))
    image.putdata([rgb(colors[index]) + (0 if transparent and index == 0 else 255,)
                   for index in ((pixels[i // 2] >> (4 * (i % 2))) & 15 for i in range(width * height))])
    return triangles, image


def main():
    cache = CACHE / 'trade-089.narc'
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{SOURCE}').read())
    members = [helper['decompress'](m) if m[:1] in (b'\x10', b'\x11') else m for m in helper['archive'](cache.read_bytes())]

    def colors(index):
        data = members[index]
        start = data.index(b'TTLP')
        raw = data[start + 0x18:start + struct.unpack_from('<I', data, start + 4)[0]]
        return list(struct.unpack_from('<' + 'H' * (len(raw) // 2), raw))

    def screen(index):
        section = helper['sections'](members[index], b'RCSN')[b'NRCS']
        width, height, _, _, length = struct.unpack_from('<HHHHI', section)
        if length == (width // 8) * (height // 8):  # affine: one byte per tile
            return width, height, list(section[12:12 + length]), True
        return width, height, list(struct.unpack_from('<' + 'H' * (length // 2), section, 12)), False

    def raster(screen_index, char_index, palette, box, index_only=False):
        """Pixels of `box` (left, top, right, bottom). `index_only` returns palette indices instead of colours."""
        width, _, entries, affine = screen(screen_index)
        char = helper['character'](members[char_index])
        deep, data = char['depth'] == 8, char['data']
        left, top, right, bottom = box
        image = Image.new('L' if index_only else 'RGBA', (right - left, bottom - top))
        pixels = image.load()
        for y in range(top, bottom):
            for x in range(left, right):
                entry = entries[(y // 8) * (width // 8) + x // 8]
                tile = entry if affine else entry & 1023
                sx = 7 - x % 8 if not affine and entry & 1024 else x % 8
                sy = 7 - y % 8 if not affine and entry & 2048 else y % 8
                if deep:
                    index = data[tile * 64 + sy * 8 + sx]
                    color = index
                else:
                    index = (data[tile * 32 + sy * 4 + sx // 2] >> (4 * (sx % 2))) & 15
                    color = (0 if affine else entry >> 12) * 16 + index
                pixels[x - left, y - top] = index if index_only else rgb(palette[color]) + (255 if index else 0,)
        return image

    images = {}
    tube = colors(3)
    for number, time in enumerate(TIMES):
        swapped = tube[:16] + tube[16 + 32 * number:48 + 32 * number] + tube[48:]
        # Colour 0 is the backdrop here, not transparency: these maps fill the screen.
        for name, member in (('tube-send', 0), ('tube-receive', 1)):
            image = raster(member, 2, swapped, (0, 0, 256, 1024))
            backdrop = Image.new('RGBA', image.size, rgb(swapped[0]) + (255,))
            backdrop.alpha_composite(image)
            images[f'{name}-{time}'] = laptop(backdrop, 112 if member == 0 else 32)
        sky = colors(17)[16 * number:16 * number + 16]
        for name, top in (('sky-upper', 0), ('sky-lower', 256)):
            image = raster(15, 16, sky, (0, top, 256, top + 192))
            backdrop = Image.new('RGBA', image.size, rgb(sky[0]) + (255,))
            backdrop.alpha_composite(image)
            images[f'{name}-{time}'] = backdrop
    pillar = colors(20)
    image = raster(18, 19, pillar, (0, 0, 256, 192))
    backdrop = Image.new('RGBA', image.size, rgb(pillar[0]) + (255,))
    backdrop.alpha_composite(image)
    images['wormhole'] = backdrop
    # One white ring per palette index: the shimmer lights index k and leaves the rest black (blended at 50%).
    rings = raster(4, 5, None, (0, 0, 256, 256), index_only=True)
    for order in range(1, 15):
        ring = Image.new('RGBA', rings.size)
        ring.putdata([(255, 255, 255, 255) if value == order else (0, 0, 0, 0) for value in rings.getdata()])
        images[f'ring-{order:02d}'] = ring

    def banks(index):
        palette = colors(index)
        return {bank: palette[bank * 16:bank * 16 + 16] for bank in range(len(palette) // 16)}

    origins = {}
    for prefix, cells_index, char_index, palette_index in (('cell', 7, 9, 10), ('streak', 11, 13, 14)):
        mapping, cells = helper['cells'](members[cells_index])
        pixels = helper['character'](members[char_index])
        for number, cell in enumerate(cells):
            if not cell:
                continue
            image, left, top = helper['render_cell'](cell, mapping, pixels, banks(palette_index))
            if image.size == (1, 1):
                continue
            images[f'{prefix}-{number:02d}'] = image
            origins[f'{prefix}-{number:02d}'] = [left, top]

    triangles, texture = ball_model(members[27])
    assert len(triangles) == 3 * (24 + 2 * 120), len(triangles)
    images['ball-texture'] = texture

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'trade-ball-model.json').write_text(json.dumps(dict(
        positions=[round(c, 4) for vertex in triangles for c in vertex['p']],
        normals=[round(c, 4) for vertex in triangles for c in vertex['n']],
        uvs=[round(c, 5) for vertex in triangles for c in vertex['t']])) + '\n')
    exported = []
    for name, image in images.items():
        target = OUT / f'trade-{name}.png'
        image.save(target)
        exported.append(dict(name=f'trade-{name}', size=list(image.size), origin=origins.get(name),
                             sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'trade-artwork-manifest.json').write_text(json.dumps(dict(
        source=f'pret/pokeheartgold@{PIN} {SOURCE} (identical to pret/pokeplatinum demo_trade.narc); '
               'tube-*: the DS icon is redrawn as a laptop by this script', images=exported), indent=1) + '\n')
    for item in exported:
        print(item['name'], item['size'], item['origin'] or '')


if __name__ == '__main__':
    main()
