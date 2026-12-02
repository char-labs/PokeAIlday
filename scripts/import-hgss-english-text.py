#!/usr/bin/env python3
"""Write the macOS app's English game text from the pinned HeartGold/SoulSilver message banks.

Names keep the original Generation IV spelling and capitalisation (BULBASAUR, DoubleSlap,
Parlyz Heal). Descriptions join the original line breaks with spaces.
"""
import json
from pathlib import Path
from urllib.request import urlopen

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'build/hgss-english-text'
OUT = ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources/game-text-en.json'

BANKS = {
    'species': 237, 'moves': 750, 'moveDescriptions': 749, 'abilities': 720,
    'abilityDescriptions': 722, 'natures': 34, 'types': 735, 'items': 222, 'itemDescriptions': 221,
}
KANTO_SPECIES = range(1, 152)
MOVES = range(1, 468)
ABILITIES = range(1, 124)
# HGSS type order (index 9 is the unused ??? type).
TYPES = ['normal', 'fighting', 'flying', 'poison', 'ground', 'rock', 'bug', 'ghost', 'steel', None,
         'fire', 'water', 'grass', 'electric', 'psychic', 'ice', 'dragon', 'dark']
# InventoryItem raw values -> HGSS item IDs (include/constants/items.h).
ITEMS = {
    'pokeBall': 4, 'greatBall': 3, 'ultraBall': 2, 'masterBall': 1, 'potion': 17, 'superPotion': 26, 'hyperPotion': 25,
    'maxPotion': 24, 'antidote': 18, 'burnHeal': 19, 'iceHeal': 20, 'awakening': 21, 'paralyzeHeal': 22,
    'fullHeal': 27, 'revive': 28, 'revivalHerb': 37, 'ether': 38, 'maxEther': 39, 'ppUp': 51, 'heartScale': 93, 'expShare': 216,
    # Battle Frontier exchange prizes.
    'hpUp': 45, 'protein': 46, 'iron': 47, 'calcium': 49, 'zinc': 52, 'carbos': 48, 'focusSash': 275,
    'focusBand': 230, 'choiceBand': 220, 'choiceScarf': 287, 'scopeLens': 232, 'muscleBand': 266,
    'brightPowder': 213, 'whiteHerb': 214, 'powerHerb': 271, 'toxicOrb': 272, 'flameOrb': 273, 'leftovers': 234,
    'lifeOrb': 270, 'choiceSpecs': 297, 'expertBelt': 268, 'quickClaw': 217, 'shellBell': 253, 'wiseGlasses': 267,
    'mentalHerb': 219, 'cheriBerry': 149, 'chestoBerry': 150, 'pechaBerry': 151, 'rawstBerry': 152,
    'aspearBerry': 153, 'leppaBerry': 154, 'oranBerry': 155, 'lumBerry': 157, 'sitrusBerry': 158,
    # Lounge Mart drink cooler.
    'freshWater': 30, 'sodaPop': 31, 'lemonade': 32,
}
APP_ITEM_NAMES = {
    'fireStone': 'Fire Stone', 'waterStone': 'Water Stone', 'thunderStone': 'Thunder Stone',
    'leafStone': 'Leaf Stone', 'moonStone': 'Moon Stone',
}


def bank(number):
    path = CACHE / f'msg_{number:04d}.json'
    if not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        url = f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/msgdata/msg/msg_{number:04d}.json'
        path.write_bytes(urlopen(url, timeout=30).read())
    messages = json.loads(path.read_text())['messages']
    return [text(message.get('en_US')) for message in messages]


def text(value):
    if value is None:
        return ''
    lines = value if isinstance(value, list) else [value]
    return ' '.join(' '.join(line.split()) for line in lines if line.strip()).strip()


def main():
    data = {key: bank(number) for key, number in BANKS.items()}
    payload = {
        'source': f'pret/pokeheartgold@{PIN} files/msgdata/msg',
        'species': {str(n): data['species'][n] for n in KANTO_SPECIES},
        'moves': {str(n): {'name': data['moves'][n], 'description': data['moveDescriptions'][n]} for n in MOVES},
        'abilities': {str(n): {'name': data['abilities'][n], 'description': data['abilityDescriptions'][n]}
                      for n in ABILITIES},
        'natures': {name.lower(): name for name in data['natures']},
        'types': {key: data['types'][index] for index, key in enumerate(TYPES) if key},
        'items': {key: {'name': data['items'][number], 'description': data['itemDescriptions'][number]}
                  for key, number in ITEMS.items()},
    }
    payload['items'].update({
        key: {'name': name, 'description': 'A stone used to evolve certain Pokémon.'}
        for key, name in APP_ITEM_NAMES.items()
    })
    for section in ('species', 'moves', 'abilities', 'items'):
        for key, value in payload[section].items():
            name = value if isinstance(value, str) else value['name']
            assert name and name not in ('-', '-----'), f'{section} {key} has no English name'
    assert len(payload['natures']) == 25
    OUT.write_text(json.dumps(payload, ensure_ascii=False, indent=1, sort_keys=False) + '\n')
    print(f'wrote {OUT.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
