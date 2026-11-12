> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/hgss-moves.md](../../domain/hgss-moves.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS 날씨 실행 체크리스트

Spec: [승인 범위](../specs/2026-11-05-hgss-weather.md)

- [x] 원작 날씨 순서·기간 및 기존 저장/receipt 경계를 확인한다.
- [x] 순수 battle 엔진의 전장 상태·날씨 효과 및 결정적 테스트.
- [x] 불변 카탈로그 다음 버전과 로컬 표시 지원을 갱신한다.
- [x] gamesync 전장 저장/턴 실행/receipt와 API 계약을 연결한다.
- [x] macOS 현재 날씨/이벤트 재생/모션 감소와 회귀 테스트.
- [x] 순수 API 19개·macOS 테스트/앱 빌드·lint/contract/layout·offscreen·현재 지식 문서 갱신.
- [x] Docker 응답 복구 후 `WeatherBattleIntegrationTest` 5개와 최종 전체 API 회귀 테스트 실행: 전체 API 127개, 실패/오류/건너뜀 0. 현재 checkout에서 `make check` 재검증 통과.

작업 분리: 엔진은 battle API/domain/service와 엔진 테스트, 카탈로그는 새 SQL/효과 정책/로컬 정의, UI는 Swift 상태·전장·타임라인을 소유한다. 주 에이전트는 gamesync 저장·통합·계약·문서와 최종 검증을 담당한다. Gradle 및 Xcode는 각각 한 작업만 실행한다. 다른 세션의 앱 업데이트·초대 작업은 보존한다.

후속 검증(2026-11-05): Docker 응답 회복 후 전체 API 테스트가 통과했고 `WeatherBattleIntegrationTest` 5개도 실패 없이 실행되었다. 사용자 커밋/푸시 요청 시 `make check`와 macOS 127개 테스트를 다시 확인했다. 아래 보류 기록은 해당 시점의 역사이며 현재 차단 사항이 아니다.
