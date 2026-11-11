# 로컬 기술 효과 구현과 지원 판정

상태: Superseded — 아래 결과의 남은 96개는 [전체 기술 완성](2026-11-07-all-move-completion.md)에서 구현됐다. 2026-11-11 `scripts/audit-local-move-support.py` 재실행 결과 371/371 실행 가능, 미구현 0개이며 [전수 현황](../domain/local-move-support.md)과 일치한다. 아래 수치는 당시 기록이다.

원래 상태: 구현 중. 사용자 요청: 씨뿌리기 및 다른 unsupported 기술의 원인 분석과 실제 지원 구현.

기준: HGSS 관동 레벨업 카탈로그 371개. 기존 로컬 실행 허용은 215개, 실행 불가는 156개(카탈로그 unsupported 146 + 서버 전용 핸들러 10). 원본 카탈로그 생성기는 effectId의 허용 목록에서 빠진 효과를 unsupported로 생성한다. Swift는 서버 허용 목록도 일부만 구현했다.

구현 원칙:
- 단순 supported 변경을 금지하고 실제 실행 분기 및 행동 테스트가 있는 효과만 허용한다.
- 지속 효과·기간·연속 사용 상태는 BattleState의 Codable conditions에 저장해 재실행해도 유지한다.
- 교대/기절 시 해당 개체에 묶인 상태를 정리한다. 턴 종료 피해·회복은 별도 대화 단계로 표시한다.
- 기존 저장의 learned/pending 기술 지원 여부도 새 엔진으로 재평가한다. HP·PP·개체/레벨을 변경하지 않는다.
- 전수 지원 현황과 남은 차단 사유를 docs/domain에 기록한다. 지닌 도구·더블배틀 등 현재 모델에 없는 기능을 가짜 구현하지 않는다.

근거: 저장소의 scripts/import-hgss-battle-catalog.py, database/reference/hgss-battle-handlers.json, Kotlin HgssCombatRules 및 pret/pokeheartgold의 subscript_0069_LeechSeed.s, subscript_0087_Protect.s. 원작 흡수량은 대상 최대 HP의 1/8이며 실제 입힌 피해만 회복한다.

## 구현 결과와 남은 범위

- 실행 가능 215 → 275개(60개 추가), 남은 96개는 [전수 목록](../domain/local-move-support.md)에 차단 사유별 기록. 전체 미구현 해소 완료가 아니라 검증한 효과 묶음의 반영이다.
- 새 효과는 씨뿌리기/지속 회복/보호/방어막, 선공기, 충전/재충전, 날씨, 조건부 위력, 혼란/풀죽음, 비축/능력치 교환이다.
- 도메인 테스트 90개, Presentation 테스트 83개 통과. Release 빌드 및 설치 앱 서명 검사 통과. `/tmp/move-effects-domain.log`, `/tmp/move-effects-ui.log`, `/tmp/move-effects-build.log`.
- 재현 테스트: 씨뿌리기 흡수·회복·풀타입 실패·기절 대상 보존, 저장 재개 결정성, 보호와 지속 피해 분리, 우선도, 재충전 PP, 칼등치기, 방어막 만료/교대, 2턴 충전·PP 단일 소비, 쾌청 솔라빔, 반사벽/비 피해 보정, 비축/꿀꺽, 꿈먹기 실패, 지속 회복 상한/독 카운터.
- 실제 앱: 기존 학습 대기 씨뿌리기의 사용 불가 표시 해제, 포기 확인 취소, 기술 설명과 복귀 확인. 실제 사용자 기술을 배우거나 거절하지 않았다.
- 남은 96개 및 지닌 도구/더블배틀/미구현 특성 조합까지 원작 동일하게 처리한다고 주장하지 않는다.
