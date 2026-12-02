#!/usr/bin/env python3
"""Export the HGSS battle party "Restore which move?" touch screen at original DS pixel size.

Source: files/pbr/b_plist_gra.narc (byte-identical to pokeplatinum's b_plist_gra, whose decompiled
src/battle_sub_menus/battle_party*.c gives the layout). Char 22, palette 23 (16 banks).
The restore-PP screen draws screen 8 on BG3 and screen 9 on BG2, the select-Pokémon (Shift) screen 18 and 19; button states come from screen 21
(move button 16x6 tiles: unpressed (0,51), pressing (16,51), pressed (0,57), disabled (16,57)).
The sub-menu cursor is BattleCursor_LoadResources (src/battle/battle_cursor.c): NARC a/0/0/8 palette 80,
char 250, cells 251 (four 16x16 corners centred on their anchor), animations 252.
The command screen backdrop is BATTLE_MENU_0 (src/battle/battle_input.c sBattleMenuTemplates): NARC a/0/0/7
char 28 (BattleInput_LoadDefaultResources), palette 246 (BattleInput_NewInit), screen 43 (sBottomScreenBgTilemapId[0]),
the only layer shown while battle text plays. It uses palette bank 0 alone, so the terrain banks do not change it.
"""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSBattlePartyArtwork'
SOURCE = 'files/pbr/b_plist_gra.narc'
CURSOR = 'files/a/0/0/8'
BACKDROP = 'files/a/0/0/7'


def tilemap(data):
    import struct
    payload = helper['sections'](data, b'RCSN')[b'NRCS']
    width, height, _, _, length = struct.unpack_from('<HHHHI', payload)
    return width, height, struct.unpack_from('<' + 'H' * (length // 2), payload, 12)


def raster(char, banks, screen):
    """4bpp text BG: 32x32-tile screen blocks, palette bank in bits 12..15, colour 0 transparent."""
    width, height, entries = screen
    image = Image.new('RGBA', (width, height))
    pixels = image.load()
    for ty in range(height // 8):
        for tx in range(width // 8):
            entry = entries[((ty // 32) * (width // 256) + tx // 32) * 1024 + (ty % 32) * 32 + tx % 32]
            tile, colors = entry & 1023, banks.get(entry >> 12, [0] * 16)
            for y in range(8):
                for x in range(8):
                    sx, sy = (7 - x if entry & 1024 else x), (7 - y if entry & 2048 else y)
                    index = (char['data'][tile * 32 + sy * 4 + sx // 2] >> (4 * (sx % 2))) & 15
                    c = colors[index]
                    pixels[tx * 8 + x, ty * 8 + y] = tuple(round(((c >> s) & 31) * 255 / 31) for s in (0, 5, 10)) + (255 if index else 0,)
    return image


def fetch(path, name):
    cache = CACHE / name
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}').read())
    return helper['archive'](cache.read_bytes())


def main():
    members = fetch(SOURCE, 'b_plist_gra.narc')
    char, banks = helper['character'](members[22]), helper['palette'](members[23])
    background = raster(char, banks, tilemap(members[8]))
    background.alpha_composite(raster(char, banks, tilemap(members[9])))
    select = raster(char, banks, tilemap(members[18]))
    select.alpha_composite(raster(char, banks, tilemap(members[19])))
    buttons = raster(char, banks, tilemap(members[21]))
    images = {'restore-pp-background': background, 'select-pokemon-background': select,
              'move-button-disabled': buttons.crop((128, 456, 256, 504))}
    backgrounds = fetch(BACKDROP, 'background-7.narc')
    backdrop = raster(helper['character'](helper['decompress'](backgrounds[28])), helper['palette'](backgrounds[246]),
                      tilemap(helper['decompress'](backgrounds[43])))
    images['command-backdrop'] = backdrop.crop((0, 0, 256, 192))
    objects = fetch(CURSOR, 'type-icons-008.narc')
    mapping, cells = helper['cells'](objects[251])
    pixels, colors = helper['character'](objects[250]), helper['palette'](objects[80])
    for corner in range(4):
        image, left, top = helper['render_cell'](cells[corner], mapping, pixels, colors)
        assert (image.size, left, top) == ((16, 16), -8, -8)
        images[f'cursor-{corner}'] = image
    OUT.mkdir(parents=True, exist_ok=True)
    exported = []
    for name, image in images.items():
        target = OUT / f'{name}.png'
        image.save(target)
        exported.append(dict(name=name, size=list(image.size), sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'battle-party-artwork-manifest.json').write_text(json.dumps(dict(
        source=f'pret/pokeheartgold@{PIN} {SOURCE} (char 22, palette 23, screens 8+9 and 18+19, button sheet 21); {CURSOR} (cursor: palette 80, char 250, cells 251); {BACKDROP} (command backdrop: char 28, palette 246, screen 43)',
        images=exported), indent=1) + '\n')
    for item in exported:
        print(item['name'], item['size'])


if __name__ == '__main__':
    main()
