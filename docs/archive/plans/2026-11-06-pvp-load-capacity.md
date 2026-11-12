> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/pvp.md](../../domain/battle/pvp.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# PvP 용량 검증 체크리스트

[요구사항](../specs/2026-11-06-pvp-load-capacity.md)

- [x] 연결 풀 병목 재현·점유 경로 증거 확보.
- [x] 최소 수정과 실패→성공 회귀 검증.
- [x] 50/100/150/200/300명 단계별 지연·오류·진행 기록.
- [x] 기존 PvP/이벤트 통합 테스트와 API lint.
- [x] Oracle 접근 정보 요청 후 사용자가 로컬 우선 검증을 선택. Oracle 실측 미검증 명시.
- [x] 현재 지식 문서/운영 결과/제약 갱신.

결과: [수정 후 로컬 용량 검증](../../operations/load-tests/2026-11-06-pvp-capacity-after-fix.md). 1,000명은 지연 기준 미달이며 Oracle 최대 수용량은 확정하지 않았다.

## 후속 승인: 자원 제한 모의 시험

- [x] ARM64 컨테이너와 호스트 발생기 분리, cpuset/메모리/swap 실제 제한 확인.
- [x] 합성 fixture를 측정 전에 생성하고 준비 JVM 종료, 소규모 실제 HTTP/턴 진행 검증.
- [x] 50/100/150/200/300명 단계별 시험 및 자원 지표 수집.
- [x] 결과에 따른 경계/지속 시험, 문서/원시 집계 보관 및 기본 테스트의 opt-in 확인.

결과: [자원 제한 시험과 120초 경계 재시험](../../operations/load-tests/2026-11-06-arm-2cpu-12g.md). 100명은 보수적 계획 구간이며 150명은 실행별 편차가 있다. [개선 spec](../../specs/2026-11-06-pvp-performance-improvements.md)은 후속 검토용 Draft로 작성했다.
