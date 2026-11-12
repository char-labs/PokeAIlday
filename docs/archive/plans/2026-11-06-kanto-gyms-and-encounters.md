> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/kanto-gyms-and-encounters.md](../../domain/battle/kanto-gyms-and-encounters.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 관동 체육관·야생 해금 실행 계획

Spec: [승인 범위](../specs/2026-11-06-kanto-gyms-and-encounters.md)

- [x] Red/Blue 관장 파티와 HGSS 기술 구성의 실제 카탈로그 대조.
- [x] 버전 고정 출현 카탈로그·순수 선택기·151종/배지별 확률 검증.
- [x] 서버 관장전 진행·연속 상대/교대·검증된 배지·위조 차단.
- [x] 기존 명령/영수증/다기기 권한·조우/포획 이력 연결.
- [x] macOS 기존 배지/파티/배틀 화면에 실제 관장전 연결.
- [x] 순수/통합/동시성/정합성·lint/계약·macOS 검증.
- [x] 현재 문서·옵시디언 갱신, 특별 보상 후속 작업 기록.

독립 파일 소유권으로 카탈로그, 체육관 서비스/턴, macOS를 분리하고 주 에이전트가 명령 통합·트랜잭션/계약·검증을 담당한다. 각 Gradle/Xcode 작업은 동시에 하나만 실행한다. 진행 중인 특성 작업은 보존한다. 커밋·푸시는 이번 요청 범위에 없다.

완료: API 전체 196개·macOS 전체 150개 및 최종 앱 빌드, lint/계약/layout/링크/diff 검사 통과. 세부 근거는 스펙 실행 증거를 따른다. 특별 보상은 별도 후속 문서로 보류하며 배포/실제 앱 실행/커밋·푸시는 수행하지 않았다.
