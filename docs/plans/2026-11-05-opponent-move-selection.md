# 상대 기술 선택 구현 계획

승인: 사용자가 2026-11-05 상성 반영 예상 피해 우선 정책을 선택했다. [설계](../archive/specs/2026-11-05-opponent-move-selection.md)를 따른다. 현재 checkout 사용, 커밋/푸시 요청 없음.

1. Battle API에 owned slot/PP 후보, 선택 결과 및 선택기 계약을 추가한다. 순수 도메인 선택기가 기존 damage 계산을 재사용하며 비급소 16개 피해 난수와 유효 명중률로 HP 제한 기대 피해를 평가한다. 다중 타격은 실제 2/3/4/5회 분포를 재사용해 계산한다. 테스트로 4배/2배, 저위력 약점 vs 고위력, 물리/특수·날씨·면역·고정 피해·PP·동률·불변성을 검증한다.
2. 명중 판정과 상태이상 부여 가능 여부를 순수 helper로 분리해 실행/평가에서 공유한다. 기존 실행의 RNG 소비 조건과 순서를 유지하고 명중/날씨/상태 회귀 테스트를 실행한다.
3. 새 전투에 `expected-damage-v1` 상대 정책을 고정한다. 기존 SaveBattle에 정책이 없으면 legacy-random-v1로 처리한다. 새 선택기를 실제 턴 실행에 연결하고 PP·발버둥/미지원 폴백을 보존한다. codec·OpenAPI·Swift 저장 모델에 정책을 왕복 보존하여 레거시 전체 세이브 PUT에서도 유실되지 않게 한다. 명령 receipt는 재계산하지 않는다.
4. 실제 PostgreSQL 명령 재시도/정책 고정/전투 생성 연결 검증, API 전체·lint·모듈 경계·계약, macOS 저장 모델 표적 테스트 및 앱 빌드를 수행한다. 관장전 미구현 범위와 현재 지식 문서를 갱신한다. macOS 앱은 직접 실행하지 않는다.

## 완료 및 증거 — 2026-11-05

1–4 완료. 상성 반영 비급소 직접 예상 피해 우선 구현. 평균 피해를 상성으로 중복 곱하지 않으며, 다중 타격은 남은 HP로 제한한 누적 분포를 동적 계획법으로 계산한다. 유효 보조 기술의 명중률/우선도와 최종 동률 처리도 동일 비교 경계를 사용한다.

| 수용 기준                                             | 증거                                                                    |
| ----------------------------------------------------- | ----------------------------------------------------------------------- |
| 4배/2배 선택, 저위력 4배보다 강한 2배, HP 상한        | `OpponentMoveSelectorTest`                                              |
| 물리/특수·화상·단계·자속·날씨·필중·명중/회피          | 같은 테스트의 real engine 계산 비교                                     |
| 면역·고정 피해·PP 소진·미지원·빈 후보                 | 같은 테스트 및 실제 명령 발버둥 통합                                    |
| 단일/연속 피해의 정확한 비급소 평균과 명중률          | double/multi expectation test; shared MoveHitDistribution               |
| 불변 상태와 평가 RNG 미소비·동률 재현                 | throwing/counting RNG와 snapshot 비교                                   |
| 기존 명중·상태·날씨 회귀                              | HgssCombatEngineTest/HgssWeatherTest/WeatherTurnServiceTest             |
| 새 전투 정책 고정, strongest 4배 실행/PP 차감/receipt | `OpponentMoveSelectionIntegrationTest` (실제 PostgreSQL, 3개)           |
| 진행 중 legacy 보존, client 정책 변경/삭제 차단       | 같은 통합 테스트; 기존 GamePolicyService의 전체 battle 동일성 검사 활용 |
| typed 저장/정책 unknown 거부                          | `GameSnapshotCodecTest`                                                 |
| macOS 저장 왕복·legacy optional/future 문자열 보존    | `OpponentPolicyCompatibilityTests`                                      |
| CLOSED 모듈·공개 API 경계                             | 전체 API architecture suite                                             |

통과한 최종 명령:

- `make api-lint api-test contract-lint layout-check`: 서버 139 tests / 36 classes, failures/errors/skips 모두 0. 전체 API 테스트 1m32s. lint/계약/저장소 구조 검사 통과.
- `tuist generate --no-open` 후 PetDomain scheme `xcodebuild ... test`: 53 tests 통과.
- PokeAIlday scheme `xcodebuild ... build`: 통과.
- `git diff --check` 및 새 문서 상대 링크 확인: 통과.

초기 red 테스트는 미구현 계약 때문에 실패했고 구현 후 통과했다. 추가 검증 중 두 fixture 문제(현재 카탈로그에 없는 TM 기술 참조 및 명중률 대비 위력이 충분하지 않은 필중 비교)를 실제 카탈로그/피해 결과에 맞게 수정했다. 결과에 맞추어 선택 알고리즘을 약화시키지는 않았다. Formatter는 이번 변경 소유 Kotlin 파일만 대상으로 실행했다.

앱을 직접 실행하지 않았다. 실제 관장전 실행·파티·콘텐츠는 이번에 구현하지 않았다. 공개 selector는 향후 관장전용 재사용 계약이며 current runtime wiring은 야생 전투다. 새로운 공격 배율·과거 receipt 재계산·현재 전투의 정책 변경은 없다. 초기 구현 시에는 커밋/푸시를 하지 않았으며, 후속 사용자 요청으로 선택기와 실제 전투 연결 두 단위로 커밋/푸시한다. 다른 작업의 `docs/design/assets/` 파일은 보존했다.
