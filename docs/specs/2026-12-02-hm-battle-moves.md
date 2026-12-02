# Change spec: 비전머신 기술과 스킬스웹을 배틀에서 쓰기

Status: Implementing
Owner: char-yb
Approval: 2026-12-02 대화. 코뿌리가 기술머신 화면에서 파도타기를 배울 수 없다고 나오는 문제를 보고했고, 배틀 엔진에 기술을 구현하는 방향(1번)을 골랐다.
Current contract: [기술 지원 현황](../domain/local-move-support.md), [로컬 모험](../domain/local-single-player.md)

## Change and acceptance

비전머신01 풀베기, 02 공중날기, 03 파도타기, 04 괴력, 06 바위깨기, 08 락클라임과 기술머신48 스킬스웹이 로컬 배틀 규칙에 없어서, 호환되는 포켓몬도 「배울 수 없다!」가 나왔다. 일곱 기술을 배틀 규칙에 넣는다.

1. 호환 표(`local-hgss-machine-compatibility.json`)에 있는 포켓몬은 일곱 기술을 배울 수 있다. 예: 코뿌리 + 비전머신03.
2. 수치는 PokeAPI 고정 리비전 `e5b79b2`의 버전 그룹 10 값이다(파도타기 위력 95, 락클라임 명중 85 등). 바위깨기는 50% 확률로 방어 1단계 하락, 락클라임은 20% 확률로 혼란.
3. 공중날기는 기존 2턴 기술 경로를 쓴다. 하늘에 있는 동안 바람일으키기·회오리·번개·스카이업퍼만 맞고(`battle_controller_player.c`의 `BATTLE_STATUS_HIT_FLY` 판정, 뛰어오르기와 같다), 바람일으키기·회오리는 위력이 2배다(`effect_script_0149`·`0146`).
4. 스킬스웹은 `subscript_0143_SwapAbility`를 따른다. 어느 한쪽이 불가사의부적·멀티타입이거나 백금옥을 지녔거나, 양쪽 모두 특성이 없으면 실패한다. 성공하면 두 포켓몬의 특성을 배틀 동안 바꾼다.

비목표: 필드 기술(풀베기로 나무 자르기, 파도타기로 이동 등). 더블배틀 대상 범위.

## Constraints and open decisions

- 세이브 형식은 바뀌지 않는다. 이미 저장된 포켓몬의 기술은 그대로다.
- 스킬스웹의 느림보·슬로스타트 턴 재설정은 하지 않는다. 관동 151종의 특성 목록에 두 특성이 없다(불가사의부적·멀티타입·백금옥 검사는 원작대로 둔다).
- 스킬스웹 성공 문구 「{포켓몬}은/는 서로의 특성을 바꿨다!」는 원작 한국어 문구 근거 없음. 영어는 원작 `msg_0197_00559`("swapped Abilities with its target!")를 따른다.
- 위액 상태에서는 포켓몬의 특성 값이 비어 있어, 덮어쓴 특성(`ability-override`)이 없으면 원래 특성을 알 수 없다. 이때는 빈 특성으로 바꾼다.

## Evidence and completion

- Targeted checks and acceptance evidence: `HiddenMachineBattleMoveTests`(MachineLearningTests.swift)가 가방의 머신 26개가 모두 배틀에서 실행되는지, 코뿌리는 비전머신03을 배우고 뿔카노는 못 배우는지, 일곱 기술의 원작 수치, 공중날기 중인 상대가 몸통박치기를 피하고 바람일으키기에 2배로 맞는지, 스킬스웹의 교환과 실패를 본다. 네 테스트 모두 변경 전에 실패하는 것을 확인했다. 원작 호환 표와 앱 호환 표는 151종 × 26개 머신에서 불일치 0건이다.
- Verification scope/date and skipped checks: 2026-12-02 `PetDomain` 661개, `PetPresentation` 832개 통과. `make macos-test`는 다른 작업이 `private-assets`에 둔 새 파일 때문에 준비 단계에서 멈춰서, 같은 스킴을 xcodebuild로 직접 돌렸다. GameSyncClient·DesktopPetWindow·TokenUsageTracking·AppUpdates·GameNotifications 스킴과 실제 앱 확인은 하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: 위 현재 계약 두 문서.
- Unresolved follow-ups and their active destination: 없음.
