#!/usr/bin/env python3
"""Export the HGSS bag pocket icons, TM/HM disc icons and TM/HM number glyphs (requires Pillow).

Sources (pinned pret/pokeheartgold, read from src/application/bag/*.c and src/item.c):
- Pocket icons: bag_graphics OBJ char 51, cells 49 (cell = pocket id), palette 48. The bag loads
  bank 8+pocket for every icon and bank `pocket` for the open pocket (BagApp_LoadObjPaletteByPocket).
  HGSS pocket ids (include/constants/items.h): 0 items, 1 medicine, 2 balls, 3 TMs & HMs, 4 berries.
- Disc icons: item_icon NCGR 397 (TM) / 414 (HM) with the per-item NCLR from sItemIndexMappings.
- TM/HM row: BagApp_PrintTMorHMNumberOnWindow draws the "No." glyph (graphic/font member 5,
  glyph 2) and two digits from the same sheet; HMs use the 24x16 "HM" label from bag_graphics
  char 37. Both are coloured by the font palette (graphic/font member 8) that the name windows use.
- Item menu (BagApp_PrepareContextMenu): bag_graphics char 51, cells 49, palette 47 (bag_app_sprite.c sprite
  templates). Slot button cell 22 and B cancel button cell 16 use bank 8; their cursor frames, cells 23 and 17
  (sCursorSpriteParam_PocketsItemsContext), use bank 9.
  The TRASH quantity box (BagApp_ShowQuantitySelectSpritesUI) adds the digit arrows, cells 25 and 27, and the
  A TRASH and B cancel buttons, cells 37 and 39, all bank 8.
- Move mode (BagApp_SetCursorSpritePos_ItemsOnly): the cursor on another item's slot is cell 20 (anim 20), the round
  pointer at the slot's top left, bank 9.
"""
import hashlib
import json
import re
import runpy
from pathlib import Path
from urllib.request import urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
PIN = HELPER['PIN']
CACHE = ROOT / 'build/hgss-bag-artwork'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSBagArtwork'
INVENTORY = ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Sources/Inventory.swift'
POCKETS = {'items': 0, 'medicine': 1, 'balls': 2, 'machines': 3, 'berries': 4}
SOURCES = []


def fetch(path):
    cached = CACHE / path.replace('/', '_')
    if not cached.exists():
        cached.parent.mkdir(parents=True, exist_ok=True)
        cached.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}', timeout=60).read())
    data = cached.read_bytes()
    SOURCES.append({'path': path, 'sha256': hashlib.sha256(data).hexdigest()})
    return data


def bag(number, extension):
    return fetch(f'files/graphic/bag/bag_graphics/bag_graphics_{number:05}.{extension}')


def rgba(color, index):
    return tuple(round(((color >> shift) & 31) * 255 / 31) for shift in (0, 5, 10)) + (255 if index else 0,)


def indices(character, x, y, width_tiles):
    """Pixel index of a tiled 4bpp character sheet laid out `width_tiles` tiles wide."""
    tile = (y // 8) * width_tiles + x // 8
    byte = character['data'][tile * 32 + (y % 8) * 4 + (x % 8) // 2]
    return (byte >> (4 * (x % 2))) & 15


def bitmap(character, colors, left, width, height, width_tiles):
    image = Image.new('RGBA', (width, height))
    for y in range(height):
        for x in range(width):
            index = indices(character, left + x, y, width_tiles)
            image.putpixel((x, y), rgba(colors[index], index))
    return image


def save(image, name, outputs):
    path = OUT / f'{name}.png'
    image.save(path)
    outputs[name] = hashlib.sha256(path.read_bytes()).hexdigest()


def export_pockets(outputs):
    character = HELPER['character'](bag(51, 'NCGR'))
    banks = HELPER['palette'](bag(48, 'NCLR'))
    mapping, cells = HELPER['cells'](bag(49, 'NCER'))
    for name, pocket in POCKETS.items():
        for suffix, bank in (('', 8 + pocket), ('-selected', pocket)):
            objects = [dict(obj, palette=bank) for obj in cells[pocket]]
            image, left, top = HELPER['render_cell'](objects, mapping, character, banks)
            assert (left, top, image.size) == (-16, -16, (32, 32)), (left, top, image.size)
            save(image, f'bag-pocket-{name}{suffix}', outputs)


def export_item_menu(outputs):
    character = HELPER['character'](bag(51, 'NCGR'))
    banks = HELPER['palette'](bag(47, 'NCLR'))
    mapping, cells = HELPER['cells'](bag(49, 'NCER'))
    for name, cell, bank, origin in (('bag-menu-button', 22, 8, (-48, -16)), ('bag-menu-cursor', 23, 9, (-48, -16)),
                                     ('bag-cancel-button', 16, 8, (-32, -16)), ('bag-cancel-cursor', 17, 9, (-32, -16)),
                                     ('bag-quantity-up', 25, 8, (-16, -16)), ('bag-quantity-down', 27, 8, (-16, -16)),
                                     ('bag-trash-button', 37, 8, (-40, -16)), ('bag-trash-cancel', 39, 8, (-48, -16)),
                                     ('bag-move-cursor', 20, 9, (-48, -24))):
        image, left, top = HELPER['render_cell']([dict(obj, palette=bank) for obj in cells[cell]], mapping, character, banks)
        assert (left, top) == origin, (name, left, top)
        save(image, name, outputs)


def machine_palettes():
    """item.c rows `[ITEM_TM01] = { data, NCGR, NCLR, ... }` for every TM/HM."""
    source = fetch('src/item.c').decode()
    rows = re.findall(r'\[ITEM_(TM|HM)(\d\d)\] = \{ [^,]+, NARC_item_icon_item_icon_(\d+)_NCGR, NARC_item_icon_item_icon_(\d+)_NCLR', source)
    assert len(rows) == 100, len(rows)
    return {f'{kind.lower()}{number}': (int(ncgr), int(nclr)) for kind, number, ncgr, nclr in rows}


def export_discs(outputs):
    held = re.findall(r'\b([th]m\d\d)\b', INVENTORY.read_text())
    palettes = machine_palettes()
    for item in sorted(set(held)):
        ncgr, nclr = palettes[item]
        character = HELPER['character'](fetch(f'files/itemtool/itemdata/item_icon/item_icon_{ncgr:03}.NCGR'))
        colors = next(iter(HELPER['palette'](fetch(f'files/itemtool/itemdata/item_icon/item_icon_{nclr:03}.NCLR')).values()))
        assert len(character['data']) == 512
        save(bitmap(character, colors, 0, 32, 32, 4), f'item-{item}', outputs)


def export_number_glyphs(outputs):
    fonts = HELPER['archive'](fetch('files/graphic/font.narc'))
    sheet = HELPER['character'](HELPER['decompress'](fonts[5]))
    font_colors = next(iter(HELPER['palette'](HELPER['decompress'](fonts[8])).values()))
    # MessagePrinter_New(1, 2, 0): sheet index 1 -> foreground 1, 2 -> shadow 2, 0 -> background 0.
    tiles = len(sheet['data']) // 32
    for digit in range(10):
        save(bitmap(sheet, font_colors, digit * 8, 8, 8, tiles), f'bag-digit-{digit}', outputs)
    save(bitmap(sheet, font_colors, 0x1A0 // 32 * 8, 16, 8, tiles), 'bag-number-no', outputs)
    label = HELPER['character'](bag(37, 'NCGR'))
    save(bitmap(label, font_colors, 0, 24, 16, 13), 'bag-hm-label', outputs)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    outputs = {}
    export_pockets(outputs)
    export_item_menu(outputs)
    export_discs(outputs)
    export_number_glyphs(outputs)
    unique = {source['path']: source for source in SOURCES}
    manifest = {'source': f'pret/pokeheartgold@{PIN}', 'sources': sorted(unique.values(), key=lambda s: s['path']),
                'images': dict(sorted(outputs.items()))}
    (OUT / 'bag-artwork-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'Exported {len(outputs)} original HGSS bag images')


if __name__ == '__main__':
    main()
