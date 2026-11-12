> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/pvp.md](../../domain/battle/pvp.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 실전 PvP 구현 체크리스트

기준: [요구사항과 정책 초안](../specs/2026-11-05-pvp-durable-battle.md).
사용자 승인 후 구현 및 자동 검증을 완료했다. 실제 기기 간 온라인 조작·운영 장애/부하 시험은
수행하지 않았으며 상세 증거와 제한은 스펙의 검증 결과를 따른다. 커밋·배포는 포함하지 않는다.

- [x] 장애 무효화·시간 초과·전투 참가 범위 정책 승인.
- [x] 전투·참가자·선택·이벤트·명령 영수증·소비/보상 원장과 마이그레이션.
- [x] 초대 수락 원자적 전투 생성과 중복 활성 전투 방지.
- [x] 영속 시드 기반 HGSS 양측 턴 판정과 자원 잠금.
- [x] 실제 HP·PP 및 소비 저장, 커밋 불확실성 조회, 실패 감사·보상 재처리.
- [x] 활성 전투 조회·이벤트 커서·명령 API와 OpenAPI.
- [x] macOS 전투 화면 연결·재접속·세션 갱신 및 상태 복구.
- [x] 장애 주입·동시성·DB 상태 재구성·중복 보상 테스트.
- [x] 도메인·아키텍처·운영·Obsidian 문서 갱신.
- [x] API lint/test, 계약 검사, macOS 테스트, diff 검토 및 검증 결과 기록.
