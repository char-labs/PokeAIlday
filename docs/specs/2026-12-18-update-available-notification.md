# Change spec: 새 버전이 나오면 macOS 알림으로 알려 주기

Status: Implementing (2026-12-18 테스트·Debug 빌드, 실제 앱 확인 남음)
Owner: char-yb
Approval: 2026-12-18 사용자 — "새 릴리즈마다 사용자에게 푸시 알림도 가능한가??", 서버 푸시(APNs)와 로컬 알림을 비교한 뒤 "로컬 알림 방식으로 스펙 써줘", 이 스펙에 "승인"(2026-12-18, 확인 주기 6시간 포함). 이어서 "latest.json이 읽는 시간과 동일하게 업데이트 UI가 발생되면 트리거로 푸시알림이 발생되도록", 질문에 6시간 주기 유지·빌드당 한 번·화면을 보는 중에는 보내지 않기로 답했다.
Current contract: [macOS 앱 업데이트 운영](../operations/app-updates.md), [macOS 조작 — 알림](../guides/macos-controls.md)

## 문제

지금 앱은 실행할 때와 펫 패널을 열 때만 업데이트를 확인하고(정상 확인은 15분 캐시), 새 버전은 게임 패널 안 업데이트 안내로만 보인다. 앱은 로그인 항목으로 며칠씩 켜져 있고 패널을 열지 않는 날도 많아서, 릴리스가 나와도 다음 재실행까지 모르는 사람이 생긴다.

서버가 보내는 푸시(APNs)는 서명·공증된 앱, Apple Developer 푸시 인증서, 기기 토큰을 받는 서버가 필요하다. 지금 DMG는 서명·공증 전이고 앱은 로컬로만 돈다([오프라인 우선](../architecture/server-and-sync.md)). 그래서 앱이 피드를 확인하고 macOS 로컬 알림을 띄운다.

## 변경과 수용 기준

1. **켜져 있는 동안 주기적으로 확인.** 앱이 켜져 있으면 지난 정상 확인에서 6시간이 지날 때마다 자동 확인(`check()`, 강제 아님)을 한 번 한다. 실행·패널 열기·수동 확인·426 응답 때의 확인과 15분 캐시, 실패 재시도 대기는 그대로다. 앱은 15분마다 지난 정상 확인 시각을 살핀다. Mac이 잠자는 동안은 확인하지 않고, 깨어난 뒤 6시간이 지났으면 다음 15분 점검에서 확인한다.
2. **업데이트 안내가 뜨면 알림도 함께, 빌드마다 한 번.** 자동 확인에서 피드(`latest.json`)를 읽은 결과로 패널의 업데이트 안내가 보이게 되면(`state.visible`), 그 순간 같은 빌드로 macOS 알림을 보낸다. 안내가 뜨는 조건(새 빌드, **나중에** 누르지 않은 선택 빌드, 필수 업데이트)을 그대로 따르고, 알림만의 조건을 따로 두지 않는다. 이미 알린 빌드면 보내지 않는다. 알린 빌드 번호 하나를 `UserDefaults`(`app-update-notified-build`)에 남겨, 재실행해도 같은 빌드로 다시 알리지 않는다. 더 새 빌드가 나오면 다시 한 번 알린다.
   - 선택 업데이트에서 **나중에**를 누른 빌드(`app-update-dismissed-build`)는 알리지 않는다.
   - 필수 업데이트도 빌드마다 한 번만 알린다(패널 안 안내는 지금처럼 늘 보인다).
   - 알릴 때 게임 패널이 열려 있으면 패널 안 안내가 보이므로 알림을 보내지 않고 알린 빌드로 남긴다.
   - 수동 **업데이트 확인**은 알림을 보내지 않는다(결과가 이미 화면에 보인다).
3. **문구.** 제목 "새 버전이 나왔어요", 본문 "PokeAIlday {version} 업데이트를 받을 수 있어요. 눌러서 설치해 주세요." 필수 업데이트는 본문 "계속 모험하려면 PokeAIlday {version} 업데이트가 필요해요." 버전 숫자 뒤 조사를 피했다. 영어도 함께 둔다([앱 업데이트 문구 기준](../operations/app-updates.md#앱-업데이트-문구-작성-기준)).
4. **누르면.** 게임 패널을 열고 업데이트 안내(설치/나중에)를 보인다. 그 사이 다른 확인으로 이미 최신이 되었으면 지금 상태를 보인다.
5. **권한.** 이 알림 때문에 권한을 새로 묻지 않는다. 이미 허용한 경우에만 보낸다. 거부·미정이면 보내지 않고 알린 빌드로도 남기지 않아, 나중에 허용하면 다음 자동 확인에서 한 번 알린다. 지금처럼 패널 안 안내는 권한과 상관없이 보인다.

비목표: 서버 푸시(APNs), 업데이트 자동 설치·자동 내려받기, 알림만 따로 끄는 설정(macOS 시스템 설정의 알림으로 끈다), Windows 앱, 웹 업데이트 소식 변경, 새 분석 이벤트.

## 제약과 결정

- 개인정보: 새로 밖으로 나가는 데이터는 없다. 확인은 지금과 같은 피드(`PokeAIldayReleaseFeedURL`, 막히면 대체 호스트)를 읽고, 6시간 주기로 요청 횟수만 늘어난다(한 대당 하루 최대 4번 더).
- 알림 발송은 기존 `GameNotifications`(`SystemGameNotificationTransport`)를 쓴다. 업데이트 알림은 모험(계정)과 상관없으므로 계정 전환·모험 알림 장부와 섞지 않고 고정 식별자 하나로 보내며, 새 알림이 오면 이전 업데이트 알림을 바꿔 놓는다.
- `PokeAIldayUpdatesEnabled`가 꺼진 빌드(Debug·QA 기본)는 지금처럼 확인하지 않으므로 알림도 없다.
- 업데이트 중(내려받기~재실행)에는 알리지 않는다.
- 확인 주기 6시간은 2026-12-18 승인으로 정했다. 더 짧으면 피드 요청이 늘고, 더 길면 늦게 안다.
- 피드 확인이 계속 실패하면(오프라인) 지난 정상 확인이 없으므로 15분마다 다시 시도한다. 실패 재시도 대기(최대 300초)보다 길어 요청이 크게 늘지 않는다.
- 이미 배포된 빌드에는 적용되지 않고, 이 변경이 들어간 빌드부터 그다음 릴리스를 알린다.

## 검증 계획

- AppUpdates: `AppUpdateCoordinatorTests` — 새 빌드를 처음 찾은 자동 확인에서 알림 한 번, 같은 빌드로 재확인·재실행해도 없음, 더 새 빌드에서 다시 한 번, **나중에** 누른 빌드·수동 확인·패널 열림·권한 없음에서는 없음, 권한을 나중에 허용하면 한 번. 6시간 주기와 잠자기 뒤 확인은 시계를 주입해 확인한다.
- App: 알림을 누르면 업데이트 안내가 보이는 경로(`onOpen`).
- 실제 앱: 이전 빌드를 설치하고 로컬 피드로 새 빌드를 올려 배너·클릭·업데이트까지([설치·업데이트 행렬](../operations/app-updates.md)).
- 현재 계약: `docs/operations/app-updates.md`의 확인 시점 문단과 `docs/guides/macos-controls.md`의 알림 문단을 함께 고친다.

## Evidence

- 2026-12-18 조사: 자동 확인은 `PokeAIldayApp.swift`의 실행 시 `updates.check()`와 `PetView.swift`의 패널 열기뿐이고, `AppUpdateCoordinator`는 정상 확인 뒤 900초 동안 다시 확인하지 않는다. Sparkle 자체 자동 확인(`SUEnableAutomaticChecks`)은 꺼져 있다. 업데이트 안내는 패널 안에서만 보이고 macOS 알림은 보내지 않는다.
- 구현(2026-12-18): `AppUpdateCoordinator`에 `announce`·`panelVisible`·`checkIfStale()`·`staleInterval`(6시간)과 시계 주입(`now`)을 더하고, 정상 확인 뒤 강제 아닌 확인에서만 `announceIfNew`가 빌드당 한 번 알린다(`app-update-notified-build`). App은 `PokeAIldayApp`의 15분 타이머로 `checkIfStale()`를 부르고, `TokenUsageStore.announceAppUpdate`가 권한이 이미 허용일 때만 고정 식별자 `app-update`로 보낸다. 알림을 누르면 `PetMenuCommand.openPanelNotification`으로 패널을 열고(펫 메뉴 이벤트로 세지 않음) `check(force: true)`로 지금 상태를 보인다. 같은 날 알림 조건을 따로 계산하던 것을 "강제 아닌 확인 뒤 `state.visible`이면"으로 바꿔 업데이트 안내와 같은 순간에 나가게 했다. 패널 열림은 `PetView`의 `onPanelVisibilityChange`로 받는다. 영어 문구 3개를 `localization-en.json`에 넣었다.
- 테스트(2026-12-18, 트리거 변경 뒤 다시 실행): AppUpdates 스킴 32개 통과 — 새 `aNewBuildIsAnnouncedOnceAcrossRelaunchesAndAgainForANewerBuild`, `noAnnouncementForManualLaterOrOpenPanelChecks`, `aNoticeWithoutPermissionIsTriedAgainOnTheNextCheck`(6시간 경계·권한 뒤 한 번). `GameSyncClientTests/LocalNotificationRuntimeTests` 9개 통과, `PokeAIlday` Debug 빌드 성공(모두 `taskpolicy -b`).
- 보지 못한 것: 실제 앱의 배너·클릭으로 패널 열기·업데이트까지(Debug는 업데이트가 꺼져 있어 설치·업데이트 행렬로 다음 릴리스 때 확인), 알림 클릭 경로의 자동 테스트(시스템 알림 센터 위임이라 없음), `PetPresentation` 전체 스위트, 영어 배너 글자 길이(시스템 배너라 렌더 감사 대상 아님).
