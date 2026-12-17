#!/usr/bin/env python3
"""Extract Kanto picture alignment and shadow metadata from original NARC180/NARC5."""
import hashlib
import json
import runpy
import struct
from pathlib import Path
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
PIN = HELPER['PIN']
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSPokemonPictureMetadata'


def load(name, source):
    path = CACHE / name
    if not path.exists(): path.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{source}').read())
    data = path.read_bytes()
    return HELPER['archive'](data), hashlib.sha256(data).hexdigest()


def main():
    CACHE.mkdir(parents=True, exist_ok=True); OUT.mkdir(parents=True, exist_ok=True)
    records, record_sha = load('pokemon-records-180.narc', 'files/a/1/8/0')
    heights, height_sha = load('pokemon-height-5.narc', 'files/poketool/pokegra/height.narc')
    assert len(records) == 1 and len(records[0]) == 494 * 89
    data = records[0]; result = {}
    for species in range(1, 252):
        record = data[species * 89:(species + 1) * 89]
        shadow_height, shadow_x, shadow_size = struct.unpack_from('<bbB', record, 0x56)
        assert 0 <= shadow_size <= 3
        offsets = []
        for member in heights[species * 4:species * 4 + 4]:
            assert len(member) <= 1
            offsets.append(member[0] if member else None)
        result[str(species)] = dict(shadowHeight=shadow_height, shadowXOffset=shadow_x, shadowSize=shadow_size,
            backFemaleYOffset=offsets[0], backMaleYOffset=offsets[1], frontFemaleYOffset=offsets[2], frontMaleYOffset=offsets[3])
    manifest = dict(version=1, sourceCommit=PIN, recordSize=89,
        sources={'files/a/1/8/0': record_sha, 'files/poketool/pokegra/height.narc': height_sha}, records=result)
    (OUT / 'HGSSPokemonPictureMetadata.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n')
    print(f'Exported {len(result)} original picture/shadow records; unavailable gender entries remain null')

if __name__ == '__main__': main()
