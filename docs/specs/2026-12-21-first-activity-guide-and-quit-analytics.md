# 첫날 활동 안내 알림과 리텐션 진단 계측

- 상태: Implemented (2026-12-21 테스트, 실제 앱 알림·종료 이벤트 전송 확인 남음)
- 요청: 2026-12-21 사용자 — Mixpanel 리텐션 분석 뒤 제안한 다음 작업 "1, 2, 3 진행해줘". 안내 위치는 macOS 알림, 보내는 때는 "30분 뒤 한 번, 다음 날 한 번 더"로 골랐다.
- 관련: [초기 제품 가치 지표](2026-11-09-product-value-metrics.md), [새 버전 알림](2026-12-18-update-available-notification.md), [펫 설정 분석](2026-12-17-pet-settings-analytics.md)

## 배경(2026-12-21 운영 Mixpanel, `$device_id` 기준)

- 새로 설치한 54개 중 첫날 토큰 성장(`growth_applied`, `source = 활동`)이 있었던 45개는 다음 날 이후 93%, 7일 뒤 이후 89%가 다시 왔다. 없었던 8개는 25%, 29%였다. 첫날 바로 끝난 설치는 스타터 선택 → 로그인 항목 등록 → 패널 몇 번 열기 뒤 이벤트가 없다.
- 앱을 끄는 순간 남는 이벤트가 없어, 마지막이 자동 이벤트인 이탈 10개는 사용자가 끈 것인지 기기가 꺼졌거나 지운 것인지 가를 수 없었다.
- 0.3.x는 실행할 때와 게임 패널을 열 때만 업데이트를 확인하고, 실패해도 표시하지 않는다(`v0.3.17` `AppUpdateCoordinator.check`). 새 빌드가 있었는데 실행 직후 안내가 없었던 경우가 0.1.0을 빼고 87번 중 13번이다. 0.4.0부터는 15분 타이머가 실패 뒤 다시 확인해(`ed708448`) 앱 쪽 수정은 하지 않는다. 0.3.x 기기는 패널을 열거나 다시 실행해야 안내를 본다.

## 동작

### 1. 첫날 활동 안내 알림

1. 스타터를 고른 저장이 성공하면 로컬 알림 두 개를 예약한다: 30분 뒤(`first-activity-30m`), 24시간 뒤(`first-activity-1d`). 앱이 꺼져 있어도 macOS가 보낸다.
2. 활동으로 처음 성장한 저장이 성공하면(`growth_applied`의 `source = activity`) 아직 보내지 않은 안내를 지운다. 이미 보낸 안내도 알림 센터에서 지운다. 두 안내 모두 한 번씩만 간다.
3. 알림이 허용된 경우에만 예약한다. 이 안내 때문에 권한을 따로 묻지 않는다(권한 요청은 지금처럼 앱 시작 때).
4. 문구(두 번 같다): 제목 "아직 Claude Code·Codex 작업이 보이지 않아요", 본문 "터미널에서 Claude Code나 Codex로 작업하면 {포켓몬}|이/가 경험치를 얻어요. Claude·ChatGPT 앱을 써도 자라요." 영어 제목 "No Claude Code or Codex work yet", 본문 "Work with Claude Code or Codex in a terminal and {pokemon} gains Exp. Points. Using the Claude or ChatGPT app counts too."
5. 알림을 누르면 게임 패널을 열고 `activity_guide_opened`(`notice`: `30m`·`1d`)를 기록한다.
6. 새 모험(데이터 초기화 포함)에서 스타터를 다시 고르면 같은 ID로 다시 예약한다. 이미 스타터가 있는 기존 사용자에게는 보내지 않는다.

### 2. 앱 종료 이벤트

1. 펫 창이 뜬 실행이 끝날 때 `app_quit`을 한 번 기록한다. `quitReason`:
   - `menu`: 펫 우클릭·펫 페이지·메뉴 막대의 종료(`pet_menu_used`의 `from`으로 경로를 본다)
   - `shortcut`: `⌘Q`
   - `systemShutdown`: macOS 종료·재시동·로그아웃(`NSWorkspace.willPowerOffNotification`)
   - `update`: 업데이트 설치나 응용 프로그램 폴더로 옮기기 중의 종료
   - `dataReset`: 설정의 데이터 초기화
   - `other`: 그 밖(업데이트 화면의 앱 종료 버튼, AppleScript 종료 등)
2. 강제 종료·크래시·`kill`은 기록되지 않는다. 다음 실행의 `startup_result`만 남는다.
3. 기록한 뒤 SDK 큐가 이벤트를 저장하고 전송을 시도할 때까지 최대 1초 기다린 다음 종료한다. 전송하지 못한 이벤트는 SDK 큐에 남아 다음 실행에 간다. 저장 대기 중인 세이브가 있으면 지금처럼 저장을 먼저 끝낸다.

### 3. Claude Code·Codex 기록 폴더 유무

1. `startup_result`에 `claudeCodeFound`·`codexFound`(bool)를 붙인다. 기본 폴더(`~/.claude/projects`, `~/.codex/sessions`, Orca의 Codex 홈)가 있거나, 실행 중인 에이전트에서 찾아 둔 홈이 하나라도 있으면 `true`다.
2. 경로·폴더 이름·파일 수는 보내지 않는다. 예/아니요 두 값만 보낸다.

`eventSchemaVersion`을 6으로 올린다. 6 이상에만 위 속성과 이벤트가 있다.

## 제약과 결정

- 개인정보: 새로 보내는 값은 종료 이유 코드, 안내 종류, 두 bool이다. 프롬프트·응답·경로·토큰 수는 보내지 않는다. QA 실행·운영/개발 분리는 다른 이벤트와 같다.
- 알림은 로컬 예약 알림이다. 서버 푸시는 하지 않는다.
- 0.3.x에 남은 기기를 서버 쪽에서 업데이트하게 만드는 일(강제 업데이트 등)은 하지 않는다. 별도 제품 결정이다.

## 분석 방법(Mixpanel)

- 안내 효과: 이 버전 배포일 전후로 "첫날 토큰 성장 있음" 비율과 다음 날 재방문율을 비교한다. `activity_guide_opened` 수 / 스타터 선택 수로 누른 비율을 본다.
- 감지: 첫 `startup_result`의 `claudeCodeFound`·`codexFound`로 나눠, 둘 다 `false`인데 성장이 없는 사람(CLI를 안 쓰는 사람)과 하나라도 `true`인데 성장이 없는 사람(감지 문제 후보)을 가른다.
- 종료: 이탈한 사용자의 마지막 `app_quit`의 `quitReason`을 본다. 마지막 이벤트가 `app_quit`이 아니면 기기가 꺼졌거나 강제 종료된 것이다.

## 증거와 완료

- 확인할 것: 스타터 선택 뒤 예약 두 개(30분·24시간), 활동 성장 뒤 두 ID 제거, 알림 허용 안 됨이면 예약 안 함, `startup_result`의 두 bool, `app_quit` 이유 값의 한글 표시.
- 테스트(2026-12-21, HEAD `4712dccf`에 이 변경만 얹은 별도 작업트리): `PokeAIlday` 빌드 성공. `GameSyncClientTests`의 `FirstActivityGuideTests`(새 4개)·`AnalyticsRuntimeTests`·`AnalyticsValueLabelTests`·`AppUpdateAnalyticsTests`·`LocalNotificationRuntimeTests`·`LocalDataResetTests` 42개, `GameNotifications` 17개, `AppUpdates` 32개 통과.
- 검증 범위와 생략: 실제 macOS 알림 배달(30분·24시간), 종료 경로별 `app_quit`의 실제 전송(로컬 캡처 서버), 운영 Mixpanel 수신은 확인하지 않았다. 종료 이유 설정과 1초 대기는 앱 델리게이트에 있어 단위 테스트가 없다.
- 현재 계약 반영: [macOS 조작 안내](../guides/macos-controls.md)의 알림 설명.
