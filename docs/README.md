# PokeAIlday 문서

처음 합류했다면 [새 개발자 온보딩](guides/developer-onboarding.md)부터 읽는다. 앱 소개·사용 흐름·현재 구현 범위·장기 후속 작업·제약을 정리했다.

## 초기 제품 가치 측정 후속 작업

- [초기 제품 가치 지표와 이벤트 분석](specs/2026-11-09-product-value-metrics.md) — 첫 가치 경험·다음 주 재방문·주간 이용일·보상 확인을 먼저 측정한다. 조우/재도전은 후속이며, 계측·Mixpanel 연동은 아직 구현하지 않았다.

## 최신 책임 결정과 온라인 설계

- [클라이언트·서버 책임 명세](specs/2026-11-09-client-server-responsibilities.md) — 승인: 싱글플레이는 클라이언트, 계정·PvP·교환·세이브/동기화는 서버. 로컬 포켓몬을 캐주얼 온라인에 사용한다.
- [서버 구현 초안](specs/2026-11-09-online-services-design.md) — 미승인 세부 설계. 저장본 선택(A)과 동시 진행 합산(B)을 모두 검토 중이다.
- [ADR-0002](adr/0002-local-game-and-online-services.md) — 기존 서버 이관 목표의 부분 대체. 현재 앱의 온라인 기능 활성화/구현 완료를 의미하지 않는다.

이 디렉터리는 제품의 현재 결정과 구현 근거의 단일 진입점이다.

| 영역           | 문서                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 사용 가이드    | [macOS 펫 화면·키보드 조작](guides/macos-controls.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| UI·디자인      | [HGSS 디자인 시스템](design/hgss-interface.md), [게임 패널 외곽](specs/2026-11-04-pixel-game-panel.md), [키보드 조작 스펙](specs/2026-11-04-game-keyboard.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| 제품           | [개요](product/overview.md), [정책·백로그](PRODUCT_POLICY_BACKLOG.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| 아키텍처       | [모노레포](architecture/monorepo.md), [macOS 상태·메모리](architecture/macos-runtime.md), [모듈러 모놀리스](architecture/modulith.md), [서버·동기화](architecture/server-and-sync.md), [타입 기반 게임 상태](architecture/typed-game-state.md), [서버 소유 게임 정책](specs/2026-11-03-server-owned-game-policy-design.md), [계정·세이브 동기화 스펙](specs/2026-11-03-github-account-game-save-sync-design.md), [포켓몬 보유 한도](specs/2026-11-03-pokemon-roster-limit-design.md), [전투 통신](architecture/battle-networking.md), [DDD·이벤트 스토밍 설계](specs/2026-11-03-server-ddd-event-storming-design.md) |
| 도메인         | [XP·진행](domain/progression.md), [전투 인덱스](domain/battle/README.md), [HGSS 확률·규칙 정책](domain/battle/hgss-probability-policy.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| 운영           | [용량·비용](operations/capacity-and-cost.md), [Railway 배포](../infra/railway/README.md), [API 계약](../packages/api-contracts/README.md), [영속 모듈 이벤트](operations/module-events.md), [deprecated API 점검](operations/2026-11-04-deprecated-api-audit.md)                                                                                                                                                                                                                                                                                                                                                     |
| 개발 절차      | [에이전트 하네스](operations/agent-development-harness.md), [SDD 시범 절차](operations/sdd-pilot.md), [기능 스펙 템플릿](spec-template.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| 공개·배포 준비 | [비공개 사전 점검](operations/private-repository-preflight.md), [후속 작업 체크리스트](plans/2026-11-04-prepublication-follow-ups.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| 결정           | [ADR-0001](adr/0001-server-platform.md)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| 설계 스펙      | [스펙 목록](specs/)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| 구현 계획      | [계획 목록](plans/)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |

기존 [랜딩 설계](specs/2026-11-01-landing-page-design.md)와 [HGSS 진화 참고](HGSS_EVOLUTION_REFERENCE.md)는 각각 웹·게임 데이터 작업의 참조 문서로 유지한다.

- [macOS 앱 업데이트 운영](operations/app-updates.md)

- [HGSS 날씨·턴 종료 효과](specs/2026-11-05-hgss-weather.md)
- [게임 알림 동작과 검증 경계](operations/game-notifications.md)
- [배틀 신청 정책](domain/battle/invitations.md)
- [상대 포켓몬 기술 선택 정책](domain/battle/opponent-move-selection.md)
- [HGSS 특성 정책](domain/battle/abilities.md) · [특성 구현 스펙](specs/2026-11-06-battle-abilities.md)

- [Desktop 동행 성장](specs/2026-11-06-desktop-companion-growth.md)

- [관동 8체육관·배지별 야생 출현](domain/battle/kanto-gyms-and-encounters.md)

- [잦은 야생 조우와 Desktop 연동](specs/2026-11-06-frequent-wild-encounters.md)

- [스타팅 가방 선택 화면](specs/2026-11-06-starter-briefcase.md)
- [첫 포켓몬 선택 이후 UX 후속 작업](plans/2026-11-06-first-pokemon-ux-follow-up.md)
- [첫 포켓몬 온보딩과 연결 상태](specs/2026-11-06-first-pokemon-onboarding.md)

- [첫 포켓몬 입력·등장 연출](specs/2026-11-06-starter-interaction-polish.md) — 확인 대기, 호버, 미확정 후보 유지.

- [HGSS 전체 타임라인 입자·프레임 비교](qa/2026-11-09-hgss-frame-parity.md) — 관측 상태 일치와 화면 픽셀 일치의 검증 경계.

- [관장전 승리 상금과 지급 대화](specs/2026-11-09-hgss-gym-prize-money.md) — 현재 파티에 HGSS 분류별 계산식 적용, 별도 지급 페이지와 원문 대조 범위.
