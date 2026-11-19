# macOS 구조 리팩토링 0·1단계 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 동작을 바꾸지 않고 큰 파일 세 개(`PetView`, `TrainerGame`, `TokenUsageStore`)를 기능 단위로 나누고, `@Observable`로 뷰 재계산 범위를 줄인다.

**Architecture:** 레이어(Domain·Presentation·Platform·App)는 그대로 둔다. 먼저 세이브 호환과 성능 기준선을 고정하고, Observation 전환 뒤 파일을 기능별로 나눈다. 저장된 상태(stored property)를 혼자 쓰는 묶음만 별도 타입으로 뺀다.

**Tech Stack:** Swift 6, SwiftUI, Observation(macOS 14), Swift Testing, Tuist, xcodebuild.

**Spec:** [macOS 앱 구조 단계적 리팩토링](../specs/2026-11-19-macos-architecture-refactor.md)

## Global Constraints

- 동작·문구·연출 타이밍을 바꾸지 않는다. 버그를 찾으면 별도 커밋으로 고치고 Obsidian 계획 노트의 결정 기록에 남긴다.
- 세이브 키·`schemaVersion`·봉인(`LocalSaveCipher`)·합법성 검사를 바꾸지 않는다.
- 새 외부 의존성 없음. 구현이 하나뿐인 프로토콜, 전달만 하는 래퍼를 만들지 않는다.
- 파일은 대체로 400줄 이하, 800줄 초과 금지. 1단계 끝 기준 macOS 소스 전체 줄 수가 기준선보다 늘지 않는다.
- Debug 전용 계측은 Release 빌드에 남기지 않는다. 수집·업로드 경로를 만들지 않는다.
- 커밋은 조각마다 하나, 형식 `refactor(macos): ...`. 시작 전 `git status`로 다른 세션의 변경과 겹치는지 본다.
- 매 커밋 전 아래 "명령"의 세 가지가 통과한다.
- 파일 행 번호는 `66141f5` 기준이다. 앞 Task가 줄을 옮기면 함수 이름으로 다시 찾는다.

## 명령

```bash
# 도메인 (apps/macos에서)
xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination platform=macOS test
# 앱 런타임
xcodebuild -workspace PokeAIlday.xcworkspace -scheme GameSyncClientTests -destination platform=macOS test
# 프레젠테이션 렌더·측정 (저장소 루트)
make ui-check
```

통과 기준: 각각 `** TEST SUCCEEDED **`, 기준선 테스트 수(PetDomain 415, 앱 런타임 61)보다 줄지 않음.

## Review Focus

1. 기존 버전 1·현재 버전 세이브 파일을 새 코드로 열었을 때 값이 같은가. 골든 테스트(Task 1)가 고정한다.
2. `$game` Combine 구독(로그인 항목, 펫 크기)이 Observation 전환 뒤에도 같은 시점에 한 번씩 동작하는가. Task 3의 테스트가 고정한다.
3. `@Observable`에서 `lazy var`·저장 캐시가 관찰 대상이 되어 생기는 불필요한 재계산이나 컴파일 오류. Task 3에서 `@ObservationIgnored`로 처리한다.
4. 파일을 나누면서 `private`을 `internal`로 넓혀 모듈 밖 공개 API가 늘어나는 것. 넓히더라도 `public`은 늘리지 않는다(Task 4~6의 `public` 개수 비교).
5. 배틀 연출 순서·대기. `make ui-check`와 기존 배틀 프레젠테이션 테스트가 고정한다.

---

### Task 1: 세이브 골든 테스트

**Files:**

- Create: `apps/macos/Projects/Domains/Pet/Domain/Tests/SaveCompatibilityTests.swift`

**Interfaces:**

- Consumes: `LocalGameSaveStore`(`save`, `load`), `TrainerGame` 공개 API
- Produces: 이후 모든 Task가 통과해야 하는 세이브 호환 테스트

이 테스트는 지금 코드의 동작을 고정하는 특성 테스트라 처음부터 통과한다. 실패를 보는 단계는 "fixture 한 글자를 바꾸면 실패한다"로 대신한다.

- [ ] **Step 1: 대표 상태 네 개를 만드는 헬퍼와 fixture 생성**

상태: 스타터 직후(`chooseLocalStarter`), 로컬 야생 배틀 중(`applyTokens`로 조우 생성 → `performLocalCommand("startBattle")`), 관장전 중(`performLocalCommand("startGym", item: GymBadge.boulder.rawValue)`), 가방·PC 가득(구매·포획으로 채움). 시드와 `now`는 고정한다. 각 상태를 `JSONEncoder` + `.sortedKeys`로 인코딩한 문자열을 테스트 파일 안 상수로 붙여 넣는다(Resources 설정 변경 없음).

- [ ] **Step 2: 테스트 작성**

```swift
@Test(arguments: SaveFixture.allCases)
func currentCodeReadsAndRewritesFixtureUnchanged(_ fixture: SaveFixture) throws {
    let decoded = try JSONDecoder().decode(TrainerGame.self, from: Data(fixture.json.utf8))
    let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
    #expect(String(decoding: try encoder.encode(decoded), as: UTF8.self) == fixture.json)
}

@Test(arguments: SaveFixture.allCases)
func sealedSaveRoundTripsThroughTheStore(_ fixture: SaveFixture) throws {
    let original = try JSONDecoder().decode(TrainerGame.self, from: Data(fixture.json.utf8))
    let store = LocalGameSaveStore(url: temporaryDirectory().appending(path: "game.json"))
    try store.save(original)
    #expect(try store.load()?.game == original)
}
```

- [ ] **Step 3: 깨지는지 확인**

fixture 하나의 값 하나를 임시로 바꿔 PetDomain 테스트를 돌린다. Expected: `currentCodeReadsAndRewritesFixtureUnchanged` FAIL. 되돌린다.

- [ ] **Step 4: 통과 확인** — PetDomain 테스트. Expected: TEST SUCCEEDED, 테스트 함수 2개 추가(인자 4개씩).

- [ ] **Step 5: 커밋** `test(macos): pin save compatibility with golden fixtures`

### Task 2: 성능·크기 기준선

**Files:**

- Create: `scripts/measure-macos-idle.sh`
- Create: `docs/qa/2026-11-19-macos-refactor-baseline.md`

**Interfaces:**

- Produces: `measure-macos-idle.sh <minutes> <out.csv>` — 실행 중인 `PokeAIlday` 프로세스를 10초마다 `ps -o %cpu=,rss=`와 `footprint -p`로 샘플링해 CSV(시각, CPU%, RSS KB, footprint KB)로 쓰고 끝에 평균·최대를 출력. 프로세스가 없으면 0이 아닌 코드로 종료.

- [ ] **Step 1: 스크립트 작성.** 인자 검증(분은 양의 정수), 프로세스 없음 처리.
- [ ] **Step 2: 1분으로 시험 실행.** Expected: 6줄 CSV, 평균 출력. 앱을 끈 채 실행하면 종료 코드 1.
- [ ] **Step 3: 측정.** Release 빌드 앱으로:
  - 펫만 띄운 30분.
  - 같은 조건에서 Claude Code·Codex 작업을 돌려 토큰 로그가 늘어나는 30분.
  - 로컬 야생 배틀 한 판: Instruments SwiftUI 템플릿의 View Body에서 `PetView` body 횟수, Animation Hitches 개수.
- [ ] **Step 4: 크기 기준선.** `find apps/macos/Projects -name '*.swift' -not -path '*/Tests/*' | xargs wc -l`의 합계와 800줄 넘는 파일 목록, 세 파일의 `public` 선언 수.
- [ ] **Step 5: QA 문서에 기록.** Mac 모델·macOS·빌드 커밋을 함께 적는다.
- [ ] **Step 6: 커밋** `chore(tools): measure macOS idle CPU and memory baseline`

### Task 3: Observation 전환

**Files:**

- Modify: `Presentation/Sources/TokenUsageViewState.swift:18` — `public protocol TokenUsageViewState: AnyObject, Observable`
- Modify: `App/Sources/TokenUsageStore.swift` — `@Observable`, `@Published` 31개 제거, `lazy var syncClient` 등 관찰 불가·불필요 저장값에 `@ObservationIgnored`
- Modify: `Presentation/Sources/PetView.swift:41`, `AccountPanel.swift:11`, `RecoveryItemPanel.swift:5` — `@ObservedObject` 제거(일반 `let`/`var`, 바인딩이 필요하면 `@Bindable`)
- Modify: `App/Sources/PokeAIldayApp.swift:119,138,191` — `$game` 구독 두 곳과 `@ObservedObject var store`
- Test: `App/Tests/` 기존 런타임 테스트 + 새 테스트 1개

**Interfaces:**

- Produces: `TokenUsageStore.onGameChange: ((TrainerGame) -> Void)?` — `game`의 `didSet`에서 호출. 앱이 로그인 항목·펫 크기 갱신에 쓴다. 기존 `removeDuplicates`는 호출하는 쪽에서 이전 값과 비교해 유지한다.
- 그대로 유지: `AppUpdateCoordinator`(`updates.$state`)와 `HGSSInputSourceMonitor`는 `ObservableObject`로 둔다(범위 밖).

- [ ] **Step 1: 실패하는 테스트** (`App/Tests/StoreGameChangeTests.swift`, `PokeAIldayApp.swift`는 테스트 타깃에 없으므로 Store 쪽을 잰다): 로컬 Store에서 스타터를 고르면 `onGameChange`가 스타터가 들어간 게임으로 한 번 호출되고, `dismissConnectionIssue()`처럼 게임이 아닌 값만 바꾸면 호출되지 않는다. Expected: `onGameChange`가 없어 컴파일 실패.
- [ ] **Step 2: 전환 구현.** 위 Files 순서대로. `objectWillChange`를 직접 부르는 곳이 없음을 grep으로 확인.
- [ ] **Step 3: 통과 확인.** 세 명령 모두. Expected: 모두 통과, 새 테스트 포함.
- [ ] **Step 4: 재계산 확인.** Task 2의 배틀 한 판 측정을 Debug에서 다시 해 body 횟수가 줄거나 같은지 QA 문서에 한 줄 추가.
- [ ] **Step 5: 커밋** `refactor(macos): observe the store with Observation instead of Combine`

### Task 4: TrainerGame 분리

**Files:**

- Create: `Domain/Sources/EncounterGauge.swift`
- Create: `Domain/Sources/TrainerGame+Codec.swift` (지금 `CodingKeys`·`init(from:)`·`encode(to:)`, 56–165행)
- Create: `Domain/Sources/TrainerGame+Inventory.swift` (구매·도구·회복, 423–553행)
- Create: `Domain/Sources/TrainerGame+LocalBattleCommand.swift` (`performLocalCommand`, 743–956행)
- Create: `Domain/Sources/TrainerGame+LocalBattleTurn.swift` (등장·교대·경험치·패배·턴 종료, 957–1336행)
- Create: `Domain/Sources/TrainerGame+Storage.swift` (PC 보관함, 1337행~)
- Modify: `Domain/Sources/TrainerGame.swift` — 저장 프로퍼티, 성장·조우, 스타터·파티만 남김(≤400줄)
- Test: `Domain/Tests/EncounterGaugeTests.swift`

**Interfaces:**

- Produces: `struct EncounterGauge { static func advance(credits: Int, remainder: Int, gainedUnits: Int, thresholdCredits: Int) -> (credits: Int, remainder: Int) }` 와 `static let unitsPerCredit = 180`. 토큰 경로(289–294행)와 Desktop 경로(684–691행)의 같은 계산을 대체한다. 특성(`illuminate`·`stench`) 배율과 `gainedUnits` 계산은 호출하는 쪽에 둔다.
- 저장 프로퍼티와 `CodingKeys`는 옮기지 않는다(파일만 이동).

- [ ] **Step 1: 실패하는 테스트** — `EncounterGaugeTests`:
  - `advance(credits: 0, remainder: 0, gainedUnits: 400 * 180, thresholdCredits: 400)` → `(400, 0)`
  - 상한: `gainedUnits`가 넘쳐도 `(400, 0)`
  - 나머지 보존: `advance(credits: 1, remainder: 179, gainedUnits: 1, thresholdCredits: 400)` → `(2, 0)`
    Expected: `EncounterGauge` 없음으로 컴파일 실패.
- [ ] **Step 2: `EncounterGauge` 구현 후 두 호출부 교체.** Expected: PetDomain 전체 통과(조우 테스트 포함).
- [ ] **Step 3: 커밋** `refactor(macos): share the encounter gauge arithmetic`
- [ ] **Step 4: 파일 이동.** 위 범위를 확장 파일로 옮긴다. 다른 파일에서 써야 하는 `private` 멤버만 접근 수준을 `internal`로 넓힌다. `public` 개수는 기준선과 같아야 한다.
- [ ] **Step 5: 통과 확인.** 세 명령 + 골든 테스트. `wc -l`로 모든 새 파일 ≤ 400(LocalBattleTurn은 ≤ 800 허용).
- [ ] **Step 6: 커밋** `refactor(macos): split TrainerGame by feature`

### Task 5: TokenUsageStore 분리

**Files:**

- Create: `App/Sources/TokenUsageStore+LocalSave.swift` (217–322, 964–1007행)
- Create: `App/Sources/TokenUsageStore+GameCommand.swift` (576–665, 1008–1126행)
- Create: `App/Sources/TokenUsageStore+Activity.swift` (789–931행)
- Create: `App/Sources/TokenUsageStore+Online.swift` (54–82, 666–788, 974–1001, 1127–1189, 1234–1317행)
- Create: `App/Sources/TokenUsageStore+Notifications.swift` (1190–1233, 1318행~)
- Modify: `App/Sources/TokenUsageStore.swift` — 저장 프로퍼티, init, `start`, 공용 계산 속성(≤400줄)
- Modify: `App/Project.swift` — `GameSyncClientTests` 타깃의 `sources` 목록에 새 파일 추가(지금 파일을 개별 나열함)

**Interfaces:**

- 분리 규칙: 저장 프로퍼티를 한 파일에서만 읽고 쓰면 그 묶음을 별도 `final class`(`@MainActor`)로 빼고 Store가 하나를 소유한다. 여러 파일이 쓰면 Store에 둔다. 후보는 알림(`notificationTask`, 권한 상태)과 PvP·초대 상태. 결정 결과를 커밋 메시지 본문에 적는다.
- `TokenUsageViewState` 프로토콜은 바꾸지 않는다.

- [ ] **Step 1: 파일 이동(동작 동일).** 접근 수준은 Task 4와 같은 규칙.
- [ ] **Step 2: 통과 확인** — 세 명령. `App/Project.swift` 누락 시 `GameSyncClientTests` 컴파일 실패로 드러난다.
- [ ] **Step 3: 커밋** `refactor(macos): split TokenUsageStore by responsibility`
- [ ] **Step 4: 분리 규칙에 맞는 묶음을 타입으로 추출.** 추출할 때마다 그 묶음의 기존 런타임 테스트를 먼저 돌려 통과를 확인하고, 추출 뒤 다시 확인.
- [ ] **Step 5: 커밋** `refactor(macos): move <묶음> state out of the store`

### Task 6: PetView 분리

**Files:**

- Create: `Presentation/Sources/PetView+BattleInput.swift` (1161–1271행, 배틀 입력·선택)
- Create: `Presentation/Sources/PetView+BattlePlayback.swift` (1447–1710행, 등장·연출 재생)
- Create: `Presentation/Sources/PetView+BattleContent.swift` (1976–2122행)
- Create: `Presentation/Sources/PetView+Party.swift` (832–924, 1272–1340행)
- Create: `Presentation/Sources/PetView+Keyboard.swift` (995–1160행)
- Create: `Presentation/Sources/PetView+Status.swift` (590–800행)
- Create: `Presentation/Sources/PetEvolutionPlayback.swift` (2269–2397행 → 자기 `@State`를 가진 뷰)
- Modify: `Presentation/Sources/PetView.swift` — 상태 선언, `body`, 목적지 이동(≤ 800줄 목표, 가능하면 ≤ 400)

**Interfaces:**

- 확장 파일로 옮기는 멤버가 쓰는 `@State`는 `private`을 떼고 `fileprivate`이 아닌 기본 접근 수준으로 둔다(같은 모듈, `public` 증가 없음).
- 자식 뷰 추출 규칙: 어떤 `@State` 묶음을 한 영역에서만 읽고 쓰면 그 영역을 자기 상태를 가진 자식 뷰로 뺀다. 진화 연출(`EvolutionPlayback`, `evolutionPlayback`)을 첫 대상으로 하고, 나머지는 grep으로 확인한 뒤 같은 규칙으로 판단한다.
- 하네스 규칙 `pet-window.md`의 경로 표기 "Presentation `PetView`"는 `PetView*.swift`를 포함하므로 바꿀 필요 없음. 새 파일 이름이 다른 규칙 경로에 걸리는지 `AGENTS.md` 표로 확인.

- [ ] **Step 1: 파일 이동(동작 동일).**
- [ ] **Step 2: 통과 확인** — 세 명령. `make ui-check`의 PNG에서 배틀·파티·진화 화면이 기준선과 같은지 확인.
- [ ] **Step 3: 커밋** `refactor(macos): split PetView by screen area`
- [ ] **Step 4: 진화 연출을 자식 뷰로 추출.** 먼저 진화 관련 프레젠테이션 테스트(`grep -l Evolution Presentation/Tests`)를 돌려 통과를 확인하고, 추출 뒤 다시 확인.
- [ ] **Step 5: 커밋** `refactor(macos): give evolution playback its own view state`
- [ ] **Step 6: 남은 `@State` 묶음에 같은 규칙 적용.** 하나씩 커밋.

### Task 7: 1단계 관문

**Files:**

- Modify: `docs/qa/2026-11-19-macos-refactor-baseline.md` — 같은 방법으로 다시 잰 값
- Modify: `docs/architecture/macos-runtime.md` — "책임" 절을 새 파일·타입 기준으로
- Modify: `docs/specs/2026-11-19-macos-architecture-refactor.md` — Status, Evidence
- Modify: 볼트 `projects/PokeAIlday/macOS 앱 리팩토링 계획.md` 체크리스트, 결정 기록

- [ ] **Step 1: 재측정.** Task 2의 세 측정과 크기 기준선. Expected: CPU·메모리·body 횟수가 기준선보다 나쁘지 않음, 세 파일 ≤ 800줄, 전체 줄 수 ≤ 기준선, `public` 수 동일.
- [ ] **Step 2: 기준 미달이면** 원인을 QA 문서에 적고 해당 Task로 돌아간다. 관문을 통과한 척 넘어가지 않는다.
- [ ] **Step 3: 문서 갱신**, `git diff --check`, 링크 확인.
- [ ] **Step 4: 2·3단계 진입 여부를 사용자에게 보고.** spec의 진입 조건 각각에 대해 관찰한 근거를 붙인다.
- [ ] **Step 5: 커밋** `docs(macos): record the stage-1 refactor gate`
