# 게임 알림 구현 계획

승인: 사용자가 2026-11-05 “구현”으로 [설계](../archive/specs/2026-11-05-game-notifications.md)를 승인했다. 현재 checkout의 다른 배틀/UI 및 업데이트 작업을 보존한다. 커밋/푸시는 요청되지 않았다.

1. `matchmaking`에 invitation 도메인, typed HTTP DTO, application service, jOOQ query/JpaRepository write adapter, migration을 추가한다. 계정 디렉터리 공개 계약으로 신뢰할 이름/존재와 트랜잭션 잠금을 제공한다. 5분 만료, 소유권, 멱등, 중복/빈도 제한, 수락/거절/취소, 탈퇴 삭제를 검증한다.
2. PetDomain에 공유 한국어 학습 문구와 typed notification route/invitation 모델을 추가한다. Platform/GameNotifications에 UserNotifications transport/coordinator, durable account-scoped dedupe, 확정 성장 상태 비교, permission/failure/click handling을 추가한다. fake transport로 private wild content, all-party growth, dedupe/restart/account switch를 검증한다.
3. GameSyncClient/TokenUsageStore에 invitation polling/actions, 확정 상태 알림, 기존 야생 claim 연결을 추가한다. PetView에서 알림 클릭의 최신 상태 검증과 대상 파티/대기 화면 이동, 최소 배틀 신청 UI, 권한 설정 안내를 제공한다. 업데이트 차단을 보존한다.
4. API 계약/도메인/사용자 문서를 갱신한다. scoped Kotlin formatting/lint, API tests, macOS tests/offscreen UI/build, layout/contract/diff checks를 수행한다. 실제 production app과 실제 OS 배너는 실행하지 않는다.

## 구현 및 검증 기록 — 2026-11-05

1–4 완료. 실제 OS 배너/집중 모드/설정 이동/클릭 전달의 수동 검증은 남아 있다. production 앱은 직접 실행하지 않았다. 커밋/푸시는 수행하지 않았다.

| 수용 기준                                                 | 구현·증거                                                                                                                                           |
| --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| 야생 정체 비공개, opaque identifier                       | `GameNotice`/`SystemGameNotificationTransport`, `wildIdentityIsOpaqueAndDuplicateSurvivesRestart`; 이전 버전의 `wild-encounter` 알림도 시작 시 제거 |
| 기존 학습 문구·한국어 조사 재사용                         | PetDomain `LearningText`, 기존 MoveLearningPanel과 알림이 동일 factory 사용                                                                         |
| 전체 파티의 진화/학습 대기와 최초 기준점·재시작 중복 방지 | `allPartyGrowthUsesConfirmedTransitionsAndExistingPendingDoesNotBurst`                                                                              |
| 권한 거부·실패·수신자·만료 판정                           | GameNotifications fake transport tests; 실제 시스템 배너 전달은 미검증                                                                              |
| 알림 클릭의 소유권·최신 상태·이미 처리된 항목             | TokenUsageStore의 최신 조회 및 계정/요청 세대 검사, PetView target routing; 클릭 자체는 게임 명령을 실행하지 않음                                   |
| 배틀 신청 영속성·소유권·멱등·만료·제한·탈퇴               | `BattleInvitationIntegrationTest` 실제 PostgreSQL/JPA/jOOQ 4개 테스트                                                                               |
| 트랜잭션 rollback·동시 같은 상대 요청                     | 동일 통합 테스트의 rollback 및 virtual-thread 경합 검증                                                                                             |
| 인증 및 HTTP 어댑터                                       | `HTTP inbox requires authentication and participants cannot respond for strangers`                                                                  |
| CLOSED 모듈 및 typed game state 경계                      | `ModulithArchitectureTests`, `GameStateArchitectureTest`                                                                                            |
| 도전장 우편함 빈 상태/수신 상태                           | `invitationInboxRendersEmptyAndPendingOffscreen`; NSHostingView bitmap 캡처 확인 (실제 앱/윈도우 실행 없음)                                         |

최종 통과 검사:

- `make api-lint`: 전체 통과. 초기에는 다른 세션의 배틀/날씨 파일 스타일 오류로 실패했으나 해당 세션 수정 반영 후 재검증 통과. 다른 세션 파일에 일괄 formatter를 실행하지 않았다.
- `make api-test`: 34 test classes, 127 tests, failures/errors/skips 모두 0. 초기 실행은 OrbStack Docker API ping에서 응답이 멈춰 해당 테스트 worker만 종료했다. 공유 Docker를 재시작하지 않았고, Docker 응답 회복 후 전체 테스트를 다시 실행하여 1m27s에 통과했다.
- `make macos-test`: domain 52, tracking 11, presentation 50, updater 8, notifications 5 통과. 추가 우편함 렌더링 및 문구 공유 변경 후 presentation 51개 재검증 통과. 최종 구성 기준 합계 127개이며 notifications 5개도 최종 transport 변경 후 별도 통과.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -workspace apps/macos/PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build`: 통과.
- `make contract-lint layout-check`: 통과.
- `git diff --check`: 통과. 관련 문서 내부 링크도 확인했다.

실제 사용자/다른 Mac 간 UI 수동 검증, 실제 OS 권한 prompt·배너·클릭 동작은 수행하지 않았다. APNs 및 앱 종료 중 수신, PvP 전투 실행은 구현 범위가 아니다. 다기기 전체 exactly-once 알림 전달을 주장하지 않는다. 운영 세부사항은 [게임 알림 가이드](../operations/game-notifications.md), [신청 정책](../domain/battle/invitations.md)을 따른다.
