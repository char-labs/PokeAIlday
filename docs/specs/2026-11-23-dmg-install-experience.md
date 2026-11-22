# macOS DMG 설치 화면과 첫 실행

상태: Implemented. 사용자가 2026-11-23에 기존 DMG의 드래그 안내와 더블클릭 시 설치 안내를 적용해 달라고 요청했다.

- Finder 창의 왼쪽에 PokeAIlday, 오른쪽에 응용 프로그램 폴더 바로가기를 배치한다. PokeAIlday의 크림색과 녹색, 픽셀 화살표를 사용하고 한·영으로 드래그할 곳을 안내한다.
- 읽기 전용 설치 이미지에서 앱을 열면 게임을 시작하기 전에 설치를 안내한다. 사용자가 선택하면 신뢰할 수 있는 설치본을 열거나 쓰기 가능한 응용 프로그램 폴더에 복사한 뒤 연다. 같은 경로에 있는 파일이나 앱은 덮어쓰지 않는다. 설치 단계를 그만두고 Finder로 돌아갈 수 있다.
- 기존 서명·공증 및 업데이트 절차를 유지한다. Finder 자동화 권한 없이 패키징하고 첫 실행 복사에서 macOS 격리 속성을 유지한다.
- 확인 항목은 실제 마운트한 Finder 창의 배경과 아이콘 위치, 대상 폴더 충돌 및 설치본 선택, DMG에서 더블클릭할 때의 첫 실행 안내다.

참고: [VLC 설치 화면](https://docs.videolan.me/vlc-user/desktop/3.0/en/gettingstarted/setup/macos.html), [Firefox DMG 첫 실행](https://firefox-source-docs.mozilla.org/toolkit/mozapps/dmgInstallHelper/docs/dmgInstallHelper.html).

검증 기록은 [DMG 설치 및 버전 교체 QA](../qa/2026-11-23-macos-install-upgrade.md)에 남긴다.
