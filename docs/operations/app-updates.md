# macOS 앱 업데이트 운영

승인 기준: [업데이트 설계](../specs/2026-11-05-app-update-design.md).

## 현재 구현과 배포 경계

`distribution`은 CLOSED Spring Modulith 모듈이다. `app_releases`와 `app_update_policies`는 audit/soft-delete/version 컬럼을 보유한다. 조회는 jOOQ, 저장은 JpaRepository와 더티 체킹을 사용한다. 관리용 공개 쓰기 API는 제공하지 않는다. 릴리스 등록/정책 변경은 내부 `ReleasePublishingService`를 통해 검증해야 한다.

서버의 공개 `GET /v1/app-updates/check`는 숫자 build, OS, 아키텍처와 게시 시점을 비교한다. 최소 지원 build 미만만 필수 업데이트이며 나머지는 선택 업데이트다. 적용할 수 있는 빌드가 없고 최소 버전을 충족하지 못하면 `osUnsupported`로 게임 변경을 차단한다. 로그인, 조회 및 업데이트 확인은 계속 가능하다. 서버 정책은 기본 비활성 상태이며 실제 다운로드 URL을 미리 등록하지 않는다.

v0.1.0에는 앱 안 업데이트 확인이 없다. v0.1.1~v0.1.7(build 8)에는 웹 정적 피드 확인 코드가 있지만 로컬 전용 모드에서 연결되지 않아 실제로는 확인하지 않는다(이 버전 사용자는 DMG로 덮어써야 한다). 연결한 뒤의 빌드는 웹 정적 피드 `apps/web/public/releases/latest.json`(`version`, `build`, 언어별 `downloadPage`·`notes`)을 확인하고, artifact가 없으면 다운로드 페이지 열기만 안내한다. 배포 빌드는 `POKEAILDAY_UPDATES_ENABLED=YES`이고, 피드에 `artifact`(`url`, `bytes`, `sha256`, `edSignature`)가 있으면 Sparkle로 앱 안에서 설치한다([spec](../specs/2026-11-15-sparkle-static-updates.md)). 운영 서버는 없으며 API 주소는 자리표시자다. 피드는 HTTPS, 숫자 버전, 양수 build, 피드와 같은 호스트의 다운로드 페이지, 500자 이하 노트일 때만 쓴다.

정적 피드 릴리스 순서: 시작 전에 `python3 scripts/release-preflight.py`로 자산 고정·복원 파일, 업데이트 설정, 새 버전 안내 문구·라운지 TV 뉴스와 영어 번역, 공증 키체인 프로필을 확인한다. 프로필은 키체인 확인 창을 띄울 수 있는 Terminal.app에서 `xcrun notarytool store-credentials`로 저장한다(원격 셸에서는 먼저 `security unlock-keychain`). ① `MARKETING_VERSION`과 `CURRENT_PROJECT_VERSION`을 올려 로컬에서 서명·공증된 DMG를 만든다. ② `sign_update <dmg>`로 EdDSA 서명과 길이를 얻고 `shasum -a 256`으로 SHA를 구한다. ③ `apps/web/public/releases/appcast.xml`에 항목(`sparkle:version`=build, enclosure url·length·`sparkle:edSignature`, `pokeailday:sha256`)을 쓰고 `sign_update appcast.xml`로 feed에 서명한 뒤 `sign_update --verify appcast.xml`로 확인한다. 서명 뒤에는 XML을 바꾸지 않는다. ④ 아래의 설치·업데이트 검증이 통과하면 DMG와 `.sha256`을 공개 다운로드 저장소(`char-yb/PokeAIlday-downloads`)에 올린다. 본 저장소에도 빌드 커밋에 `vX.Y.Z` 태그를 붙여 푸시하고, 같은 파일을 첨부한 `PokeAIlday vX.Y.Z` 릴리스를 만든다. 공개 DMG를 다시 받아 SHA-256과 크기가 같은지 확인한다. 보고 전에 원격에서 태그가 빌드 커밋을 가리키는지(`git ls-remote --tags origin vX.Y.Z`), 본 저장소 `PokeAIlday vX.Y.Z`가 Latest이고 DMG·`.sha256`이 첨부됐는지(`gh release view vX.Y.Z`) 확인한다. 둘 중 하나라도 없으면 배포가 끝나지 않은 것이다. 보고에는 두 저장소의 릴리스 링크와 태그가 가리키는 커밋을 적는다. 웹의 DMG 링크와 `latest.json`의 version·build·notes·artifact를 같은 값으로 올려 main에 푸시하고 `make web-deploy`로 배포한다(푸시만으로는 배포되지 않는다). `make web-deploy`는 이 Mac에서 빌드하므로 셸이나 `apps/web/.env*`의 `POKEAILDAY_DMG_URL`이 다운로드 버튼 주소를 덮어쓸 수 있다. 그래서 빌드한 페이지의 DMG 주소가 `landing-page.tsx`의 주소와 다르면 배포하지 않고 멈춘다(2026-12-04 로컬 `.env.production`이 버튼을 v0.1.0으로 바꿔 28.7시간 동안 새 사용자가 v0.1.0을 받았다). 피드를 DMG보다 먼저 올리지 않는다. `appcast.xml`이 바뀌면 `make web-deploy`는 새 appcast를 기존 `latest.json`과 함께 먼저 배포하고, 두 도메인이 새 appcast를 제공한 뒤에 새 `latest.json`을 배포한다. 앱은 `latest.json`이 새 build를 알려야 Sparkle을 시작하므로, appcast에 아직 없는 build로 업데이트를 시작하지 않는다(v0.3.1 배포 직후 "확인" 단계 실패 3건, 2026-12-02). 새 appcast가 10분 안에 보이지 않으면 `latest.json`을 올리지 않고 멈추므로 다시 실행한다. 업데이트 후 한 번 보여 주는 "새로워진 점" 안내는 서버 없이 동작한다. 릴리스에서 `MARKETING_VERSION`을 올릴 때 `AppVersionNotice.notes(for:)`에 해당 버전 문구와 영어 번역을 추가한다. 같은 버전의 라운지 TV 뉴스도 `AppVersionNotice.newsByVersion`에 영어 번역과 함께 추가한다. 넣지 않으면 TV가 이전 버전 뉴스를 계속 보여 주고, `release-preflight.py`가 실패한다. [버전 안내 spec](../specs/2026-11-13-app-version-notice.md).

2026-12-28에 저장소들을 `char-labs`에서 `char-yb`로 옮겼다. 1.0.0 피드는 서명돼 있어 이전 주소(`char-labs/PokeAIlday-downloads`)를 그대로 두며, 다운로드는 GitHub 리디렉션으로 이어진다. `char-labs`에 `PokeAIlday-downloads`를 다시 만들면 리디렉션이 영구히 사라져 업데이트가 끊긴다. 다음 버전의 피드부터 `char-yb` 주소를 쓴다.

앱은 시작/펫 패널 열기/수동 확인/서버 426 응답 시 정책을 확인하고, 켜져 있는 동안에는 지난 정상 확인에서 6시간이 지나면 다시 확인한다(15분마다 점검). 자동 확인에서 새 빌드를 처음 찾으면 알림이 이미 허용된 경우에만 macOS 알림을 빌드당 한 번 보낸다. **나중에**를 누른 선택 빌드, 수동 확인, 게임 패널이 열려 있을 때는 보내지 않고, 누르면 패널에 업데이트 안내를 연다([spec](../specs/2026-12-18-update-available-notification.md)). 정상 확인은 15분 캐시하고 실패에는 제한된 재시도 대기 시간을 적용한다. 필수 정책은 로컬에 보관하여 네트워크 실패로 해제되지 않는다. 선택 업데이트는 나중에 진행할 수 있다. 다운로드 바는 실제 수신 바이트로 표시하고 길이를 모르면 불확정 상태를 표시한다. 다운로드는 취소할 수 있으나 설치 준비 이후에는 취소하지 않는다. 내려받기·다운로드 검증·설치 파일 준비 중에는 기다림 안내를 보이고 **나중에**·**닫기**를 보이지 않는다. 같은 단계가 60초 동안 바뀌지 않으면 **나중에**를 다시 보이고, 누르면 업데이트를 취소한다([spec](../specs/2026-12-15-update-later-after-stall.md)).

로컬 **설정**과 온라인 **계정**의 **업데이트 확인**은 캐시 대기 시간을 건너뛰고, 앞서 닫은 선택 업데이트의 결과도 표시한다. 선택 업데이트에서 **나중에**를 누른 빌드는 앱을 다시 실행해도 자동으로 다시 띄우지 않고, 더 새 빌드가 나오면 한 번 다시 보인다([spec](../specs/2026-12-04-update-later-once-per-build.md)).

## 앱 업데이트 문구 작성 기준

앱의 **새로워진 점**과 업데이트 화면에 쓰이는 `latest.json`의 `notes`에 이 기준을 적용한다. 같은 커밋에서 `apps/web/src/app/updates.json` 맨 앞에 새 버전(`version`, KST `date`, `notes`)을 넣는다. 빠지면 웹 빌드가 실패한다. 0.4.0부터 웹의 `notes`는 앱 안 문구를 그대로 옮기지 않고, 공개 GitHub 릴리스 설명의 "달라진 점"처럼 그 버전에서 실제로 바뀐 것만 적는다(2026-12-20 사용자 결정). 앱의 **새로워진 점**·라운지 TV에 넣지 않는 변경도 GitHub 릴리스와 웹에는 적는다. 공개 GitHub 릴리스 설명은 기존 작성 기준을 따른다.

- 사용자가 직접 볼 수 있는 변화나 개선을 한 항목에 짧은 문장 하나로 적는다. 중요한 변화 1~3개를 기본으로 하고, 내부 작업만 있는 릴리스는 사용자에게 해당하는 결과를 한 줄로 요약한다.
- 알고리즘, 통신 프로토콜과 메시지 형식, 데이터 구조, 정산 방식, 디버깅 정보는 커밋·명세·QA 기록에 남긴다.
- 호환 조건이나 사용자가 취해야 하는 조치가 있으면 필요한 문장만 적는다. 예를 들어 “근처 교환 화면을 개선했어요. 교환하려면 두 Mac 모두 업데이트해 주세요.”
- 라운지 TV 뉴스(`AppVersionNotice.newsByVersion`)는 같은 버전의 변화를 포켓몬 세계 소식처럼 전한다. 말투는 원작 포켓기어 라디오 방송(`msg_0412`~`msg_0420`: 포켓몬 토크, 그 마을 이 사람, 포켓몬 탐험대)을 따른다: 첫 쪽은 프로그램 이름을 구호처럼 외치고("관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다!"), 진행자가 듣는 사람에게 직접 말을 걸며 감탄문·되묻는 말·"짜잔!"으로 소식을 전하고, 마지막 쪽은 "다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다!"로 닫는다. 장소·인물은 원작 이름(갈색시티, 마티스)으로 부른다. 숫자와 앱 용어(업데이트, Mac, 버튼, 패널)는 쓰지 않으며, 한 쪽은 두 줄 이내다([명세](../specs/2026-12-01-lounge-interactions-and-news.md)).
- 게시 전에 앱의 **새로워진 점**과 피드의 `notes`를 한·영으로 비교한다. 같은 버전에 대해 사용자에게 보이는 변화와 필요한 조치가 일치하는지 확인한다.

## macOS 릴리스 설치·업데이트 검증

Release DMG를 만들 때와 마운트한 후보 앱을 검증할 때 `--verify-battle-catalogs`로 번들 속 전투 JSON 8개를 게임과 같은 로더로 읽는다. 검증은 앱 창이나 세이브를 열기 전에 끝난다. 필수 파일·형식, 배지별 출현표, 종 참조 또는 성장표 길이에 오류가 있으면 배포 검증에 실패한다.

이전 공개 릴리스 DMG와 해당 시점의 `latest.json`, 릴리스 후보 DMG와 배포 예정인 `latest.json`·서명된 `appcast.xml`을 준비한다. 공개 링크나 피드를 교체하기 전에 실행한다.

```sh
make macos-release-verify \
  PREVIOUS_DMG=/path/to/previous.dmg PREVIOUS_MANIFEST=/path/to/previous-latest.json \
  CANDIDATE_DMG=/path/to/candidate.dmg CANDIDATE_MANIFEST=/path/to/candidate-latest.json \
  CANDIDATE_APPCAST=/path/to/candidate-appcast.xml STYLED_DMG=1
```

이 명령은 빌드 순서, DMG 크기와 SHA-256, Developer ID 서명과 공증 티켓, 이전 앱의 서명 요구 사항, Sparkle 공개 키와 EdDSA 서명, 두 피드의 일치 여부를 검증한다. 두 DMG는 읽기 전용으로 마운트하며 임시 경로에서만 배치·교체한다. `STYLED_DMG=1`은 새 설치 디자인이 들어간 후보에 적용한다. 이 결과로 Sparkle 앱 내 설치 및 게임 진행 복구를 확인했다고 간주하지 않는다.

실제 macOS에서 별도 테스트 계정 또는 격리 프로필과 설치 폴더를 사용한다. 자동 재실행에서도 같은 격리가 유지되는지 확인하고, 실제 사용자 저장에는 손대지 않는다.

| 경로                    | 통과 기준                                                                                                                                                                                                  |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 처음 설치               | DMG를 열면 드래그 안내, 앱, 응용 프로그램 바로가기가 보인다. 복사한 앱을 열고 새 모험을 저장할 수 있다. DMG 안의 앱을 열면 설치 안내가 뜨며, 사용자가 선택하면 설치본을 열고 취소하면 Finder로 돌아간다.   |
| Finder에서 이전 앱 교체 | 이전 버전에서 트레이너와 포켓몬을 저장하고 종료한다. 새 DMG로 교체해 실행하면 후보 build가 뜨고 같은 트레이너·포켓몬·저장이 복구된다.                                                                      |
| Sparkle 앱 내 업데이트  | 이전 버전이 서명 검증을 유지하는 검증용 HTTPS 피드에서 후보를 발견한다. 업데이트 버튼을 눌러 다운로드, 설치, 자동 재실행을 확인한다. 동일 설치 경로의 build가 후보로 바뀌고 기존 저장을 열 수 있어야 한다. |
| 실패와 복구             | 취소, 서명 또는 피드 불일치, 경로 충돌, 저장 실패를 격리 환경이나 자동 테스트로 확인한다. 실패 후 이전 앱과 저장을 열 수 있고, 원인이 표시되며 다시 시도할 수 있어야 한다.                                 |

이전·후보 버전과 build, 서명된 DMG SHA-256, 설치 경로, 재실행·저장 확인, 실패 경로의 테스트 결과를 릴리스 QA 기록에 남긴다. 실패하거나 직접 검증하지 못한 필수 경로가 있으면 공개 배포를 보류한다.

## 빌드 설정

v0.1.7부터 `apps/macos/Projects/App/Project.swift`에 아래 값을 둔다(피드 `https://pokeailday.com/releases/appcast.xml`, 호스트 `github.com`). v0.1.14 이하 빌드는 `https://pokeailday.vercel.app/releases/`의 `appcast.xml`·`latest.json`을 읽으므로, 두 도메인 모두 같은 파일을 리디렉션 없이 계속 제공한다. `latest.json`의 `downloadPage`는 예전 빌드를 위해 vercel.app 주소로 두고(예전 빌드는 피드와 다른 호스트면 피드 전체를 거부한다), 새 빌드는 그 경로를 피드와 같은 호스트에서 연다. vercel.app의 페이지와 `/releases/`는 리디렉션 없이 그대로 제공한다.

### pokeailday.com이 막힌 사용자

일부 회사·학교 네트워크는 `pokeailday.com`을 막고 `pokeailday.vercel.app`은 연다([스펙](../specs/2026-11-24-update-feed-fallback-host.md)). 다음 버전부터 앱은 `.com`의 `latest.json`이 실패하거나(연결 실패, 200이 아닌 응답, 피드가 아닌 응답) 차단 안내 페이지가 오면 같은 경로를 `PokeAIldayUpdateFallbackHost`(`pokeailday.vercel.app`)에서 한 번 더 읽는다. 거기서 받으면 다운로드 페이지와 Sparkle `appcast.xml`도 그 주소에서 연다. 그래서 두 도메인의 `/releases/`는 항상 같은 파일이어야 한다(`make web-deploy`가 비교한다).

v0.2.9 이하 빌드는 `.com`만 읽어 앱 안에서 새 버전을 알 수 없다. 이런 사용자에게는 한 번만 직접 설치하도록 안내한다.

> pokeailday.com이 열리지 않는 네트워크라면 https://github.com/char-yb/PokeAIlday-downloads/releases/latest 또는 https://pokeailday.vercel.app/#download 에서 최신 DMG를 받아 설치해 주세요. 기존 모험은 그대로 이어집니다. 이 버전부터는 pokeailday.com이 막혀 있어도 앱 안에서 업데이트 알림을 받을 수 있습니다.

| 설정 | 값 |
| --- | --- |
| `CURRENT_PROJECT_VERSION` | 단조 증가하는 양의 정수 build |
| `MARKETING_VERSION` | 사용자에게 보이는 버전 |
| `POKEAILDAY_UPDATES_ENABLED` | 서명 검증과 배포 점검 후 YES. Debug 구성은 NO이고, Debug 빌드는 업데이트를 확인하지 않고 항상 최신으로 본다(2026-11-28, 설치판 옆에서 도는 별도 앱이라 업데이트하면 릴리스 앱으로 바뀐다) |
| `POKEAILDAY_UPDATE_FEED_URL` | 고정 HTTPS appcast URL |
| `POKEAILDAY_UPDATE_PUBLIC_KEY` | Sparkle Ed25519 공개키, base64 32 bytes |
| `POKEAILDAY_UPDATE_ARTIFACT_HOSTS` | 허용 아카이브 호스트 목록 |

서버의 `pokeailday.distribution.allowed-artifact-hosts`에도 동일한 허용 호스트를 설정한다. 개인키는 저장소, DB 또는 앱에 넣지 않는다. 현재 개인키는 릴리스하는 Mac의 로그인 키체인(Sparkle 기본 계정)에만 있다. 키를 잃으면 기존 앱은 앱 안 업데이트를 받을 수 없으므로 안전한 곳에 백업(`generate_keys -x`)한다. 시스템 프로파일링과 자동 설치/자동 확인은 비활성이다.

## 릴리스 순서

1. 자동 업데이트에 사용할 배포 앱과 아카이브를 준비한다.
2. 고정된 Sparkle 2.10.1 SDK의 `generate_appcast`로 아카이브와 enclosure 서명을 만든다. `SURequireSignedFeed=YES`, `SUVerifyUpdateBeforeExtraction=YES`를 유지한다.
3. 아카이브 SHA-256을 계산하고 해당 item에 `pokeailday:sha256` 확장 요소를 넣는다. namespace는 `https://pokeailday.app/xml-namespaces/app-update`를 사용한다. 값은 소문자 hex 64자다. 앱은 이 signed-feed 메타데이터와 API SHA 값을 비교하고, 실제 파일의 진위는 Sparkle의 EdDSA 검증에 위임한다. 독립적인 다운로드 SHA 재계산 기능을 구현했다고 간주하지 않는다.
4. XML을 수정한 뒤 `generate_appcast`를 다시 실행해 feed 서명을 갱신한다. SDK 공식 도움말도 수동 수정 후 재실행을 요구한다. 최종 feed에 확장 요소가 유지되고 서명이 유효한지 확인한다. 서명 이후 XML을 변경하지 않는다.
5. 최종 enclosure의 URL, build, 길이, EdDSA 서명, SHA 값과 동일한 릴리스를 내부 등록 서비스로 게시한다. 별도 운영자 import CLI는 아직 제공하지 않는다. 정책 enforcement는 계속 끈다.
6. 업데이터 포함 기준 버전을 먼저 배포한다. 이전 버전에는 업데이터 자체가 없을 수 있으므로 바로 강제 정책을 켜지 않는다.
7. 서명된 이전 버전에서 다운로드, 서명 실패, 취소, 설치, 재실행, 세이브/Keychain/활동 큐 보존을 실제 검증한다. 이후 게시/필수 최소 build 활성화는 별도 승인으로 진행한다.

Release `build-dmg.sh`는 DMG 옆에 같은 빌드의 `PokeAIlday.app.dSYM`(공개 미리보기는 `PokeAIlday-public-preview.app.dSYM`)을 남긴다. 공개 저장소·다운로드에는 올리지 않고, 배포 Mac의 `~/Library/Application Support/PokeAIlday-release/dSYMs/vX.Y.Z-<build>/`에 릴리스마다 보관한다(다음 빌드가 DMG 옆 dSYM을 덮어쓴다). 보관 뒤 `dwarfdump --uuid`가 DMG 안 앱의 실행 파일과 같은지 확인한다. Mixpanel `app_crashed`의 `appBinaryUUID`가 `dwarfdump --uuid`와 같은 dSYM을 골라 `atos -arch arm64 -o <dSYM>/Contents/Resources/DWARF/PokeAIlday -l 0x100000000 <0x100000000 + appFrames 값>`으로 줄을 찾는다([크래시 진단 명세](../specs/2026-12-04-crash-diagnostics.md)).

`build-dmg.sh`는 DMG에 넣는 Release 앱에서 로컬·디버그·Swift 심볼을 제거하고, 세이브 키 조립 코드의 이름이 남아 있으면 빌드를 중단한다. UUID와 코드 오프셋은 그대로라서 위 dSYM으로 계속 해석할 수 있다. 이 처리는 역공학을 어렵게 할 뿐이다. Swift 타입 메타데이터, 앱 안의 그림·JSON, 앱에 들어 있는 세이브 키는 여전히 추출할 수 있으므로 앱에 서버 비밀값을 넣지 않는다.

최소 버전을 올릴 때 호환 가능한 published 릴리스가 필요하다. 문제가 생기면 enforcement를 끄고 더 큰 policyVersion으로 복구한다. 이미 배포한 build 번호를 재사용하지 않는다.

## 보존과 실패 처리

설치 전 신규 변경을 멈추고 진행 중 요청을 최대 10초 기다린다. 활동 outbox를 원자 파일 저장하고 기존 세이브를 동기 저장한다. 준비 실패 시 설치를 중단하고 앱 처리를 복구한다. Keychain 로그인 및 pending command receipt 저장 위치는 바꾸지 않는다. 관찰되지 않은 토큰은 재시작 후 기존 누적 커서로 재수집한다. 이 절차는 저장 API 이상의 전원 장애 내구성을 보장하지 않는다.

DMG 창에는 PokeAIlday 아이콘, 응용 프로그램 바로가기, 한·영 드래그 안내가 표시된다. 읽기 전용 설치 이미지에서 앱을 직접 열면 앱을 시작하기 전에 응용 프로그램으로 복사하거나 이미 설치된 앱을 열 수 있다. 첫 설치는 사용자가 선택한 뒤 진행하며 기존 경로를 덮어쓰지 않는다. [설치 화면 명세](../specs/2026-11-23-dmg-install-experience.md).

Sparkle은 읽기 전용 볼륨(마운트된 DMG, 격리된 채 옮기지 않아 임시 경로에서 실행되는 사본)에 있는 앱을 교체하지 않는다. 이 경우 **업데이트**를 누르면 위와 같은 저장 절차 뒤에 실행 중인 번들을 `/Applications`(쓸 수 없으면 `~/Applications`)로 복사하고, 격리 속성을 지운 사본이 실행 중인 앱과 같은 서명인지 확인한 다음 그 사본을 실행하고 종료한다. 사본은 첫 업데이트 확인에서 같은 빌드의 Sparkle 설치를 한 번 이어서 시작한다. 같은 번들 ID이면서 더 새롭지 않은 앱만 교체하며, 실패하면 실행 중인 앱과 대상 폴더를 그대로 둔다. DMG에는 끌어 놓기용 `Applications` 바로가기가 들어간다. [명세](../specs/2026-11-16-app-update-location.md).

읽기 전용 사본에서 업데이트를 확인할 때 `/Applications`와 `~/Applications`의 앱 중, 제공되는 버전과 최소 지원 build 이상이고 번들 ID와 지정 서명이 일치하는 가장 높은 build를 찾으면 **설치된 앱 열기**를 표시한다. 버튼을 누르면 저장을 마친 뒤 해당 앱을 다시 검증하고, 현재 프로세스가 종료된 뒤 연다. 복사 중 새 버전이 설치되어 충돌한 경우에도 같은 화면으로 돌아간다. 이전 버전의 충돌 안내에는 다운로드 페이지의 한·영 복구 방법을 적용한다.

앱이 쓰기 가능한 위치(응용 프로그램 등)에서 시작하면 같은 번들 ID의 앱이 들어 있는 읽기 전용 볼륨을 모두 꺼낸다. Finder로 끌어 옮긴 뒤 연 경우, DMG에서 열어 옮긴 뒤 다시 실행된 경우, 업데이트 뒤 다시 실행된 경우가 모두 같다. 이전 설치에서 남은 PokeAIlday DMG도 함께 꺼내므로 Finder 사이드바에 설치 이미지가 쌓이지 않는다. 사용 중인 볼륨은 그대로 두고, 세이브는 볼륨에 두지 않으므로 영향을 받지 않는다. macOS 버전과 관계없이 같다.

실제 앱을 실행하거나 교체하지 않는 자동 검증과, 서명된 실제 앱 교체 검증은 별개다. 후자는 배포 활성화 전에 반드시 수행해야 한다.

참고: [Sparkle 배포 문서](https://sparkle-project.org/documentation/publishing/), [프로그램 설정](https://sparkle-project.org/documentation/programmatic-setup/).

macOS 운영 분석 토큰은 각 배포 작업 공간의 Git 제외 파일 `build/analytics.xcconfig`에 `POKEAILDAY_MIXPANEL_TOKEN_RELEASE`로 주입한다. 로컬 파일이 없으면 DMG 스크립트는 배포 Mac의 `~/Library/Application Support/PokeAIlday-release/analytics.xcconfig`를 사용한다. DMG 빌드와 릴리스 쌍 검증은 후보 앱의 실제 Info.plist를 운영 프로젝트 지문과 대조한다. 프로젝트 교체 시 설정과 `scripts/release_analytics.py`의 지문을 함께 갱신한다. 업데이트를 실행한 기존 사용자도 같은 가명 ID로 Mixpanel Users에 등록된다.

GitHub 프로필 펫의 GitHub App Client ID도 Git에 올리지 않는다. 배포 Mac은 `build/analytics.xcconfig`(없으면 `~/Library/Application Support/PokeAIlday-release/analytics.xcconfig`)에 `POKEAILDAY_GITHUB_APP_CLIENT_ID`를 둔다. `build/owner-build.xcconfig`에는 두지 않는다. DMG를 만들 때마다 `local-save-key.swift`가 이 파일을 새로 써서 값이 지워진다(2026-12-22). 비어 있으면 `scripts/release-preflight.py`와 `build-dmg.sh`가 실패한다.
