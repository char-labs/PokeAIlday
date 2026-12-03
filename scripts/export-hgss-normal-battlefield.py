#!/usr/bin/env python3
"""Export original normal battle BG3 (GENERAL) character3/map2 and time palettes176–178."""
import hashlib
import argparse
import json
import runpy
import struct
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSBattlefieldArtwork'


def relocate_platforms(background, player, opponent):
    """BattleSystem_SetBackground: preserve transparent OBJ nibbles, write BG bank7."""
    assert len(background) == 0x10000 and len(player) >= 0x1000 and len(opponent) >= 0x1000
    pixels = bytearray(background)

    def copy(source, source_offset, destination, nibble):
        value = (source[source_offset] >> (4 * nibble)) & 15
        if value:
            pixels[destination] = value + 0x70

    for y in range(8):
        for x in range(16):
            for i in range(64):
                source = y * 0x100 + x * 0x20 + i // 2 + (0x700 if x >= 8 else 0)
                copy(opponent, source, (y + 20) * 0x800 + (x + 16) * 0x40 + i, i & 1)
    for i in range(0x800):
        copy(player, i // 2, 0x9800 + i, i & 1)
    for y in range(4):
        for x in range(24):
            for i in range(64):
                source = 0x400 + (x // 8) * 0x400 + (x % 8) * 0x20 + y * 0x100 + i // 2
                copy(player, source, (y + 28) * 0x800 + x * 0x40 + i, i & 1)
    return pixels


def render_field(members, platform_archive, location, bg_id, player_id, opponent_id, platform_palette, variants):
    char = HELPER['decompress'](members[3 + bg_id])
    # The original file's header includes a missing optional16-byte SOPC section.
    # NNS's character loader uses the complete RAHC section; do not invent/pad pixels.
    assert char[:4] == b'RGCN' and char[16:20] == b'RAHC'
    section_length = struct.unpack_from('<I', char, 20)[0]
    p = char[24:16 + section_length]
    height, width, depth, mapping, layout, length, offset = struct.unpack_from('<HHIIIII', p)
    assert depth == 4 and layout == 0 and length == 65536 and offset + length <= len(p)
    intro_pixels = p[offset:offset + length]
    pixels = relocate_platforms(intro_pixels,
                               HELPER['character'](platform_archive[player_id])['data'],
                               HELPER['character'](platform_archive[opponent_id])['data'])
    screen = HELPER['sections'](members[2], b'RCSN')[b'NRCS']
    w, h, color, kind, size = struct.unpack_from('<HHHHI', screen)
    assert (w, h, color, kind, size) == (512, 256, 1, 0, 4096)
    tiles = struct.unpack_from('<' + 'H' * (size // 2), screen, 12)
    resources = {}
    OUT.mkdir(parents=True, exist_ok=True)
    for variant, pal_id in enumerate(range(176 + 3 * bg_id, 176 + 3 * bg_id + variants)):
        colors = list(HELPER['palette'](members[pal_id])[0])
        # ov12_02265E28 loads the terrain/time OBJ palette into mainBG bank7 too.
        colors[0x70:0x80] = HELPER['palette'](platform_archive[platform_palette + variant])[0]
        def draw(source):
            image = Image.new('RGBA', (w, h)); dest = image.load()
            for ty in range(h // 8):
                for tx in range(w // 8):
                    entry = tiles[(tx // 32) * 1024 + ty * 32 + tx % 32]
                    tile = entry & 1023
                    for y in range(8):
                        for x in range(8):
                            sx, sy = (7-x if entry & 1024 else x), (7-y if entry & 2048 else y)
                            index = source[tile * 64 + sy * 8 + sx]
                            c = colors[index]
                            dest[tx*8+x, ty*8+y] = tuple(round(((c >> bit) & 31)*255/31) for bit in [0,5,10]) + (255 if index else 0,)
            return image
        name = f'battlefield-{location}-{variant}'
        HELPER['save_png_if_changed'](draw(pixels), OUT / f'{name}.png')
        # Before BattleSystem_SetBackground: the BG3 the intro shows while the platform OBJs slide in.
        HELPER['save_png_if_changed'](draw(intro_pixels), OUT / f'{name}-intro.png')
        resources[str(variant)] = dict(image=name, introImage=f'{name}-intro', characterID=3 + bg_id, paletteID=pal_id, screenID=2,
                                       width=w, height=h, backdropRGB555=colors[0])
    return resources


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--self-test', action='store_true')
    if parser.parse_args().self_test:
        background = bytes([42]) * 0x10000
        player, opponent = bytearray(0x1000), bytearray(0x1000)
        player[0] = 0x21; player[0x400] = 0x87; player[0xc00] = 0xa9
        opponent[0] = 0x43; opponent[0x800] = 0x65
        result = relocate_platforms(background, player, opponent)
        for address, expected in [(0x9800, [0x71, 0x72]), (0xa400, [0x73, 0x74]),
                                  (0xa600, [0x75, 0x76]), (0xe000, [0x77, 0x78]), (0xe400, [0x79, 0x7a])]:
            assert result[address:address + 2] == bytearray(expected), hex(address)
        assert result[0xe002] == 42 and background[0x9800] == 42
        print('BattleSystem_SetBackground relocation self-test PASS')
        return
    data = (ROOT / 'build/hgss-original-animations/background-7.narc').read_bytes()
    members = HELPER['archive'](data)
    platform_data = (ROOT / 'build/hgss-original-animations/clone-8.narc').read_bytes()
    platform_archive = HELPER['archive'](platform_data)
    resources = render_field(members, platform_archive, 'general', 0, 127, 130, 1, 3)
    # MapHeader.battleBg and the terrain character/palette tables in ov12_02265E28.
    locations = {
        'green': render_field(members, platform_archive, 'building', 6, 143, 144, 19, 1),
        'red': render_field(members, platform_archive, 'snow', 5, 141, 142, 16, 3),
    }
    # Original platform OBJ resources: terrain2 grass and terrain0 plain.
    platforms = {}
    for terrain, name, chars, palettes in [(2, 'grass', [127, 130], [1, 2, 3]), (0, 'plain', [135, 136], [7, 8, 9])]:
        variants = []
        for variant, pal_id in enumerate(palettes):
            pair = []
            for side, char_id in enumerate(chars):
                cell_id, anim_id = (128, 129) if side == 0 else (131, 132)
                mapping, cells = HELPER['cells'](platform_archive[cell_id])
                sequence = HELPER['sequences'](platform_archive[anim_id])[0]
                assert sequence['frames'] == [dict(cell=0, duration=4)]
                image, left, top = HELPER['render_cell'](cells[0], mapping, HELPER['character'](platform_archive[char_id]), HELPER['palette'](platform_archive[pal_id]))
                asset = f'platform-{name}-{"player" if side == 0 else "opponent"}-{variant}'
                HELPER['save_png_if_changed'](image, OUT / f'{asset}.png')
                pair.append(dict(image=asset, characterID=char_id, paletteID=pal_id, cellID=cell_id, animationID=anim_id,
                    x=64 if side == 0 else 192, y=136 if side == 0 else 88, left=left, top=top, width=image.width, height=image.height, bgPriority=3))
            variants.append(pair)
        platforms[str(terrain)] = dict(name=name, variants=variants)
    manifest = dict(version=1, sourceCommit=HELPER['PIN'], sourceSHA256=hashlib.sha256(data).hexdigest(), backgroundID=0, resources=resources, specialTrainers=locations, platformSourceSHA256=hashlib.sha256(platform_data).hexdigest(), platforms=platforms,
                    platformRelocation='BattleSystem_SetBackground', platformBGPaletteBank=7)
    (OUT / 'HGSSBattlefieldArtwork.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print('Exported original GENERAL BG3 and grass/plain OBJ platforms for day-evening-night')

if __name__ == '__main__': main()
