# Change spec: macOS 앱 구조 단계적 리팩토링

Status: Verified — 1·2·3단계 구현과 관문 측정 완료(2026-11-20). 전체 줄 수 관문만 미달로 수용
Owner: char-yb
Approval: 2026-11-19 사용자 요청. 기능 단위 분리(A)를 먼저 하고, 필요할 때만 경계 추상화(B)와 기능별 리듀서(C)를 단계적으로 얹는다.
Current contract: [macOS 상태·표시·자원 수명](../../architecture/macos-runtime.md), [타입 있는 게임 상태](../../architecture/typed-game-state.md), [모노레포](../../architecture/monorepo.md)
Related plan: [0·1단계 구현 계획](../plans/2026-11-19-macos-architecture-refactor.md) · [2단계 구현 계획](../plans/2026-11-19-macos-online-boundary.md) · [3단계 구현 계획](../plans/2026-11-19-macos-typed-game-commands.md)

## 왜

- 기능 하나를 고치면 다른 곳이 깨진다. 최근 교대 화면·메인 메뉴 복귀 버그는 모두 큰 파일 세 개 안의 상태가 엉켜서 생겼다.
- 지금 느린 화면은 없다. 다만 화면과 연출이 늘어나면 프레임이 떨어지고, 오래 켜 두면 CPU·메모리를 계속 쓸 수 있다.
- 짧은 시간에 많이 만든 코드라 타입 하나와 파일 하나가 너무 많은 일을 한다.

## 현재 관찰 (2026-11-19, 코드 기준)

| 파일                                 | 줄    | 맡은 일                                                                                   |
| ------------------------------------ | ----- | ----------------------------------------------------------------------------------------- |
| `Presentation/Sources/PetView.swift` | 2,401 | 펫·패널 탐색, 배틀 입력, 연출 재생, 파티·가방·PC 흐름. `@State` 63개, `store.` 참조 328곳 |
| `Domain/Sources/TrainerGame.swift`   | 1,521 | 성장, 조우 게이지, 로컬 배틀 명령 12종(문자열), 가방·상점, 코덱                           |
| `App/Sources/TokenUsageStore.swift`  | 1,350 | 게임 상태 발행, 로컬·온라인 명령, 저장, 분석, 알림, 동기화                                |

- `TokenUsageStore`는 `ObservableObject`이고 `@Published`가 31개다. `game`(TrainerGame 전체)이 한 값이라 토큰 스캔(약 2초)이나 게임 변경마다 `PetView` body 전체가 다시 계산된다. 최소 배포 대상은 macOS 14라 Observation(`@Observable`)을 쓸 수 있다.
- 명령은 `performLocalCommand(_ action: String, ...)`로 들어와 복사본에 적용 → 저장 성공 → UI 발행 순서다. 이미 리듀서와 같은 모양이지만 명령 이름이 문자열이다.
- 경계 프로토콜은 이미 있다: `TokenUsageViewState`, `AnalyticsRecorder`, `GameNotificationTransport`, `AppUpdateEngine`. 세이브 저장(`LocalGameSaveStore`)은 구체 타입이다.
- 테스트: PetDomain 415개, 앱 런타임 61개, `make ui-check` 렌더 검사. 세이브 바이트를 고정한 골든 테스트는 없다.

## 목표·비목표·반목표

목표

- 기능 하나를 고칠 때 열어야 하는 파일과 타입을 그 기능 것으로 좁힌다.
- 장기 실행 시 유휴 CPU와 불필요한 뷰 재계산을 줄인다.
- 파일은 대체로 400줄 이하, 800줄을 넘지 않는다. 전체 줄 수는 늘리지 않는다(1단계 끝 기준 비교).

비목표

- 서버(`services/api`)와 웹(`apps/web`). 서버는 이미 모듈러 모놀리스 경계가 있다.
- 동작·문구·연출 타이밍 변경. 리팩토링 중 발견한 버그는 별도 커밋으로 고치고 기록한다.
- 새 외부 의존성(TCA 등).

반목표(기술적으로 돌아가도 실패로 본다)

- 기존 세이브가 열리지 않거나 값이 바뀐다.
- 구현이 하나뿐인 프로토콜, DI 컨테이너, 전달만 하는 래퍼가 늘어 코드가 커진다.
- HGSS 연출 프레임 순서·대기 시간이 달라진다.

## 접근

| 안  | 내용                                                                                                         | 판단                                                                            |
| --- | ------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------- |
| A   | 지금 레이어(Domain·Presentation·Platform·App)를 두고 큰 파일을 기능 단위 타입으로 나눈다. `@Observable` 전환 | **1단계로 채택.** B·C의 단위가 되는 기능 경계를 만든다                          |
| B   | 기능마다 Entity·UseCase·Repository 프로토콜·Presenter, DI 컨테이너                                           | 정석 전체는 채택 안 함. 2단계에서 구현이 둘 이상인 경계에만                     |
| C   | 기능별 State·Action·Reducer로 재작성(TCA 방식)                                                               | 전체 재작성은 채택 안 함. 3단계에서 기능 안쪽 명령만 `enum Action` + `reduce`로 |

B와 C는 둘 다 "명령을 받아 상태를 바꾸는 계층"을 정의하므로 겹치지 않게 나눈다: 기능 안쪽 상태 변경은 C 방식, 바깥 경계(저장·동기화·분석·알림)는 B 방식.

## 단계와 관문

각 단계 끝에 관문을 둔다. 측정값과 "고칠 때 깨진 곳"이 여전히 문제일 때만 다음 단계로 간다. 1단계만으로 충분하면 멈춘다. 다음 단계는 시작 전에 이 문서의 해당 절을 갱신하고 승인받는다.

### 0. 기준선 (1단계 시작 전)

- 세이브 골든 테스트: 대표 상태(스타터 직후, 배틀 중, 관장전 중, 가방·PC 가득) 몇 개를 지금 코드로 인코딩해 fixture로 저장한다. 리팩토링 뒤 같은 fixture를 디코드→인코드한 결과가 의미상 같아야 하고, 지금 코드가 쓴 파일을 새 코드가 읽어야 한다.
- 성능 기준선: 같은 Mac에서 Release 빌드로 측정해 `docs/qa/`에 남긴다.
  - 메뉴를 닫고 펫만 띄운 상태 30분: 평균 CPU %, 메모리(phys footprint).
  - 같은 조건에서 토큰 로그가 계속 늘어날 때.
  - 로컬 야생 배틀 한 판: `PetView` body 평가 횟수(`Self._printChanges()` 또는 signpost 카운트, Debug 전용), 프레임 드롭(Instruments SwiftUI·Animation Hitches).
- 크기 기준선: 모듈별 줄 수, 800줄 넘는 파일 목록.

### 1. 기능 단위 분리 + Observation (A)

1. `TokenUsageStore`와 `TokenUsageViewState`를 `@Observable`로 바꾼다. 뷰는 읽는 값이 바뀔 때만 다시 그려진다. `PetView`의 제네릭 구조는 유지한다.
2. `TrainerGame` 분리. 기능별 값 타입(예: 조우 게이지, 로컬 배틀 명령, 가방·상점, 성장)을 만들고 `TrainerGame`은 조합과 코덱만 맡는다. JSON 키와 `CodingKeys`는 그대로 둔다.
3. `TokenUsageStore` 분리: 저장 실행, 로컬 명령 실행, 분석 기록, 알림, 온라인 동기화를 각 타입으로. Store는 그것들을 묶고 UI에 발행만 한다.
4. `PetView` 분리: 메뉴·배틀·파티·가방·PC 등 목적지마다 자기 `@State`를 가진 뷰로. 목적지 사이 이동만 `PetView`에 남긴다.

각 조각은 동작 변경 없이 하나의 커밋이고, 매 커밋 PetDomain·앱 런타임 테스트와 `make ui-check`가 통과한다.

관문: 기준선과 같은 방법으로 다시 잰다. 세 파일이 800줄 이하이고, 측정값이 기준선보다 나쁘지 않으며, 골든 테스트가 통과하면 완료.

### 2. 경계 추상화 (B) — 2026-11-19 범위 승인

진입 근거: 원래 조건(경계 때문에 깨진 수정, 느린 런타임 테스트)은 충족되지 않았다. 최근 macOS 수정 86건 중 로컬/온라인 경계로 깨진 사례는 0건이고, 앱 런타임 테스트 63개는 12초다. 사용자가 그래도 진행을 택했다.
코드에서 찾은 실제 경계 문제는 `TokenUsageStore.isLocalOnly = true` 상수다. 온라인 경로(`GameSyncClient` 등 전용 파일 약 1,400줄)에는 도달할 수 없는데, 이 상수로 갈리는 분기가 App 51곳·Presentation 41곳에 흩어져 있다. 사용자는 온라인 코드를 지우지 않고 실행기 뒤로 분리하는 쪽을 택했다(제거안, 클라이언트 주입만 하는 안은 기각).

설계:

1. `OnlineGameSession`(App, `@MainActor @Observable final class`)이 `GameSyncClient`, 온라인 전용 상태(로그인·충돌·동기화 문구·연결 단계·기기 세션·계정 진행·PvP·초대·서버 명령 진행)와 온라인 메서드(`TokenUsageStore+Online.swift` 전체, 각 명령의 온라인 분기)를 가진다. Store 공용 상태(게임·저장·알림·분석)는 `unowned` Store 참조로 쓴다(온라인 코드가 쓰는 Store 훅이 20개를 넘어 클로저 주입은 기각).
2. Store는 `online: OnlineGameSession?`을 가진다. 지금은 항상 `nil`이고 `isLocalOnly`는 `online == nil`이다. 두 경로가 있는 Store 메서드는 맨 앞에서 `if let online { online.x(...); return }`로 넘기고, 나머지는 로컬 본문만 남는다.
3. Presentation은 온라인 상태를 `OnlineViewState` 프로토콜(Presentation 모듈, `TokenUsageViewState`와 같은 이유로 모듈 경계에 필요)로 읽는다. `TokenUsageViewState`의 온라인 멤버 14개는 `var online: (any OnlineViewState)? { get }` 하나로 바뀌고, 뷰의 `isLocalOnly` 분기는 `store.online == nil`이 된다.
4. 로컬 동작, 세이브, 분석 이벤트 이름은 바꾸지 않는다. 온라인 경로는 도달할 수 없으므로 컴파일과 기존 `GameSyncClient` 테스트로만 지킨다.

비용: 줄 수는 줄지 않고 새 타입·프로토콜 머리만큼 조금 는다. 온라인 경로는 실행 검증이 없다.

관문: Store 파일들에서 `syncClient`와 온라인 전용 상태가 사라지고, `isLocalOnly` 분기가 `online` 한 곳 판정으로 모이며, 1단계와 같은 테스트·`ui-check`·골든 테스트가 통과한다.

### 3. 기능별 Action·리듀서 (C) — 2026-11-19 범위 승인

진입 근거: 최근 수정 중 잘못된 화면의 명령 버그가 여러 건이다(교대 화면의 포기·기술, 도망 뒤 메뉴 복귀, 진화 확인). 2026-11-19 사용자 승인.
조사 결과 화면은 이미 타입 있는 Store API(`useMove(at:)`, `throwBall(_:)`, `switchGym(to:)` 등)를 부른다. 문자열 명령은 Store와 Domain 사이(`performGameCommand`·`performLocalCommand`), 서버 요청, 분석 값, 테스트 163곳에만 있다.

설계:

1. PetDomain에 `public enum GameCommand: Equatable, Sendable`을 둔다. 로컬 명령은 `startBattle`, `startGym(GymBadge)`, `switchGym(to: UUID)`, `forfeitGym`, `runAway`, `strike(slot: Int?)`, `capture(ball: InventoryItem)`, `purchase(InventoryItem, quantity: Int)`, `useItem(InventoryItem, on: UUID?, moveSlot: Int?)`, `rest`, `resumeEntry`, `resumeFainted`, `refreshLearning`이다. 보존된 온라인 경로만 쓰는 명령(`encounter`, `claimEncounterNotification`, `learnMove`, `chooseActive`, `release`, `acceptEvolution`, `cancelEvolution`, `takeControl`)도 같은 enum에 둔다.
2. `name`은 지금의 문자열을 그대로 돌려준다. 분석 값·DEBUG 로그·서버 요청은 이 문자열을 쓴다. 서버 요청 필드(`item`, `pokemonID`, `moveSlot`)는 `GameCommand`가 만든다.
3. `TrainerGame.performLocalCommand(_ command: GameCommand, now:seed:onStep:)`와 `TokenUsageStore.performGameCommand(_ command: GameCommand)`가 문자열 판정을 대신한다. Store의 문자열 집합(`battleCommands`, 피드백·차단 목록)은 enum 속성이 된다.
4. 문자열을 받던 메서드는 남기지 않는다. 테스트도 타입 있는 명령으로 바꾼다.

동작: 잘못된 문자열·누락된 인자로 생기던 경로(알 수 없는 도구 이름, 빠진 슬롯)는 타입으로 막히고, 그 밖의 판정·메시지·분석 값은 같다.

관문: 문자열 명령 판정(`case "strike"` 등)과 `performLocalCommand("…")` 호출이 소스·테스트에서 0곳, 1·2단계와 같은 테스트·`ui-check`·골든 테스트 통과.

## 제약

- 세이브 호환: 키 이름·버전·봉인(`LocalSaveCipher`)·합법성 검사를 바꾸지 않는다. 형식을 바꿔야 하면 이 문서를 벗어나므로 별도 결정을 받는다.
- 로컬 처리 원칙: 수집·업로드 경로를 새로 만들지 않는다(`AGENTS.md`). Debug 전용 계측은 Release에 남기지 않는다.
- HGSS 연출: 프레임 대기·순서는 `docs/qa/2026-11-09-hgss-frame-parity.md`와 기존 테스트를 기준으로 유지한다.
- 하네스 규칙(`pet-window.md`, `hgss-ui-layout.md`, `session-activity.md`)이 가리키는 파일 이름이 바뀌면 같은 변경에서 볼트 규칙과 `AGENTS.md` 표를 고친다.
- 큰 파일을 나누는 동안 다른 세션이 같은 파일을 고칠 수 있다. 조각마다 시작 전에 작업 트리를 확인하고 짧게 커밋한다.

## 구현자에게 남긴 것

- 기능 타입의 정확한 이름과 경계, 파일 배치(같은 모듈 안 하위 폴더 여부)는 1단계 계획에서 코드를 읽고 정한다.
- 분리 순서는 위(Observation → TrainerGame → Store → PetView)를 기본으로 하되, 앞 조각이 뒤 조각을 막으면 계획에서 바꾸고 이유를 적는다.

## Evidence and completion

- Targeted checks and acceptance evidence: 단계별 관문 측정 기록(`docs/qa/`), 골든 세이브 테스트, PetDomain·앱 런타임 테스트, `make ui-check`.
- Verification scope/date and skipped checks: 2026-11-19 1단계(`9871aad`..`cc9c1a4`, 히스토리 재작성 전 `414932d`..`c268924`), 2단계(`320a064`), 3단계(`659de86`). 매 단계 PetDomain·PetPresentation·`GameSyncClientTests`·앱 빌드·`make ui-check` 통과. 2026-11-19~20 관문 측정(기준선 `9871aad`과 같은 소스의 `4d4fae8`, 현재 `30fbfc3`, Release와 같은 `wholemodule` 측정용 빌드, [QA](../../qa/2026-11-19-macos-refactor-baseline.md)): 배틀 한 판의 View body 갱신 8,046 → 7,115회, `PetView` body 240 → 219ms, Hitches 늘지 않음. 트랜스크립트 4배 30분에서 CPU 16.4 → 2.5%, 메모리 증가 없음. 조용한 환경 10분×3회에서 CPU 0.12 → 0.04%(펫만), 2.56 → 2.57%(로그 증가), 메모리 같음. 건너뛴 것: Release 서명 빌드 측정(소유자 전용 도구 필요, 대신 Debug 구성에 `-O`·`wholemodule`), 같은 Mac의 다른 앱 부하 통제.
- Gate result: 세 파일 800줄 이하·`public` 수 같음·골든 테스트·측정값 관문은 통과. 전체 줄 수 관문(늘지 않음)은 미달이다(1단계 +155줄 +0.44%, 2단계 +7줄, 3단계 +113줄). 늘어난 줄은 확장 파일 머리와 `GameCommand`의 이름·서버 필드 표이고, 구조 개선을 되돌리지 않으므로 미달인 채로 수용한다.
- Current contracts/tests/ADR/QA updated: `macos-runtime.md`의 상태·표시 책임 절(Observation, 확장 파일, `OnlineGameSession`, `GameCommand`), `SaveCompatibilityTests` 골든 세이브, QA 측정 기록.
- Unresolved follow-ups: 없음. 기록만 남긴 것: Debug 기본 `singlefile` 빌드에서는 확장 파일로 옮긴 `some View` 프로퍼티를 런타임에 해석해 `PetView` body가 약 2.5배 느리다(배포 빌드는 해당 없음). 춤 렌더링(30fps, 메인 스레드 약 1.5~2%)은 지금 상태를 유지하기로 했다.
