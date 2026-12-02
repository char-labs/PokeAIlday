# 로컬 배틀 재생 분리 계획

> 상태: Task 0-6 구현 완료, Task 7(실제 앱 비교·보관) 남음. 단계는 체크박스로 추적한다.

**Goal:** 로컬 배틀 대사의 재생 루프·상태·기술 프레임 계산, 결과 대사 만들기, 로컬 설정 항목 순서를 각자 한 곳으로 모아, 화면 동작을 바꾸지 않고 자동 넘김(#6)이 붙을 자리를 만든다.

**Architecture:** 시간 루프는 `FramePacing.play`, 재생 상태는 `LocalBattlePlayback`(`LinkBattlePlayback`처럼 `@State`에 두는 값 타입), 기술·HP 프레임은 `LocalMoveTimeline`이 맡는다. 어떤 연출을 틀고 언제 다음 대사로 넘길지는 `PetView`에 남는다. 배틀 결과 대사는 `PetDomain`의 순수 함수가, 설정 항목 순서는 `LocalSettingsRow` 목록 하나가 정한다.

**Tech Stack:** Swift, SwiftUI Observation, Swift Testing, Tuist.

**Spec:** 새 동작이 없어 변경 명세를 쓰지 않는다([절차](../operations/sdd-pilot.md)). 배경은 [#6](https://github.com/char-labs/PokeAIlday/issues/6), 지킬 계약은 [로컬 모험](../domain/local-single-player.md)의 연출 절이다.

## Global Constraints

- 보이는 동작, 연출 길이, 대사 순서, 저장 값, 문구를 바꾸지 않는다.
- 늦은 프레임은 건너뛰고 마지막 프레임은 항상 그린다(로컬 모험 계약).
- `S` = `apps/macos/Projects/Domains/Pet/Presentation/Sources`, `T` = 같은 패키지의 `Tests`.
- 제외: 등장·관장 컷인·온라인 루프 3개, `destination` 등 화면 이동 상태, `battleMenu`·`battleCursor`, 배틀 계산, 자동 넘김.
- PR #4가 고치는 배틀 파일은 없다. `PetView.swift`는 재생 `@State` 4줄과 대체 1줄만 고친다.
- PR #4는 `TokenUsageStore+GameCommand.swift`와 `PetView+Panels.swift` 427-447행도 고친다. Task 6은 291-322행, Task 5는 134-165행만 옮기고, 둘 중 먼저 병합되는 쪽에 맞춰 다시 올린다.
- 결과 대사 표시(자동 넘김이 멈출 페이지)는 #6에서 단다. 여기서는 옮기기만 한다.

## Review Focus

- 취소된 재생이 다음 대사로 넘어가면 안 된다(Task 1).
- 다단 공격은 타격 사이에도 busy를 유지해야 한다(Task 2, 기존 `defer` 유지).
- 교체·포획·퇴장은 넘긴 뒤 busy를 풀고, 빈 경험치 페이지는 busy를 푼 뒤 넘긴다(Task 2, `defer` 순서 유지).
- 패배 연출은 끝나도 마지막 프레임을 지우지 않는다(Task 2).
- 앞 step의 프레임이 새 step 위에 보이면 안 된다(Task 3).
- 포획 결과는 줄바꿈이 있어도 한 페이지, 이미 나온 대사는 다시 붙이지 않는다(Task 6).
- 설정 커서가 언어 수가 바뀌어도 업데이트 확인 버튼에 닿아야 한다(Task 5).

---

### Task 0: 시작 조건

- [x] [#12](https://github.com/char-labs/PokeAIlday/issues/12)에서 이 분리 범위를 오너와 합의한다(`CONTRIBUTING.md` 2·4절).
- [x] `git submodule update --init private-assets` (HTTPS 주소가 실패해 이 worktree 로컬 설정만 메인 체크아웃 경로로 바꿨다), `make private-assets`
- [x] `cd apps/macos && tuist generate --no-open`(worktree에서는 `.git`이 파일이라 루트를 못 찾는다. 임시 `Tuist.swift`를 두고 생성한 뒤 지운다), 이어서 `PetPresentation` scheme 테스트를 돌려 변경 전 결과를 기록한다. 기록: 826개 중 픽셀 비교 4개 실패(`namingPromptKeepsEqualFrameEdges`, `originalParticleProgramDrivesTheSceneLengthsAndRendersEveryPhase`, `shopSlotDrawsTheOriginalIconPixelForPixel`, `tradeSequenceRendersEveryPhase`)

### Task 1: 시간 루프 하나

**Files:** Modify `S/FramePacing.swift` · Create `T/FramePacingPlayTests.swift`

**Produces:** `@MainActor static func play(last: Int, nanoseconds: Int64, draw: (Int) -> Void) async -> Bool`. `0...last`를 재생하고 끝까지 가면 `true`, 취소되면 `false`.

- [x] 실패하는 테스트를 쓴다.

```swift
@Test func playsEveryTickInOrder() async {
    var ticks: [Int] = []
    let done = await FramePacing.play(last: 3, nanoseconds: 20_000_000) { ticks.append($0) }
    #expect(done && ticks.first == 0 && ticks.last == 3 && ticks == ticks.sorted())
}
@Test func slowDrawingDropsTicksButDrawsTheLast() async {
    var ticks: [Int] = []
    let done = await FramePacing.play(last: 20, nanoseconds: 1_000_000) { ticks.append($0); Thread.sleep(forTimeInterval: 0.05) }
    #expect(done && ticks == [0, 20])
}
@Test func cancelledPlaybackReportsFalse() async {
    let task = Task { @MainActor in await FramePacing.play(last: 1_000, nanoseconds: 20_000_000) { _ in } }
    task.cancel()
    #expect(await task.value == false)
}
```

- [x] `FramePacingPlayTests`만 돌려 컴파일 실패를 확인한다.
- [x] 기존 루프 그대로 구현한다: 틱마다 취소 확인 → `passed`면 건너뜀 → `draw` → 절대 시각까지 대기. 대기 중 취소도 `false`다.
- [x] 테스트 통과를 확인하고 커밋한다: `refactor(macos): add one paced frame loop`

### Task 2: 로컬 루프 9개 교체

**Files:** Modify `S/PetView+BattlePlayback.swift` (행 번호는 계획 작성 시점 기준)

**Consumes:** Task 1의 `FramePacing.play`

- [x] 215, 243, 258, 275, 290, 305, 321, 345, 384행 루프를 바꾼다. `localPlaybackBusy`·`localPlaybackFrame` 대입과 `defer`는 그 자리에 둔다.
- [x] 루프 뒤에 넘기는 4곳(퇴장·패배·교체·포획)은 `guard await FramePacing.play(...) else { return }`로 취소를 막는다.
- [x] `last`와 간격을 그대로 옮긴다: 능력치는 `timeline.duration - 1`, 기술·HP는 `windup + effectFrames + 18`에 33,333,333ns, `playLocalTicks`는 인자 값, 나머지는 16,666,667ns.
- [x] `grep -nE 'for tick in' S/PetView+BattlePlayback.swift` 결과가 등장 컷인·관장 결과 2줄뿐인지 확인한다. (실제로는 파티클 prewarm `for tick in Set(candidates)`까지 3줄이다. 이 줄은 시간 루프가 아니다)
- [x] 빌드 확인 후 커밋했다(전체 테스트는 Task 4 뒤에 돌렸다): `refactor(macos): pace local battle pages with one loop`

### Task 3: 재생 상태

**Files:** Create `S/LocalBattlePlayback.swift`, `T/LocalBattlePlaybackTests.swift` · Modify `S/PetView.swift:120-123`, `S/PetView+BattlePlayback.swift`, `S/PetView+BattleContent.swift`, `S/PetView+Keyboard.swift:37`, `S/PetView+Evolution.swift:58`

**Produces:** `struct LocalBattlePlayback` (계획의 `@Observable` 클래스 대신 기존 `LinkBattlePlayback`과 같은 값 타입으로 했다)

- 저장: `var frame: BattleAnimationFrame?`, `var isBusy = false`, `private(set) var stepID: UUID?`, `private(set) var completedStepID: UUID?`
- `func clear()`: 프레임과 busy만 지운다.
- `func begin(_ id: UUID)`: `completedStepID = nil`, `stepID = id`
- `func complete(_ id: UUID)`: `completedStepID = id`
- `func frame(for id: UUID?) -> BattleAnimationFrame?`: 현재 `currentLocalPlaybackFrame`과 같은 `stepID == id` 비교

- [x] 실패하는 테스트를 쓴다: `begin`이 이전 완료를 지움, 다른 id의 `frame(for:)`은 nil, `clear`가 `stepID`·`completedStepID`를 남김.
- [x] 구현하고 `PetView`의 `@State` 4줄을 `@State var localPlayback = LocalBattlePlayback()` 한 줄로 바꾼다.
- [x] 시작 단계의 `clear`는 guard 앞, `begin`은 등장 연출 뒤에 둔다(현재 174-188행 순서).
- [x] `grep -rnE 'localPlayback(Frame|Busy|StepID)|completedLocalBattleStepID' S`가 0건인지 확인한다(`currentLocalPlaybackFrame`은 대문자라 걸리지 않는다).
- [x] 새 테스트만 돌린 뒤 커밋했다(전체 테스트는 Task 4 뒤에 돌렸다): `refactor(macos): move local battle playback state out of PetView`

### Task 4: 기술·HP 프레임 계산

**Files:** Create `S/LocalMoveTimeline.swift`, `T/LocalMoveTimelineTests.swift` · Modify `S/PetView+BattlePlayback.swift:353-438`

**Produces:** `@MainActor struct LocalMoveTimeline`

- `init?(step: LocalBattleStep, original: HGSSOriginalMovePlayback?, reducedMotion: Bool)`: 현재 353-354행 조건을 만족하지 않으면 nil
- `let duration: Int`, `func frame(at tick: Int) -> BattleAnimationFrame`
- 원작 연출 조회(`HGSSOriginalMovePlayback.cached`)와 파티클 prewarm은 `PetView`에 남긴다. nil 판정은 조회 전에도 필요하므로 `static func plays(_ step: LocalBattleStep) -> Bool`을 둔다.

- [x] 실패하는 테스트를 쓴다.
  - HP만 30→12: `duration == 18`, HP는 tick 0에서 30, tick 18에서 12
  - 원작 연출 없는 기술: `duration == 48`, 상대 HP는 tick 30까지 처음 값, tick 48에서 최종 값
  - 원작 연출 없는 기술: 분신은 tick 29까지 `initialOpponentSubstitute`, tick 30부터 결과 값
  - 동작 줄이기: 원작 연출 없는 공격의 `playerX`가 모든 tick에서 0
  - HP 변화도 기술도 없는 step: `plays`가 false, `init?`이 nil
- [x] 기존 식을 그대로 옮긴다.
- [x] `PetPresentation` 전체 테스트 통과 후 커밋한다: `refactor(macos): split the local move timeline from PetView`

### Task 5: 로컬 설정 항목 목록

**Files:** Create `S/LocalSettingsRow.swift`, `T/LocalSettingsRowTests.swift` · Modify `S/PetView+Panels.swift:134-165`, `S/PetView.swift:145`(주석만)

**Produces:** `enum LocalSettingsRow: Equatable { case notifications, language(LanguagePreference), update }`, `static var all: [LocalSettingsRow]`(알림 → `LanguagePreference.all` 순서 → 업데이트)

- [x] 실패하는 테스트를 쓴다: `all.first == .notifications`, `all.last == .update`, `all.count == LanguagePreference.all.count + 2`, 가운데가 `LanguagePreference.all` 순서.
- [x] `handleSettingsKey`는 `Array(LocalSettingsRow.all.indices)`로 이동하고 `.confirm`은 `all[settingsCursor]`로 분기한다.
- [x] `accountContent`의 포커스 계산 3곳(`== 0`, `settingsCursor - 1`, `count + 1`)을 `all[settingsCursor]` 비교로 바꾼다. 보이는 순서와 문구는 그대로다.
- [x] `grep -n 'LanguagePreference.all.count' S/PetView+Panels.swift`가 0건인지 확인한다.
- [x] `PetPresentation` 전체 테스트 통과 후 커밋한다: `refactor(macos): list local settings rows in one place`

### Task 6: 배틀 결과 대사 만들기

**Files:** Create `apps/macos/Projects/Domains/Pet/Domain/Sources/LocalBattleResultPages.swift`, `apps/macos/Projects/Domains/Pet/Domain/Tests/LocalBattleResultPagesTests.swift` · Modify `apps/macos/Projects/App/Sources/TokenUsageStore+GameCommand.swift:300-322`

**Produces:** `public enum LocalBattleResultPages { public static func appending(to steps: [LocalBattleStep], before: TrainerGame, after: TrainerGame, publishesResultPages: Bool, capturing: Bool) -> [LocalBattleStep] }`. 300-322행의 두 `if`(결과 대사, 퇴장 페이지)를 그대로 옮긴다. `game != before` 확인, 분석 기록, `localBattleSteps` 대입은 앱 계층에 남는다.

- [x] 실패하는 테스트를 쓴다. 기존 `LocalGameRuntimeTests`·`LocalCaptureRuntimeTests`·`LocalBattleExitRuntimeTests`·`LocalGymPrizeRuntimeTests`가 앱 전체로 검사하는 순서를 함수 단위로 고정한다.
  - 승리: `"A\nB"` 메시지면 기존 step 뒤에 `A`, `B`, 마지막에 `fadesBattleOut == true` 한 장
  - 이미 step에 있는 대사는 다시 붙지 않는다
  - 포획: 메시지 전체가 한 페이지(퇴장 페이지의 `opponentCaptured`는 `LocalCaptureRuntimeTests`가 확인)
  - `defeatStage`가 있는 step이 있으면 아무것도 붙지 않는다
  - 배틀이 이어지면(`after.battle != nil`, 같은 상대) 그대로 돌려준다
- [x] 식을 그대로 옮기고 앱 계층은 `steps = LocalBattleResultPages.appending(...)` 한 줄로 바꾼다.
- [x] `PetDomain` 테스트와 앱 런타임 테스트 4개 통과 후 커밋한다: `refactor(macos): build local battle result pages in the domain`

### 검증 기록 (2026-12-02, d2a82a5)

- 전체 테스트는 통과하지 않았다. 실패 목록이 변경 전과 같다.
- `PetPresentation`: 838개 중 4개 실패. Task 0에 기록한 픽셀 비교 4개와 같다.
- `DesktopPetWindow`: 29개 중 `aPetOnTheFloorUnderABottomDockClimbsOntoIt` 1개 실패(두 번 돌려 두 번 모두). 이 타깃은 바꾼 모듈에 의존하지 않는다.
- `PetDomain` 661개, `TokenUsageTracking` 78개, `AppUpdates` 24개, `GameNotifications` 12개, `GameSyncClientTests`(앱 계층) 86개 통과.
- `PokeAIlday` 앱 빌드 성공.
- `make macos-test`는 worktree에서 `tuist generate`가 실패해 scheme을 하나씩 돌렸다.

### Task 7: 마무리 확인

- [ ] `make macos-test`, `git diff --check`
- [ ] 실제 앱에서 야생전 승리·포획·전멸·교체·다단 공격·레벨업, 관장전 승리, 설정 화면 키 이동을 변경 전과 비교한다. 하지 못한 항목은 PR에 적는다.
- [ ] 완료 뒤 이 계획을 `docs/archive/plans/`로 옮기고 목록을 고친다.
