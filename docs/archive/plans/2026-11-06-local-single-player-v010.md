> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# v0.1.0 로컬 싱글플레이 구현

[승인 명세](../specs/2026-11-06-local-single-player-v010.md)

- [x] 별도 저장 파일과 버전·원자적 저장·백업 테스트
- [x] 로컬 실행 경로, 온라인 UI 숨김, 신규 프로필
- [x] 번들 규칙, 활동 성장, 조우, 전투, 관장전
- [x] 상점·회복·학습·진화·백업 UI
- [x] 테스트·빌드·실제 UI 확인, 현재 문서 갱신

온라인 저장과 outbox는 열지 않는다. 새 로컬 기록만 사용하며 공개 배포는 하지 않는다.

검증: 전체 macOS 198개 테스트 및 Release 빌드 통과. 별도 QA 앱에서 구매·백업 복원·야생 조우·공격·도주·관장전 진입과 축소 배틀/순차 대화를 확인했다.
로컬 엔진의 특수 기술/날씨 미지원 범위는 [현재 정책](../../domain/local-single-player.md)에 남겼다. 전체 Kotlin 엔진 동등성은 완료로 표시하지 않는다.
