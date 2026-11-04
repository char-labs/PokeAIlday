#!/usr/bin/env python3
"""Emit an apply_patch patch for a reproducible Gen IV catalog migration."""
import csv
import io
import json
import urllib.request
from pathlib import Path

REVISION = 'e5b79b2e15d7c50735a945936afd4cd1cfd94eae'
BASE = f'https://raw.githubusercontent.com/PokeAPI/pokeapi/{REVISION}/data/v2/csv/'

def rows(name):
    return list(csv.DictReader(io.StringIO(urllib.request.urlopen(BASE + name + '.csv').read().decode())))

stats = {(int(r['pokemon_id']), int(r['stat_id'])): int(r['base_stat']) for r in rows('pokemon_stats')}
# Past records describe values through generation_id. Choose the earliest
# generation >= 4 for each changed stat, rather than using modern buffs.
for r in sorted(rows('pokemon_stats_past'), key=lambda r: int(r['generation_id']), reverse=True):
    if int(r['generation_id']) >= 4:
        stats[int(r['pokemon_id']), int(r['stat_id'])] = int(r['base_stat'])
names = {int(r['pokemon_species_id']): r['name'].replace('’', "'") for r in rows('pokemon_species_names') if r['local_language_id'] == '9'}
species = [dict(dexNumber=int(r['id']), name=names[int(r['id'])],
                baseStats=[stats[int(r['id']), s] for s in range(1, 7)],
                captureRate=int(r['capture_rate']),
                encounterWeight=0 if r['is_legendary'] == '1' or r['is_mythical'] == '1' else 1)
           for r in rows('pokemon_species') if int(r['id']) <= 151]
natures = [dict(name=r['identifier'], increasedStat=int(r['increased_stat_id']) - 1,
                decreasedStat=int(r['decreased_stat_id']) - 1) for r in rows('natures')]
assert len(species) == 151 and len(natures) == 25
definition = dict(sourceRevision=REVISION, generation=4, ivMinimum=0, ivMaximum=31,
                  initialMoney=3000, maximumPokemonCount=6, encounterXP=100,
                  cooldownSeconds=1200, species=species, natures=natures,
                  balls=[dict(id=i, name=n, price=p, requiredBadges=b, requiredLevel=l, multiplierTenths=m)
                         for i,n,p,b,l,m in [('pokeBall','몬스터볼',200,0,5,10),('greatBall','슈퍼볼',600,2,8,15),('ultraBall','하이퍼볼',1200,3,15,20)]])
definition['items'] = [dict(id=i, name=n, price=p, requiredBadges=b, requiredLevel=l,
                            healingHP=hp, ppRestore=pp, curesStatus=cure, ppUp=up)
    for i,n,p,b,l,hp,pp,cure,up in [
        ('potion','상처약',300,0,5,20,0,'',False),
        ('superPotion','좋은상처약',700,2,8,50,0,'',False),
        ('hyperPotion','고급상처약',1200,3,15,200,0,'',False),
        ('maxPotion','풀회복약',2500,5,25,9999,0,'',False),
        ('antidote','해독제',100,0,5,0,0,'poison',False),
        ('burnHeal','화상치료제',250,0,5,0,0,'burn',False),
        ('iceHeal','얼음상태치료제',250,0,5,0,0,'freeze',False),
        ('awakening','잠깨는약',250,0,5,0,0,'sleep',False),
        ('paralyzeHeal','마비치료제',200,0,5,0,0,'paralysis',False),
        ('fullHeal','만병통치제',600,2,10,0,0,'all',False),
        ('ether','에테르',400,0,5,0,10,'',False),
        ('maxEther','맥스에테르',2000,5,25,0,9999,'',False),
        ('ppUp','PP에이드',9800,3,15,0,0,'',True),
    ]]
payload = json.dumps(definition, ensure_ascii=False, separators=(',', ':')).replace("'", "''")
sql = f"""-- Generated from PokeAPI {REVISION}; see docs/domain/pokemon-catalog.md.
INSERT INTO rulesets(version, category, definition) VALUES
('hgss-wild-v1', 'wild-pokemon', '{payload}'::jsonb);
INSERT INTO service_metadata(metadata_key, value) VALUES
('active-wild-ruleset', '{{"version":"hgss-wild-v1"}}'::jsonb);
"""
destination = Path(__file__).resolve().parent.parent / 'database/migrations/V2__wild_catalog.sql'
if destination.exists():
    print(f'*** Begin Patch\n*** Update File: {destination}\n@@')
    print('\n'.join('-' + line for line in destination.read_text().splitlines()))
else:
    print(f'*** Begin Patch\n*** Add File: {destination}')
print('\n'.join('+' + line for line in sql.splitlines()))
print('*** End Patch')
