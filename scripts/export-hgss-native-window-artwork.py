#!/usr/bin/env python3
"""Original native80–83 OBJ-window shine and native44 Surf backgrounds."""
import hashlib
import json
import runpy
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BG = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-backgrounds.py')))
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSNativeWindowArtwork'


def main():
    data = (BG['CACHE'] / 'background-7.narc').read_bytes()
    members = BG['archive'](data)
    resources = {}
    OUT.mkdir(parents=True, exist_ok=True)
    for group, (char_id, pal_id, screen_id) in enumerate([(54, 294, 55), (48, 291, 49), (50, 292, 51), (52, 293, 53)]):
        image = BG['raster'](BG['character'](members[char_id]), BG['palette'](members[pal_id]), BG['screen'](members[screen_id]))
        name = f'native-window-{group}'
        image.save(OUT / f'{name}.png')
        resources[str(group)] = dict(image=name, characterID=char_id, paletteID=pal_id, screenID=screen_id, width=image.width, height=image.height)
    # Native44 Surf: sourceFB7C group48, normal/enemy/contest tilemaps.
    for variant, screen_id in enumerate([168, 169, 168]):
        image = BG['raster'](BG['character'](members[167]), BG['palette'](members[345]), BG['screen'](members[screen_id]))
        hardware = BG['Image'].new('RGBA', (512, 512))
        hardware.paste(image, (0, 0))
        image = hardware
        name = f'native-surf-{variant}'
        image.save(OUT / f'{name}.png')
        resources[f'surf-{variant}'] = dict(image=name, characterID=167, paletteID=345, screenID=screen_id, width=image.width, height=image.height)
    # Native45 Muddy Water uses the same character/map geometry with palette347.
    for variant, screen_id in enumerate([168, 169, 168]):
        image = BG['raster'](BG['character'](members[167]), BG['palette'](members[347]), BG['screen'](members[screen_id]))
        hardware = BG['Image'].new('RGBA', (512, 512))
        hardware.paste(image, (0, 0))
        image = hardware
        name = f'native-muddy-water-{variant}'
        image.save(OUT / f'{name}.png')
        resources[f'muddy-water-{variant}'] = dict(image=name, characterID=167, paletteID=347, screenID=screen_id, width=image.width, height=image.height)
    manifest = dict(version=1, sourceCommit=BG['PIN'], sourceSHA256=hashlib.sha256(data).hexdigest(), resources=resources)
    (OUT / 'HGSSNativeWindowArtwork.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print(f'Exported {len(resources)} original native window/water backgrounds')

if __name__ == '__main__': main()
