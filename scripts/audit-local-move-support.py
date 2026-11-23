#!/usr/bin/env python3
"""Audit the bundled local move catalog against the executable Swift handler registry."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
catalog = json.loads((root / 'apps/macos/Projects/Domains/Pet/Domain/Resources/local-battle-v1.json').read_text())
source = (root / 'apps/macos/Projects/Domains/Pet/Domain/Sources/LocalBattleCatalog.swift').read_text()
handlers = set(re.findall(r'"([^"]+)"', source.split('static let supportedHandlers: Set<String> = [', 1)[1].split(']', 1)[0]))
groups = {
    '지닌 도구 및 소비 이력 모델 필요': {271, 278, 282, 343, 363, 365, 374, 415, 450},
    '교대 대상 선택 또는 배틀 종료 흐름 필요': {18, 46, 100, 226, 361},
    '임의 기술 실행 또는 기술/개체 복사 상태 필요': {102, 118, 119, 144, 214, 382, 383},
    '장기 행동 잠금 및 행동 선택 규칙 필요': {37, 50, 80, 99, 200, 205, 210, 227, 253, 269, 286, 387, 389},
    '지속 상태/필드 조건 및 해제 규칙 필요': {54, 164, 170, 171, 174, 191, 193, 194, 195, 199, 212, 219, 248, 277, 281, 288, 300, 316, 335, 346, 356, 357, 366, 381, 390, 393},
    '타입·특성·성별 변환 또는 필드 의존 판정 필요': {160, 176, 272, 293, 355, 380, 388, 445},
    '더블배틀 대상 모델 필요': {266, 270},
    '위력·반격·명중·조건별 특수 처리 필요': {6, 12, 26, 32, 67, 68, 90, 136, 173, 180, 187, 222, 228, 229, 233, 239, 243, 250, 252, 279, 280, 312, 329, 360, 364, 367},
}
rows = []
for move in catalog['moves']:
    supported = move['handler'] in handlers
    reason = '로컬 실행기 연결' if supported else next((reason for reason, ids in groups.items() if move['id'] in ids), '해당 effectId 실행기 및 조건 검증 필요')
    rows.append(f"| {move['id']} | {move['displayName']} | {move['handler']} | {'가능' if supported else '미구현'} | {reason} (effect {move['effectId']}) |")
count = sum(move['handler'] in handlers for move in catalog['moves'])
text = f'''# 로컬 기술 실행 지원 전수 현황

`scripts/audit-local-move-support.py`로 생성. 총 {len(rows)}개 중 실행 가능 {count}개, 미구현 {len(rows) - count}개.
기존 215개에서 {count - 215}개를 추가했다. 실행 가능은 로컬 구현 범위를 뜻하며 원작 모든 특성·지닌 도구·더블배틀 조합의 완전 동등성을 뜻하지 않는다.
기술 한국어 이름은 하트골드 한국판(4세대) 이름을 쓴다([변경 기록](../specs/2026-11-23-hgss-korean-move-names.md)).

원인: 가져오기 스크립트의 effectId 매핑에서 빠진 기술은 `unsupported`가 되었고, 서버 핸들러 일부도 Swift로 옮겨지지 않았다. 표시 플래그만 수정하지 않고 전투 처리와 상태 저장을 연결했다. 남은 항목은 실제 구현 전까지 사용 가능으로 표시하지 않는다.

| ID | 기술 | 핸들러 | 실행 | 사유 |
| --- | --- | --- | --- | --- |
''' + '\n'.join(rows) + '\n'
(root / 'docs/domain/local-move-support.md').write_text(text)
print(f'{count}/{len(rows)} executable; {len(rows)-count} pending')
