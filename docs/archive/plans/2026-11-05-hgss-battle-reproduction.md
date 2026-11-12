> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS 배틀 재현 구현

기준: [승인 스펙](../../specs/2026-11-05-hgss-battle-reproduction.md).

- [x] 공식 설명서·원작 코드·공개 이미지 웹 조사와 좌표/차이 문서화.
- [x] 고정 리비전 HGSS 151종 정면/뒷면 및 공개 프레임 리소스·출처·검증.
- [x] 상단 전장·아군/상대 상태창·EXP·대사 및 모션 개선.
- [x] 하단 명령·타입별 기술 슬롯·키보드·두 화면 셸/정수 배율 생산 연결.
- [x] offscreen PNG/GIF 및 타임라인/배치 회귀 테스트.
- [x] 시각 검토 최대 2회, macOS 전체 테스트·앱 빌드·문서/리소스 검사.
- [x] 후속 요청: 기술명 467개 한국어 표시 공통화, 실제 HGSS 종/레벨 학습 목록으로 연출 fixture 검증. macOS 112개 테스트·앱 빌드 통과.

파일 소유권을 나눠 진행하고 주 에이전트가 생산 경로와 API를 통합한다. PvP 서버 구현·ROM 추출·앱 실행·배포·커밋·푸시는 포함하지 않는다.
