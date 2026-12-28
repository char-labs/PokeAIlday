# Change spec: 루기아·칠색조·세레비·뮤·뮤츠 출현 조건 조정

Status: Implemented
Owner: char-yb
Approval: 2026-12-28 사용자 요청. 루기아·칠색조 "성도 배지 8개 모으면 출현", "그린/레드 조건은 빼줘", "중앙값은 50 레벨 이상으로 출현레벨은 50레벨로 고정". 뮤 "관동 8개 모았을때 레벨 중앙 값이 50레벨 이상 및 50레벨로 출현". 뮤츠 "기존 조건에서 70레벨로 출현". 같은 날 추가 요청: "세레비도 루기아·칠색조와 같은 조건으로"
Current contract: [로컬 전설·환상 포켓몬](../domain/battle/kanto-gyms-and-encounters.md#로컬-전설환상-포켓몬), [로컬 싱글 플레이](../domain/local-single-player.md)

## Change and acceptance

레드까지 이긴 플레이어가 아직 적어 루기아·칠색조·세레비·뮤를 만나기 어려웠다. 다섯 종의 조건은 모두 원작에 없는 앱의 선택이다.

| 종 | 이전 조건 | 새 조건 | 출현 레벨 |
| --- | --- | --- | --- |
| 루기아·칠색조·세레비 | 관동 배지 8개, 그린·레드 승리, 범위 윗값 Lv.70 이상 | 성도 배지 8개, 파티 레벨 중앙값 50 이상 | Lv.50 고정 |
| 뮤 | 위와 같음 | 관동 배지 8개, 파티 레벨 중앙값 50 이상 | Lv.50 고정 |
| 뮤츠 | 위와 같음 | 바꾸지 않음 | Lv.70 고정 |

- 확률(루기아·칠색조·뮤츠 각 0.05%, 뮤·세레비 각 0.01%), 추첨 순서, 직접 포획 이력·보유 조건은 그대로다.
- 중앙값 49는 야생 범위 윗값이 Lv.50이지만 루기아·칠색조·세레비·뮤의 조건을 채우지 못한다.
- 성도 체육관은 관동 배지 8개 뒤에 열리므로 루기아·칠색조·세레비에는 관동 배지 8개도 필요하다.
- 프리져·썬더·파이어, 배회 전설은 바꾸지 않는다.
- macOS와 Windows에 같이 적용한다. 이미 저장된 야생 조우와 잡은 포켓몬은 바뀌지 않는다.

## Evidence and completion

- 테스트: macOS `JohtoLegendaryTests`, `LocalWildLevelTests`. Windows `legends_open_at_their_badges_and_median_and_come_at_a_fixed_level`.
- 결과(2026-12-28): macOS `PetDomain` 테스트 924개, Windows 핵심 테스트 659개와 clippy(호스트·Windows 타깃) 통과.
- 확인하지 않은 것: 실제 macOS 앱과 Windows 실기(`soak.ps1` 포함).
