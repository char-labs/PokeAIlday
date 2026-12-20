# Change spec: 배틀 파티 화면의 HP 회복 연출

Status: Implemented
Owner: char-yb
Approval: 2026-12-04 사용자 보고 "배틀 중 파티 포켓몬에게 상처약이나 좋은상처약 사용하면 게이지가 찰텐데?" → 원작 근거와 제안을 보고한 뒤 "진행".
Current contract: [로컬 모험 — 회복 도구 화면](../domain/local-single-player.md#회복-도구-화면-2026-11-07) · [macOS 조작 가이드](../guides/macos-controls.md)

## 변경과 수용 기준

배틀 중 가방에서 회복 도구를 쓰면 지금은 대상 포켓몬을 고르고 예를 누르는 즉시 배틀 화면으로 돌아간다. 원작은 배틀 파티 화면에서 결과를 먼저 보여 준다.

- 배틀 중 HP·되살리기·상태 회복 도구는 예를 고르면 배틀 파티 화면에 남아 원작 결과 문구를 띄운다. HP가 바뀌면 그 포켓몬 카드의 HP가 한 프레임(1/60초)에 1씩 오른다. 대표든 다른 파티 포켓몬이든 같다.
- 연출이 끝나면 입력(`Enter`·`Esc`·클릭)을 기다리고, 그 입력에 도구를 실제로 쓰고 배틀로 돌아간다. 대표에게 썼으면 위 배틀 화면 게이지가 카드와 같은 값으로 함께 오르고, 입력 뒤 배틀 문구에서는 이미 찬 게이지를 보여 준다. 원작은 입력 뒤 `subscript_0224_BagItemRestoreHp`(`BATTLE_SUBSCRIPT_UPDATE_HP`)로 게이지를 그때 올린다. 함께 오르게 한 것은 원작에 없는 앱의 선택이다(2026-12-20 사용자 결정: "두 화면 동시에 차오르기", 이전 구현 `e6a5a3ac`는 차례로 올렸다).
- 결과 문구는 원작 `BattlePartyText_PrintUseItemEffect` 순서다: 되살리기 → HP 회복량 → 상태 회복. 필드 결과 문구와 같은 줄은 그대로 쓰고, 되살리기만 배틀 파티 줄("{0} recovered from fainting!")을 쓴다.
- 연출 중에 대상이 사라지거나 바뀌면 PP 도구처럼 쓰지 않고 "사용해도 효과가 없다" 상태로 돌아간다.
- 범위 밖: PP 도구(이미 같은 방식), 필드 사용(이미 결과 문구 뒤 가방으로), 소리, 위 화면 연출 속도.

## 원작 근거와 제약

- 원작: pokeplatinum `79f40c4` `src/battle_sub_menus/battle_party.c` `BattlePartyTask_UseRestorationItem`(`START_RESTORING_HP` → `RESTORING_HP`에서 `curHP++` 한 프레임에 1 → `FINISHING`에서 `UseBagItem` 뒤 입력 대기), `battle_party_text.c` `BattlePartyText_PrintUseItemEffect`, `res/text/battle_party.json`. 하트골드는 같은 배틀 파티 화면을 쓴다([PP 명세](2026-11-20-pp-item-move-selection.md)와 같은 근거).
- 원작은 도구를 먼저 적용하고 연출한다. 앱은 PP 도구처럼 미리 계산한 결과로 연출하고 마지막 입력에 저장한다. 그래서 중간에 패널을 닫으면 도구를 쓰지 않는다.
- 한국어 되살리기 줄은 한국어판 ROM 문구를 확보하지 못해 영어 원문을 옮긴 "{pokemon|은/는} 기절에서 회복했다!"로 둔다.
- 세이브 형식과 도메인 규칙은 바꾸지 않는다.

## 검증

- `PetDomain`: 배틀 파티 결과(되살리기·HP·상태)가 원작 순서의 문구와 회복 뒤 포켓몬을 돌려주고 저장하지 않는다.
- `PetPresentation`: 배틀에서 예 → 입력 전에는 `onUse`가 불리지 않고 카드 HP가 오르며, 입력에 한 번 불린다. 수정 전에는 실패한다.
- 실제 앱: 배틀에서 대표·다른 파티 포켓몬에게 상처약 한 번씩.

2026-12-04: `PetDomain` 677개, `PetPresentation` 859개 통과. 한국어·영어 렌더(`recovery-item-battle-hp.png`)에서 카드 86/86, 메시지 창 하나. 사용자가 Debug 앱 배틀에서 확인했다.
