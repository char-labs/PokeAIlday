# Change spec: 턴 끝 잔여 효과 연출

Status: Implemented; 실제 앱 조작 확인 남음
Owner: char-yb
Approval: 2026-11-18 사용자 요청: 씨뿌리기 같은 기술은 턴이 끝난 뒤 애니메이션이 나오고 체력이 오르거나 내려가야 하는데 애니메이션이 보이지 않는다. 원작 하트골드를 조사해 구현한다.
Current contract: [HGSS 배틀 참고](../design/hgss-battle-reference.md)

## Change and acceptance

지금은 턴 끝 잔여 효과(씨뿌리기, 독, 화상, 조이기류, 뿌리박기, 아쿠아링, 저주, 악몽)가 메시지만 보여 주고, 같은 쪽의 효과를 모두 적용한 최종 체력을 첫 메시지부터 그대로 보여 준다. 원작처럼 효과마다 공통 애니메이션과 HP 바 변화를 순서대로 보여 준다.

원작 근거: pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`의 `files/battledata/script/subscript`와 `include/constants/battle_subscript.h`의 `BATTLE_ANIMATION_*`(archive61 공통 애니메이션).

| 효과 | subscript | 애니메이션 ID | 순서 |
| --- | --- | --- | --- |
| 씨뿌리기 | 0069 LeechSeed | 32, 씨를 심은 쪽 → 심긴 쪽 | 애니메이션 → 심긴 쪽 HP 감소 → 심은 쪽 HP 회복 → 메시지 |
| 독·맹독 | 0023 PoisonDamage | 2 | 메시지 → 애니메이션 → HP 감소 |
| 화상 | 0026 BurnDamage | 3 | 메시지 → 애니메이션 → HP 감소 |
| 조이기류 | 0059 Bind | 조이기 33, 김밥말이 34, 회오리불꽃 35, 마그마스톰 36, 껍질끼우기 37, 바다회오리 38, 모래지옥 39 | 애니메이션 → 메시지 → HP 감소 |
| 뿌리박기 | 0137 IngrainHeal | 40 | 애니메이션 → 메시지 → HP 회복 |
| 아쿠아링 | 0169 AquaRingHeal | 14 | 메시지 → 애니메이션 → HP 회복 |
| 저주 | 0098 CurseDamage | 30 | 애니메이션 → 메시지 → HP 감소 |
| 악몽 | 0094 Nightmare | 31 | 애니메이션 → 메시지 → HP 감소 |

- 날씨 특성 회복(건조피부의 비 회복, sub0104 `_076`)도 같은 방식이다: 깜빡임 없이 HP를 올린 뒤 메시지와 대기를 보여 준다. 2026-11-18 사용자 추가 요청. 날씨 데미지는 기존대로 메시지 → 대기 → 깜빡임 → HP다.
- 잔여 효과는 모두 `BATTLE_STATUS_NO_BLINK`로 HP를 바꾸므로 깜빡임 없이 HP 바만 움직인다.
- 메시지 뒤 대기(`WaitButtonABTime 30`)는 기존 날씨·혼란 연출과 같은 15틱(30Hz)을 쓴다.
- 각 효과 페이지는 그 효과 직전·직후의 HP를 보여 준다. 같은 쪽에 효과가 여러 개면 차례로 줄거나 는다.
- 모션 줄이기 설정에서는 애니메이션 없이 짧게 HP만 바뀐다.

Non-goals: 조이기 메시지를 원작처럼 기술 이름으로 바꾸기, 큰뿌리 등 도구 보정, HP 바 속도를 원작의 양 비례 속도로 바꾸기.

## Constraints and open decisions

- 저장 형식은 바꾸지 않는다. 조이기류 기술 ID는 배틀 상태 `trap-move`에만 둔다.
- 공통 애니메이션 스크립트는 `scripts/export-hgss-confusion.py`로 같은 고정 커밋에서 추출한다. 파티클 그림과 프로그램은 이미 번들에 있다.
- 분석 이벤트는 새로 보내지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `LocalResidualPageTests`(씨뿌리기·독이 각자 페이지와 전후 HP를 가짐, 조이기류 기술별 애니메이션, 회복·저주 순서, 효과 없으면 페이지 없음), `LocalResidualTimelineTests`(14개 애니메이션 번들·재생, 독/씨뿌리기/조이기 순서, 깜빡임 없음, 모션 줄이기, 실제 배틀 화면 렌더에서 파티클이 그려짐). 렌더 결과는 `docs/generated/hgss-audit/residual-*.png`.
- Verification scope/date and skipped checks: 2026-11-18 PetDomain 412개, PetPresentation 547개 통과(건조피부 회복 테스트 `drySkinRainHealGetsAHealPageWithItsHP`, `healScrollsHPWithoutBlinkThenShowsTheMessage` 포함). 기존 공통 애니메이션 5개(혼란·날씨)는 재추출 뒤에도 바이트 단위로 같다. 원작 실기 영상과 프레임 단위 비교는 하지 않았고, 실제 앱 조작도 아직 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [HGSS 배틀 참고 · 턴 끝 잔여 효과](../design/hgss-battle-reference.md#턴-끝-잔여-효과).
- Unresolved follow-ups and their active destination: 실제 앱에서 씨뿌리기·독 연출 확인.
