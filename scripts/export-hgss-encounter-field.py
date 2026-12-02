#!/usr/bin/env python3
"""Export the wild-encounter field: Route 29's map textures, the tall-grass field effects and the walking-Pokémon
(follower) frames for the Kanto 151, without redrawing.

Needs a pret/pokeheartgold checkout at the pinned commit with its `files/` extracted (build/hgss-pret), and an
isolated tools venv with ndspy==4.2.0 and Pillow:

    python3 scripts/export-hgss-encounter-field.py build/hgss-pret
"""
import argparse
import hashlib
import json
import re
import struct
import subprocess
from pathlib import Path

from ndspy import _common as ndspy_common
import ndspy.narc
import ndspy.texture
from PIL import Image

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSFieldArtwork'
SPECIES = ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources/local-species-v1.json'
# map_headers.h: MAP_ROUTE_29 .areaDataBank = 2; a/0/4/2[2] names texture set 2 of a/0/4/4.
ROUTE_29_AREA = 2
# (texture, output) from Route 29's texture set: ground, sand road, the two flowers, and the tall-grass block's top
# and front faces.
MAP_TEXTURES = [
    ('grass02', 'hgss-field-ground'),
    ('road01', 'hgss-field-road'),
    ('flower01', 'hgss-field-flower-0'),
    ('flower02', 'hgss-field-flower-1'),
    ('egrass', 'hgss-field-tall-grass-top'),
    ('egrass_u', 'hgss-field-tall-grass'),
]
# (member of a/1/0/3, texture, output): the tall grass that covers a standing object's feet (TILE_BEHAVIOR_TALL_GRASS,
# not the very tall `lgrass`), and the three frames of shaking grass.
EFFECTS = [
    (22, 'ngrass_ani1.1', 'hgss-field-grass-cover'),
    (16, 'e_kusaeff1.1', 'hgss-field-grass-shake-0'),
    (16, 'e_kusaeff1.2', 'hgss-field-grass-shake-1'),
    (16, 'e_kusaeff1.3', 'hgss-field-grass-shake-2'),
]
# Follower textures sort by their numeric suffix; the third and fourth face the camera (two walking frames).
FRONT_FRAMES = (2, 3)


def palettes(btx):
    """Each palette's colours from its start to the end of the palette block. Palettes share data, so ndspy's
    split at the next start offset leaves some of them short or empty."""
    tex0 = struct.unpack_from('<I', btx, 0x10)[0]
    data = btx[tex0:]
    fields = struct.unpack_from('<IHH3IHH4IHH2I', data, 0x8)
    pal_len, pal_off, pal_data_off = fields[12] << 3, fields[14], fields[15]
    result = {}
    for name, _, _, header in ndspy_common.loadInfoBlock(data, pal_off, 4):
        start = struct.unpack_from('<H', header)[0] << 3
        raw = data[pal_data_off + start:pal_data_off + pal_len]
        result[name] = [tuple((v >> s & 31) for s in (0, 5, 10)) for v in struct.unpack(f'<{len(raw) // 2}H', raw)]
    return result


def decode(texture, colors):
    """Indexed 2- or 4-bit texels; index 0 is transparent when TEX0 declares it."""
    bits = {2: 2, 3: 4}[int(texture.format)]
    pixels = []
    for value in texture.data1:
        for shift in range(0, 8, bits):
            index = value >> shift & ((1 << bits) - 1)
            color = colors[index]
            pixels.append(tuple((color[channel] * 255 + 15) // 31 for channel in range(3)) +
                          (0 if index == 0 and texture.isColor0Transparent else 255,))
    image = Image.new('RGBA', (texture.width, texture.height))
    image.putdata(pixels)
    return image


def mmodel_name(species):
    special = {'Nidoran♀': 'NIDORAN_F', 'Nidoran♂': 'NIDORAN_M', "Farfetch'd": 'FARFETCHD', 'Mr. Mime': 'MR_MIME'}
    return 'MMODEL_FOLLOWER_MON_' + special.get(species, species.upper())


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('checkout', type=Path)
    args = parser.parse_args()
    if subprocess.check_output(['git', '-C', str(args.checkout), 'rev-parse', 'HEAD'], text=True).strip() != PIN:
        parser.error(f'expected pret/pokeheartgold at {PIN}')
    files = args.checkout / 'files'
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = dict(sourceCommit=PIN, images=[])

    def save(image, name, source):
        output = OUT / f'{name}.png'
        image.save(output)
        manifest['images'].append(dict(image=output.name, source=source,
                                       imageSHA256=hashlib.sha256(output.read_bytes()).hexdigest()))

    area = ndspy.narc.NARC((files / 'a/0/4/2').read_bytes()).files[ROUTE_29_AREA]
    texture_set = struct.unpack('<3H2B', area)[1]
    btx = ndspy.narc.NARC((files / 'a/0/4/4').read_bytes()).files[texture_set]
    nsbtx, colors = ndspy.texture.NSBTX(btx), palettes(btx)
    # Each texture's material names its palette: `<texture>_pl`, or the texture's own name.
    for texture_name, name in MAP_TEXTURES:
        texture = dict(nsbtx.textures)[texture_name]
        palette = colors.get(texture_name + '_pl') or colors[texture_name]
        save(decode(texture, palette), name, f'files/a/0/4/4[{texture_set}] {texture_name}')

    effects = ndspy.narc.NARC((files / 'a/1/0/3').read_bytes()).files
    for member, texture_name, name in EFFECTS:
        effect = ndspy.texture.NSBTX(effects[member])
        palette = palettes(effects[member])[effect.palettes[0][0]]
        save(decode(dict(effect.textures)[texture_name], palette), name, f'files/a/1/0/3[{member}] {texture_name}')

    mmodels = (args.checkout / 'include/constants/mmodel.h').read_text()
    for species in json.loads(SPECIES.read_text())['species']:
        base = mmodel_name(species['name'])
        variants = [('', base)] + ([('-f', base + '_F')] if re.search(rf'^#define {base}_F\s', mmodels, re.M) else [])
        for suffix, define in variants:
            index = int(re.search(rf'^#define {define}\s+(\d+)\s*$', mmodels, re.M)[1])
            path = f'data/mmodel/mmodel/mmodel_{index:08}.NSBTX'
            raw = (files / path).read_bytes()
            sheet_file = ndspy.texture.NSBTX(raw)
            frames = sorted(sheet_file.textures, key=lambda item: int(item[0].split('.')[-1]))
            width, height = frames[0][1].width, frames[0][1].height
            colors_by_name = palettes(raw)
            # Row 0 uses the normal palette, row 1 the shiny one (tsure_poke0, tsure_poke1).
            sheet = Image.new('RGBA', (width * len(FRONT_FRAMES), height * 2))
            for row, (palette_name, _) in enumerate(sheet_file.palettes[:2]):
                for column, frame in enumerate(FRONT_FRAMES):
                    sheet.paste(decode(frames[frame][1], colors_by_name[palette_name]), (width * column, height * row))
            save(sheet, f"hgss-field-follower-{species['dexNumber']}{suffix}", f'files/{path} ({define})')
    (OUT / 'HGSSFieldArtwork.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f"{len(manifest['images'])} images in {OUT}")


if __name__ == '__main__':
    main()
