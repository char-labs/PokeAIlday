#!/usr/bin/env python3
"""Export HGSS field emote75's original texture (no redrawing).
Run in an isolated tools venv with ndspy==4.2.0 and Pillow installed.
"""
import hashlib
import json
from pathlib import Path
from urllib.request import urlopen

import ndspy.narc
import ndspy.texture
from PIL import Image

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
ROOT = Path(__file__).resolve().parents[1]
SOURCE = 'files/a/1/0/3'
CACHE = ROOT / 'build/hgss-field-reference/field-103.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/MenuUIIcons'


def main():
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    if not CACHE.exists():
        CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{SOURCE}', timeout=60).read())
    data = CACHE.read_bytes()
    member = ndspy.narc.NARC(data).files[17]
    texture_file = ndspy.texture.NSBTX(member)
    name, texture = texture_file.textures[0]
    colors = texture_file.palettes[0][1].colors
    assert name == 'sisen_ef' and (texture.width, texture.height) == (16, 16) and int(texture.format) == 3
    # Original linear4-bit texels; index0 is transparent, as declared in TEX0.
    pixels = []
    for value in texture.data1:
        for index in (value & 15, value >> 4):
            color = colors[index]
            pixels.append(tuple((color[channel] * 255 + 15) // 31 for channel in range(3)) +
                          (0 if index == 0 and texture.isColor0Transparent else 255,))
    image = Image.new('RGBA', (16, 16))
    image.putdata(pixels)
    assert image.getbbox() == (1, 1, 15, 15)
    OUT.mkdir(parents=True, exist_ok=True)
    output = OUT / 'hgss-field-exclamation.png'
    image.save(output)
    manifest = dict(sourceCommit=PIN, archive=SOURCE, archiveID=103, member=17, texture=name,
                    width=16, height=16, sourceSHA256=hashlib.sha256(data).hexdigest(),
                    memberSHA256=hashlib.sha256(member).hexdigest(), imageSHA256=hashlib.sha256(output.read_bytes()).hexdigest())
    (OUT / 'HGSSFieldExclamation.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(output)


if __name__ == '__main__':
    main()
