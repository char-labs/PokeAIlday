# Change spec: 성도 희귀·초희귀는 관동 배지 8개 뒤 성도 배지로 열기

Status: Implemented
Owner: char-yb
Approval: 2026-12-20 사용자 요청 "성도에서의 희귀, 초희귀도 관동 8개 이후 성도 뱃지 개수에 따라 해금"
Current contract: [로컬 싱글 플레이 — 야생 출현](../domain/local-single-player.md), [2세대 명세 1절·5절](2026-12-17-johto-generation.md#1-야생-출현)

## Change and acceptance

이전에는 성도 종(#152~251)이 등급과 관계없이 관동 배지 수로 열렸다. 이제 성도 **희귀(R)·초희귀(E)** 종은 관동 배지 8개를 모은 뒤에만 열리고, 각 종의 `minimumBadges`를 성도 배지 수와 비교한다(원작에 없는 앱의 선택). 문턱 값은 기존 표를 그대로 쓴다. 성도 희귀는 성도 배지 3·4·5개에서, 성도 초희귀는 5~8개에서 열린다.

- 성도 일반·준희귀와 관동 종은 지금처럼 관동 배지로 연다. 등급 확률과 야생 레벨 범위도 관동 배지 기준 그대로다.
- 야생 진화형도 같은 판정(`LocalBattleCatalog.isOpen`)을 쓴다. 예: 성도 배지 5개 전에는 골뱃이 크로뱃으로, 6개 전에는 뚜벅쵸가 아르코로 나오지 않는다.
- 관동 배지 8개·성도 배지 5개 상태에서는 성도 희귀 10종이 열리고 성도 초희귀는 2종만 열린다. 그래서 관동 초희귀 한 종(0.171%)이 가장 드문 희귀(0.157%)보다 흔해진다. 기존 상한 장치가 넘는 몫을 일반 등급에서 다시 뽑아 초희귀 한 종을 0.157% 이하로 맞춘다.
- 전설·배회 전설, 키우미집 알, 트레이너 파티는 바꾸지 않는다.

## Evidence and completion

- 2026-12-20 `PetDomain` 테스트 913개 통과. 새 테스트: `johtoRaresOpenWithJohtoBadgesAfterTheEighthKantoBadge`, `wildOddishBecomesBellossomOnlyWithTheSixthJohtoBadge`, `babiesComeFromTheThirdJohtoBadgeAtTheBottomOfTheWindow`. 초희귀 상한 검사는 관동 배지 0~8개와 관동 8개 뒤 성도 배지 1~8개 상태를 모두 돈다.
- 실제 앱 확인은 하지 않았다. `docs/qa/2026-12-18-johto-stage4-encounters.md`의 배지별 출현율 표는 이전 규칙의 기록이다.
