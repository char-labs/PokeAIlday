#!/usr/bin/env python3
"""Export the ordinary HGSS trainer classes used for gauge trainer battles (spec 2026-12-04-local-trainer-battles).

For each class: the HGSS class number, its prize factor from `sPrizeMoneyTbl` (asm/overlay_12_battle_command.s), every
original trainer party of that class reduced to #1-251 species in party order (`files/poketool/trainer/trainers.json`),
and the English `TRMSG_LOSE` line of the first such trainer that has one, split into dialogue pages.

Johto stage 5 (docs/plans/2026-12-18-johto-stage5-opponents.md Task 1): parties keep #152-251 species; the app drops
them (and parties left empty) while the Johto release is off, which gives back the Kanto-only lists. Classes marked
`johto` are met only with the release on.
"""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path
from urllib.request import urlopen

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
REPOSITORY = 'https://github.com/pret/pokeheartgold'
ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['files/poketool/trainer/trainers.json', 'include/constants/trainer_class.h', 'include/constants/species.h',
           'asm/overlay_12_battle_command.s']
# App id: HGSS trainer class constant.
CLASSES = {
    'youngster': 'YOUNGSTER', 'lass': 'LASS', 'camper': 'CAMPER', 'picnicker': 'PICNICKER',
    'bug-catcher': 'BUG_CATCHER', 'hiker': 'HIKER', 'fisherman': 'FISHERMAN', 'black-belt': 'BLACK_BELT',
    'psychic': 'PSYCHIC_M', 'firebreather': 'FIREBREATHER', 'biker': 'BIKER', 'bird-keeper': 'BIRD_KEEPER_GS',
    # HGSS's own Ace Trainers are classes 24/25 (the _GS pair has no trainers). User decision 2026-12-04: original prize.
    'ace-trainer-m': 'ACE_TRAINER_M', 'ace-trainer-f': 'ACE_TRAINER_F',
}
# Johto stage 5: classes with a prize factor of 8 or less (spec 2026-12-17-johto-generation item 4). Scientist is the
# HGSS class 113 (SCIENTIST_GS, factor 8), not the Platinum class 41 (factor 12).
JOHTO_CLASSES = {
    'swimmer-m': 'SWIMMER_M', 'swimmer-f': 'SWIMMER_F', 'juggler': 'JUGGLER', 'scientist': 'SCIENTIST_GS',
    'boarder': 'BOARDER',
}
# Legendary and mythical species never join an ordinary trainer's party in the app.
EXCLUDED = {144, 145, 146, 150, 151, 243, 244, 245, 249, 250, 251}
LAST_DEX = 251


def pages(message):
    """`\\r` and `\\f` end a dialogue page; `\\n` breaks a line inside it."""
    text = message.replace('’', '’').rstrip('\\n').rstrip('\\r')
    return [page.replace('\\n', '\n').strip('\n') for page in re.split(r'\\[rf]', text) if page.strip('\\n')]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir', type=Path, help='Existing pret checkout; reads pinned Git objects without modifying it')
    parser.add_argument('--output', type=Path, default=ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources/local-trainers-v1.json')
    args = parser.parse_args()
    data = {}
    for path in SOURCES:
        if args.source_dir:
            data[path] = subprocess.check_output(['git', '-C', str(args.source_dir), 'show', f'{PIN}:{path}'])
        else:
            data[path] = urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}', timeout=60).read()
    trainers = json.loads(data[SOURCES[0]])['trainers']
    class_numbers = {name: int(value) for name, value in re.findall(r'#define TRAINERCLASS_(\w+)\s+(\d+)', data[SOURCES[1]].decode())}
    species = {name: int(value) for name, value in re.findall(r'#define SPECIES_(\w+)\s+(\d+)', data[SOURCES[2]].decode())}
    table = data[SOURCES[3]].decode().split('sPrizeMoneyTbl:')[1]
    prize = {name: int(value) for name, value in re.findall(r'\.short TRAINERCLASS_(\w+), (\d+)', table)}
    classes = []
    for app_id, constant in (CLASSES | JOHTO_CLASSES).items():
        johto = app_id in JOHTO_CLASSES
        parties, lose = [], None
        for trainer in trainers:
            if trainer['class'] != f'TRAINERCLASS_{constant}' or trainer['double']:
                continue
            dex = [species[member['species'].removeprefix('SPECIES_')] for member in trainer['party']]
            members = [number for number in dex if number <= LAST_DEX and number not in EXCLUDED]
            if not members:
                continue
            parties.append(members)
            # The lose line stays the first Kanto-party trainer's, so the Kanto class reads the same with Johto off.
            if lose is None and (johto or any(number <= 151 for number in members)):
                lose = next((pages(m['message']) for m in trainer['messages'] if m['type'] == 'TRMSG_LOSE'), None)
        assert parties and lose, app_id
        assert 1 <= prize[constant] <= (15 if app_id.startswith('ace-trainer') else 8), (app_id, prize[constant])
        entry = dict(id=app_id, trainerClass=class_numbers[constant], prizeFactor=prize[constant], losePages=lose,
                     parties=parties)
        if johto:
            entry['johto'] = True
        classes.append(entry)
    # The lowest level each species has in any original trainer party: stone and trade evolutions have no level
    # in the evolution data, so this keeps a Lv.5 Arcanine or Golem out of a scaled party.
    floors = {}
    for trainer in trainers:
        for member in trainer['party']:
            number = species[member['species'].removeprefix('SPECIES_')]
            if number <= LAST_DEX:
                floors[number] = min(floors.get(number, 100), member['level'])
    result = dict(sourceRepository=REPOSITORY, sourceCommit=PIN,
                  sourceFiles=[dict(path=path, sha256=hashlib.sha256(data[path]).hexdigest()) for path in SOURCES],
                  classes=classes,
                  speciesLowestTrainerLevel={str(number): floors[number] for number in sorted(floors)})
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    print(f'Exported {len(classes)} trainer classes ({sum(len(c["parties"]) for c in classes)} parties) to {args.output}')


if __name__ == '__main__':
    main()
