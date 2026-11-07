#!/usr/bin/env python3
"""Collect original HGSS substitute/shadow images, preserving index-zero transparency."""
import hashlib
import json
from io import BytesIO
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSPictureEffects'
CACHE = ROOT / 'build/hgss-original-animations/pictures'


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    CACHE.mkdir(parents=True, exist_ok=True)
    entries = []
    for name, path in [('substitute-back', 'substitute/back.png'), ('substitute-front', 'substitute/front.png'), ('shadow', 'shadow.png')]:
        url = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/poketool/pokegra/otherpoke/{path}'
        cached = CACHE / (name + '.png')
        if not cached.exists(): cached.write_bytes(urlopen(url).read())
        data = cached.read_bytes()
        image = Image.open(BytesIO(data))
        assert image.size == (160, 80) and image.info.get('transparency') == 0
        target = OUT / (name + '.png')
        image.convert('RGBA').crop((0, 0, 80, 80)).save(target)
        entries.append(dict(name=name, source=url, sourceSHA256=hashlib.sha256(data).hexdigest(),
                            sha256=hashlib.sha256(target.read_bytes()).hexdigest()))
    (OUT / 'HGSSPictureEffectsManifest.json').write_text(json.dumps(dict(sourceCommit=PIN, entries=entries), indent=2)+'\n')
    print(f'Exported {len(entries)} original picture effects')


if __name__ == '__main__':
    main()
