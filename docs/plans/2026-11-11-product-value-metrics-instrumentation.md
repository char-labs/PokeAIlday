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

## 승인된 기본값

스펙의 D·E 항목이다. 2026-11-11 사용자 승인 결과를 "결정" 열에 적었고, 스펙의 "2026-11-11 결정" 표에도 옮겼다.

| # | 항목 | 내용 | 이유 | 결정 |
| --- | --- | --- | --- | --- |
| D1 | 저장과 이벤트의 경계 | 세이브 저장(`localSave.save`)이 성공한 뒤에 이벤트를 큐에 넣는다. 이벤트 큐를 세이브와 같은 트랜잭션에 넣지 않는다. 저장 직후 앱이 종료되면 이벤트 일부를 잃을 수 있고, 이 손실은 측정 품질 지표로 드러낸다. | 게임 저장이 분석 때문에 실패하거나 커지지 않게 한다(스펙: 분석 실패로 게임을 막지 않음). | 승인 |
| D2 | 큐 구현 | 1단계 스파이크에서 SDK 대기열이 재시작 후에도 남고 `$insert_id`를 지원하면 SDK 대기열을 그대로 쓴다. 둘 중 하나라도 안 되면 `local-v1/analytics-outbox.json`에 직접 큐를 두고 `/track` HTTP로 보낸다. 이때도 자동 속성은 SDK와 같은 항목만 붙인다. | 문서로 확인되지 않은 SDK 동작에 기대지 않는다. | 승인 |
| D3 | 큐 한도 | 최대 2,000건. 발생 후 5일이 지난 이벤트는 보내지 않고 버린 뒤 개수만 센다. 큐가 가득 차면 `meaningful_action`부터 오래된 순으로 버리고, 퍼널·안정성 이벤트는 마지막까지 남긴다. 재시도는 지수 백오프로 최대 1시간 간격. | Mixpanel `/track`의 5일 한도에 맞춘다. 사용자당 하루 이벤트가 수십 건 수준이라 2,000건이면 며칠 오프라인도 견딘다. | 승인 |
| D4 | 이벤트 ID와 시간 | 발생 시 `eventId`(UUID)를 만들어 `$insert_id`로 보내고, 발생 시각을 `time`으로 보존한다. 재전송은 같은 값을 쓴다. | 스펙의 오프라인 재전송·중복 제거 요구. | 승인 |
| D5 | 시계 어긋남 | v1에서는 격리하지 않는다. 직전 이벤트보다 발생 시각이 5분 넘게 거꾸로 가면 `clockAnomaly: true`를 붙인다. 미래 1시간 초과 이벤트는 Mixpanel이 거부한다. | 정밀한 격리 규칙은 실제 분포를 본 뒤 정한다. | 승인 |
| E1 | 오류 코드 | 세 이벤트 모두 미리 정한 enum 값만 보낸다. `save_result`: `ok`, `encodeFailed`, `writeFailed`, `unsupportedVersion`, `recoveredFromBackup`. `startup_result`: `ok`, `recoveredFromBackup`, `blocked`. `battle_blocked`: 도메인이 거부한 명령의 오류 case 이름. | 자유 형식 메시지·스택 전송 금지(스펙). | 승인 |
| E2 | 전투 진행 불가 판정 | 명시적 오류와 시간 초과를 모두 센다. 사용자 입력을 기다리는 상태(명령 선택·대화 넘기기)는 아무리 오래 멈춰도 세지 않는다. 앱이 스스로 진행해야 하는 상태(애니메이션·처리 중)가 화면에 보이는 채로 30초 넘게 진행되지 않으면 `battle_blocked`(`reason: timeout`)로 기록한다. 같은 전투 단계에서는 한 번만 기록한다. | 스펙이 요구한 "활성 표시 시간·예상 대기 상태 구분" 기준을 이것으로 정한다. 30초는 가장 긴 기술 연출보다 충분히 길다. | 수정 승인 (원안: 명시적 오류만) |
| E3 | 자동 이벤트 | `trackAutomaticEvents = true`. `$ae_first_open`·`$ae_updated`·`$ae_session`을 보조 지표로 수집한다. 이 이벤트들은 의미 있는 행동·첫 UI 진입·재방문 계산에 쓰지 않고, 직접 정의한 이벤트가 기준이다. | Mixpanel 문서는 클라이언트 상태에 의존해 부정확할 수 있다며 권장하지 않는다. macOS에서의 동작은 문서로 확인되지 않아 1단계 스파이크에서 함께 확인한다. | 수정 승인 (원안: 끄기) |
| E4 | 데이터 리전과 보존 | 운영·개발 프로젝트 모두 US 리전(기본). 이벤트 보존 기간은 Mixpanel 요금제 기본값을 따르고, 요금제를 정할 때 다시 확인한다. | 별도 리전 요구가 없다. | 승인 |
| E5 | 프로젝트 토큰 | 커밋하지 않고 빌드 설정(xcconfig·환경 변수)으로 Info.plist에 주입한다. 토큰이 없는 빌드는 계측을 끈 채로 동작한다. | 클라이언트 토큰은 비밀 값이 아니지만 저장소 보안 규칙에 맞춘다. | 승인 |

## 구현 단계

각 단계는 따로 리뷰할 수 있는 단위로 나눈다. macOS 변경은 `make macos-test`로 검증한다.

1. **스파이크 (코드 머지 없음)** — mixpanel-swift를 정확한 버전으로 고정해(Sparkle과 같은 방식) 임시 빌드를 만든다. 개발 프로젝트로 보내 확인할 것: 재시작 후 큐 유지, `$insert_id` 반영, 실제 전송 payload의 자동 속성 목록, macOS에서 자동 이벤트(`$ae_*`)가 언제 발생하는지. 결과에 따라 D2의 분기를 정한다.
2. **도메인: 분석 식별자** — `TrainerGame`에 `analyticsId`, 마일스톤·조우 연결용 UUID를 옵셔널 필드로 추가한다. schemaVersion 1 세이브는 필드 없이도 읽혀야 한다. 새 모험이면 새 ID와 리셋 표시를 만든다. 백업 복원과 직전 정상본 복구에서는 ID가 유지되는지 테스트한다.
3. **앱: 기록기 경계** — App 모듈에 `AnalyticsRecorder` 프로토콜과 Mixpanel 어댑터, 아무것도 하지 않는 구현을 둔다. `TokenUsageStore`에서 `localSave.save`가 성공한 뒤에만 이벤트를 기록한다. 분석 오류는 삼키지 않고 로컬 진단 로그(외부 전송 없음)에 남기되, 게임 흐름은 막지 않는다.
4. **이벤트: 1~4순위 + 안정성** — 스펙 이벤트 표의 `app_first_ui_opened`, `starter_selected`, `meaningful_action`, `growth_applied`/`growth_feedback_shown`, `milestone_created`/`milestone_shown`, `battle_started`/`battle_resolved`/`battle_result_shown`, `capture_completed`, `save_result`, `startup_result`, `battle_blocked`. `encounter_available`/`encounter_opened`는 5순위지만 모험 경로 연결에 필요하면 포함한다. 각 이벤트의 발행 지점과 중복 방지(같은 마일스톤은 최초 표시 1회)를 테스트한다.
5. **전송 검증** — 오프라인 → 재연결, 재시작, 중복 재전송, 5일 초과 폐기, 큐 포화, Debug/Release 프로젝트 분리, 전투 시간 초과(입력 대기 중에는 기록하지 않음, 자동 진행 단계 30초 초과 시 한 번만 기록)를 테스트한다. 실제 payload를 캡처해 제외 데이터가 없는지 확인한다. 분석 전송이 실패하는 동안에도 게임이 계속 저장·진행되는지 확인한다.
6. **대시보드와 검산** — 작은 가상 코호트로 합집합 활성화, 미성숙 코호트 제외, 8~14일차 창, 주간 이용일(월요일 시작, Asia/Seoul), 마일스톤 중복 제거를 검산한다. 대시보드에는 표본 수와 `metricDefinitionVersion`을 표시한다.

## 문서 영향

- 스펙 체크리스트와 상태를 단계별로 갱신하고, 계측 시작 시 `docs/domain/local-single-player.md`와 `docs/architecture/macos-runtime.md`에 분석 ID·큐 저장 위치를 적는다.
- `AGENTS.md`의 "명시적 제품 결정 없는 텔레메트리 금지"는 이 스펙의 2026-11-11 결정으로 충족된다. 다른 데이터 경계 문장은 바꾸지 않는다.
- 웹의 개인정보 문구는 사용자 결정에 따라 바꾸지 않는다.
