#!/usr/bin/env python3
"""Export HeartGold common battle animations (6 confusion, 19-22 weather), without rewriting move catalogs."""
import hashlib
import json
import struct
from pathlib import Path
from urllib.request import urlopen
from hgss_move_script import decode

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
SOURCE = 'files/a/0/6/1'
ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'build/hgss-confusion-reference/common-scripts-61.narc'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSMoveEffects/HGSSCommonBattleAnimations.json'
# battle_controller_player.c UFC_STATE_*: tempData 19 rain, 20 hail, 21 sandstorm, 22 sun.
# Each loads the same particle file as its weather move (240, 258, 201, 241).
WEATHER_PARTICLES = {19: 258, 20: 276, 21: 220, 22: 259}


def main():
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    if not CACHE.exists():
        CACHE.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{SOURCE}', timeout=30).read())
    data = CACHE.read_bytes()
    assert data[:4] == b'NARC'
    position = struct.unpack_from('<H', data, 12)[0]
    for _ in range(struct.unpack_from('<H', data, 14)[0]):
        kind, length = struct.unpack_from('<4sI', data, position)
        if kind == b'BTAF':
            table = position + 12
        if kind == b'GMIF':
            payload = data[position + 8:position + length]
        position += length
    scripts = {}
    members = []
    for index in [6, *WEATHER_PARTICLES]:
        start, end = struct.unpack_from('<II', data, table + index * 8)
        member = payload[start:end]
        script = decode(member)
        assert not script['diagnostics']
        # EmitPlayStatusEffect sets attacker == defender; the VM must use actor coordinates.
        script['targetRange'] = 16
        scripts[str(index)] = script
        members.append(member)
    confusion = scripts['6']['commands']
    assert any(c['opcode'] == 51 and c['arguments'] == [0, 27] for c in confusion)
    assert any(c['opcode'] == 46 and c['arguments'] == [0, 5, 17] for c in confusion)
    for index, particle in WEATHER_PARTICLES.items():
        assert any(c['opcode'] == 51 and c['arguments'] == [0, particle] for c in scripts[str(index)]['commands'])
    OUT.write_text(json.dumps(dict(version=1, sourceCommit=PIN, source=SOURCE,
        sourceSHA256=hashlib.sha256(data).hexdigest(), memberSHA256=hashlib.sha256(members[0]).hexdigest(),
        memberSHA256s={str(i): hashlib.sha256(m).hexdigest() for i, m in zip([6, *WEATHER_PARTICLES], members)},
        scripts=scripts), indent=2) + '\n')
    print(OUT.relative_to(ROOT))


if __name__ == '__main__':
    main()
