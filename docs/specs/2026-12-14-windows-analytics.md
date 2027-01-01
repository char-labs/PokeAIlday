# Windows 앱 제품 분석(Mixpanel)

- 상태: Implemented. 토큰을 넣은 빌드의 실제 전송 확인 남음.
- 승인: 2026-12-14 사용자 요청. Windows 앱도 macOS와 같은 Mixpanel 이벤트를 보내고, 기기(macOS·Windows)를 구분해 집계하며 두 플랫폼의 값이 겹치지 않게 한다. [Windows 1차 명세](2026-12-06-windows-app.md)의 "제품 분석 전송 제외"를 이 명세가 대체한다.

## 2026-12-30 변경 범위와 검증 기준

- 사용자 승인에 따라 기존 운영 설치의 분석용 기기 ID를 한 번 교체한다. 이후 동일 프로필 재실행과 동일 백업 복구에서는 유지하고 다른 프로필로 전환할 때 교체한다. 운영 기기 수가 일시 증가할 수 있다. 개발·QA 실행은 이 교체를 진행하지 않는다.
- 분석 스레드에서만 기기 파일을 갱신한다. 기존 큐와 진단 정보, 세이브와 프로필 UUID를 보존한다. 이전 형식 읽기, 재실행, 신규 설치, 프로필 왕복 전환을 호스트 테스트로 검증한다.
- 배틀 연출 타이머에서 같은 단계가 30초 지속될 때 한 번만 `battle_blocked`를 기록한다. 입력 대기·창 숨김·최소화·잠금·화면 꺼짐은 제외한다. 시간 경계와 단계 변경, 중단, 한글 속성을 테스트하고 Windows 교차 빌드를 확인한다.

### 2026-12-30 검증 결과

- `make windows-check`에서 호스트 테스트 667건 통과, 2건 제외. 호스트와 Windows x64 Clippy 통과. 기존 로컬 통신 테스트는 포트 사용이 허용된 환경에서 재검증했다. 토큰 없이 Windows ARM64 Release 교차 빌드 성공. MSVC 런타임 디버그 심볼 누락 경고가 있었다.
- 테스트용 파티가 있는 세이브를 메모리에서 복원하고 분석용 ID 교체 전후 직렬화 바이트가 같은지 확인했다. 기존 큐의 이벤트는 이전 기기 ID를 유지한다. 프로필 확인 전의 시작 이벤트는 기기 기준이며 프로필 전환에 따른 새 ID는 식별 시점부터 적용된다.
- 사용자 지정 범위에 따라 Windows VM을 실행하지 않았다. 실제 설치 업데이트와 암호화 세이브 복구, 화면 상태별 타이머 동작, 장시간 응답성·메모리·핸들·CPU 측정 및 운영 수신은 미검증이다.

## 계약

- 이벤트·속성 이름과 값, 한글 값 표기(`AnalyticsValueLabel`), `$insert_id`·`time`(ms)·`metricDefinitionVersion`(1)·`eventSchemaVersion`(9)·`profileOrigin`·`clockAnomaly`·`environment`·`traffic_type`은 macOS([계측 계획](../plans/2026-11-11-product-value-metrics-instrumentation.md), [지표 명세](2026-11-09-product-value-metrics.md))와 같다. 같은 Mixpanel 프로젝트(Debug는 개발, Release는 운영)로 보낸다.
- 기기 구분: Windows 이벤트는 `$os`에 `Windows`를 보낸다. macOS SDK는 이미 `$os`에 `macOS`를 자동으로 붙이므로, 기존 macOS 데이터도 같은 속성으로 나뉜다. `mp_lib`는 `pokeailday-windows`(macOS SDK는 `swift`), `$os_version`은 Windows 빌드 번호, `$app_version_string`은 Windows 앱 버전이다. 앱 버전 문자열은 두 앱이 따로 매기므로 버전으로 집계할 때는 `$os`와 함께 거른다.
- ID: 분석 프로필 ID(`distinct_id`)와 `$device_id`, 이벤트·마일스톤·조우·성장 구간 ID는 모두 Windows에서 새로 만든 UUID v4다. Windows 세이브는 macOS 세이브를 가져오지 않으므로 macOS 프로필 ID와 겹치지 않는다. 프로필은 세이브(`GameSave.analytics`)에 두어 재실행·백업 복구에서 유지한다. 처음 실행이면 `newAdventure`, 분석 이전 세이브에 포켓몬이 있으면 `existingSave`이며, 사용자 프로필에 `profileOrigin`을 `$set_once`로 등록한다.
- 토큰: 빌드할 때 `POKEAILDAY_MIXPANEL_TOKEN_DEBUG`(debug 빌드)·`POKEAILDAY_MIXPANEL_TOKEN_RELEASE`(release 빌드) 환경 변수를 실행 파일에 넣는다. 없으면 아무것도 보내지 않는다. `POKEAILDAY_ANALYTICS_QA=1`이면 `traffic_type`이 `qa`이고 무작위 ID로 보낸다. debug 빌드만 `POKEAILDAY_MIXPANEL_SERVER_URL`로 전송 주소를 바꿀 수 있다(`scripts/analytics-capture-server.py`).
- 전송: 이벤트는 기록 즉시 분석 스레드의 큐로 가고, 그 스레드가 `%LOCALAPPDATA%\PokeAIlday\analytics\queue.json`에 남긴 뒤 WinHTTP로 `api.mixpanel.com/track`에 50건씩 보낸다. 실패하면 60초에서 600초까지 늘려 다시 보낸다. 큐는 최대 2,000건이고 5일이 지난 이벤트는 버린다(서버가 받지 않는다). UI 스레드는 네트워크·파일을 기다리지 않으며, 종료할 때는 큐 파일만 쓰고 전송은 다음 실행에 한다. 큐가 비면 타이머 없이 기다린다.
- 저장과의 경계: Windows는 게임 변경을 메모리에 먼저 반영하고 저장 스레드가 나중에 쓴다([1차 명세](2026-12-06-windows-app.md) 실패·복구). 그래서 상태 변화 이벤트는 변경이 메모리에 반영된 때(`mark_dirty`) 기록한다. 저장 실패는 `save_result`로 드러난다.

신규 모험에서는 스타팅을 고른 뒤 `startup_result`를 기록한다. 선택창에서 끝낸 실행은 관측되지 않는다. `firstUIPending`은 이때 남은 첫 화면 마커를 뜻한다. 야생 포획 명령 전후 볼 총량이 줄었을 때만 `captureSucceeded`를 기록한다. 관동 배지가 있는 대전 상태의 재대결 여부는 `kantoRematch`로 전달한다. [공통 분모와 누락 기준](2026-11-09-product-value-metrics.md#첫-화면포획관동-진행의-분모)을 따른다.

스키마 9의 [전투 식별과 진행 속성](2026-11-09-product-value-metrics.md#사용자-흐름-집계)은 macOS와 같다. 웹 세션을 받지 않으므로 `webLinked`는 전송하지 않는다. 기존 비동기 저장 전에 종료하면 전투 마커가 남지 않을 수 있다. 도감 등록은 야생 개체의 도감 번호와 도감 목록으로 판정한다. 번호와 개체 ID를 추가로 전송하지 않는다.

## 이벤트 대응

| 구분 | 이벤트 |
| --- | --- |
| 같은 조건으로 보냄 | `startup_result`(`ok`·`recoveredFromBackup`), `save_result`, `starter_selected`, `growth_applied`, `milestone_created`, `starter_level_up`, `encounter_available`, `shiny_encounter_available`, `battle_started`, `battle_resolved`, `capture_completed`, `shiny_capture_completed`, `meaningful_action`, `gym_badge_earned`, `boss_cleared`(그린·레드만, 아래), `token_growth_daily`, `token_growth_window`, `token_growth_evolution`, `encounter_theme_selected`, `lounge_setting_changed`, `lounge_entered`, `lounge_facility_used`, `app_first_ui_opened`, `growth_feedback_shown`, `milestone_shown`, `encounter_opened`, `battle_result_shown`, `battle_blocked`(`rejected`: 배틀 중 명령 뒤 게임이 그대로일 때), `battle_hp_display_mismatch`(HUD가 마지막으로 그린 HP는 페이지가 멈추는 값으로 본다. 넘긴 HP 스크롤 중간값은 비교하지 않는다), `app_update_shown`, `app_update_completed`(`inApp`은 항상 false), `$ae_first_open`, `$ae_updated` |
| Windows 이벤트 로그로 확인 | `app_crashed` — 승인된 범위에서 토큰이 있는 분석 작업자가 다음 실행 시 Application Error 1000의 실행 경로·PID·생성 시각이 직전 실행과 모두 일치하면 기록한다. QA와 운영은 구분하며 경로와 프로세스 정보는 전송하지 않는다. |
| Windows에 해당 기능이 없어 보내지 않음 | `app_move_started`·`app_move_completed`·`app_move_failed`(DMG 위치 이동), `app_update_started`·`app_update_failed`(앱 안 설치 없음, 다운로드 페이지를 연다), `login_item_registered`(로그인 항목 없음), `$ae_session`(앱 활성 시간 기준이 macOS 메뉴 막대 앱과 다르다) |

Windows에 빌드 번호가 없어 `app_update_completed`는 `fromBuild`·`targetBuild` 대신 `fromVersion`·`targetVersion`(문자열)을, `app_update_shown`은 `targetVersion`과 `required: false`·`canReplace: false`를 보낸다. `$ae_updated`에는 `$ae_updated_version`을 붙인다. 해당 기능이 Windows에 들어오면 macOS와 같은 이벤트를 같은 변경에서 추가한다.

구현 위치와 macOS 대응:

- `src/analytics.rs`(이벤트·한글 값·페이로드·큐), `analytics/transition.rs`(`AnalyticsTransition`), `analytics/display.rs`(`AnalyticsDisplayTracker`), `analytics/token_growth.rs`(`DailyTokenGrowth`·`TokenGrowthWindows`), `src/app/analytics.rs`(전송 스레드).
- 상태 변화 이벤트는 `App::mark_changed`가 직전 스냅숏과 비교해 만든다. macOS 명령 이름은 화면 진입점이 넘긴다(배틀 명령, `useItem`, `learnMove`, `chooseActive`, `acceptEvolution`·`cancelEvolution`, `release`, `rest`, `purchase`). BP 교환과 파티 안 순서 바꾸기처럼 macOS에 명령이 없는 변경은 명령 없이 기록한다.
- 표시 이벤트: 펫 클릭으로 패널 열기(`status`), 메뉴 이동(`party`·`battle`·`bag`·`badges`·`account`·`store`), 요약, 파티 화면의 레벨·경험치, 기술 습득 패널(파티·배틀), 진화 연출, 조우가 있는 배틀 메뉴, 배틀 결과 뒤 화면을 떠날 때(`battle_result_shown`), 배틀 중 레벨업 페이지가 화면에 오를 때(경험치를 받은 포켓몬의 `growth_feedback_shown`·`milestone_shown`, surface `battle`. `Page.level_up_of`가 수령자를 가리킨다).
- 닫힌 토큰 성장 집계는 다음 세이브 변경이나 다음 실행 때 보낸다(이벤트 시각은 집계 구간 기준). 쉬는 동안 깨우지 않으려고 집계 종료 시각용 타이머는 두지 않는다.
- 기존 세이브의 스타터는 분석 프로필을 처음 부여할 때의 대표 포켓몬으로 본다(Windows 세이브에는 `starterPokemonID`가 없었다).
- `boss_cleared`(2026-12-21 macOS `d8b27504` 이식, [macOS 명세](2026-12-07-boss-clear-analytics.md)): 그린·레드 첫 승리가 세이브에 반영되면 보스마다 한 번 `boss`(`그린`·`레드`)와 `backfilled: false`를 보낸다. 실행할 때 이미 이긴 보스는 `backfilled: true`로 한 번 보낸다. 조토 보스(사천왕·목호·실버)는 macOS처럼 보내지 않는다(macOS `SpecialTrainer`는 그린·레드뿐이다). macOS는 보고한 보스를 설치 설정에 남기지만 Windows는 배지처럼 세이브의 `analytics.reported_bosses`에 남긴다. 다른 이벤트처럼 메모리 반영 때(`mark_dirty`) 기록한다.

## 검증

- [x] `make windows-check`(2026-12-14, Mac): 코어 481개 통과(분석 15개: 페이로드의 `$os`·한글 값·필수 속성, 큐 한도·5일 폐기·직렬화, 시계 어긋남, 실행 이벤트, 마일스톤, 세이브 호환, 스타터·성장·조우·배틀·배지·표시 이벤트, KST 일별·구간 집계, 진화 연결, 배틀 레벨업 페이지의 수령자), 호스트·Windows 대상 clippy `-D warnings` 통과.
- [x] 토큰 없는 빌드의 회귀 확인(2026-12-15, Windows ARM VM, 작업 트리 08:09 빌드): `functional-check.ps1` 132개 통과, `soak.ps1` 통과(쉬는 동안 CPU 0.05%, 작업 중 2.43%, 식은 뒤 0.15%, 사설 메모리 증가 128 KB). 분석 변경이 없는 빌드는 같은 실행에서 0.05~0.15%였다.
- [x] 펫 설정 분석 포팅(2026-12-20, Mac, [macOS 스펙](2026-12-17-pet-settings-analytics.md)): 모든 이벤트에 `petScalePercent`·`petPinned`·`petMini`·`petShowsName`·`petShowsExperience`를 싣고 `token_growth_daily`·`token_growth_window`에는 빈 값(null)을 싣는다. 프로필에는 식별 때와 바뀔 때만 `$set`하고 QA 실행에서는 하지 않는다. `pet_menu_used`는 `item`과 `from`(우클릭 `pet`, 펫 페이지 `page`, 트레이 메뉴 `menuBar`)만 보낸다. Ctrl+±·Ctrl+Q 단축키는 macOS처럼 기록하지 않는다. `cargo test --lib` 통과(`every_event_carries_the_current_pet_settings`).
- [x] `boss_cleared` 이식(2026-12-21, Mac): `boss_clears_are_reported_once_with_backfill_at_launch`(실행 때 백필, 새 승리, 반복 없음, 조토 보스 제외).
- [ ] Windows VM에서 토큰을 넣은 debug 빌드로 캡처 서버에 실제 전송된 payload 확인.
- [ ] 운영 Mixpanel에서 `$os = Windows` 수신 확인.
- [x] [개인정보 안내](../operations/macos-privacy.md)에 Windows 항목 추가.

## 2026-12-29 플랫폼 간 일치

트레이너전·구속 상태·특성 때문에 도망이 거부되면 반복 시에도 battle_blocked에서 제외한다. 도망 성공이나 패배로 세지 않는다. 기존 Windows 전송 스레드는 창 활성화와 무관하게 큐를 처리한다. 종료나 작업 스레드 오류만으로 크래시를 추론하지 않는다.

사용자 승인으로 직전 실행의 Windows Application Error 1000 진단을 다음 실행에서 조회한다. 토큰이 있는 분석 작업자에서만 수행하며 QA와 운영은 구분한다. 실행 파일 경로·프로세스 ID·생성 시각이 모두 일치할 때만 app_crashed로 기록한다. 경로와 프로세스 정보는 전송하지 않는다. 예외 코드와 해당 앱 버전만 기존 공통 속성에 추가한다. 원문·덤프·스택은 저장하지 않는다. 진단 지연, 로그 비활성화·접근 실패, 경로 변경으로 누락될 수 있어 포착률 또는 crash-free 산출 근거로 쓰지 않는다.

- [Windows 이벤트 로그 API](https://learn.microsoft.com/en-us/windows/win32/api/winevt/nf-winevt-evtcreaterendercontext)로 같은 실행 경로의 최근 5일 진단 중 최신 8건까지 조사한다. 직전 실행별로 같은 이벤트 ID를 사용한다. 진단과 마지막 보고 ID를 큐 파일에 함께 저장한 뒤 실행 정보를 갱신하고 전송한다. 큐 저장 실패 시 재시도하며 전송 후에도 마지막 보고 ID를 유지한다. 기록 시각은 다음 실행에서 확인한 시각이다. 기기 기준으로 기록하므로 사용자·세션 기준 무충돌률 계산에 사용하지 않는다.
- 2026-12-29 Rust 테스트에서 PID 재사용·다른 프로세스·예외 코드 0을 거부하고 버전과 예외 코드만 진단 속성으로 넣는지 검증했다. 트레이너전 연속 도망도 검사했다. 실제 Windows 충돌 유도와 운영 프로젝트 수신은 확인하지 않았다.
- PR #25 검증에서 큐 파일 교체 실패, 기기 파일 교체 실패, 재실행을 차례로 모의했다. 첫 실패 때 이전 실행 정보를 유지했고 동일한 진단을 모의 전송한 횟수는 총 1회였다. 날짜가 바뀌고 전송이 끝난 뒤에도 중복을 막는 회귀 테스트를 추가했다.
