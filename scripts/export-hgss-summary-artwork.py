#!/usr/bin/env python3
"""Export pinned HGSS summary tilemaps at their original DS pixel dimensions."""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-backgrounds.py')))
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations/summary-162.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSSummaryArtwork'


def summary_raster(tiles, banks, screen, transparent_zero=False):
    width, height, entries = screen
    image = Image.new('RGBA', (width, height))
    pixels = image.load()
    for y in range(height):
        for x in range(width):
            block = (y // 256) * (width // 256) + x // 256
            entry = entries[block * 1024 + (y % 256) // 8 * 32 + (x % 256) // 8]
            sx = 7 - x % 8 if entry & 1024 else x % 8
            sy = 7 - y % 8 if entry & 2048 else y % 8
            byte = tiles['data'][(entry & 1023) * 32 + sy * 4 + sx // 2]
            index = (byte >> (4 * (sx % 2))) & 15
            color = banks[entry >> 12][index]
            pixels[x, y] = tuple(round(((color >> shift) & 31) * 255 / 31)
                                 for shift in (0, 5, 10)) + (0 if transparent_zero and index == 0 else 255,)
    return image


def main():
    source = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/1/6/2'
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_bytes(urlopen(source).read())
    data = CACHE.read_bytes()
    members = helper['archive'](data)
    colors = helper['palette'](members[0])
    OUT.mkdir(parents=True, exist_ok=True)
    exported = []
    # Page1 move learning uses maps19/18; map10 is the ribbons page.
    for member, character, name, crop in [
        (10, 2, 'summary-moves', (0, 0, 256, 192)),
        (13, 2, 'summary-base', (0, 0, 256, 192)),
        (18, 1, 'summary-learn-moves', (0, 0, 256, 192)),
        (19, 2, 'summary-learn-info', (0, 0, 256, 192)),
        # Party summary pages: the touch screens with the info/moves/ribbon tabs and the Cancel button.
        (12, 1, 'summary-info-tabs', (0, 0, 256, 192)),
        (17, 1, 'summary-moves-tabs', (0, 0, 256, 192)),
        (21, 20, 'summary-move-details', (256, 6, 384, 164)),
    ]:
        # Overlay BG5 color0 is transparent, including its rounded outer corners.
        image = summary_raster(helper['character'](members[character]), colors, helper['screen'](members[member]),
                               transparent_zero=member == 21)
        target = OUT / f'{name}.png'
        image.crop(crop).save(target)
        exported.append(dict(name=name, palette=0, character=character, screen=member, crop=list(crop),
                             sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    icon_source = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/0/8'
    icon_cache = CACHE.with_name('summary-icons-8.narc')
    if not icon_cache.exists():
        icon_cache.write_bytes(urlopen(icon_source).read())
    sprites = helper['helper']
    icons = sprites['archive'](icon_cache.read_bytes())
    mapping, frames = sprites['cells'](icons[242])
    palettes = sprites['palette'](icons[74])
    for name, member, bank in [('physical', 244, 0), ('special', 246, 1), ('status', 245, 0)]:
        image, _, _ = sprites['render_cell'](frames[0], mapping, sprites['character'](icons[member]), {0: palettes[bank]})
        target = OUT / f'move-category-{name}.png'
        image.save(target)
        exported.append(dict(name=target.stem, archive=8, character=member, palette=74, bank=bank,
                             sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'HGSSSummaryArtworkManifest.json').write_text(json.dumps(dict(source=source, sourceCommit=PIN,
        archiveSHA256=hashlib.sha256(data).hexdigest(),
        iconSource=icon_source, iconArchiveSHA256=hashlib.sha256(icon_cache.read_bytes()).hexdigest(), exports=exported), indent=2)+'\n')
    print(f'Exported {len(exported)} original summary assets')


if __name__ == '__main__':
    main()
