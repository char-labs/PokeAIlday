#!/usr/bin/env python3
"""Decode the item and OBJ resources specified by HGSS src/item.c and ov07_022375BC."""
import hashlib
import json
import runpy
import subprocess
import sys
from pathlib import Path
from urllib.request import urlopen

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))
items = runpy.run_path(str(SCRIPTS / 'export-hgss-revival-items.py'))
PIN, ROOT, decoder = items['PIN'], items['ROOT'], items['HELPER']
OUT = ROOT / 'apps/macos/Projects/App/Resources/MasterBallArt'


def source(path):
    checkout = ROOT / 'build/hgss-frame-reference/pokeheartgold'
    if (checkout / '.git').exists():
        return subprocess.check_output(['git', '-C', str(checkout), 'show', f'{PIN}:{path}'])
    return urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}', timeout=60).read()


def main():
    OUT.mkdir(exist_ok=True, parents=True)
    archive_path = 'files/a/0/0/8'
    icon = 'files/itemtool/itemdata/item_icon/item_icon_'
    sources = {p: source(p) for p in [archive_path, icon + '002.NCGR', icon + '003.NCLR']}
    items['item_image'](sources[icon + '002.NCGR'], sources[icon + '003.NCLR']).save(OUT / 'item-master-ball.png')
    archive = decoder['archive'](sources[archive_path])
    pixels = decoder['character'](archive[261])
    banks = decoder['palette'](archive[83])
    mapping, cells = decoder['cells'](archive[260])
    origins = []
    for index, objects in enumerate(cells):
        image, x, y = decoder['render_cell'](objects, mapping, pixels, banks)
        image.save(OUT / f'capture-masterBall-{index:02}.png')
        origins.append([x, y])
    manifest = dict(commit=PIN, sources={p: hashlib.sha256(data).hexdigest() for p, data in sources.items()},
                    resourceIDs=[261, 83, 260, 259], origins=origins, sequences=decoder['sequences'](archive[259]))
    (OUT / 'HGSSMasterBall.json').write_text(json.dumps(manifest, indent=2) + '\n')


if __name__ == '__main__':
    main()
