#!/usr/bin/env python3
"""Export original HGSS2D move sprites (NARC22–25), preserving cell origins/timing.
Source: pinned pret/pokeheartgold; Nitro structures cross-checked against Tinke.
This decodes assets, not the asynchronous sprite task functions in overlay07.
"""
import hashlib
import json
import struct
from collections import defaultdict
from pathlib import Path
from urllib.request import urlopen

from PIL import Image, ImageOps
from hgss_move_script import decode

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSMoveSprites'


def save_png_if_changed(image, path):
    # The pinned private assets keep their original PNG encoding when decoded pixels agree.
    if path.exists():
        with Image.open(path) as previous:
            if previous.size == image.size and previous.convert('RGBA').tobytes() == image.convert('RGBA').tobytes():
                return
    image.save(path)


def archive(data):
    assert data[:4] == b'NARC'
    position = struct.unpack_from('<H', data, 12)[0]
    table, image = [], b''
    for _ in range(struct.unpack_from('<H', data, 14)[0]):
        kind, length = struct.unpack_from('<4sI', data, position)
        assert length >= 8 and position + length <= len(data)
        if kind == b'BTAF':
            count = struct.unpack_from('<H', data, position + 8)[0]
            table = [struct.unpack_from('<II', data, position + 12 + index * 8) for index in range(count)]
        if kind == b'GMIF': image = data[position + 8:position + length]
        position += length
    assert table and image
    assert all(0 <= start <= end <= len(image) for start, end in table)
    return [image[start:end] for start, end in table]


def decompress(data):
    if data[:1] != b'\x10': return data
    size = int.from_bytes(data[1:4], 'little')
    position, result = 4, bytearray()
    while len(result) < size:
        flags = data[position]; position += 1
        for bit in range(7, -1, -1):
            if len(result) >= size: break
            if flags & (1 << bit):
                high, low = data[position:position + 2]; position += 2
                length, distance = (high >> 4) + 3, ((high & 15) << 8 | low) + 1
                assert distance <= len(result), 'invalid LZ10 distance'
                for _ in range(length): result.append(result[-distance])
            else:
                result.append(data[position]); position += 1
    return bytes(result[:size])


def sections(data, magic):
    data = decompress(data)
    assert data[:4] == magic, (data[:4], magic)
    assert struct.unpack_from('<I', data, 8)[0] == len(data)
    position = struct.unpack_from('<H', data, 12)[0]
    result = {}
    for _ in range(struct.unpack_from('<H', data, 14)[0]):
        kind, length = struct.unpack_from('<4sI', data, position)
        assert length >= 8 and position + length <= len(data)
        result[kind] = data[position + 8:position + length]
        position += length
    return result


def character(data):
    payload = sections(data, b'RGCN')[b'RAHC']
    height, width, depth, mapping, layout, length, offset = struct.unpack_from('<HHIIIII', payload)
    assert depth in (3, 4), f'unsupported NCGR depth{depth}'
    assert layout & 255 == 0, 'unsupported linear NCGR layout'
    assert offset + length <= len(payload)
    return dict(data=payload[offset:offset + length], depth=4 if depth == 3 else 8,
                width=width, height=height, mapping=mapping)


def palette(data):
    parts = sections(data, b'RLCN'); payload = parts[b'TTLP']
    depth, _, length, offset = struct.unpack_from('<IIII', payload)
    assert depth in (3, 4)
    # Some original headers describe the uncompressed palette size; the actual
    # TTLP section stores only banks selected by PMCP.
    length = min(length, len(payload) - offset)
    assert length > 0 and length % 2 == 0
    colors = struct.unpack_from('<' + 'H' * (length // 2), payload, offset)
    bank_size = 16 if depth == 3 else 256
    assert len(colors) % bank_size == 0
    indices = list(range(len(colors) // bank_size))
    if b'PMCP' in parts:
        compression = parts[b'PMCP']; count, _, offset = struct.unpack_from('<HHI', compression)
        assert count == len(indices)
        indices = list(struct.unpack_from('<' + 'H' * count, compression, offset))
    return {index: colors[number * bank_size:(number + 1) * bank_size] for number, index in enumerate(indices)}


SIZES = [
    [(8, 8), (16, 16), (32, 32), (64, 64)],
    [(16, 8), (32, 8), (32, 16), (64, 32)],
    [(8, 16), (8, 32), (16, 32), (32, 64)],
]


def cells(data):
    payload = sections(data, b'RECN')[b'KBEC']
    count, kind, offset, mapping, partition_offset = struct.unpack_from('<HHIII', payload)
    assert kind in (0, 1) and mapping in (0, 1, 2, 3), (kind, mapping)
    stride = 16 if kind & 1 else 8
    object_base = offset + count * stride
    partitions = [(0, 0)] * count
    if partition_offset:
        _, first = struct.unpack_from('<II', payload, partition_offset)
        partitions = [struct.unpack_from('<II', payload, partition_offset + first + number * 8) for number in range(count)]
    result = []
    for number in range(count):
        objects, _, relative = struct.unpack_from('<HHI', payload, offset + number * stride)
        oams = []
        for index in range(objects):
            a, b, c = struct.unpack_from('<HHH', payload, object_base + relative + index * 6)
            shape, size = a >> 14, b >> 14
            assert shape < 3, 'unsupported prohibited OAM shape'
            if a & 0x200 and not a & 0x100: continue
            assert not a & 0x100, 'authored affine OAM requires an external affine matrix'
            assert (a >> 10) & 3 in (0, 1), 'unsupported OBJ mode'
            width, height = SIZES[shape][size]
            x, y = b & 511, a & 255
            if x >= 256: x -= 512
            if y >= 128: y -= 256
            oams.append(dict(x=x, y=y, width=width, height=height, flipX=bool(b & 4096),
                flipY=bool(b & 8192), depth=8 if a & 8192 else 4, tile=c & 1023,
                priority=(c >> 10) & 3, palette=c >> 12, index=index,
                partition=partitions[number][0]))
        result.append(oams)
    return mapping, result


def sequences(data):
    payload = sections(data, b'RNAN')[b'KNBA']
    count, _, sequence_offset, frame_offset, value_offset = struct.unpack_from('<HHIII', payload)
    result = []
    for number in range(count):
        frames, loop_start, animation_type, play_mode, relative = struct.unpack_from('<HHIII', payload, sequence_offset + number * 16)
        assert animation_type == 65536, f'unsupported NANR element type{animation_type}'
        assert play_mode in (1, 2), f'unsupported NANR playback mode{play_mode}'
        values = []
        for frame in range(frames):
            value, duration, _ = struct.unpack_from('<IHH', payload, frame_offset + relative + frame * 8)
            cell = struct.unpack_from('<H', payload, value_offset + value)[0]
            assert duration > 0
            values.append(dict(cell=cell, duration=duration))
        assert values and loop_start < len(values)
        result.append(dict(playMode=play_mode, loopStart=loop_start, frames=values))
    return result


def render_cell(objects, mapping, pixels, banks):
    if not objects: return Image.new('RGBA', (1, 1)), 0, 0
    left, top = min(o['x'] for o in objects), min(o['y'] for o in objects)
    right, bottom = max(o['x'] + o['width'] for o in objects), max(o['y'] + o['height'] for o in objects)
    image = Image.new('RGBA', (right - left, bottom - top))
    raw = pixels['data']
    for obj in sorted(objects, key=lambda o: (o['priority'], o['index']), reverse=True):
        assert obj['depth'] == pixels['depth']
        bank_index = obj['palette'] if obj['depth'] == 4 else 0
        assert bank_index in banks, f'palette bank{bank_index} unavailable in{list(banks)}'
        colors = banks[bank_index]
        piece = Image.new('RGBA', (obj['width'], obj['height']))
        bytes_per_tile = 32 if obj['depth'] == 4 else 64
        base = obj['partition'] + obj['tile'] * (32 << mapping)
        for y in range(obj['height']):
            for x in range(obj['width']):
                tile = (y // 8) * (obj['width'] // 8) + x // 8
                position = base + tile * bytes_per_tile + (y % 8) * obj['depth'] + (x % 8) * obj['depth'] // 8
                assert position < len(raw), f'OAM tile outside NCGR: {position}/{len(raw)}'
                value = raw[position] if obj['depth'] == 8 else (raw[position] >> ((x % 2) * 4)) & 15
                if not value: continue
                color = colors[value]
                piece.putpixel((x, y), (((color & 31) * 255 + 15) // 31,
                    (((color >> 5) & 31) * 255 + 15) // 31, (((color >> 10) & 31) * 255 + 15) // 31, 255))
        if obj['flipX']: piece = ImageOps.mirror(piece)
        if obj['flipY']: piece = ImageOps.flip(piece)
        image.alpha_composite(piece, (obj['x'] - left, obj['y'] - top))
    return image, left, top


def overlaps(objects):
    return any(a['x'] < b['x'] + b['width'] and b['x'] < a['x'] + a['width']
               and a['y'] < b['y'] + b['height'] and b['y'] < a['y'] + a['height']
               for i, a in enumerate(objects) for b in objects[i + 1:])


def render_object_sheet(objects, mapping, pixels, banks):
    """Overlapping OBJs side by side in OAM order, so a scaled affine OBJ can sample texels
    that a lower-index OBJ covers in the composed cell image (move 57 and 330 captures)."""
    pieces = [render_cell([obj], mapping, pixels, banks)[0] for obj in objects]
    sheet = Image.new('RGBA', (sum(p.width for p in pieces), max(p.height for p in pieces)))
    x = 0
    for piece in pieces:
        sheet.paste(piece, (x, 0)); x += piece.width
    return sheet


def collect_templates(scripts):
    templates = defaultdict(set)
    for move, script in enumerate(scripts[1:468], 1):
        decoded = decode(script)
        assert not decoded['diagnostics'], (move, decoded['diagnostics'])
        for command in decoded['commands']:
            if command['opcode'] in (78, 79):
                templates[tuple(command['arguments'][2:6])].add(move)
    return templates


def main():
    CACHE.mkdir(parents=True, exist_ok=True); OUT.mkdir(parents=True, exist_ok=True)
    archives, sources = {}, {}
    for index in (2, 3, 4, 5):
        path = CACHE / f'sprite-{index}.narc'
        url = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/2/{index}'
        if not path.exists(): path.write_bytes(urlopen(url, timeout=60).read())
        data = path.read_bytes(); archives[index] = archive(data)
        sources[f'files/a/0/2/{index}'] = hashlib.sha256(data).hexdigest()
    # Validate every member in all four original archives, including resources
    # not selected by the467move scripts currently rendered by the app.
    decoded = {
        2: [character(data) for data in archives[2]],
        3: [palette(data) for data in archives[3]],
        4: [cells(data) for data in archives[4]],
        5: [sequences(data) for data in archives[5]],
    }
    scripts = archive((CACHE / 'move-scripts.narc').read_bytes())
    templates = collect_templates(scripts)
    resources, diagnostics, moves = {}, {}, defaultdict(list)
    for ids, move_ids in sorted(templates.items()):
        key = '-'.join(map(str, ids))
        try:
            char, pltt, cell, animation = ids
            pixels = decoded[2][char]; banks = decoded[3][pltt]
            mapping, cell_objects = decoded[4][cell]
            # Sequences are enriched with rendered frame metadata per palette combination.
            animations = json.loads(json.dumps(decoded[5][animation]))
            rendered = []
            for number, objects in enumerate(cell_objects):
                image, left, top = render_cell(objects, mapping, pixels, banks)
                name = f'hgss-sprite-{key}-cell-{number:03}'
                image.save(OUT / (name + '.png'))
                if overlaps(objects):
                    render_object_sheet(objects, mapping, pixels, banks).save(OUT / (name + '-objects.png'))
                rendered.append(dict(image=name, originX=left, originY=top, width=image.width, height=image.height, cell=number))
            for sequence in animations:
                sequence['frames'] = [dict(rendered[f['cell']], duration=f['duration']) for f in sequence['frames']]
            resources[key] = dict(resourceIDs=list(ids), sequences=animations)
            for move in move_ids: moves[str(move)].append(key)
        except (AssertionError, IndexError, KeyError, struct.error) as error:
            diagnostics[key] = dict(moves=sorted(move_ids), reason=str(error))
    manifest = dict(version=1, sourceCommit=PIN, sources=sources,
        archiveCounts={str(index): len(values) for index, values in archives.items()},
        resources=resources, moves=dict(moves), diagnostics=diagnostics)
    (OUT / 'HGSSMoveSpriteEffects.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print(f'{len(resources)}/{len(templates)} original sprite combinations; {len(moves)} move scripts; diagnostics:{len(diagnostics)}')
    for key, diagnostic in diagnostics.items(): print(key, diagnostic)


if __name__ == '__main__': main()
