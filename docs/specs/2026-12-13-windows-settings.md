# Change spec: Windows 앱 — 설정 화면 다섯 행

Status: Approved
Owner: char-yb
Approval: 2026-12-13 사용자 결정. 라운지 설정을 옮기며 설정 화면 범위를 묻자 "다섯 행 모두"를 골랐고, 이어서 "다섯 행의 기능을 윈도우 전용으로 추가 개발 진행해줘"라고 했다. 업데이트는 "1번과 latest.json으로 업데이트 추적하여 업데이트 할 수 있도록 진행"(현재 버전 표시와 릴리스 페이지 열기, `latest.json`으로 새 버전 확인), 알림은 "트레이 풍선 알림"을 골랐다.
Current contract: [Windows 앱 — macOS 앱 UI 전부 옮기기](2026-12-12-windows-macos-ui-parity.md), [Windows 앱 1차 스펙](2026-12-06-windows-app.md)
Related plan: [Windows macOS UI 이식 체크리스트](../plans/2026-12-12-windows-macos-ui-parity.md)

## Change and acceptance

메인 메뉴의 "설정"은 macOS 로컬 설정 화면(`accountContent`, `LocalSettingsRow`)과 같은 행을 같은 순서로 보인다: 알림, 언어, 라운지, 근처 통신(아래 6, 2026-12-21), 업데이트. 배틀 대기 화면 행은 macOS `c092492d`처럼 없어졌다(아래 3). 방향키는 macOS처럼 행 안의 버튼을 순서대로 지나가고 Enter가 누른다. 클릭도 같다. 선택은 이 PC의 표시 설정(`save.rs` `Display`)에 남고 세이브와 함께 쓴다. 2026-12-20 macOS `d07f9427`을 옮겨 고른 값은 ▶로 표시하지 않는다: 알림과 라운지는 스위치 한 줄(왼쪽 꺼짐·오른쪽 켜짐, Enter로 뒤집고 ←는 끄고 →는 켠다), 언어는 버튼 안의 불(켜진 것이 지금 언어)로 보인다. macOS가 바꿀 때 보내는 분석 이벤트(`lounge_setting_changed`, `encounter_theme_selected`)는 Windows에 분석이 없어(1차 스펙 non-goal) 보내지 않는다.

1. **알림**: 앱이 보내는 알림을 트레이 아이콘의 풍선 알림(`Shell_NotifyIconW`, `NIF_INFO`)으로 보인다. Windows 10 이상에서는 알림 센터 토스트로 나온다. 새 의존성은 없다. 행에는 켜기·끄기(기본 켜기), 지금 상태 한 줄, "알림 설정" 버튼(Windows 설정의 알림 페이지 `ms-settings:notifications`를 연다)을 둔다. 알림 종류와 문구는 macOS `GameNotificationCoordinator`와 같다: 토큰 레벨업, 야생·트레이너 조우, 진화·기술 배우기, 재대결. 재대결은 예약 토스트로 앱이 꺼져 있어도 오고, 나머지는 앱이 떠 있을 때만 보낸다. 같은 일로 두 번 보내지 않는다.
2. **언어**: 시스템 언어, 한국어, English. 고르면 바로 적용되어 패널을 다시 그린다. 시스템 언어는 Windows UI 언어(`GetUserDefaultUILanguage`)가 한국어면 한국어, 아니면 English다. 시스템 언어일 때만 "현재 {language}"를 보인다.
3. **배틀 대기 화면**(2026-12-20 없앰): macOS `c092492d`처럼 모든 배틀 대기 화면이 들판이다. 예전 세이브의 "기존" 선택(`display.classic_waiting`)은 읽고 버리며 다시 쓰지 않는다.
4. **라운지**: 켜기·끄기(기본 켜기). 끄면 메뉴가 macOS처럼 아홉 칸(포켓몬, 배틀, 가방, 프렌들리숍, 배지, PC, 트레이너 카드, 통신, 설정)이 되고, 상점과 PC는 메뉴에서 바로 열려 닫으면 메뉴로 돌아온다. 통신은 교환·링크 배틀을 옮길 때 연결하며, 그전에는 준비 중 안내만 보인다.
6. **근처 통신**(2026-12-21 사용자 결정 "macOS처럼"): 라운지 행과 업데이트 행 사이에 macOS `LocalSettingsRow`·`NearbyOption`과 같은 안내 한 줄("카드를 숨기면 신청을 받지 않고 직접 신청만 할 수 있어요.")과 스위치 세 줄을 둔다: **근처 트레이너에게 내 카드 표시**, **교환 신청 받기**, **대전 신청 받기**. 처음에는 모두 켜져 있다. 방향키 순서는 알림 → 언어 → 라운지 → 세 스위치 → 업데이트이고, 스위치는 다른 스위치처럼 Enter로 뒤집고 ←는 끄고 →는 켠다. macOS는 기기 설정(UserDefaults)에 두지만 Windows는 다른 설정처럼 세이브의 `display`(`nearby_hidden`, `trade_requests_off`, `battle_requests_off`)에 둔다. 동작은 [교환·통신 대전 스펙](2026-12-14-windows-trade-and-link-battle.md)의 "근처 통신 설정"을 따른다.
5. **업데이트**: "버전 {version}"(Windows 앱 버전)과 "업데이트 확인" 버튼. 누르면 작업 스레드가 WinHTTP(시스템 DLL, 새 의존성 없음)로 `https://pokeailday.com/releases/latest.json`을 한 번 읽는다. 앱의 첫 네트워크 요청이며 이 버튼을 누를 때만 보낸다(주기 확인·자동 다운로드·자동 설치 없음). 요청에는 사용자·기기 정보를 넣지 않는다. 피드의 `windows` 항목(`version`, `downloadPage.ko/en`, `notes.ko/en`)을 읽어 새 버전이 있으면 버전과 안내문, "받으러 가기"(기본 브라우저로 `downloadPage`를 연다)를 보이고, 없으면 "최신 버전이에요", 읽지 못하면 실패 문구를 보인다. macOS 항목은 그대로 두며 macOS 앱은 모르는 키를 무시한다. 피드에 `windows`가 없으면 "아직 Windows 업데이트 정보가 없어요"를 보인다.

   - 새 버전으로 바꾸기(2026-12-28, "새 버전 업데이트가 정상적으로 작동되는 지" 확인 요청에서 찾은 결함): 받은 새 exe를 열 때 이전 버전이 켜져 있으면, 이전 버전을 `--quit`과 같은 길(`WM_CLOSE`)로 저장하고 끝낸 뒤 새 버전이 시작한다. 그전에는 새 exe가 바로 끝나고 이전 펫만 다시 보였다. 실행 중인 exe의 버전 리소스가 더 낮을 때만 바꾼다. 같거나 더 높으면 지금처럼 실행 중인 펫을 보인다. 30초 안에 끝나지 않으면 바꾸지 않는다.

## Constraints

- UI 스레드는 파일·네트워크를 기다리지 않는다. 업데이트 확인은 작업 스레드가 하고 `PostMessageW`로 결과만 보낸다. 시간 제한은 10초다.
- 쉬는 동안 타이머를 늘리지 않는다. 알림은 이미 일어나는 일(레벨업 계산, 조우 생성)에서만 보낸다.
- 1차 스펙의 "자동 업데이트" non-goal은 그대로다. 이 변경은 사용자가 누를 때의 확인과 다운로드 페이지 열기만 더한다.
- 웹 배포는 이 변경에 포함하지 않는다. 저장소의 `latest.json`에 `windows` 항목을 더하는 것은 Windows 배포물이 정해진 뒤 따로 승인받는다.

## Implementation notes (2026-12-13)

- 알림은 토큰 레벨업, 야생 조우, 트레이너 조우, 진화, 기술 배우기, 관장 재대결을 보낸다. 장부(`notices.rs` `Ledger`)는 macOS처럼 첫 확인에서 이미 대기 중인 일을 본 것으로 적고, 최근 500개만 메모리에 둔다(앱을 다시 켜면 그때 대기 중인 일은 다시 보내지 않는다). 배틀 중에는 확인하지 않는다(`holdsGrowth`). 알림을 끈 동안의 일도 본 것으로 적어, 다시 켤 때 한꺼번에 오지 않는다. 풍선을 누르면 펫이 다시 보인다.
- 2026-12-13 사용자 결정("지금 기능째 옮기기"): 관장 재대결([2026-11-24 스펙](2026-11-24-gym-leader-rematch.md))과 게이지 트레이너([2026-12-04 스펙](2026-12-04-local-trainer-battles.md))를 Windows에 옮기고 그 알림을 함께 보낸다.
  - 재대결 알림(2026-12-14 사용자 결정 "재대결 타이머도 macOS 정책을 따르도록"으로 바꿈): macOS `scheduleRematches`처럼 운영체제가 예약해 두고 앱이 꺼져 있어도 오는 알림이다. Windows 예약 토스트(`ScheduledToastNotification`, WinRT)를 새 의존성 없이 combase를 `GetProcAddress`로 불러 COM으로 부른다(`app/toast.rs`). 예약 토스트는 매주 반복하지 않으므로 관장 8명의 다음 4주(32개)를 예약하고, 앱을 켤 때·알림을 켜고 끌 때·언어가 바뀔 때·시각이나 시간대가 바뀔 때(`WM_TIMECHANGE`) 이 앱의 예약(`rm-` ID)을 지우고 다시 채운다. 배지가 8개 미만이거나 알림이 꺼지면 모두 지운다. 시간은 현지 시각 12:00·18:00을 서머타임까지 반영해 UTC로 바꾼다. 포장되지 않은 앱이라 알림 ID `PokeAIlday.Pet`의 표시 이름과 아이콘(`app.ico`)을 `HKCU\Software\Classes\AppUserModelId`에 적는다. 예약·등록은 작업 스레드가 하고, 앱 타이머는 쓰지 않는다(이전의 "한 번짜리 대기" 예외는 없어졌다). 한계: 앱을 4주 넘게 켜지 않으면 그 뒤로는 오지 않는다. 토스트를 눌러도 앱을 열지 않는다(COM 활성화 등록 없음). 예약 토스트를 못 쓰는 환경에서는 재대결 알림이 오지 않는다. 확인(2026-12-14, Windows 11 ARM64 VM, 기능 점검 23단계): 배지 8개 세이브로 켜면 32개가 예약되고 첫 알림이 앞으로 올 12시·18시 정각이며, 배지를 0개로 되돌리면 모두 지워진다. 화면에 뜨는 모습은 눈으로 보지 않았다.
  - 트레이너 조우 알림은 "트레이너와 눈이 마주쳤어요!" / "{직업}이(가) 승부를 걸어왔어요! 배틀에서 맞서 볼까요?"이다. Windows에는 메뉴 아래 줄(`MainMenuAttention`)이 없어서 그 줄의 트레이너 문구는 옮기지 않았다.
- 알림 상태 한 줄은 `SHQueryUserNotificationState`로 방해 금지·전체 화면 같은 Windows 쪽 보류를 알린다. 풍선은 `NIIF_RESPECT_QUIET_TIME`을 쓴다.
- 알림 모양은 Windows 앱 알림 구성([App notification content](https://learn.microsoft.com/en-us/windows/apps/develop/notifications/app-notifications/app-notifications-content))을 따른다. 머리글(앱 이름·아이콘)은 셸이 exe에서 읽으므로 exe에 버전 리소스(`FileDescription` "PokeAIlday")와 앱 아이콘을 넣는다(`build.rs`). 앱 아이콘은 macOS `AppIcon.icns`의 몬스터볼에서 둥근 사각 바탕판을 걷어 낸 실루엣이다(Windows 앱 아이콘은 바탕판 없이 그린다, `scripts/make-icon.py`). 본문 왼쪽 그림은 정보 기호(`NIIF_INFO`) 대신 대표 포켓몬 그림을 큰 아이콘 크기로 넣는다(`NIIF_USER | NIIF_LARGE_ICON`, `hBalloonIcon`). 그림이 없으면 앱 아이콘을 쓴다. 2026-12-13 사용자 지적("아이콘 이미지도 없네")으로 고쳤다.
- 파일 하나로 받는 배포용 exe 옆에는 `app.ico`가 없어 예약 토스트(재대결)의 머리글에 앱 아이콘이 나오지 않았다. 배포용은 알림 작업 스레드가 exe 안의 아이콘을 `%APPDATA%\PokeAIlday\app.ico`에 쓰고 그 경로를 등록한다(2026-12-28 사용자 요청 "좌측 상단에 있는 아이콘도 지금 앱 아이콘으로", VM에서 시험 토스트로 확인).
- 업데이트 요청은 `app/net.rs`가 WinHTTP로 보낸다(사용자 에이전트 "PokeAIlday", 쿠키·기기 정보 없음, 64 KiB까지, 단계마다 10초). Windows 8.1 이전처럼 자동 프록시가 없으면 시스템 기본 프록시로 다시 연다. 다운로드 페이지는 `https:`일 때만 연다.
- (2026-12-20까지) 기존 대기 화면은 데스크톱 펫 그림(이로치면 이로치 시트의 첫 프레임)을 진화 계열 크기(`EvolutionSpriteSizing`)로 그린다. 조우 제안의 "!"는 macOS `panelOrigin`처럼 몸통 윗부분 오른쪽 윤곽에 맞춘다(2026-12-13 사용자 결정 "macOS처럼 윤곽에 맞추기"). 그림은 화면을 열 때 작업 스레드가 읽는다.
- Windows 전용 문구의 영어는 macOS 카탈로그를 건드리지 않고 `l10n.rs` `WINDOWS_ENGLISH`에 둔다.

## Verification

- 설정 행 순서·커서 이동·선택 저장, 근처 통신 스위치(`nearby_switches_flip_and_take_left_and_right`), 메뉴 아홉 칸 구성, 피드 파싱·버전 비교, 알림 중복 방지를 테스트로 확인한다.
- `make windows-check`, VM 기능 점검, soak 수치를 계획 문서에 남긴다.
