#!/usr/bin/env python3
"""Export pinned HGSS summary tilemaps at their original DS pixel dimensions."""
import hashlib
import json
import runpy
from pathlib import Path
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-backgrounds.py')))
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations/summary-162.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSSummaryArtwork'


def main():
    source = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/1/6/2'
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_bytes(urlopen(source).read())
    data = CACHE.read_bytes()
    members = helper['archive'](data)
    tiles, colors = helper['character'](members[2]), helper['palette'](members[0])
    OUT.mkdir(parents=True, exist_ok=True)
    exported = []
    for member, name in [(10, 'summary-moves'), (13, 'summary-base')]:
        image = helper['raster'](tiles, colors, helper['screen'](members[member]))
        assert image.width == 256 and image.height >= 192
        target = OUT / f'{name}.png'
        image.crop((0, 0, 256, 192)).save(target)
        exported.append(dict(name=name, palette=0, character=2, screen=member,
                             sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'HGSSSummaryArtworkManifest.json').write_text(json.dumps(dict(source=source, sourceCommit=PIN,
        archiveSHA256=hashlib.sha256(data).hexdigest(), dimensions=[256,192], exports=exported), indent=2)+'\n')
    print(f'Exported {len(exported)} original summary tilemaps')


if __name__ == '__main__':
    main()
