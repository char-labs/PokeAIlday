# PokeAIlday 문서

작업 주제에 맞는 현재 계약과 코드/테스트부터 확인한다. 새 합류자는 [온보딩](guides/developer-onboarding.md)을 사용한다. spec/plan 전체나 완료 이력을 미리 읽지 않는다. 승인 의도와 실제 구현이 다르면 근거를 구분해 해결한다.

## 현재 계약 찾기

| 작업 주제                 | 먼저 읽을 현재 문서                                                                                                                                                                                                                                                                        |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 기본 앱·키보드·파티·도구  | [macOS 조작 가이드](guides/macos-controls.md), [HGSS 디자인](design/hgss-interface.md), [디자인 시스템](design/design-system.md)                                                                                                                                                           |
| 작업 감지·토큰→XP         | [성장·작업 반응](domain/progression.md), [실행/스캔 수명](architecture/macos-runtime.md)                                                                                                                                                                                                   |
| 로컬 전투·조우·교대·학습  | [로컬 모험](domain/local-single-player.md), [기술 지원 범위](domain/local-move-support.md), [전투 인덱스](domain/battle/README.md)                                                                                                                                                         |
| 관장전·배지·야생 풀       | [체육관/출현의 모드별 범위](domain/battle/kanto-gyms-and-encounters.md)                                                                                                                                                                                                                    |
| 앱/웹/API 책임과 통신     | [모노레포](architecture/monorepo.md), [서버·동기화](architecture/server-and-sync.md), [ADR-0002](adr/0002-local-game-and-online-services.md), [API 계약](../packages/api-contracts/README.md)                                                                                              |
| API 구현·트랜잭션·모듈    | [API 지침](../services/api/AGENTS.md), [모듈 경계](architecture/modulith.md), [이벤트](operations/module-events.md), [typed state](architecture/typed-game-state.md)                                                                                                                       |
| 웹 페이지                 | [웹 제품 계약](../apps/web/PRODUCT.md), [웹 디자인](../apps/web/DESIGN.md), [웹 지침](../apps/web/AGENTS.md)                                                                                                                                                                               |
| 제품 범위·개인정보·미결정 | [제품 개요](product/overview.md), [정책/백로그](PRODUCT_POLICY_BACKLOG.md)                                                                                                                                                                                                                 |
| 운영·공개 배포            | [비공개 사전 점검](operations/private-repository-preflight.md), [앱 업데이트](operations/app-updates.md), [용량/비용](operations/capacity-and-cost.md), [로컬 ARM](../infra/arm/README.md), [기여 절차](../CONTRIBUTING.md)·[GitHub 저장소 설정](operations/github-repository-settings.md) |

문서 제목과 파일명으로 후보를 좁힌 뒤 관련 절을 읽는다. 기본 앱은 서버 없이 실행한다. [선택형 온라인 기능](specs/2026-12-23-offline-first-services.md)은 로컬 ARM 환경에서 개발 중이다. 동기화 충돌 시 두 저장본을 백업하고 하나를 고른다. 이전 서버 판정 경로와 새 클라우드 저장을 구분한다.

## 진행·승인·검토 작업

- [작업 spec 인덱스](specs/README.md) — 명시된 설계 상태와 적용 범위 검토 대상을 구분한다.
- [진행·검토 plan 인덱스](plans/README.md) — 해당 작업 체크리스트만 확인한다.
- [온라인 책임 명세](specs/2026-11-09-client-server-responsibilities.md) · [초기 대안 검토](specs/2026-11-09-online-services-design.md).
- [제품 가치 측정 명세](specs/2026-11-09-product-value-metrics.md) — 방향의 승인과 실제 계측/분석 구현 상태는 구분한다.

## 개발 절차와 증거

- [짧은 변경 spec·현재 계약 절차](operations/sdd-pilot.md), [템플릿](spec-template.md), [에이전트 하네스](operations/agent-development-harness.md).
- [변경·검증 이력](archive/README.md) — 승인 출처, 누락된 요구, 회귀 또는 당시 한계를 확인할 때만 연다. 보관은 요구사항 폐기가 아니다.
- [Spec 유무·컨텍스트·정리 진단](qa/2026-11-12-spec-usefulness-and-cleanup.md), [Wiki 조회 비용 실험](qa/2026-11-12-doc-cost-decision.md) — 측정 당시 스냅샷과 한계를 보존한다. 일반 개발 비용 절감률로 해석하지 않는다.
- [HGSS 프레임 대조 증거](qa/2026-11-09-hgss-frame-parity.md), [진행 중 원본 프레임 범위](specs/2026-11-09-hgss-frame-parity.md), [진화 자료](HGSS_EVOLUTION_REFERENCE.md).

승인/검증이 불명확한 기록은 날짜만 보고 완료로 이동하지 않는다. 현재 계약에 없는 중요한 조건은 관련 이력에서 확인하고 계약을 보완한 뒤 구현한다.
