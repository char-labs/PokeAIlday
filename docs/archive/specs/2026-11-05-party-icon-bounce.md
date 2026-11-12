> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 포켓몬 목록 아이콘 점프

Status: Verified — 사용자의 인게임처럼 점프하도록 수정 요청에 따른다.

선택된 건강한 포켓몬 아이콘만 원작처럼 논리 y=-3/+1 픽셀을 오간다.
카드 배경·볼·이름·HP는 움직이지 않는다. 비선택, HP 0, 상태 이상,
macOS 동작 줄이기에서는 기준 위치로 돌아간다. 화면에서 제거되면 갱신도 종료한다.
이번 변경은 기존 정적 아이콘의 위치 애니메이션이며 원본 2프레임 포즈 교체는 포함하지 않는다.
주기는 현재 앱에서 건강할 때 0.4초, HP 50% 이하는 0.6초, 20% 이하는 0.8초로 둔다.
원본 위치 규칙: pret/pokeheartgold src/party_menu_sprites.c sub_0207F178.

검증: 시간별 위치 및 정지 조건 테스트, 실제 앱에서 서로 다른 시점의 아이콘 이동 확인,
PetPresentation 테스트, Release 빌드. docs/design/hgss-interface.md에 반영한다.

검증 완료: PetPresentation 58개 통과, Release 빌드·서명·DMG 체크섬 검증 통과.
실제 설치 앱에서 연속 두 스크린샷으로 선택한 이상해씨의 상/하 위치가 바뀌고
볼·이름·HP가 고정된 것을 확인했다.
