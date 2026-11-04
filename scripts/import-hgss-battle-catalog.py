#!/usr/bin/env python3
"""Generate an immutable HGSS move/type/learnset migration as an apply_patch patch."""
import argparse
import csv
import io
import json
import urllib.request
from collections import defaultdict
from pathlib import Path

REVISION = 'e5b79b2e15d7c50735a945936afd4cd1cfd94eae'
BASE = f'https://raw.githubusercontent.com/PokeAPI/pokeapi/{REVISION}/data/v2/csv/'
ROOT = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
parser.add_argument('--cache-dir', type=Path, help='Previously downloaded CSVs from the pinned revision')
args = parser.parse_args()

def rows(name):
    cached = args.cache_dir / (name + '.csv') if args.cache_dir else None
    content = cached.read_text() if cached and cached.exists() else urllib.request.urlopen(BASE + name + '.csv').read().decode()
    return list(csv.DictReader(io.StringIO(content)))

policy = json.loads((ROOT / 'database/reference/hgss-battle-handlers.json').read_text())
groups = {int(r['id']): int(r['order']) for r in rows('version_groups')}
learnsets = defaultdict(list)
for row in rows('pokemon_moves'):
    if int(row['pokemon_id']) <= 151 and row['version_group_id'] == '10' and row['pokemon_move_method_id'] == '1':
        learnsets[int(row['pokemon_id'])].append(dict(level=int(row['level']), moveId=int(row['move_id']), order=int(row['order'] or 0)))
move_ids = {m['moveId'] for entries in learnsets.values() for m in entries} | {165}
moves = {int(r['id']): r for r in rows('moves') if int(r['id']) in move_ids}
# Changelogs contain values before the named change. Reverse changes after HGSS.
for old in sorted(rows('move_changelog'), key=lambda r: groups[int(r['changed_in_version_group_id'])], reverse=True):
    if int(old['move_id']) in moves and groups[int(old['changed_in_version_group_id'])] > groups[10]:
        for key, value in old.items():
            if key not in ('move_id', 'changed_in_version_group_id') and value:
                moves[int(old['move_id'])][key] = value
names = defaultdict(dict)
for row in rows('move_names'):
    names[int(row['move_id'])][row['local_language_id']] = row['name']
stat_names = {r['id']: r['identifier'] for r in rows('stats')}
changes = defaultdict(list)
for row in rows('move_meta_stat_changes'):
    changes[int(row['move_id'])].append(dict(stat=stat_names[row['stat_id']], change=int(row['change'])))
meta = {int(r['move_id']): r for r in rows('move_meta')}
types = {int(r['id']): r['identifier'] for r in rows('types') if 1 <= int(r['id']) <= 17}
move_types = {**types, 10001: 'unknown'}  # Gen IV Curse retains the historical ??? type.
definitions = []
for move_id, row in sorted(moves.items()):
    m = meta[move_id]
    integer = lambda key, default=0: int(m[key] or default)
    chance = lambda key: int(row['effect_chance']) if integer(key) > 0 and row['effect_chance'] else integer(key)
    handler = 'struggle' if move_id == 165 else policy['effects'].get(row['effect_id'], 'unsupported')
    stat_changes = policy['statOverrides'].get(str(move_id), changes[move_id])
    # Self-stat secondary effects are a distinct category; pure status buffs use target_id.
    self_stats = m['meta_category_id'] == '7' or row['target_id'] in ('7', '13', '15') or row['effect_id'] in ('183','205','219','230')
    definitions.append(dict(id=move_id, identifier=row['identifier'], name=names[move_id]['9'],
        displayName=names[move_id].get('3', names[move_id]['9']), type=move_types[int(row['type_id'])],
        damageClass={'1':'status','2':'physical','3':'special'}[row['damage_class_id']],
        power=int(row['power'] or 0), pp=int(row['pp'] or 1), accuracy=int(row['accuracy']) if row['accuracy'] else None,
        priority=int(row['priority']), effectId=int(row['effect_id']), handler=handler, supported=handler != 'unsupported',
        statChanges=stat_changes, statChance=chance('stat_chance'), selfStats=self_stats,
        ailment={1:'paralysis',2:'sleep',3:'freeze',4:'burn',5:'poison',6:'confusion'}.get(integer('meta_ailment_id')),
        ailmentChance=chance('ailment_chance'), flinchChance=chance('flinch_chance'),
        drain=integer('drain'), healing=integer('healing'), critStage=integer('crit_rate')))
species_types = defaultdict(dict)
for r in rows('pokemon_types'):
    if int(r['pokemon_id']) <= 151: species_types[int(r['pokemon_id'])][int(r['slot'])] = int(r['type_id'])
past = defaultdict(list)
for r in rows('pokemon_types_past'):
    if int(r['pokemon_id']) <= 151 and int(r['generation_id']) >= 4: past[int(r['pokemon_id'])].append(r)
for pokemon_id, values in past.items():
    generation = min(int(r['generation_id']) for r in values)
    species_types[pokemon_id] = {int(r['slot']):int(r['type_id']) for r in values if int(r['generation_id']) == generation}
matchups = {(int(r['damage_type_id']), int(r['target_type_id'])):int(r['damage_factor']) for r in rows('type_efficacy')}
for r in sorted(rows('type_efficacy_past'), key=lambda r:int(r['generation_id']), reverse=True):
    if int(r['generation_id']) >= 4: matchups[int(r['damage_type_id']),int(r['target_type_id'])] = int(r['damage_factor'])
species = [dict(dexNumber=i, types=[types[t] for _,t in sorted(species_types[i].items())],
    learnset=sorted(learnsets[i], key=lambda m:(m['level'],m['order'],m['moveId']))) for i in range(1,152)]
definition = dict(sourceRevision=REVISION, generation=4, versionGroup='heartgold-soulsilver', maximumMoves=4,
    moves=definitions, species=species,
    matchups=[dict(attack=types[a], defense=types[b], factor=matchups[a,b]) for a in types for b in types])
assert len(species) == 151 and len(move_ids) == 371
assert next(m for m in definitions if m['id']==33)['power'] == 35
payload = json.dumps(definition, ensure_ascii=False, separators=(',', ':')).replace("'", "''")
sql = f"""-- Generated from PokeAPI {REVISION}; HGSS version group 10, level-up only.
INSERT INTO rulesets(version, category, definition) VALUES
('hgss-battle-v1', 'battle-policy', '{payload}'::jsonb);
INSERT INTO service_metadata(metadata_key, value) VALUES
('active-battle-ruleset', '{{"version":"hgss-battle-v1"}}'::jsonb);
"""
destination = ROOT / 'database/migrations/V6__hgss_battle_catalog.sql'
if destination.exists(): raise SystemExit('Do not rewrite a published migration; create a new catalog version.')
print('*** Begin Patch\n*** Add File: '+str(destination))
print('\n'.join('+'+line for line in sql.splitlines()))
print('*** End Patch')
