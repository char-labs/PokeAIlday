#!/usr/bin/env python3
"""Write Korean ability descriptions for the local ability catalog from the pinned PokeAPI revision.

PokeAPI has no Korean HGSS text, so like scripts/import-move-descriptions.py this keeps the HGSS
version group (10) when present and otherwise the earliest Korean one (X/Y), with its line breaks.
"""
import csv
import io
import json
import urllib.request
from pathlib import Path

REVISION = 'e5b79b2e15d7c50735a945936afd4cd1cfd94eae'
ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources'
url = f'https://raw.githubusercontent.com/PokeAPI/pokeapi/{REVISION}/data/v2/csv/ability_flavor_text.csv'
texts = {}
for row in csv.DictReader(io.StringIO(urllib.request.urlopen(url, timeout=30).read().decode())):
    if row['language_id'] != '3':
        continue
    key, group = int(row['ability_id']), int(row['version_group_id'])
    if key not in texts or group == 10 or (texts[key][0] != 10 and group < texts[key][0]):
        lines = [' '.join(line.split()) for line in row['flavor_text'].splitlines() if line.strip()]
        texts[key] = (group, '\n'.join(lines))
abilities = json.loads((RESOURCES / 'local-abilities-v1.json').read_text())['abilities']
missing = [a['id'] for a in abilities if a['id'] not in texts]
if missing:
    raise SystemExit(f'No Korean description for abilities {missing}')
out = dict(source=url, descriptions={str(a['id']): texts[a['id']][1] for a in abilities},
           versionGroups={str(a['id']): texts[a['id']][0] for a in abilities})
(RESOURCES / 'local-ability-descriptions-ko.json').write_text(json.dumps(out, ensure_ascii=False, indent=1) + '\n')
print(f'Wrote {len(abilities)} Korean ability descriptions')
