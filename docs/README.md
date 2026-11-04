# PokeAIlday 문서

이 디렉터리는 제품의 현재 결정과 구현 근거의 단일 진입점이다.

| 영역 | 문서 |
| --- | --- |
| 제품 | [개요](product/overview.md), [정책·백로그](PRODUCT_POLICY_BACKLOG.md) |
| 아키텍처 | [모노레포](architecture/monorepo.md), [모듈러 모놀리스](architecture/modulith.md), [서버·동기화](architecture/server-and-sync.md), [서버 소유 게임 정책](specs/2026-11-03-server-owned-game-policy-design.md), [계정·세이브 동기화 스펙](specs/2026-11-03-github-account-game-save-sync-design.md), [포켓몬 보유 한도](specs/2026-11-03-pokemon-roster-limit-design.md), [전투 통신](architecture/battle-networking.md), [DDD·이벤트 스토밍 설계](specs/2026-11-03-server-ddd-event-storming-design.md) |
| 도메인 | [XP·진행](domain/progression.md), [전투 인덱스](domain/battle/README.md), [HGSS 확률·규칙 정책](domain/battle/hgss-probability-policy.md) |
| 운영 | [용량·비용](operations/capacity-and-cost.md), [Railway 배포](../infra/railway/README.md), [API 계약](../packages/api-contracts/README.md), [영속 모듈 이벤트](operations/module-events.md) |
| 개발 절차 | [에이전트 하네스](operations/agent-development-harness.md), [SDD 시범 절차](operations/sdd-pilot.md), [기능 스펙 템플릿](spec-template.md) |
| 공개·배포 준비 | [비공개 사전 점검](operations/private-repository-preflight.md), [후속 작업 체크리스트](plans/2026-11-04-prepublication-follow-ups.md) |
| 결정 | [ADR-0001](adr/0001-server-platform.md) |
| 설계 스펙 | [스펙 목록](specs/) |
| 구현 계획 | [계획 목록](plans/) |

기존 [랜딩 설계](specs/2026-11-01-landing-page-design.md)와 [HGSS 진화 참고](HGSS_EVOLUTION_REFERENCE.md)는 각각 웹·게임 데이터 작업의 참조 문서로 유지한다.
