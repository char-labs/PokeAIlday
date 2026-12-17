#!/usr/bin/env python3
"""Import the Kanto badge illustrations used by the compact badge case and the eight Johto badges after them."""
import hashlib
import json
import struct
from pathlib import Path
from urllib.request import urlopen

PIN = '1b3b7c0a538dd2226ae08d0d2f8955125075bbd4'
# PokeAPI numbers the badges in this order: Kanto 1-8, then Johto 9-16.
BADGES = ['boulder', 'cascade', 'thunder', 'rainbow', 'soul', 'marsh', 'volcano', 'earth',
          'zephyr', 'hive', 'plain', 'fog', 'storm', 'mineral', 'glacier', 'rising']
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'apps/macos/Projects/App/Resources/MenuUIIcons'


def main():
    records = []
    for number, badge in enumerate(BADGES, 1):
        source = f'sprites/badges/{number}.png'
        url = f'https://raw.githubusercontent.com/PokeAPI/sprites/{PIN}/{source}'
        data = urlopen(url, timeout=30).read()
        assert data[:8] == b'\x89PNG\r\n\x1a\n'
        width, height = struct.unpack_from('>II', data, 16)
        assert 1 <= width <= 128 and 1 <= height <= 128
        name = f'gym-badge-{badge}.png'
        (OUT / name).write_bytes(data)
        records.append(dict(badge=badge, file=name, source=source, width=width, height=height,
            sha256=hashlib.sha256(data).hexdigest()))
    (OUT / 'GymBadgeIcons.json').write_text(json.dumps(dict(repository='https://github.com/PokeAPI/sprites',
        commit=PIN, scope='Kanto and Johto badge illustrations, not HGSS-native sprites', badges=records), indent=2) + '\n')


if __name__ == '__main__':
    main()
