#!/usr/bin/env python3
"""Export original HGSS (#1-251) experience and effort yields and cumulative growth tables."""
import argparse
import csv
import hashlib
import io
import json
from pathlib import Path
import subprocess
from urllib.request import urlopen

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
REPOSITORY = 'https://github.com/pret/pokeheartgold'
ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['files/poketool/personal/personal.json', 'files/poketool/personal/growtbl.csv']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir', type=Path, help='Existing pret checkout; reads pinned Git objects without modifying it')
    parser.add_argument('--output', type=Path, default=ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources/local-battle-experience-v1.json')
    args = parser.parse_args()
    data = {}
    for path in SOURCES:
        if args.source_dir:
            data[path] = subprocess.check_output(['git', '-C', str(args.source_dir), 'show', f'{PIN}:{path}'])
        else:
            data[path] = urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}').read()
    personal = json.loads(data[SOURCES[0]])['baseStats']
    # Effort yields in the app's stat order (HP, Atk, Def, SpA, SpD, Spe); personal.json keeps Speed before SpA.
    effort = ['hp_yield', 'atk_yield', 'def_yield', 'spatk_yield', 'spdef_yield', 'speed_yield']
    species = [dict(dexNumber=dex, baseExperienceYield=personal[dex]['expYield'], growthRate=personal[dex]['growthRate'],
                    effortYield=[personal[dex][key] for key in effort])
               for dex in range(1, 252)]
    rates = {entry['growthRate'] for entry in species}
    tables = {}
    for row in csv.DictReader(io.StringIO(data[SOURCES[1]].decode())):
        rate = row['rate'].removeprefix('GROWTH_')
        if rate in rates:
            tables[rate] = [int(row[f'lv{level:03d}']) for level in range(101)]
    assert len(species) == 251 and set(tables) == rates
    assert all(0 < entry['baseExperienceYield'] <= 255 for entry in species)
    assert all(0 < sum(entry['effortYield']) <= 3 for entry in species)
    assert all(len(table) == 101 and table[1] == 0 and all(table[level + 1] > table[level] for level in range(1, 100))
               for table in tables.values())
    result = dict(sourceRepository=REPOSITORY, sourceCommit=PIN, generation=4,
                  sourceFiles=[dict(path=path, sha256=hashlib.sha256(data[path]).hexdigest()) for path in SOURCES],
                  species=species, growthTables=tables)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    print(f'Exported {len(species)} species and {len(tables)} original growth tables to {args.output}')


if __name__ == '__main__':
    main()
