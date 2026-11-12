> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 다기기 활동 구현 체크리스트

기준: [승인 스펙](../../specs/2026-11-05-multi-device-activity-design.md).

- [x] 서버 원장·활동 수신·서버 성장 계산·조우 회차·활성화/PUT 보호
- [x] 로컬 원본 식별·범위 관측·영속 큐·재시작/중복 테스트
- [x] 앱 활동 전송·최신 상태 반영·기존 UI 안내 통합
- [x] 배틀 권한·이어받기·명령 경합 및 알림 claim
- [x] PostgreSQL 부하·정합성·동시성 테스트와 결과 기록
- [x] macOS 전체 테스트·빌드, API 전체 테스트·lint, 문서 최신화

검증 증거: [최종 실행 결과](../../operations/2026-11-05-multi-device-validation.md). HTTP/네트워크·실제 두 Mac 수동 검증 및 배포는 이번 자동화 검사에 포함하지 않는다.

파일 소유권을 나눠 병렬 작업 후 주 에이전트가 API 계약·상태 전이·데이터 경계를 통합 검토한다. 기존 진행 중 조우/UI 수정은 보존하며 커밋·푸시·배포는 이번 요청 범위에 포함하지 않는다.
