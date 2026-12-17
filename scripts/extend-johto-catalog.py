#!/usr/bin/env python3
"""Extend the macOS app's local HGSS catalogs from the Kanto 151 to the national dex 1-251.

Every entry is built by one function applied to 1-251 with the rules of import-hgss-catalog.py,
import-hgss-battle-catalog.py, import-hgss-abilities.py and import-ability-descriptions.py
(PokeAPI e5b79b2e, generation-4 values restored from the *_past tables and move_changelog) and
pret pokeheartgold e1d5a46 (TM/HM compatibility, weights). Entries 1-151 must equal the files
already in the app (except the new evolvesFrom field); otherwise the differences are printed and
nothing is written. Moves and abilities the app does not have yet are added as unsupported.
"""
import argparse
import csv
import io
import json
import re
import subprocess
import sys
import urllib.request
from collections import defaultdict
from pathlib import Path

REVISION = 'e5b79b2e15d7c50735a945936afd4cd1cfd94eae'
PRET = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
BASE = f'https://raw.githubusercontent.com/PokeAPI/pokeapi/{REVISION}/data/v2/csv/'
ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources'
MOVE_NAMES = ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Sources/MoveDisplayName.swift'
KANTO, DEX = range(1, 152), range(1, 252)
HGSS = 10  # PokeAPI version group heartgold-soulsilver
# App policy, not source data: the battle engine decides these per move once it implements them.
MOVE_POLICY_FIELDS = ('handler', 'supported', 'trainerMoveDescription')
# Moves new to the app that the battle engine now runs, with their handler (stage 2 Task 3 onward).
JOHTO_HANDLERS = {
    **dict.fromkeys([177, 190, 211, 221, 413, 425, 466], 'damage'),
    **dict.fromkeys([178, 204, 336], 'stage'),
    **dict.fromkeys([186, 320], 'ailment'),
    **dict.fromkeys([208, 234], 'heal'),
    169: 'advanced-control', 215: 'advanced-support', 284: 'advanced-damage',
    # Task 4: attacking moves with their own rules in LocalAdvancedDamageEffects and LocalCombat.
    **dict.fromkeys([117, 149, 167, 217, 237, 251, 311, 369], 'advanced-damage'),
    # Task 5: status moves in LocalAdvancedSupportEffects; Psycho Shift (375) is in LocalCombat.
    **dict.fromkeys([166, 220, 273, 373, 375, 377, 379], 'advanced-support'),
}
# Fixed trainer moves also fix their power: Return (216) is 102, its maximum-friendship power.
TRAINER_MOVE_POLICY_FIELDS = MOVE_POLICY_FIELDS + ('power',)


class Source:
    def __init__(self, cache_dir, pret_dir):
        self.cache_dir, self.pret_dir, self.memo = cache_dir, pret_dir, {}

    def rows(self, name):
        if name not in self.memo:
            path = self.cache_dir / (name + '.csv')
            if not path.exists():
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(urllib.request.urlopen(BASE + name + '.csv', timeout=60).read())
            self.memo[name] = list(csv.DictReader(io.StringIO(path.read_text())))
        return self.memo[name]

    def pret(self, path):
        return json.loads(subprocess.check_output(['git', '-C', str(self.pret_dir), 'show', f'{PRET}:{path}']))


def species_entries(src):
    stats = {(int(r['pokemon_id']), int(r['stat_id'])): int(r['base_stat']) for r in src.rows('pokemon_stats')}
    # Past records describe values through generation_id; the earliest generation >= 4 wins.
    for r in sorted(src.rows('pokemon_stats_past'), key=lambda r: int(r['generation_id']), reverse=True):
        if int(r['generation_id']) >= 4:
            stats[int(r['pokemon_id']), int(r['stat_id'])] = int(r['base_stat'])
    names = {int(r['pokemon_species_id']): r['name'].replace('’', "'")
             for r in src.rows('pokemon_species_names') if r['local_language_id'] == '9'}
    result = {}
    for r in src.rows('pokemon_species'):
        dex = int(r['id'])
        if dex not in DEX:
            continue
        entry = dict(dexNumber=dex, name=names[dex], baseStats=[stats[dex, s] for s in range(1, 7)],
                     captureRate=int(r['capture_rate']),
                     encounterWeight=0 if r['is_legendary'] == '1' or r['is_mythical'] == '1' else 1)
        parent = int(r['evolves_from_species_id'] or 0)
        if parent in DEX:
            entry['evolvesFrom'] = parent
        result[dex] = entry
    return result


def gender_rates(src):
    return {int(r['id']): int(r['gender_rate']) for r in src.rows('pokemon_species') if int(r['id']) in DEX}


def battle_species_entries(src):
    types = {int(r['id']): r['identifier'] for r in src.rows('types') if 1 <= int(r['id']) <= 17}
    learnsets = defaultdict(list)
    for row in src.rows('pokemon_moves'):
        if int(row['pokemon_id']) in DEX and row['version_group_id'] == str(HGSS) and row['pokemon_move_method_id'] == '1':
            learnsets[int(row['pokemon_id'])].append(
                dict(level=int(row['level']), moveId=int(row['move_id']), order=int(row['order'] or 0)))
    species_types = defaultdict(dict)
    for r in src.rows('pokemon_types'):
        if int(r['pokemon_id']) in DEX:
            species_types[int(r['pokemon_id'])][int(r['slot'])] = int(r['type_id'])
    past = defaultdict(list)
    for r in src.rows('pokemon_types_past'):
        if int(r['pokemon_id']) in DEX and int(r['generation_id']) >= 4:
            past[int(r['pokemon_id'])].append(r)
    for pokemon_id, values in past.items():
        generation = min(int(r['generation_id']) for r in values)
        species_types[pokemon_id] = {int(r['slot']): int(r['type_id']) for r in values if int(r['generation_id']) == generation}
    return {dex: dict(dexNumber=dex, types=[types[t] for _, t in sorted(species_types[dex].items())],
                      learnset=sorted(learnsets[dex], key=lambda m: (m['level'], m['order'], m['moveId'])))
            for dex in DEX}


def hgss_korean_move_names():
    """The app's HeartGold Korean move names (docs/specs/2026-11-23-hgss-korean-move-names.md)."""
    body = re.search(r'static let json = #"""\n(.*?)\n"""#', MOVE_NAMES.read_text(), re.S).group(1)
    return {entry['id']: entry['korean'] for entry in json.loads(body)}


def move_entries(src, move_ids):
    policy = json.loads((ROOT / 'database/reference/hgss-battle-handlers.json').read_text())
    groups = {int(r['id']): int(r['order']) for r in src.rows('version_groups')}
    moves = {int(r['id']): dict(r) for r in src.rows('moves') if int(r['id']) in move_ids}
    # Changelogs contain values before the named change. Reverse changes after HGSS.
    for old in sorted(src.rows('move_changelog'), key=lambda r: groups[int(r['changed_in_version_group_id'])], reverse=True):
        if int(old['move_id']) in moves and groups[int(old['changed_in_version_group_id'])] > groups[HGSS]:
            for key, value in old.items():
                if key not in ('move_id', 'changed_in_version_group_id') and value:
                    moves[int(old['move_id'])][key] = value
    english = {int(r['move_id']): r['name'] for r in src.rows('move_names') if r['local_language_id'] == '9'}
    korean = hgss_korean_move_names()
    stat_names = {r['id']: r['identifier'] for r in src.rows('stats')}
    changes = defaultdict(list)
    for row in src.rows('move_meta_stat_changes'):
        changes[int(row['move_id'])].append(dict(stat=stat_names[row['stat_id']], change=int(row['change'])))
    meta = {int(r['move_id']): r for r in src.rows('move_meta')}
    types = {int(r['id']): r['identifier'] for r in src.rows('types') if 1 <= int(r['id']) <= 17}
    move_types = {**types, 10001: 'unknown'}  # Gen IV Curse retains the historical ??? type.
    result = {}
    for move_id, row in sorted(moves.items()):
        m = meta[move_id]
        integer = lambda key, default=0: int(m[key] or default)
        chance = lambda key: int(row['effect_chance']) if integer(key) > 0 and row['effect_chance'] else integer(key)
        self_stats = m['meta_category_id'] == '7' or row['target_id'] in ('7', '13', '15') or row['effect_id'] in ('183', '205', '219', '230')
        result[move_id] = dict(
            id=move_id, identifier=row['identifier'], name=english[move_id], displayName=korean[move_id],
            type=move_types[int(row['type_id'])],
            damageClass={'1': 'status', '2': 'physical', '3': 'special'}[row['damage_class_id']],
            power=int(row['power'] or 0), pp=int(row['pp'] or 1),
            accuracy=int(row['accuracy']) if row['accuracy'] else None, priority=int(row['priority']),
            effectId=int(row['effect_id']), handler='unsupported', supported=False,
            statChanges=policy['statOverrides'].get(str(move_id), changes[move_id]), statChance=chance('stat_chance'),
            selfStats=self_stats,
            ailment={1: 'paralysis', 2: 'sleep', 3: 'freeze', 4: 'burn', 5: 'poison', 6: 'confusion'}.get(integer('meta_ailment_id')),
            ailmentChance=chance('ailment_chance'), flinchChance=chance('flinch_chance'),
            drain=integer('drain'), healing=integer('healing'), critStage=integer('crit_rate'))
    return result


def ability_slots(src):
    definitions = {int(r['id']): r for r in src.rows('abilities')}
    slots = {dex: {} for dex in DEX}
    for row in src.rows('pokemon_abilities'):
        dex = int(row['pokemon_id'])
        if dex in slots and row['is_hidden'] == '0':
            slots[dex][int(row['slot'])] = int(row['ability_id'])
    # Past entries specify a slot's contents through the named generation (inclusive); blank means absent.
    for row in sorted(src.rows('pokemon_abilities_past'), key=lambda r: int(r['generation_id']), reverse=True):
        dex = int(row['pokemon_id'])
        if dex in slots and int(row['generation_id']) >= 4 and row['is_hidden'] == '0':
            if row['ability_id']:
                slots[dex][int(row['slot'])] = int(row['ability_id'])
            else:
                slots[dex].pop(int(row['slot']), None)
    for dex, values in slots.items():
        slots[dex] = {slot: value for slot, value in sorted(values.items())
                      if slot in (1, 2) and int(definitions[value]['generation_id']) <= 4}
        if not slots[dex]:
            raise ValueError(f'No legal Gen IV ability for species {dex}')
    return {dex: [dict(slot=slot, abilityId=value) for slot, value in values.items()] for dex, values in slots.items()}


def ability_entries(src, ability_ids):
    identifiers = {int(r['id']): r['identifier'] for r in src.rows('abilities')}
    names = {int(r['ability_id']): r['name'] for r in src.rows('ability_names') if r['local_language_id'] == '3'}
    return {i: dict(id=i, identifier=identifiers[i], displayName=names[i], effect='UNSUPPORTED') for i in ability_ids}


def korean_ability_texts(src):
    """HGSS version group when present, otherwise the earliest Korean one (import-ability-descriptions.py)."""
    texts = {}
    for row in src.rows('ability_flavor_text'):
        if row['language_id'] != '3':
            continue
        key, group = int(row['ability_id']), int(row['version_group_id'])
        if key not in texts or group == HGSS or (texts[key][0] != HGSS and group < texts[key][0]):
            lines = [' '.join(line.split()) for line in row['flavor_text'].splitlines() if line.strip()]
            texts[key] = (group, '\n'.join(lines))
    return texts


def machine_compatibility(src, move_ids):
    """Dex numbers per machine move, from pret personal.json TM/HM numbers."""
    personal = src.pret('files/poketool/personal/personal.json')['baseStats']
    items = {int(r['machine_number']): int(r['move_id']) for r in src.rows('machines') if r['version_group_id'] == str(HGSS)}
    # PokeAPI machine numbers: TM01-92 are 1-92, HM01-08 are 101-108.
    result = {move_id: [] for move_id in move_ids}
    for dex in DEX:
        numbers = personal[dex]['tms'] + [100 + hm for hm in personal[dex]['hms']]
        for number in numbers:
            if items[number] in result:
                result[items[number]].append(dex)
    return result


def weights(src):
    stats = src.pret('files/application/zukanlist/zkn_data/zukan_data.json')['mon_stats']
    return [stats[dex]['weight'] for dex in range(0, 252)]


def without(entry, keys):
    return {key: value for key, value in entry.items() if key not in keys}


def build(src):
    """Return {file name: new text} and a list of 1-151 parity differences."""
    read = lambda name: json.loads((RESOURCES / name).read_text())
    diffs = []

    def check(label, old, new):
        if old != new:
            diffs.append(f'{label}: app {json.dumps(old, ensure_ascii=False)} != generated {json.dumps(new, ensure_ascii=False)}')

    stats = read('local-species-v1.json')
    species = species_entries(src)
    for old in stats['species']:
        if old['dexNumber'] in KANTO:
            check(f"species {old['dexNumber']}", without(old, ('evolvesFrom',)), without(species[old['dexNumber']], ('evolvesFrom',)))
    stats['species'] = [species[dex] for dex in DEX]

    battle = read('local-battle-v1.json')
    battle_species = battle_species_entries(src)
    for old in battle['species']:
        if old['dexNumber'] in KANTO:
            check(f"battle species {old['dexNumber']}", old, battle_species[old['dexNumber']])
    learned = {m['moveId'] for entry in battle_species.values() for m in entry['learnset']}
    existing_moves = {m['id']: m for m in battle['moves']}
    generated_moves = move_entries(src, learned | set(existing_moves))
    for move_id, old in existing_moves.items():
        policy = TRAINER_MOVE_POLICY_FIELDS if 'trainerMoveDescription' in old else MOVE_POLICY_FIELDS
        check(f'move {move_id}', without(old, policy), without(generated_moves[move_id], policy))
    # Existing moves keep the app's handler policy; moves new to the app wait for their handler as unsupported.
    battle['moves'] = sorted([*battle['moves'], *(generated_moves[i] for i in learned - set(existing_moves))], key=lambda m: m['id'])
    for move in battle['moves']:
        if move['id'] in JOHTO_HANDLERS:
            move.update(handler=JOHTO_HANDLERS[move['id']], supported=True)
    battle['species'] = [battle_species[dex] for dex in DEX]

    abilities = read('local-abilities-v1.json')
    slots = ability_slots(src)
    for key, old in abilities['species'].items():
        if int(key) in KANTO:
            check(f'ability slots {key}', old, slots[int(key)])
    used = {slot['abilityId'] for values in slots.values() for slot in values}
    existing_abilities = {a['id']: a for a in abilities['abilities']}
    generated_abilities = ability_entries(src, used | set(existing_abilities))
    for ability_id, old in existing_abilities.items():
        check(f'ability {ability_id}', without(old, ('effect',)), without(generated_abilities[ability_id], ('effect',)))
    abilities['abilities'] = sorted([*abilities['abilities'], *(generated_abilities[i] for i in used - set(existing_abilities))],
                                    key=lambda a: a['id'])
    abilities['species'] = {str(dex): slots[dex] for dex in DEX}

    metadata = read('local-ability-metadata.json')
    rates = gender_rates(src)
    for key, old in metadata['genderRates'].items():
        if int(key) in KANTO:
            check(f'gender rate {key}', old, rates[int(key)])
    metadata['genderRates'] = {str(dex): rates[dex] for dex in DEX}

    descriptions = read('local-ability-descriptions-ko.json')
    texts = korean_ability_texts(src)
    for key, old in descriptions['descriptions'].items():
        check(f'ability description {key}', [old, descriptions['versionGroups'][key]], [texts[int(key)][1], texts[int(key)][0]])
    ids = [a['id'] for a in abilities['abilities']]
    missing = [i for i in ids if i not in texts]
    if missing:
        raise SystemExit(f'No Korean description for abilities {missing}')
    descriptions['descriptions'] = {str(i): texts[i][1] for i in ids}
    descriptions['versionGroups'] = {str(i): texts[i][0] for i in ids}

    machines = read('local-hgss-machine-compatibility.json')
    compatible = machine_compatibility(src, [int(key) for key in machines])
    for key, old in machines.items():
        check(f'machine {key}', [dex for dex in old if dex in KANTO], [dex for dex in compatible[int(key)] if dex in KANTO])
    machines = {key: compatible[int(key)] for key in machines}

    damage = read('local-advanced-damage-v1.json')
    weight = weights(src)
    check('weights 0-151', damage['weights'][:152], weight[:152])
    damage['weights'] = weight

    compact = lambda value: json.dumps(value, ensure_ascii=False, separators=(',', ':'))
    indented = lambda value, indent: json.dumps(value, ensure_ascii=False, indent=indent) + '\n'
    outputs = {
        'local-species-v1.json': compact(stats),  # This file has no trailing newline.
        'local-battle-v1.json': indented(battle, 2),
        'local-abilities-v1.json': indented(abilities, 2),
        'local-ability-metadata.json': compact(metadata) + '\n',
        'local-ability-descriptions-ko.json': indented(descriptions, 1),
        'local-hgss-machine-compatibility.json':
            '{\n' + ',\n'.join(f'  "{key}": [{", ".join(map(str, value))}]' for key, value in machines.items()) + '\n}\n',
        'local-advanced-damage-v1.json': compact(damage) + '\n',
    }
    return outputs, diffs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache-dir', type=Path, default=ROOT / 'build/johto-work/pokeapi-csv',
                        help='PokeAPI CSVs from the pinned revision; missing files are downloaded here')
    parser.add_argument('--pret-dir', type=Path, default=ROOT / 'build/hgss-pret',
                        help='pret/pokeheartgold checkout; pinned Git objects are read without changing it')
    parser.add_argument('--check', action='store_true', help='Fail if a file would change')
    args = parser.parse_args()
    outputs, diffs = build(Source(args.cache_dir, args.pret_dir))
    if diffs:
        print('\n'.join(diffs), file=sys.stderr)
        raise SystemExit(f'{len(diffs)} entries for 1-151 differ from the app catalogs; nothing written.')
    changed = [name for name, text in outputs.items() if (RESOURCES / name).read_text() != text]
    if args.check:
        if changed:
            raise SystemExit(f'Generated output differs: {changed}')
    else:
        for name in changed:
            (RESOURCES / name).write_text(outputs[name])
    print(f"{'Verified' if args.check else 'Wrote'} {len(changed) if not args.check else len(outputs)} files; 1-151 match the app catalogs.")


if __name__ == '__main__':
    main()
