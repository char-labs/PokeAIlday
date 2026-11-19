# macOS 온라인 경계 분리 (2단계) 구현 계획

**Goal:** 도달할 수 없는 온라인 경로를 `OnlineGameSession` 뒤로 모으고, `isLocalOnly` 분기 92곳을 `online == nil` 판정 하나로 바꾼다.

**Spec:** [macOS 앱 구조 단계적 리팩토링](../specs/2026-11-19-macos-architecture-refactor.md) 2절. 앞 단계: [0·1단계 계획](2026-11-19-macos-architecture-refactor.md).

## Global Constraints

- 로컬 동작, 세이브 형식, 분석 이벤트 이름은 바꾸지 않는다.
- 앱은 지금 오프라인 전용이다. 온라인 경로는 컴파일과 기존 `GameSyncClient` 테스트로만 지킨다(2026-11-19 사용자 결정: 온라인 개발은 서버 배포 뒤 따로 요청).
- 매 커밋 PetDomain·PetPresentation·앱 런타임(`GameSyncClientTests`) 테스트, 앱 빌드, `make ui-check`가 통과한다.

## 로컬 모드 불변식

다음 상태는 로컬 모드에서 한 번도 기본값이 아닌 값으로 바뀌지 않는다(쓰기는 모두 `!isLocalOnly` 분기 안에 있다, 2026-11-19 grep 확인). 그래서 화면이 `store.online?.x ?? 기본값`으로 읽어도 로컬 동작은 같다.

`isSignedIn`·`hasSyncConflict`·`accountOperationInFlight`·`battleControlledElsewhere`·`pvpBusy`·`invitationBusy` = false, `connectionPhase` = `.local`, `deviceSessions`·`battleInvitations` = [], `pvpBattle`·`pvpMessage`·`invitationOwnerID`·`invitationMessage`·`battlePresentation` = nil.

## Task 1: 화면이 온라인 상태를 `OnlineViewState`로 읽는다

**Files:** Presentation `TokenUsageViewState.swift`, 새 `OnlineViewState.swift`, `AccountPanel.swift`, `PetView*.swift`; App `TokenUsageStore.swift`.

- `OnlineViewState`(`@MainActor public protocol: AnyObject, Observable`)에 위 상태와 온라인 메서드(`signInAndSync`, `restoreAdventure`, `retryConnection`, `endAccountSession`, `refreshDeviceSessions`, `revokeDeviceSession`, `resolveSyncConflict`, `takeBattleControl`, `acknowledgeBattlePresentation`, PvP·초대 메서드)를 옮긴다.
- `TokenUsageViewState`에서 그 멤버와 `isLocalOnly`를 빼고 `var online: (any OnlineViewState)? { get }`를 넣는다. 따르는 타입이 Store 하나뿐이라 쓰이지 않던 기본 구현도 함께 지운다.
- 뷰: `store.isLocalOnly` → `store.online == nil`, 나머지는 `store.online?.x`(불·배열은 위 기본값으로).
- Store: `var online: (any OnlineViewState)? { nil }`. 기존 온라인 멤버는 Store 안에서만 쓰인 채 남는다.
- 검증: PetPresentation 553, `GameSyncClientTests`, 앱 빌드, `make ui-check`. 커밋 `refactor(macos): read online state through OnlineViewState`.

## Task 2: 온라인 코드를 `OnlineGameSession`으로 옮긴다

**Files:** App 새 `OnlineGameSession.swift`(+필요하면 `OnlineGameSession+*.swift`), `TokenUsageStore*.swift`, `PokeAIldayApp.swift`, `App/Project.swift` 테스트 소스 목록.

- `OnlineGameSession`(`@MainActor @Observable final class: OnlineViewState`)이 `GameSyncClient`, 온라인 전용 상태, `TokenUsageStore+Online.swift`의 메서드, 각 명령의 온라인 분기를 가진다. Store 공용 상태(`game`, 저장, 알림, 분석)는 `unowned let store`로 쓴다.
- Store: `var online: OnlineGameSession?`(항상 nil), `isLocalOnly`는 `online == nil`. 두 경로 메서드는 `if let online { …; return }` 뒤에 로컬 본문만 남긴다.
- 검증: Task 1과 같음 + Store 파일들에 `syncClient`가 없음(`grep -c syncClient TokenUsageStore*.swift` = 0). 커밋 `refactor(macos): move the dormant online path into OnlineGameSession`.

## Task 3: 문서와 관문

- `macos-runtime.md` 로컬 전용 절, spec 2절 상태·증거, QA 기록, 볼트 노트 갱신. 커밋 `docs(macos): record the online boundary split`.
