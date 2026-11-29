#!/usr/bin/env python3
"""Export the original HGSS item icons the bag and shop draw (requires Pillow).

Icon and palette ids are `sItemNarcIds` in pret/pokeheartgold `src/item.c`. The Master Ball is
exported with its capture animation by export-hgss-master-ball.py."""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
OUT = ROOT / 'apps/macos/Projects/App/Resources/ItemSprites'
CACHE = ROOT / 'build/hgss-revival-items'
# name: (item_icon NCGR, NCLR); several medicines share one shape with their own palette.
ICONS = {
    'poke-ball': (8, 9), 'great-ball': (6, 7), 'ultra-ball': (4, 5),
    'potion': (24, 25), 'super-potion': (24, 37), 'hyper-potion': (24, 36), 'max-potion': (33, 35),
    'antidote': (26, 27), 'burn-heal': (30, 28), 'ice-heal': (30, 29), 'awakening': (30, 31),
    'paralyze-heal': (30, 32), 'full-heal': (38, 39), 'revive': (40, 42), 'revival-herb': (56, 57),
    'ether': (58, 59), 'max-ether': (58, 60), 'pp-up': (92, 93),
    'moon-stone': (117, 118), 'fire-stone': (119, 120), 'thunder-stone': (121, 122),
    'water-stone': (123, 124), 'leaf-stone': (125, 126), 'heart-scale': (138, 139),
}


def item_image(character, palette):
    char = HELPER['character'](character)
    banks = HELPER['palette'](palette)
    assert char['depth'] == 4
    # Shared item OBJ is a32x32 canvas, tiled4bpp; index0 is transparent.
    assert len(char['data']) == 512, len(char['data'])
    colors = next(iter(banks.values()))
    image = Image.new('RGBA', (32, 32))
    for y in range(32):
        for x in range(32):
            tile = (y // 8) * 4 + x // 8
            byte = char['data'][tile * 32 + (y % 8) * 4 + (x % 8) // 2]
            index = (byte >> (4 * (x % 2))) & 15
            color = colors[index]
            image.putpixel((x, y), tuple(round(((color >> shift) & 31) * 255 / 31) for shift in (0, 5, 10)) + (255 if index else 0,))
    return image


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    resources = {}
    for name, (character_id, palette_id) in ICONS.items():
        sources = []
        for index, suffix in [(character_id, 'NCGR'), (palette_id, 'NCLR')]:
            path = f'files/itemtool/itemdata/item_icon/item_icon_{index:03}.{suffix}'
            cached = CACHE / Path(path).name
            if not cached.exists():
                cached.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}', timeout=30).read())
            data = cached.read_bytes()
            sources.append({'path': path, 'sha256': hashlib.sha256(data).hexdigest()})
        image = item_image((CACHE / f'item_icon_{character_id:03}.NCGR').read_bytes(),
                           (CACHE / f'item_icon_{palette_id:03}.NCLR').read_bytes())
        output = OUT / f'item-{name}.png'
        image.save(output)
        resources[name] = {'sources': sources, 'image': output.name, 'sha256': hashlib.sha256(output.read_bytes()).hexdigest()}
    (OUT / 'HGSSRevivalItemSprites.json').write_text(json.dumps({'sourceCommit': PIN, 'resources': resources}, indent=2) + '\n')
    print(f'Exported {len(resources)} original 32x32 item icons')


if __name__ == '__main__':
    main()
