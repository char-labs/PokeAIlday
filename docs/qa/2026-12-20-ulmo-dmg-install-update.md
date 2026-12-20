# ULMO DMG 설치·업데이트 실측

- 날짜: 2026-12-20
- 변경: `ee3ccb9c`(DMG 압축 UDZO → ULMO, 스타터 가방 그림 WebP, `private-assets` `744451e`의 무손실 PNG). 릴리스·버전 변경 없이 확인했다.
- 후보: `main`(`ee3ccb9c`)을 build 56으로만 바꿔(`Project.swift`, 커밋하지 않고 되돌림) `build-dmg.sh`로 빌드했다. 0.4.0(56), 32,017,911바이트(0.4.0 공개 DMG는 50,178,151바이트), SHA-256 `cc259d7a67971eacfbcaefd3903db52d9ad371545521f3a2bf9bec6ca0c49846`, `hdiutil imageinfo` 형식 "lzma". Developer ID 서명, 공증 Accepted, DMG 스테이플.
- 배포: `PokeAIlday-downloads`에 임시 사전 릴리스 `qa-ulmo-56`(Latest 아님)을 만들어 DMG와 서명한 검증용 `appcast.xml`·`latest.json`을 올렸다. 확인 뒤 릴리스와 태그를 지웠다. 사용자 피드(`pokeailday.com/releases/*`)는 바꾸지 않았다.

## 결과

| 항목 | 경로 | 결과 |
| --- | --- | --- |
| Sparkle 앱 안 업데이트 | 공개 0.4.0(55) 앱을 격리 폴더·홈(`POKEAILDAY_ANALYTICS_QA=1`)에 두고 피드 주소만 검증용으로 바꿔 Developer ID로 다시 서명. 설정 → **업데이트 확인** → **업데이트** | 통과. 약 57초 뒤 같은 경로가 build 56(Notarized Developer ID)으로 바뀌었다. 번들 안 스타터 그림이 `.webp`다 |
| 세이브 유지 | 0.3.17 → 0.4.0 실측 세이브(스키마 2, 트레이너 "가", 이상해씨 Lv.5, 5,000원)를 넣고 업데이트 뒤 같은 홈으로 다시 열기 | 통과. 메인 메뉴가 열리고, 복호화한 스키마·트레이너·포켓몬 ID·레벨·HP·돈이 업데이트 전과 같다 |
| 첫 설치 | 사전 릴리스에서 받은 DMG에 브라우저 격리 속성을 붙이고 마운트 → `ditto`로 복사 | 통과. 격리 속성이 앱까지 이어졌고 `spctl -a -t exec`가 `accepted`(Notarized Developer ID). 새 격리 홈으로 실행하면 새 모험 화면이 뜨고, 이름을 정하면 스타터 가방 화면이 WebP 그림으로 그려진다 |

- `syspolicy_check distribution`은 DMG 안 앱에 공증 티켓이 스테이플되지 않았다고 한다. 공개 0.4.0 앱도 같다(`build-dmg.sh`는 DMG에만 스테이플한다). Gatekeeper는 온라인 공증 확인으로 허용했다.
- 보지 못한 것: Finder로 열 때의 "인터넷에서 다운로드한 앱" 확인 창(사용자 화면을 막아 실행 파일을 직접 띄웠다), Finder 창의 DMG 배경·아이콘 배치, Intel Mac.
- 실측 중 설치본 설정 도메인(`com.pokeailday.macos`)에 QA 값이 쓰였다. 시작 전 백업으로 되돌리고 새로 생긴 `app-update-notified-build`를 지워 백업과 차이가 없음을 확인했다.
- 처음 빌드에서 공증 키체인 프로필(`pokeailday`)이 없어 공증이 실패했다. 소유자가 프로필을 다시 저장한 뒤 같은 DMG를 공증·스테이플했다.
