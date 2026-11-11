# 제품 분석 전송 검증 (2026-11-11)

[지표 계측 계획](../plans/2026-11-11-product-value-metrics-instrumentation.md) 5단계 기록이다. 자동으로 확인할 수 있는 항목은 끝냈고, 클릭이 필요한 실기 확인은 아래 체크리스트로 남겨 두었다(사용자가 나중에 진행).

## QA 환경

실제 세이브와 Mixpanel 프로젝트를 건드리지 않도록 번들 ID와 전송 주소를 바꾼 Debug 빌드를 쓴다.

- 번들 ID가 `com.pokeailday.macos`가 아니면 앱은 세이브를 `~/Library/Application Support/<번들 ID>/local-v1/`에 두고, UserDefaults도 번들별로 따로 쓴다.
- Mixpanel 큐 이름도 번들 ID를 따른다. SDK는 instance 이름에서 영숫자가 아닌 글자를 빼므로, 운영 큐는 `~/Library/Caches/compokeaildaymacosanalytics_MPDB.sqlite`, 아래 QA 빌드의 큐는 `compokeaildaymacosanalyticsqaanalytics_MPDB.sqlite`다.
- `POKEAILDAY_MIXPANEL_SERVER_URL`은 Debug 빌드에서만 읽는다. 비어 있으면 Mixpanel 기본 서버로 보낸다. xcconfig에서는 `//`가 주석이 되므로 명령줄로 넘긴다.

```sh
# 1. 캡처 서버 (끄면 오프라인 상태가 된다)
python3 scripts/analytics-capture-server.py 8765 /tmp/pokeailday-analytics.jsonl

# 2. QA 앱 빌드와 실행 (apps/macos에서, 개발용 토큰은 build/analytics.xcconfig)
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
tuist generate --no-open
xcodebuild build -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /tmp/pokeailday-analytics-qa \
  PRODUCT_BUNDLE_IDENTIFIER=com.pokeailday.macos.analytics-qa \
  POKEAILDAY_MIXPANEL_SERVER_URL=http://127.0.0.1:8765
open -n /tmp/pokeailday-analytics-qa/Build/Products/Debug/PokeAIlday.app

# 3. 종료와 정리 (QA 세이브·큐만 지운다)
osascript -e 'tell application id "com.pokeailday.macos.analytics-qa" to quit'
rm -rf ~/Library/Application\ Support/com.pokeailday.macos.analytics-qa
rm -f ~/Library/Caches/compokeaildaymacosanalyticsqaanalytics_MPDB.sqlite*
defaults delete com.pokeailday.macos.analytics-qa
```

QA 앱도 실제 Claude Code·Codex 로그를 읽어 성장을 계산한다. 로그 내용은 전송하지 않고 성장 결과(레벨 수 등)만 이벤트에 들어간다.

## 확인한 항목

| 항목 | 방법 | 결과 |
| --- | --- | --- |
| 오프라인 기록·재시작 후 전송 | 서버를 끈 채 첫 실행 후 종료하고, 서버를 켜고 재실행 | 첫 실행 이벤트 4건(`$identify`, `startup_result`, `app_first_ui_opened`, `$ae_first_open`)이 큐에 남았다가 재실행 뒤 원래 `time`·`$insert_id`로 전송됐다 |
| 중복 | 캡처의 `(event, $insert_id)` 집계 | 중복 없음 |
| 최초 1회 | 두 번째 실행 | `app_first_ui_opened`가 다시 나오지 않고 `startup_result`만 나왔다 |
| 분석 실패 중 게임 진행 | 서버를 끈 첫 실행 | `game.json`·`.backup`이 정상 저장됐다 |
| 한글 값 | 캡처 payload | `result: 성공`, `surface: 상태`, `profileOrigin: 새 모험`, `environment: 개발` |
| 제외 데이터 | 앱 코드의 이벤트 속성 키 전수와 캡처 키 대조 | 앱이 보내는 키는 `actionKind`, `battleKind`, `command`, `count`, `encounterId`, `kind`, `levelsGained`, `milestoneId`, `outcome`, `panel`, `pokemonCount`, `reason`, `result`, `source`, `surface`와 공통 키(`metricDefinitionVersion`, `eventSchemaVersion`, `profileOrigin`, `environment`)뿐이다. 값은 정해진 코드·숫자·분석 전용 UUID다. 프롬프트·응답·로그·경로·원시 토큰 수·세이브 전문·자유 형식 오류는 없다. 나머지는 스파이크에서 본 SDK 자동 속성이다 |
| Debug/Release 분리 | 빌드된 Info.plist와 `build/analytics.xcconfig` | Debug는 개발용 토큰과 일치. Release 토큰은 아직 비어 있어 Release 빌드는 계측이 꺼진다 |
| 시계 역행 | `AnalyticsClockCheckTests` | 직전 이벤트보다 5분 넘게 이른 이벤트에만 `clockAnomaly: true`. 마지막 시각은 UserDefaults에 두어 재실행 뒤에도 비교한다. 실제 시계를 바꾸는 실기 확인은 하지 않았다 |
| 5일 초과 이벤트 | 1단계 스파이크 | 서버가 오류 없이 버린다(D3 결정대로 손실·건수 미측정) |
| 큐 상한 | D3 결정 | SDK 큐에는 건수 상한이 없다. 포화 시험은 하지 않는다 |
| 이벤트 발행 지점·중복 방지·실패 | 자동 테스트 | `AnalyticsTransitionTests`, `AnalyticsDisplayTrackerTests`, `AnalyticsRuntimeTests`, `AnalyticsValueLabelTests` 포함 앱 런타임 테스트 47개 통과 |

## 남은 실기 확인 (사용자)

화면 조작 도구가 펫 창(테두리 없는 패널)의 접근성 정보를 읽지 못해 클릭 흐름은 자동으로 돌리지 못했다. 캡처 서버를 켠 채 아래를 진행하고 출력과 대조한다. SDK는 최대 1분 단위로 묶어 보내므로 출력이 늦게 나온다.

- [ ] 펫을 클릭해 패널을 열고 스타터를 확정한다 → `meaningful_action`(패널 열기·상태), `starter_selected`
- [ ] 패널을 닫았다가 펫 클릭으로 다시 연다 → `meaningful_action`(상태)
- [ ] 메뉴 → 포켓몬, 포켓몬 하나를 눌러 요약을 연다 → `meaningful_action`(파티), `meaningful_action`(포켓몬 요약)
- [ ] 메뉴 → 상점에서 몬스터볼 1개를 산다 → `meaningful_action`(관리·구매)
- [ ] 메뉴 → 배지에서 첫 관장전을 시작하고 기술을 1~2번 쓴다 → `battle_started`(관장전), `meaningful_action`(전투·공격)
- [ ] 관장전 중 메뉴 → 포기 → 확인 뒤 결과 대화가 뜨기 전에 패널을 닫고 10초 기다린다 → `battle_resolved`(기권)만 나오고 `battle_result_shown`은 없다. 다시 열어 대화를 넘기면 그때 `battle_result_shown`이 나온다
- [ ] 레벨업·기술 습득·진화가 생긴 뒤 화면에서 확인한다 → `growth_feedback_shown`, `milestone_shown`(같은 변화는 한 번)
- [ ] 조우가 생긴 뒤 배틀 화면을 연다 → `encounter_opened`(같은 조우는 한 번)

전투 연출이 30초 넘게 멈추는 `battle_blocked`(`timeout`)는 정상 앱에서 일부러 일으킬 방법이 없어 실기 확인 대상에서 뺐다. 판정 조건은 `PetView.battleStallKey`에 있다.

## 이번에 고친 것

- 계획 D5의 `clockAnomaly` 표시가 구현에서 빠져 있었다. `AnalyticsClockCheck`로 추가했다.

- 문서에 적힌 큐 파일 이름(`com.pokeailday.macos.analytics_MPDB.sqlite`)이 실제와 달랐다. SDK가 instance 이름의 점을 빼기 때문이다. [macOS 런타임](../architecture/macos-runtime.md)을 고쳤다.
- QA 빌드가 실제 앱과 큐를 나눠 쓰도록 instance 이름을 번들 ID에서 만들게 했다. 운영 번들의 큐 이름은 그대로다.
