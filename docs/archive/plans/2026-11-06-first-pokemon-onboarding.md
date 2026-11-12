> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 첫 포켓몬 P1 구현

Spec: [온보딩과 연결 상태](../specs/2026-11-06-first-pokemon-onboarding.md)

- [x] 복원 확인과 새 게임 생성 게이트 분리.
- [x] 획득 안내 대상 보존·완료 및 연결 안내.
- [x] typed 연결 상태와 현재 화면 오류/재시도.
- [x] 확인창 키보드 포커스와 접근성 레이블.
- [x] 상태·화면 테스트 및 앱 빌드.
- [x] 문서 및 검증 한계 갱신.

`make macos-test` 168개 통과 후 마지막 UI 변경에 PetPresentation 76개를 재실행했다. 실제 앱·OAuth·VoiceOver 실사용 검증은 하지 않았다. 세부 로그와 검증 범위는 스펙에 기록했다. 커밋·푸시는 별도 요청 전까지 수행하지 않는다.
