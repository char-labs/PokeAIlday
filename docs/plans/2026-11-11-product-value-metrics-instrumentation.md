# 제품 가치 지표 계측 구현 계획

> Status: Approved — 2026-11-11 사용자가 D1~D5, E1~E5를 승인했다(E2·E3는 수정 승인). 1단계 스파이크부터 진행할 수 있다.
> Spec: [초기 제품 가치 지표와 이벤트 분석](../specs/2026-11-09-product-value-metrics.md) (2026-11-11 결정 포함)
> Scope: macOS 앱의 1~4순위 지표와 안정성 지표. 5~6순위(조우 퍼널 세분화, 진행 후 재도전)는 후속 확장.

## 확정된 전제 (스펙의 2026-11-11 결정)

- Mixpanel로 외부 전송한다. 앱 내 고지·토글·동의 창은 두지 않는다.
- Debug 빌드는 개발용 프로젝트로, Release 빌드는 운영 프로젝트로 보낸다. 모든 이벤트에 `environment`를 기록한다.
- 분석 ID와 연결용 UUID는 로컬 세이브(`game.json`)에 저장한다. 게임 내부 ID는 보내지 않는다.
- SDK 자동 속성은 기본값을 쓴다. IP 기반 지역 추정(`useIPAddressForGeoLocation` 기본 `true`)도 포함한다.
- 스펙의 제외 데이터 목록(프롬프트·응답·CLI 로그·코드·경로·원시 토큰 카운터·세이브 전문·인증값·자유 형식 오류 텍스트)은 그대로 금지한다.

## Mixpanel 동작 근거 (2026-11-11 공식 문서 확인)

| 사실 | 상태 | 출처 |
| --- | --- | --- |
| `/track`은 5일보다 오래된 이벤트를 받지 않는다. `/import`는 서버 전용 인증이라 앱에서 쓸 수 없다 | 확인 | [Swift SDK](https://docs.mixpanel.com/docs/tracking-methods/sdks/swift), [Track](https://docs.mixpanel.com/reference/track-event), [Import](https://docs.mixpanel.com/reference/import-events) |
| `(event, time, distinct_id, $insert_id)`가 같으면 중복으로 처리한다. `$insert_id`는 36바이트 이하 | 확인 | [Import](https://docs.mixpanel.com/reference/import-events) |
| SDK 7.x는 macOS 12 이상을 지원한다(앱은 14.0 이상). `trackAutomaticEvents` 기본값은 `false` | 확인 | [mixpanel-swift](https://github.com/mixpanel/mixpanel-swift) |
| `flushInterval` 기본 60초, 배치 최대 50개 | 확인 | Swift SDK 문서 |
| 데이터 리전 US(기본)·EU·IN은 프로젝트 생성 시 고르며, SDK는 `serverURL`로 맞춘다 | 확인 | Swift SDK 문서, [EU residency](https://docs.mixpanel.com/docs/privacy/eu-residency) |
| SDK 대기열이 앱 재시작 후에도 디스크에 남는지, 대기열 상한 | **미확인** | 문서에 없음. 1단계 스파이크에서 확인 |
| Swift SDK의 `track`이 `$insert_id` 속성을 그대로 쓰는지 | **미확인** | 문서에 없음. 1단계 스파이크에서 확인 |

### mixpanel-swift 7.1.0 소스 확인 (2026-11-11, 태그 `7.1.0` 커밋 `38e63de`)

1단계 스파이크 전에 소스를 읽어 확인한 내용이다. 런타임 동작은 스파이크에서 다시 확인한다.

- **큐 유지:** 이벤트는 SQLite(`MPDB.swift`)에 저장된다. macOS에서는 `cachesDirectory` 아래 `<토큰>_` 접두 파일이라 재시작 후에도 남지만, OS가 캐시를 비우면 사라질 수 있다.
- **큐 한도:** 소스에서 건수 상한이나 오래된 이벤트 삭제 로직을 찾지 못했다. 재시도 백오프는 60~600초(`Constants.swift`), 배치는 50건이다. 따라서 D3의 2,000건·5일 한도는 SDK 큐만으로는 지킬 수 없다.
- **`$insert_id`와 `time`:** `Track.swift`에서 호출자가 넘긴 속성이 자동 속성·`time` 뒤에 병합된다. 따라서 `$insert_id`를 넣을 수 있고, `time`(밀리초)을 발생 시각으로 덮어쓸 수 있다.
- **자동 속성:** `$os`, `$os_version`, `$app_build_number`, `$app_version_string`, `mp_lib`, `$lib_version`, `$manufacturer`, `$model`, `$screen_width`, `$screen_height`. 기기 이름이나 하드웨어 식별자는 없다.
- **macOS 전송(2026-12-29):** SDK는 앱이 활성 상태를 잃을 때 주기 전송 타이머를 중지한다. 비활성 상태에서 앱 이벤트를 기록하면 첫 기록 60초 후 한 번만 전송을 요청한다. 후속 기록으로 시간을 미루지 않는다. 종료나 [크래시 진단](../specs/2026-12-04-crash-diagnostics.md)으로 먼저 전송을 요청하면 예약을 취소한다. 서버 수신 시간은 보장하지 않는다.
- **macOS 자동 이벤트:** `$ae_session`은 `NSApplication` 활성화·비활성화 알림으로 잰다(10초 이상). 이 앱은 `LSUIElement` 메뉴 막대 앱이라, 세션은 "앱 창이 포커스를 가진 시간"에 가깝고 펫이 떠 있는 시간과 다르다. `$ae_first_open`·`$ae_updated`는 실행 시 한 번 기록된다.

### 1단계 스파이크 결과 (2026-11-11)

스크래치패드의 독립 실행 파일(mixpanel-swift 7.1.0, 앱 코드 변경 없음)로 로컬 캡처 서버와 개발용 프로젝트에 전송해 확인했다.

| 확인 항목 | 결과 |
| --- | --- |
| 재시작 후 큐 유지 | 확인. 오프라인(닫힌 포트)으로 기록하고 종료한 이벤트 2건이 다음 실행에서 전송됐다 |
| `$insert_id`·`time` 지정 | 확인. 넘긴 값이 `/track/?ip=1` 요청에 그대로 실렸다 |
| 실제 자동 속성 | `$os`, `$os_version`, `$model`(`arm64`), `$manufacturer`, `$lib_version`, `mp_lib`, `$app_version_string`, `$app_build_number`, `$screen_width`/`$screen_height`(자동 이벤트), 그리고 SDK가 만든 `$device_id`·`distinct_id`(`$device:<UUID>`) |
| macOS 자동 이벤트 | `$ae_first_open` 기록 확인 |
| 5일 초과 이벤트 | `strict=1`이면 `time, 6.0 days in the past (max 5.0)`로 해당 이벤트만 거부되고 나머지는 받아들여진다. SDK가 쓰는 기본 모드(`ip=1`)는 `{"status":1}`만 돌려준다. 즉 오래된 이벤트는 **오류 없이 버려지고**, SDK는 이를 알 수 없다 |
| 큐 파일 위치 | `~/Library/Caches/<instanceName>_MPDB.sqlite`. 번들별 폴더가 아니라 캐시 폴더 루트라, `instanceName`을 번들 ID처럼 고유하게 지어야 한다 |

구현 시 반영할 점:
- 분석 ID는 SDK의 기기 ID와 별개다. 시작할 때 `identify(distinctId: analyticsId)`로 맞추고, 새 모험(프로필 리셋)에서는 `reset()` 뒤 새 ID로 다시 `identify`한다.
- D2 기준(재시작 후 유지 + `$insert_id`)은 SDK 큐가 충족한다. 그러나 D3의 2,000건 상한과 "5일 경과 폐기 건수 기록"은 SDK 큐로는 지킬 수 없다. 이 차이는 사용자 결정이 필요하다.

## 승인된 기본값

스펙의 D·E 항목이다. 2026-11-11 사용자 승인 결과를 "결정" 열에 적었고, 스펙의 "2026-11-11 결정" 표에도 옮겼다.

| # | 항목 | 내용 | 이유 | 결정 |
| --- | --- | --- | --- | --- |
| D1 | 저장과 이벤트의 경계 | 세이브 저장(`localSave.save`)이 성공한 뒤에 이벤트를 큐에 넣는다. 이벤트 큐를 세이브와 같은 트랜잭션에 넣지 않는다. 저장 직후 앱이 종료되면 이벤트 일부를 잃을 수 있고, 이 손실은 측정 품질 지표로 드러낸다. | 게임 저장이 분석 때문에 실패하거나 커지지 않게 한다(스펙: 분석 실패로 게임을 막지 않음). | 승인 |
| D2 | 큐 구현 | 1단계 스파이크에서 SDK 대기열이 재시작 후에도 남고 `$insert_id`를 지원하면 SDK 대기열을 그대로 쓴다. 둘 중 하나라도 안 되면 `local-v1/analytics-outbox.json`에 직접 큐를 두고 `/track` HTTP로 보낸다. 이때도 자동 속성은 SDK와 같은 항목만 붙인다. | 문서로 확인되지 않은 SDK 동작에 기대지 않는다. | 승인 → 스파이크 결과 SDK 큐 사용 확정 (2026-11-11) |
| D3 | 큐 한도 | Mixpanel SDK 큐(SQLite)를 그대로 쓴다. SDK에는 건수 상한이 없고 재시도 백오프는 60~600초다. 발생 후 5일이 지난 이벤트는 서버가 오류 없이 버리므로, 5일 넘게 오프라인이면 그 기간 이벤트를 잃고 손실 건수도 알 수 없다. | 스파이크에서 SDK 큐가 재시작 후 유지·`$insert_id`를 충족했다. 데스크톱 앱이 5일 넘게 오프라인일 일은 드물어, 직접 큐를 만드는 비용보다 손실 위험이 작다고 판단했다. | 수정 승인 (2026-11-11, 원안: 최대 2,000건·5일 경과 폐기 건수 기록) |
| D4 | 이벤트 ID와 시간 | 발생 시 `eventId`(UUID)를 만들어 `$insert_id`로 보내고, 발생 시각을 `time`으로 보존한다. 재전송은 같은 값을 쓴다. | 스펙의 오프라인 재전송·중복 제거 요구. | 승인 |
| D5 | 시계 어긋남 | v1에서는 격리하지 않는다. 직전 이벤트보다 발생 시각이 5분 넘게 거꾸로 가면 `clockAnomaly: true`를 붙인다. 미래 1시간 초과 이벤트는 Mixpanel이 거부한다. | 정밀한 격리 규칙은 실제 분포를 본 뒤 정한다. | 승인 |
| E1 | 오류 코드 | 세 이벤트 모두 미리 정한 enum 값만 보낸다. `save_result`: `ok`, `encodeFailed`, `writeFailed`, `unsupportedVersion`, `recoveredFromBackup`. `startup_result`: `ok`, `recoveredFromBackup`, `blocked`. `battle_blocked`: 도메인이 거부한 명령의 오류 case 이름. | 자유 형식 메시지·스택 전송 금지(스펙). | 승인 |
| E2 | 전투 진행 불가 판정 | 명시적 오류와 시간 초과를 모두 센다. 사용자 입력을 기다리는 상태(명령 선택·대화 넘기기)는 아무리 오래 멈춰도 세지 않는다. 앱이 스스로 진행해야 하는 상태(애니메이션·처리 중)가 화면에 보이는 채로 30초 넘게 진행되지 않으면 `battle_blocked`(`reason: timeout`)로 기록한다. 같은 전투 단계에서는 한 번만 기록한다. | 스펙이 요구한 "활성 표시 시간·예상 대기 상태 구분" 기준을 이것으로 정한다. 30초는 가장 긴 기술 연출보다 충분히 길다. | 수정 승인 (원안: 명시적 오류만) |
| E3 | 자동 이벤트 | `trackAutomaticEvents = true`. `$ae_first_open`·`$ae_updated`·`$ae_session`을 보조 지표로 수집한다. 이 이벤트들은 의미 있는 행동·첫 UI 진입·재방문 계산에 쓰지 않고, 직접 정의한 이벤트가 기준이다. | Mixpanel 문서는 클라이언트 상태에 의존해 부정확할 수 있다며 권장하지 않는다. macOS에서의 동작은 문서로 확인되지 않아 1단계 스파이크에서 함께 확인한다. | 수정 승인 (원안: 끄기) |
| E4 | 데이터 리전과 보존 | 운영·개발 프로젝트 모두 US 리전(기본). 이벤트 보존 기간은 Mixpanel 요금제 기본값을 따르고, 요금제를 정할 때 다시 확인한다. | 별도 리전 요구가 없다. | 승인 |
| E5 | 프로젝트 토큰 | 커밋하지 않고 빌드 설정(xcconfig·환경 변수)으로 Info.plist에 주입한다. 토큰이 없는 빌드는 계측을 끈 채로 동작한다. | 클라이언트 토큰은 비밀 값이 아니지만 저장소 보안 규칙에 맞춘다. | 승인 |

## 구현 단계

각 단계는 따로 리뷰할 수 있는 단위로 나눈다. macOS 변경은 `make macos-test`로 검증한다.

1. **스파이크 (코드 머지 없음)** — mixpanel-swift를 정확한 버전으로 고정해(Sparkle과 같은 방식) 임시 빌드를 만든다. 개발 프로젝트로 보내 확인할 것: 재시작 후 큐 유지, `$insert_id` 반영, 실제 전송 payload의 자동 속성 목록, macOS에서 자동 이벤트(`$ae_*`)가 언제 발생하는지. 결과에 따라 D2의 분기를 정한다. **완료(2026-11-11):** 위 "1단계 스파이크 결과" 참고.
2. **도메인: 분석 식별자** — `TrainerGame`에 `analyticsId`, 마일스톤·조우 연결용 UUID를 옵셔널 필드로 추가한다. schemaVersion 1 세이브는 필드 없이도 읽혀야 한다. 새 모험이면 새 ID와 리셋 표시를 만든다. 백업 복원과 직전 정상본 복구에서는 ID가 유지되는지 테스트한다. **완료(2026-11-11):** `AnalyticsProfile`(`id`, `origin`: `newAdventure`/`existingSave`)을 `TrainerGame.analyticsProfile`로, 조우 연결용 `WildEncounter.analyticsID`를 추가했다. 두 필드 모두 옵셔널이라 기존 schemaVersion 1 세이브를 그대로 읽는다. 로컬 모드에는 별도의 새 모험(리셋) 흐름이 없고 빈 게임에서 스타팅을 고르는 것이 새 모험이므로, 프로필은 `assignAnalyticsProfileIfNeeded()`가 한 번만 만든다. 스타팅 전 빈 게임이면 `newAdventure`, 이미 포켓몬이 있는 세이브(업데이트 전 사용자)면 `existingSave`다. 백업 복원·직전 정상본 복구는 프로필을 그대로 유지한다. 마일스톤(레벨업·학습·진화) UUID는 생성 지점이 여러 곳이라 4단계에서 이벤트 발행 지점과 함께 추가한다. 검증: `AnalyticsProfileTests` 5개 포함 PetDomain 315개 통과, 앱 빌드 성공, GameSyncClientTests 29개 통과.
3. **앱: 기록기 경계** — App 모듈에 `AnalyticsRecorder` 프로토콜과 Mixpanel 어댑터, 아무것도 하지 않는 구현을 둔다. `TokenUsageStore`에서 `localSave.save`가 성공한 뒤에만 이벤트를 기록한다. 분석 오류는 삼키지 않고 로컬 진단 로그(외부 전송 없음)에 남기되, 게임 흐름은 막지 않는다. **완료(2026-11-11):** `AnalyticsRecorder` 프로토콜, 토큰이 없을 때 쓰는 `DisabledAnalyticsRecorder`, `MixpanelAnalyticsRecorder`(mixpanel-swift 7.1.0 고정, `instanceName` `com.pokeailday.macos.analytics`, 자동 이벤트 켬, `environment` 상위 속성, `$insert_id`·`time`·`metricDefinitionVersion`·`eventSchemaVersion`·`profileOrigin` 첨부)를 추가했다. 앱 시작 시 세이브에 분석 프로필을 부여해 저장한 뒤 `identify`한다. 그래서 첫 실행에도 `game.json`이 생기고, 스타팅 전에 재실행해도 같은 ID가 유지된다. `changeLocal`은 저장이 성공한 뒤에만 이벤트를 기록하며, 경로 검증용으로 `starter_selected` 하나를 연결했다. 토큰은 `apps/macos/Projects/App/Config/Analytics.xcconfig`(빈 값, 커밋됨)가 무시되는 `build/analytics.xcconfig`를 선택적으로 include해 Debug는 `POKEAILDAY_MIXPANEL_TOKEN_DEBUG`, Release는 `_RELEASE`를 쓴다. 현재 Release 토큰은 없어 Release 빌드는 계측이 꺼진다. 패키지 고정은 `apps/macos/.package.resolved`에 반영했다(mixpanel-swift 7.1.0, mixpanel-swift-common 2.0.0). 검증: `AnalyticsRuntimeTests` 3개 포함 GameSyncClientTests 32개 통과, 앱 Debug 빌드 성공, Debug Info.plist 토큰이 개발용 파일과 일치함을 값 출력 없이 확인, `make layout-check` 통과. 기존 `failedSaveDoesNotConsumeMoneyOrPublishStarter`는 시작 시 저장 폴더가 생기므로 실패 주입 전에 폴더를 지우도록 준비 단계만 고쳤다. 실제 앱 실행은 Debug와 Release가 같은 번들 ID·저장 폴더를 써 사용자 세이브에 프로필이 기록되므로 하지 않았다.
4. **이벤트: 1~4순위 + 안정성** — 스펙 이벤트 표의 `app_first_ui_opened`, `starter_selected`, `meaningful_action`, `growth_applied`/`growth_feedback_shown`, `milestone_created`/`milestone_shown`, `battle_started`/`battle_resolved`/`battle_result_shown`, `capture_completed`, `save_result`, `startup_result`, `battle_blocked`. `encounter_available`/`encounter_opened`는 5순위지만 모험 경로 연결에 필요하면 포함한다. 각 이벤트의 발행 지점과 중복 방지(같은 마일스톤은 최초 표시 1회)를 테스트한다. **완료(2026-11-11):**
   - 상태 변화 이벤트(4a): `AnalyticsTransition`이 저장 직전 이전·다음 상태를 비교해 `starter_selected`, `growth_applied`(`source` activity/command), `milestone_created`(`kind` levelUp/moveLearning/evolution), `encounter_available`, `battle_started`, `battle_resolved`(`outcome` won/lost/captured/fled/forfeited), `capture_completed`, `meaningful_action`(battle·manage·gym, `command`)을 만들고, `changeLocal`이 저장에 성공한 뒤에만 기록한다. `save_result`는 실패를 즉시, 성공을 1시간 단위 건수로 보낸다. `startup_result`는 `ok`·`recoveredFromBackup`·`blocked`(+`reason`).
   - 표시 이벤트(4b): 펫 화면이 `AnalyticsDisplay`(패널 열기, 포켓몬 레벨·경험치 표시, 기술 습득 패널, 진화 연출, 조우 화면, 전투 단계)를 보고하고 `AnalyticsDisplayTracker`가 이벤트로 바꾼다. 최초 1회여야 하는 표시(`app_first_ui_opened`, `milestone_shown`, `encounter_opened`)는 세이브의 표시 마커(`analyticsMilestones`, 최대 100개)를 저장으로 소비한 뒤에만 기록해 재시작 후에도 다시 세지 않는다. 첫 UI 마커는 새 모험 프로필에만 만든다. 지나간 조우의 마커는 다음 저장에서 지운다. `growth_feedback_shown`은 마지막으로 화면에 보인 레벨·경험치보다 늘었을 때만, `battle_result_shown`은 결과를 낸 명령의 마지막 전투 단계가 보일 때 한 번 기록한다(실행 중 메모리 기준). 표시 이벤트에는 `surface`(status·party·summary·battle·evolution)를 붙이고, `meaningful_action`(`actionKind: panel`)은 사용자가 직접 연 상태·파티·요약 패널만 센다. 자동으로 열린 패널은 `app_first_ui_opened`에만 쓴다.
   - 전투 진행 불가(4c): 전투 중 명령을 도메인이 상태 변화 없이 거부하면 `battle_blocked`(`reason: rejected`, `command`). 2026-12-29 macOS·Windows 수정부터 트레이너전·속박·상대 특성으로 도망이 금지된 경우는 같은 안내가 반복돼 상태가 그대로여도 제외한다. 도메인에 세분된 오류 case가 없어 E1의 "오류 case 이름" 대신 명령 이름을 보낸다. 자동 진행 단계(전투 연출 재생·입장 애니메이션)가 패널에 보이는 채로 30초 동안 바뀌지 않으면 `battle_blocked`(`reason: timeout`)를 한 번 기록한다. 2026-12-29부터 macOS는 여기에 멈춘 연출 종류(`battlePhase`)와 기록 시점의 게임 창 상태(`panelVisibility`: 보임·가려짐·닫힘)를 함께 보낸다. 화면 꺼짐·잠금도 가려짐에 들어간다. 다른 창의 이름이나 내용은 읽지 않는다. 대화 넘기기·명령 선택·조우 선택 대기는 세지 않는다. Windows는 기존 연출 타이머에서 같은 페이지와 연출이 30초 지속되면 같은 속성을 기록한다. 창 숨김·최소화·화면 꺼짐·잠금 또는 2초를 초과한 타이머 공백은 대기 시간을 끊는다. Windows의 `보임`은 다른 창이 겹쳤는지까지 판별하지 않는다. UI 스레드가 완전히 멈추면 타이머도 실행되지 않으므로 이 이벤트만으로 전체 정지 횟수를 알 수 없다.
   - 범위 밖: 온라인(서버 권한) 경로는 v0.1.0에서 꺼져 있어 표시 이벤트를 연결하지 않았다. 단계 없이 끝난 전투(`resolveVictory` 직접 호출)는 `battle_result_shown`이 없다.
   - 함께 고친 것: 4a의 기술 습득 마일스톤 키가 옵셔널 `moveId`를 그대로 문자열에 넣던 문제(`Optional(…)`)를 고쳤다. 아직 푸시 전이라 기존 세이브 영향은 없다.
   - 검증: `AnalyticsDisplayTrackerTests` 5개, `AnalyticsRuntimeTests` 5개 포함 GameSyncClientTests 45개 통과.
5. **전송 검증** — 오프라인 → 재연결, 재시작, 중복 재전송, 5일 초과 폐기, 큐 포화, Debug/Release 프로젝트 분리, 전투 시간 초과(입력 대기 중에는 기록하지 않음, 자동 진행 단계 30초 초과 시 한 번만 기록)를 테스트한다. 실제 payload를 캡처해 제외 데이터가 없는지 확인한다. 분석 전송이 실패하는 동안에도 게임이 계속 저장·진행되는지 확인한다. **자동 확인 완료, 실기 확인 남음(2026-11-11):** 번들 ID를 바꾼 Debug 빌드와 로컬 캡처 서버(`scripts/analytics-capture-server.py`)로 오프라인 기록·재시작 후 전송·중복 없음·최초 1회·분석 실패 중 저장·한글 값·제외 데이터·Debug/Release 분리를 확인했다. D5의 `clockAnomaly`가 빠져 있어 추가했다(마지막 이벤트 시각을 UserDefaults에 두어 앱을 껐다 켜도 비교한다). 클릭이 필요한 흐름(스타터·패널·전투·패널 숨김)은 [전송 검증 기록](../qa/2026-11-11-analytics-delivery.md)의 체크리스트로 남겼다.
6. **대시보드와 검산** — 작은 가상 코호트로 합집합 활성화, 미성숙 코호트 제외, 8~14일차 창, 주간 이용일(월요일 시작, Asia/Seoul), 마일스톤 중복 제거를 검산한다. 대시보드에는 표본 수와 `metricDefinitionVersion`을 표시한다.

## Mixpanel 한글 표시 (2026-11-11 사용자 결정)

이벤트·속성 이름은 영어 그대로 보내고, Mixpanel Lexicon의 표시 이름(Display Name)으로 한글을 붙인다. Lexicon 표시 이름은 화면에만 적용돼 원본 데이터와 내보내기를 바꾸지 않으므로 나중에 고쳐도 데이터가 이어진다. 속성 값은 Lexicon으로 바꿀 수 없어서 앱이 한글로 보낸다. 앱 코드와 테스트는 영어 코드를 쓰고, `MixpanelAnalyticsRecorder`가 보낼 때 `AnalyticsValueLabel`로 바꾼다. ID·숫자와 표에 없는 값은 그대로 보낸다. E1의 오류 코드도 정해진 한글 값만 보낸다.

Lexicon 등록 대응표(개발·운영 프로젝트 모두, 관리자 권한 필요):

| 이벤트 | 표시 이름 | 이벤트 | 표시 이름 |
| --- | --- | --- | --- |
| `app_first_ui_opened` | 첫 화면 열림 | `battle_started` | 전투 시작 |
| `starter_selected` | 스타팅 포켓몬 선택 | `battle_resolved` | 전투 종료 |
| `meaningful_action` | 의미 있는 행동 | `battle_result_shown` | 전투 결과 표시 |
| `growth_applied` | 성장 반영 | `capture_completed` | 포획 성공 |
| `growth_feedback_shown` | 성장 표시 | `battle_blocked` | 전투 진행 불가 |
| `milestone_created` | 마일스톤 발생 | `save_result` | 저장 결과 |
| `milestone_shown` | 마일스톤 확인 | `startup_result` | 시작 결과 |
| `encounter_available` | 조우 발생 | `$ae_first_open` | 첫 실행(자동) |
| `encounter_opened` | 조우 열람 | `$ae_updated` | 앱 업데이트(자동) |
| | | `$ae_session` | 세션(자동) |
| `app_quit` | 앱 종료 | `app_crashed` | 앱 크래시 |
| `app_update_shown` | 업데이트 안내 표시 | `app_update_started` | 업데이트 시작 |
| `app_update_completed` | 업데이트 완료 | `app_update_failed` | 업데이트 실패 |
| `login_item_registered` | 로그인 시 실행 등록 | `pet_menu_used` | 펫 메뉴 사용 |
| `lounge_entered` | 라운지 입장 | `lounge_facility_used` | 라운지 시설 이용 |
| `lounge_setting_changed` | 라운지 설정 변경 | `encounter_theme_selected` | 대기 화면 테마 선택(종료) |
| `starter_level_up` | 스타팅 포켓몬 레벨업 | `gym_badge_earned` | 관장 배지 획득 |
| `boss_cleared` | 보스 첫 승리 | `token_growth_daily` | 일별 토큰 성장 |
| `token_growth_window` | 토큰 성장 구간 | `token_growth_evolution` | 토큰 성장 후 진화 |
| `github_pet_connect_started` | GitHub 펫 연결 시작 | `github_pet_connected` | GitHub 펫 연결 완료 |
| `github_pet_connect_failed` | GitHub 펫 연결 실패 | `github_pet_setup_needed` | GitHub 펫 추가 설정 필요 |
| `github_pet_published` | GitHub 펫 게시 | `github_pet_disconnected` | GitHub 펫 연결 해제 |

| 속성 | 표시 이름 | 속성 | 표시 이름 |
| --- | --- | --- | --- |
| `source` | 성장 원인 | `panel` | 패널 |
| `levelsGained` | 오른 레벨 수 | `surface` | 표시 화면 |
| `pokemonCount` | 포켓몬 수 | `result` | 처리 결과 |
| `kind` | 마일스톤 종류 | `reason` | 원인 |
| `milestoneId` | 마일스톤 ID | `count` | 건수 |
| `encounterId` | 조우 ID | `profileOrigin` | 프로필 출처 |
| `battleKind` | 전투 종류 | `environment` | 환경 |
| `outcome` | 전투 결과 | `metricDefinitionVersion` | 지표 정의 버전 |
| `actionKind` | 행동 종류 | `eventSchemaVersion` | 이벤트 스키마 버전 |
| `command` | 명령 | `clockAnomaly` | 시계 역행 |
| `petScalePercent` | 펫 크기(%) | `petPinned` | 펫 고정 |
| `petMini` | 미니 펫 | `petShowsName` | 이름 표시 |
| `petShowsExperience` | 경험치 표시 | `battlePhase` | 멈춘 연출 |
| `panelVisibility` | 게임 창 상태 | | |
| `speciesId` | 도감 번호 | `startingLevel` | 시작 레벨 |
| `fromSpeciesId` | 진화 전 도감 번호 | `toSpeciesId` | 진화 후 도감 번호 |
| `fromLevel` | 이전 레벨 | `toLevel` | 이후 레벨 |
| `growthSource` | 스타팅 성장 원인 | `xpGained` | 획득 경험치 |
| `tokenUsageBucket` | 토큰 사용량 구간 | `durationBucket` | 경과 시간 구간 |
| `growthDay` | 성장 날짜(KST) | `growthWindowId` | 성장 구간 ID |
| `unlockedEvolution` | 진화 조건 달성 | `desktopContribution` | 데스크톱 기여 비중 |
| `encounterRulesVersion` | 조우 규칙 버전 | `badge` | 관장 배지 |
| `boss` | 보스 | `backfilled` | 과거 기록 소급 |
| `traffic_type` | 트래픽 구분 | `quitReason` | 종료 방법 |
| `fromBuild` | 이전 빌드 | `targetBuild` | 대상 빌드 |
| `required` | 필수 업데이트 | `canReplace` | 앱 안 업데이트 가능 |
| `inApp` | 앱 안에서 업데이트 | `failedStage` | 실패 단계 |
| `loginItemStatus` | 로그인 시 실행 상태 | `enabled` | 설정 켜짐 |
| `item` | 펫 메뉴 항목 | `from` | 펫 메뉴 경로 |
| `facility` | 라운지 시설 | `claudeCodeFound` | Claude Code 기록 있음 |
| `codexFound` | Codex 기록 있음 | `theme` | 선택한 테마 |
| `previousTheme` | 이전 테마 | `githubPetStatus` | GitHub 펫 상태 |
| `trigger` | 실행 방식 | `newlyShown` | README에 새로 표시 |
| `readmeMini` | README 미니 펫 | `readmeScale` | README 펫 크기(%) |
| `setupNeed` | 필요한 설정 | `connectFailure` | 연결 실패 원인 |
| `disconnectReason` | 연결 해제 원인 | `petRemoved` | README에서 펫 제거 |
| `crashVersion` | 크래시 앱 버전 | `crashBuild` | 크래시 앱 빌드 |
| `exceptionType` | 예외 유형 | `exceptionCode` | 예외 코드 |
| `signal` | 종료 시그널 | `appFrames` | 앱 스택 주소 |
| `appBinaryUUID` | 앱 바이너리 UUID | | |

등록 상태(2026-12-30): 운영과 개발 프로젝트에 이미 수집된 항목만 등록했다. Mixpanel은 한 번도 수집되지 않은 이름을 거부하므로, 운영의 `battlePhase`·`panelVisibility`·`clockAnomaly`와 개발에서 아직 수집되지 않은 항목은 처음 수집된 뒤 등록한다. `encounter_theme_selected`는 테마 선택 기능이 없어져 새 버전이 보내지 않는다.

속성 값 예: `outcome` 승리·패배·포획·도주·기권, `actionKind` 전투·관리·관장·패널 열기, `environment` 개발·운영. 전체 목록은 `AnalyticsValueLabel.swift`이고, `AnalyticsValueLabelTests`가 앱이 보내는 코드마다 한글 값이 있는지 확인한다.

## 문서 영향

- 스펙 체크리스트와 상태를 단계별로 갱신하고, 계측 시작 시 `docs/domain/local-single-player.md`와 `docs/architecture/macos-runtime.md`에 분석 ID·큐 저장 위치를 적는다.
- `AGENTS.md`의 "명시적 제품 결정 없는 텔레메트리 금지"는 이 스펙의 2026-11-11 결정으로 충족된다. 다른 데이터 경계 문장은 바꾸지 않는다.
- 웹의 개인정보 문구는 사용자 결정에 따라 바꾸지 않는다.
