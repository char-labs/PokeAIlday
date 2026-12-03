#!/usr/bin/env python3
"""Export HeartGold common battle animations (6 confusion, 11 shiny, 19-22 weather, end-of-turn residuals), without rewriting move catalogs."""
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
# battle_subscript.h BATTLE_ANIMATION_*: 2 poisoned, 3 burned, 14 restore HP (Aqua Ring), 30 curse, 31 nightmare,
# 32 leech seed, 33-39 bind family, 40 ingrain. Value: particle file the script loads (31 loads none).
RESIDUAL_PARTICLES = {2: 27, 3: 27, 14: 27, 30: 194, 31: None, 32: 102, 33: 51, 34: 66, 35: 114, 36: 481, 37: 153,
                      38: 268, 39: 346, 40: 293}
# sub0069 PlayBattleAnimationOnMons(attacker = seeder, defender = seeded); every other residual targets its own battler.
BETWEEN_BATTLERS = {32}
# BATTLE_ANIMATION_SHINY: the sparkle on a shiny battler as it appears; loads particle file 31.
SHINY_PARTICLES = 31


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
    indices = [6, 11, *WEATHER_PARTICLES, *RESIDUAL_PARTICLES]
    for index in indices:
        start, end = struct.unpack_from('<II', data, table + index * 8)
        member = payload[start:end]
        script = decode(member)
        assert not script['diagnostics']
        # EmitPlayStatusEffect sets attacker == defender; the VM must use actor coordinates.
        script['targetRange'] = 0 if index in BETWEEN_BATTLERS else 16
        scripts[str(index)] = script
        members.append(member)
    confusion = scripts['6']['commands']
    assert any(c['opcode'] == 51 and c['arguments'] == [0, 27] for c in confusion)
    assert any(c['opcode'] == 46 and c['arguments'] == [0, 5, 17] for c in confusion)
    assert any(c['opcode'] == 51 and c['arguments'] == [0, SHINY_PARTICLES] for c in scripts['11']['commands'])
    for index, particle in WEATHER_PARTICLES.items():
        assert any(c['opcode'] == 51 and c['arguments'] == [0, particle] for c in scripts[str(index)]['commands'])
    for index, particle in RESIDUAL_PARTICLES.items():
        loads = [c['arguments'][1] for c in scripts[str(index)]['commands'] if c['opcode'] == 51]
        assert (particle in loads) if particle is not None else not loads, (index, loads)
    OUT.write_text(json.dumps(dict(version=1, sourceCommit=PIN, source=SOURCE,
        sourceSHA256=hashlib.sha256(data).hexdigest(), memberSHA256=hashlib.sha256(members[0]).hexdigest(),
        memberSHA256s={str(i): hashlib.sha256(m).hexdigest() for i, m in zip(indices, members)},
        scripts=scripts), indent=2) + '\n')
    print(OUT.relative_to(ROOT))


if __name__ == '__main__':
    main()
