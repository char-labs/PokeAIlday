#!/usr/bin/env python3
"""Print an apply_patch patch for Korean descriptions from the pinned PokeAPI revision."""
import csv
import io
import json
import urllib.request
from pathlib import Path

REVISION = 'e5b79b2e15d7c50735a945936afd4cd1cfd94eae'
root = Path(__file__).resolve().parent.parent
sql = (root / 'database/migrations/V6__hgss_battle_catalog.sql').read_text()
start = sql.index('{"sourceRevision"')
catalog = json.loads(sql[start:sql.index("'::jsonb", start)].replace("''", "'"))
url = f'https://raw.githubusercontent.com/PokeAPI/pokeapi/{REVISION}/data/v2/csv/move_flavor_text.csv'
rows = csv.DictReader(io.StringIO(urllib.request.urlopen(url).read().decode()))
texts = {}
for row in rows:
    if row['language_id'] != '3':
        continue
    key, group = int(row['move_id']), int(row['version_group_id'])
    if key not in texts or (group == 10 or (texts[key][0] != 10 and group < texts[key][0])):
        texts[key] = (group, ' '.join(row['flavor_text'].split()))
entries = []
for move in catalog['moves']:
    group, description = texts.get(move['id'], (0, '한국어 설명이 등록되지 않았습니다.'))
    entries.append(dict(id=move['id'], name=move['displayName'], description=description,
                        versionGroup=group, power=move['power'] or 0, accuracy=move['accuracy'],
                        pp=move['pp'], type=move['type'], damageClass=move['damageClass']))
payload = json.dumps(entries, ensure_ascii=False, separators=(',', ':'))
source = '''import Foundation

public struct MoveInformation: Decodable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let description: String
    public let versionGroup: Int
    public let power: Int
    public let accuracy: Int?
    public let pp: Int
    public let type: String
    public let damageClass: String
    /// The Korean description, or the HGSS move description in a translated language.
    public var localizedDescription: String {
        GameText.isTranslated() ? GameText.move(id: id)?.description ?? description : description
    }
    public static let catalog = try! JSONDecoder().decode([MoveInformation].self, from: Data(json.utf8))
    public static func find(_ move: GameMove) -> MoveInformation? {
        let id = move.moveId ?? LocalMoveCatalog.data.moves.first(where: { $0.name == move.name })?.moveId
        return catalog.first { $0.id == id || $0.name == move.displayName }
    }
    private static let json = #"""
''' + payload + '\n"""#\n}\n'
print('*** Begin Patch\n*** Add File: apps/macos/Projects/Domains/Pet/Domain/Sources/MoveInformation.swift')
print('\n'.join('+' + line for line in source.splitlines()))
print('*** End Patch')
