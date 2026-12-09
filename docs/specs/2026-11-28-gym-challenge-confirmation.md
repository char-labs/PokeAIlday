# Change spec: 관장 도전 확인과 포기 패배 안내

Status: Implemented; 실제 앱 확인 남음
Owner: 사용자
Approval: 2026-11-28 사용자 요청 — 도전 버튼을 누르면 바로 배틀이 시작돼 불만이 생겼다. 한 번 되묻고, 포기하면 기존 패배 패널티를 받는다는 것을 추가 안내 UI로 보여 준 뒤 진행한다.
Current contract: [관동 체육관 진행 규칙](../domain/battle/kanto-gyms-and-encounters.md), [로컬 패배 흐름](../domain/local-single-player.md), [macOS 조작](../guides/macos-controls.md)

## Change and acceptance

배지 케이스의 `도전`·`재대결` 버튼과 그린·레드 `도전` 버튼은 바로 배틀을 시작하지 않고 확인창을 띄운다.

- 확인창: "{상대}에게 도전할까요?" / `그만둔다`·`도전한다`. 커서는 `그만둔다`에서 시작한다(연속 Enter로 바로 시작하지 않게). `도전한다`만 배틀을 시작하고, `그만둔다`·Esc는 배지 화면에 남는다.
- 관장전 중 포기는 두 단계다.
  1. 기존 "관장전을 포기하시겠습니까?" / `계속 싸운다`·`포기한다`.
  2. `포기한다`를 고르면 패배 안내: "포기하면 패배로 처리돼요." 아래에 "소지금 일부를 잃어요."(손실이 0인 재대결 등은 "잃는 소지금은 없어요.")와 "포켓몬은 모두 회복돼요."(2026-12-09부터 "포켓몬은 회복되지 않아요.", [포기 회복 없음 명세](2026-12-09-gym-forfeit-keeps-damage.md))를 보이고 `계속 싸운다`·`패배를 받아들인다`. 커서는 `계속 싸운다`에서 시작한다.
- 패배를 받아들이면 로컬 관장전·그린·레드전은 전멸 패배와 같은 흐름을 탄다: 상금 손실(0이면 생략) → 말줄임 → "눈앞이 깜깜해졌다!" → 복귀 안내 → 전원 회복. 손실액은 `LocalDefeatPolicy.moneyLoss`이고 재대결은 0이다. "쓰러졌다"·"더 이상 싸울 수 있는 포켓몬이 없다"는 포기에서는 나오지 않는다. 금액은 보여 주지 않는다(2026-11-28 사용자 결정). 안내의 손실 여부와 실제 손실은 같은 함수에서 나온다.
- 모든 버튼은 방향키·Enter·Esc로 조작한다.
- 확인창 모양(2026-12-01 사용자 요청 "원작 하트골드 컴포넌트 팝업으로 … 아님 아래 대화창으로 변경해도 좋아"): 가운데 종이 팝업 대신 원작 필드 질문처럼 아래 대화 창에 문구를, 그 위 오른쪽에 원작 필드 창 틀(`a/0/3/8` 0번, `hgssFieldWindow()`)의 선택 창을 띄운다. 원작 예/아니요처럼 실행이 위, 취소가 아래이고 `↑`/`↓`로 고른다. 대화 창은 두 줄이라 포기 패배 안내(세 줄)는 두 쪽으로 넘기고, 마지막 쪽에서 선택 창이 열린다.

Non-goals: 서버 관장전(`serverAuthority`) 포기 규칙은 바꾸지 않는다. 야생 도망은 그대로다.

## Constraints and open decisions

- 원작에 없는 앱의 선택: 도전 전 확인창과 포기 2단계 안내. HGSS에는 관장전 포기가 없다(원작 근거 없음).
- 포기 = 패배는 기존 계약("전멸·포기는 패배다")이다. 지금까지 코드는 포기 시 소지금 손실·회복 없이 배틀만 끝냈다(관찰된 동작). 이 명세가 계약 쪽으로 맞춘다.
- 문구는 앱 문구라 `ux-writing.md`를 따른다(해요체 안내, 동작을 말하는 버튼). 배틀 대사는 기존 패배 대사를 그대로 쓴다.

## Evidence and completion

- Targeted checks and acceptance evidence: `LocalGymPrizeTests.forfeitTakesTheDefeatPenaltyItAnnounced`(안내 손실 여부 = 실제 손실, 암전·회복, "더 이상 싸울 수 있는 포켓몬이 없다!" 없음, 재대결 0), `ButtonKeyboardReachTests.confirmationStartsOnCancelAndReachesTheAction`(첫 Enter는 취소, `↑`+Enter로 실행, Esc 취소; 2026-12-01 전에는 `→`), `confirmationPagesItsMessageBeforeTheChoice`(세 줄 안내는 첫 Enter가 쪽을 넘기고 마지막 쪽에서 고름), `GymBadgeCaseVisualTests.challengeAndForfeitQuestionsFitThePanel`(한·영 렌더가 512×384 게임 패널을 채움; 2026-12-01 전에는 440pt 팝업).
- Verification scope/date and skipped checks: 2026-11-28 PetDomain 대상 4개 스위트 30개, GameSyncClientTests `LocalGameRuntimeTests`·`AnalyticsTransitionTests` 26개 통과. PetPresentation 전체 670개 중 실패 1개는 같은 시각 다른 작업이 고치던 `HGSSEvolutionSceneTests.learningAfterTheCongratulationsKeepsTheSceneUntilItIsSettled`(이 변경과 무관). `PetView`에서 도전 버튼 → 확인창 → 배틀 시작, 포기 → 안내 → 패배 대사 재생 → 메뉴 복귀는 테스트 호스트에 `PetView`가 없어 실제 앱 확인이 남았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `kanto-gyms-and-encounters.md` 진행 규칙, `local-single-player.md` 패배 흐름, `macos-controls.md` 관장전 조작.
- Unresolved follow-ups and their active destination: 실제 앱 확인(`pokeailday-app-qa`).
