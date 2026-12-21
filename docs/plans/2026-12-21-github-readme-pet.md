# GitHub 프로필 README 대표 펫 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 파티 1번 펫이 걷고, 뛰고, 춤추는 GIF를 만들고, 한 번 GitHub에 연결하면 공개 상태가 바뀔 때마다 앱이 사용자 프로필 저장소에 자동으로 올린다.

**Architecture:** GitHub 통신, README 블록 병합, 반영 판단은 새 Platform 모듈 `GitHubProfilePet`(PetDomain만 의존, 순수 로직과 주입 가능한 HTTP 전송)에 둔다. GIF 렌더링과 GitHub 화면은 `PetPresentation`에서 데스크톱 펫 그림 코드를 재사용한다. App이 Keychain, `TokenUsageStore.gameChanges`, Info.plist의 Client ID를 묶는다.

**Tech Stack:** Swift 6, SwiftUI `ImageRenderer`, ImageIO(`CGImageDestination`), `URLSession`, `Network`(`NWPathMonitor`), Swift Testing, Tuist.

**Spec:** [docs/specs/2026-12-21-github-readme-pet-gif.md](../specs/2026-12-21-github-readme-pet-gif.md), 사용자 안내 [docs/guides/github-profile-pet.md](../guides/github-profile-pet.md)

## Global Constraints

- 새 의존성 없음. macOS 14.0.
- Client ID는 git에 두지 않는다. 빌드 설정 `POKEAILDAY_GITHUB_APP_CLIENT_ID`(기본값 빈 문자열, `Config/Analytics.xcconfig`)를 Info.plist 키 `PokeAIldayGitHubClientID`로 넣고, 값은 Git 제외 `build/owner-build.xcconfig`에 있다. 비어 있으면 연결 기능을 숨기고 **GIF로 저장**만 보인다.
- GitHub App slug `pokeailday`. 설치 URL `https://github.com/apps/pokeailday/installations/new`. 커밋 작성자 `pokeailday[bot] <371698300+pokeailday[bot]@users.noreply.github.com>`, 메시지 `chore: update PokeAIlday pet`.
- 저장소 `<login>/<login>`, 파일 `pokeailday-pet.gif`(맨 위 폴더), README 블록 표식 `<!-- pokeailday-pet:start -->` / `<!-- pokeailday-pet:end -->`, 링크 `https://pokeailday.com/#github-pet`, 대체 텍스트 한국어 `PokeAIlday에서 키우는 내 대표 펫`, 영어 `My PokeAIlday pet`.
- 공개 상태 = 파티 1번(`game.pokemon.first`)의 `appearanceName`, `isShiny`, `progression.profile.level`, 앱 언어. 경험치는 넣지 않는다. 변경 뒤 60초 동안 더 바뀌지 않으면 올린다.
- 사용자가 **GitHub 연결**을 누르기 전에는 네트워크를 쓰지 않는다. GitHub로 보내는 것은 GIF와 README 블록뿐이다.
- 사용자 문구는 해요체, 한·영 `localization-*.json`에 함께 넣는다(`ux-writing.md`, `localization.md`).
- 테스트는 `taskpolicy -b`로 돌리고, 공유 작업 트리의 다른 세션 변경 파일은 건드리지 않는다.
- 커밋 제목은 영어 Conventional Commit, `main`에 직접 커밋한다.

## Review Focus

1. README가 CRLF 줄바꿈이거나 마지막 줄바꿈이 없음 → 블록 밖 바이트가 그대로 남아야 한다. Task 2 테스트.
2. 사용자가 README에서 블록을 직접 지움 → 자동 반영은 GIF만 바꾸고 블록을 되살리지 않는다. 블록은 처음 연결과 **지금 반영**에서만 넣는다(설명서 3절 2항을 이 뜻으로 좁힌다, 제 결정). Task 5 테스트.
3. 프로필 저장소의 기본 브랜치가 보호되어 쓰기가 403/409로 거절됨 → 반영을 멈추지 말고 실패 이유를 화면에 남긴다. Task 5 테스트.
4. 파티가 비거나(전부 맡김) 세이브를 초기화함 → 아무것도 올리지 않고 마지막 GIF를 둔다. Task 1 테스트.
5. Mac이 잠든 사이 액세스 토큰이 만료됨 → 만료 시각과 무관하게 401을 받으면 한 번 갱신하고 다시 시도한다. Task 3 테스트.

---

### Task 1: `GitHubProfilePet` 모듈과 공개 상태·반영 판단

**Files:**
- Create: `apps/macos/Projects/Platform/GitHubProfilePet/Project.swift` (LocalTrade와 같은 모양, bundleId `com.pokeailday.macos.github-profile-pet`)
- Create: `.../GitHubProfilePet/Sources/PublicPet.swift`
- Create: `.../GitHubProfilePet/Tests/PublicPetTests.swift`
- Modify: `apps/macos/Workspace.swift`, `Makefile`의 `macos-test`(GitHubProfilePet 스킴 추가), `apps/macos/Projects/App/Project.swift`(의존성)

**Interfaces:**
- Produces: `public struct PublicPet: Codable, Equatable, Sendable { appearanceName: String; isShiny: Bool; level: Int; language: String }`, `public init?(game: TrainerGame, language: AppLanguage)`(파티가 비면 nil), `public static func needsPublish(current: PublicPet?, published: PublicPet?) -> Bool`(current가 nil이면 false), `public static let quietPeriod: Duration = .seconds(60)`

- [ ] **Step 1: 실패하는 테스트** `aLevelUpNeedsPublishButExperienceDoesNot`(레벨 +1이면 true, 경험치만 바뀌면 `PublicPet`이 같아 false), `anEmptyPartyPublishesNothing`(`init?` nil, `needsPublish(current: nil, published: x) == false`), `theFirstPartySlotIsPublicEvenWhenFainted`(1번 기절, 2번 active여도 1번의 이름).
- [ ] **Step 2:** `tuist generate --no-open` 뒤 `taskpolicy -b xcodebuild -workspace PokeAIlday.xcworkspace -scheme GitHubProfilePet -destination 'platform=macOS' test` → 컴파일 실패.
- [ ] **Step 3:** `PublicPet` 구현.
- [ ] **Step 4:** 같은 명령 → PASS.
- [ ] **Step 5:** 커밋 `feat(macos): add the public profile pet state`.

### Task 2: README 블록 병합

**Files:**
- Create: `.../GitHubProfilePet/Sources/ReadmePetBlock.swift`, `.../Tests/ReadmePetBlockTests.swift`

**Interfaces:**
- Produces: `public enum ReadmePetBlock { static func block(language: AppLanguage) -> String; static func inserting(into readme: String?, language: AppLanguage) -> String?` (블록이 이미 있으면 nil = 바꿀 것 없음, README가 nil이면 블록 + `\n`) `; static func removing(from readme: String) -> String?` (블록이 없으면 nil) `}`

- [ ] **Step 1: 실패하는 테스트**
  - `insertsTheBlockAtTheTopAndKeepsTheRest`: `"# Hi\n\ntext"` → `block + "\n\n# Hi\n\ntext"`.
  - `leavesAReadmeThatAlreadyHasTheBlock`: 블록이 중간에 있으면 nil.
  - `createsAReadmeWhenThereIsNone`.
  - `keepsCRLFAndAMissingFinalNewline`: `"a\r\nb"` 삽입 후 `hasSuffix("a\r\nb")`, 제거 후 원문과 바이트 동일.
  - `removingTakesOnlyTheBlockAndItsBlankLine`.
  - 블록 문자열이 Global Constraints의 표식, 경로 `./pokeailday-pet.gif`, 링크, 한·영 대체 텍스트와 같음.
- [ ] **Step 2:** Task 1 명령 → FAIL. **Step 3:** 구현. **Step 4:** PASS.
- [ ] **Step 5:** 커밋 `feat(macos): merge the profile pet block into a README`.

### Task 3: GitHub 클라이언트(기기 코드 로그인, 토큰 갱신, Contents API)

**Files:**
- Create: `.../GitHubProfilePet/Sources/GitHubClient.swift`, `GitHubTokens.swift`, `.../Tests/GitHubClientTests.swift`

**Interfaces:**
- Produces:
  - `public protocol HTTPTransport: Sendable { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }`, `URLSession` 확장 구현.
  - `public struct GitHubTokens: Codable, Equatable, Sendable { access: String; accessExpiry: Date; refresh: String; refreshExpiry: Date }`
  - `public struct DeviceCode: Sendable { deviceCode, userCode: String; verificationURL: URL; interval: Duration; expiry: Date }`
  - `public enum GitHubError: Error, Equatable { authorizationPending, slowDown, expired, denied, badRefreshToken, unauthorized, notFound, conflict, forbidden, http(Int) }`
  - `public struct GitHubClient { init(clientID: String, transport: HTTPTransport, now: @escaping @Sendable () -> Date); func startDeviceLogin() async throws -> DeviceCode; func pollToken(_ code: DeviceCode) async throws -> GitHubTokens` (`authorization_pending`면 interval 대기 반복, `slow_down`이면 interval + 5초, `expired_token` → `.expired`, `access_denied` → `.denied`) `; func refresh(_ tokens: GitHubTokens) async throws -> GitHubTokens; func login(token: String) async throws -> String; func profileRepoInstalled(token: String, login: String) async throws -> Bool` (`GET /user/installations` 후 각 설치의 저장소 목록에서 `login/login`) `; func repoExists(token: String, login: String) async throws -> Bool; func file(token: String, login: String, path: String) async throws -> (content: Data, sha: String)?; func put(token: String, login: String, path: String, content: Data, sha: String?) async throws; func delete(token: String, login: String, path: String, sha: String) async throws }`
  - 기기 코드는 `https://github.com/login/device/code`, 토큰은 `https://github.com/login/oauth/access_token`(`grant_type` `urn:ietf:params:oauth:grant-type:device_code` / `refresh_token`, 시크릿 없음), API는 `https://api.github.com`, 헤더 `Accept: application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28`. `put`/`delete`는 Global Constraints의 작성자와 메시지를 보낸다. 상태 401/403/404/409·422는 `unauthorized`/`forbidden`/`notFound`/`conflict`.
- [ ] **Step 1: 실패하는 테스트**(가짜 `HTTPTransport`가 요청을 기록하고 정해진 응답을 돌려준다): `pollingWaitsOnPendingAndSlowsDownOnRequest`(pending, slow_down, 성공 순서 → 대기 5초, 10초 기록, 토큰 만료 시각 = now + `expires_in`), `expiredAndDeniedCodesSurface`, `refreshSendsNoSecret`(바디에 `client_secret` 없음, `bad_refresh_token` → `.badRefreshToken`), `putSendsTheBotAuthorAndTheShaWhenReplacing`, `installationListFindsTheProfileRepo`, `statusCodesMapToErrors`.
- [ ] **Step 2–4:** FAIL → 구현(대기는 주입한 `sleep: @Sendable (Duration) async throws -> Void`로, 테스트는 기록만) → PASS.
- [ ] **Step 5:** 커밋 `feat(macos): talk to GitHub with the device flow and contents API`.

### Task 4: GIF 렌더러(데스크톱 펫 그림 재사용)

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Sources/ProfilePetGIF.swift`, `.../Tests/ProfilePetGIFTests.swift`
- Modify: `PetView+DesktopPet.swift`(그림 배치와 스프라이트 자세 계산을 공유 타입으로 꺼냄), `PetStageWalk.swift`(바꾸지 않고 `position`, `lift` 재사용)

**Interfaces:**
- Produces:
  - `struct PetSpritePose: Equatable { bounce: CGFloat; squash: CGSize }`와 `static func pose(at date: Date, dancing: Bool, jump: PetJump?) -> PetSpritePose`. `desktopPetSprite`의 0.36초 춤, 공중에서 춤 멈춤, `PetJump.scale` 계산을 그대로 옮기고 데스크톱도 이것을 쓴다(데스크톱 동작 변화 없음).
  - `PetFigurePlacement`: 지금 `PetView`의 `petArtwork`, `spriteScale`, `desktopPetPlacement` 계산을 `(sprite, spriteMetrics, menuIcon, assetBundle)` 클로저를 받는 구조체로 옮긴다. `PetView`와 GIF가 같은 코드를 쓴다.
  - `enum ProfilePetTimeline { static let duration: TimeInterval; static func frame(at t: TimeInterval) -> (x: CGFloat, right: Bool, jump: PetJump?, lift: CGFloat, dancing: Bool) }`. 순서는 설명서 1절 4항: 오른쪽 걷기(1.5초에 점프), 오른쪽 끝에서 2초 춤, 왼쪽 걷기(중간에 점프), 왼쪽 끝에서 오른쪽을 보고 끝. 걷기 속도는 `PetStageWalk.speed`, 점프는 `PetStageWalk.crouch`/`air`/`lift`.
  - `public struct ProfilePetGIF { init(sprite:spriteMetrics:menuIcon:assetBundle:); @MainActor func render(_ pet: GamePokemon, language: AppLanguage) throws -> Data }`. 장면 폭은 830px 안, 펫은 정수 배율(시작값 2배), 배경 투명, 이름표는 `PetNameplate(showsName: true, showsExperience: false)`, 기절 표시 없음, 프레임 간격 0.05초(시작값), 루프 0.
- [ ] **Step 1: 실패하는 테스트**: `theLoopEndsWhereItStarts`(`frame(at: 0)`과 `frame(at: duration)`의 x, 방향 같음), `theFirstJumpComesWithinTwoSeconds`, `theDanceHappensAtTheRightEnd`, `theGIFLoopsForeverAndStaysUnderOneMegabyte`(테스트 리소스의 가장 큰 스프라이트로 렌더, `kCGImagePropertyGIFLoopCount == 0`, 크기 < 1,048,576, 폭 ≤ 830), `danceAndJumpFramesDifferFromWalkFrames`(픽셀 비교), `theDesktopPoseIsUnchanged`(옛 공식 값과 `PetSpritePose.pose` 비교 몇 점).
- [ ] **Step 2:** `taskpolicy -b xcodebuild ... -scheme PetPresentation -only-testing:PetPresentationTests/ProfilePetGIFTests -only-testing:PetPresentationTests/PetStageWalkTests test` → FAIL.
- [ ] **Step 3:** 구현. 크기 또는 프레임 간격 때문에 1 MB를 넘으면 프레임 간격을 0.08초까지 늘리고, 그래도 넘으면 보고한다.
- [ ] **Step 4:** 같은 명령 PASS. 렌더한 GIF를 `$CLAUDE_JOB_DIR/tmp`에 저장해 밝은·어두운 배경 HTML로 눈으로 확인한다.
- [ ] **Step 5:** 커밋 `feat(macos): render the profile pet GIF from the desktop pet drawing`.

### Task 5: 게시기(처음 연결, 자동 반영, 제거)

**Files:**
- Create: `.../GitHubProfilePet/Sources/GitHubPetPublisher.swift`, `.../Tests/GitHubPetPublisherTests.swift`

**Interfaces:**
- Consumes: Task 1–3.
- Produces:
  - `public protocol GitHubTokenStore: Sendable { func load() -> GitHubTokens?; func save(_ tokens: GitHubTokens) throws; func delete() }`
  - `public enum PublishMode { firstOrManual, automatic }` (`automatic`은 GIF만, `firstOrManual`은 GIF + `ReadmePetBlock.inserting`)
  - `public enum PublishOutcome: Equatable { published, unchanged, needsReconnect, needsProfileRepo, needsInstall, failed(GitHubError) }`
  - `public actor GitHubPetPublisher { init(client: GitHubClient, tokens: GitHubTokenStore, now: @escaping @Sendable () -> Date); func publish(gif: Data, language: AppLanguage, mode: PublishMode) async -> PublishOutcome; func remove() async -> PublishOutcome }`. 액세스 토큰이 60초 안에 끝나거나 401이면 한 번 갱신하고 다시 시도, 갱신 실패면 토큰을 지우고 `needsReconnect`. 409/422는 다시 읽어 한 번 더. GIF 내용이 원격과 같으면 `unchanged`(커밋 없음).
- [ ] **Step 1: 실패하는 테스트**: `firstPublishWritesGifAndBlock`, `automaticPublishLeavesTheReadmeAlone`(블록이 없어도 README PUT 없음, Review Focus 2), `aConflictIsRetriedOnce`, `aProtectedBranchSurfacesForbidden`(Review Focus 3), `a401RefreshesOnceThenRetries`(Review Focus 5), `aDeadRefreshTokenAsksToReconnectAndClearsTokens`, `missingRepoAndInstallAreReported`, `removeDeletesGifAndBlock`, `identicalGifMakesNoCommit`.
- [ ] **Step 2–4:** FAIL → 구현 → PASS.
- [ ] **Step 5:** 커밋 `feat(macos): publish the profile pet to the GitHub profile repo`.

### Task 6: GitHub 화면과 펫 메뉴 항목

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Sources/GitHubPetPage.swift`, `.../Tests/GitHubPetPageTests.swift`
- Modify: `PetMenu.swift`(`case github`, 제목 "GitHub 프로필에 펫 올리기"), `PetView+DesktopPet.swift`(우클릭 메뉴), `App/Sources/PetMenuBarItem.swift`, `PetPage.swift`(펫 페이지에 들어가는 줄), `TokenUsageViewState.swift`, `localization-ko.json`/`localization-en.json`

**Interfaces:**
- Produces: `public protocol GitHubPetViewState: AnyObject, Observable { var githubAvailable: Bool { get }; var githubStatus: GitHubPetStatus { get }; func connectGitHub(); func recheckGitHub(); func publishGitHubNow(); func setGitHubAutoPublish(_ on: Bool); func removeFromGitHub(); func disconnectGitHub(); func saveProfileGIF() }`, `TokenUsageViewState`에 `var githubPet: (any GitHubPetViewState)? { get }`.
- `public enum GitHubPetStatus: Equatable { disconnected, waitingForCode(userCode: String), needsProfileRepo(login: String), needsInstall(login: String), connected(login: String, lastPublished: Date?, lastFailure: String?, autoPublish: Bool), working }`
- 화면 내용은 설명서 2절 2항, 5절 버튼과 문구. `githubAvailable == false`면 미리보기와 **GIF로 저장**만. 파티가 비면 메뉴 항목을 숨긴다.
- [ ] **Step 1: 실패하는 테스트**: 상태마다 보이는 버튼 목록(`GitHubPetPage.actions(for:available:)` 순수 함수), 메뉴 항목이 파티가 비면 빠짐, 한·영 문구 키 존재.
- [ ] **Step 2–4:** FAIL → 구현(HGSS 화면 부품 `pixelPanel`, `HGSSSwitchRow`, 방향키 이동은 `GameListNavigation`) → PASS.
- [ ] **Step 5:** `make ui-check`로 PNG를 만들고 `hgss-ui-layout.md` 기준으로 넘침과 정렬을 확인한다. 새 화면이므로 `ui-qa` 에이전트 검토를 받는다.
- [ ] **Step 6:** 커밋 `feat(macos): add the GitHub profile pet page and menu item`.

### Task 7: App 연결(Keychain, 자동 반영, Client ID, GIF로 저장)

**Files:**
- Create: `apps/macos/Projects/App/Sources/GitHubPetCoordinator.swift`, `apps/macos/Projects/App/Tests/GitHubPetCoordinatorTests.swift`
- Modify: `App/Project.swift`(Info.plist `PokeAIldayGitHubClientID: $(POKEAILDAY_GITHUB_APP_CLIENT_ID)`), `App/Config/Analytics.xcconfig`(`POKEAILDAY_GITHUB_APP_CLIENT_ID =`), `TokenUsageStore.swift`(`githubPet`), `PokeAIldayApp.swift`(생성)

**Interfaces:**
- Consumes: Task 1–6.
- `@MainActor @Observable final class GitHubPetCoordinator: GitHubPetViewState`. `KeychainGitHubTokenStore`(기존 `Keychain`, 키 `github-profile-pet-tokens`, JSON). 마지막 올린 `PublicPet`, 자동 반영 켬/끔, 마지막 반영 시각과 실패 이유는 `UserDefaults`.
  - `gameChanges`를 구독해 `PublicPet.needsPublish`이면 기존 대기를 취소하고 `PublicPet.quietPeriod` 뒤 렌더와 `publish(mode: .automatic)`. 앱 시작, `NWPathMonitor`가 연결을 되찾을 때도 같은 비교.
  - 기기 코드: 코드를 `NSPasteboard`에 넣고 `NSWorkspace.open(verificationURL)`. 프로필 저장소가 없으면 `https://github.com/new?name=<login>&visibility=public`, 설치가 없으면 설치 URL을 연다. `NSApplication.didBecomeActiveNotification`에서 다시 확인.
  - 연결 직후 `publish(mode: .firstOrManual)`.
  - **GIF로 저장**: `NSSavePanel`(기본 이름 `pokeailday-pet.gif`) → 저장 → `ReadmePetBlock.block`의 이미지 줄을 클립보드에 넣고 설명서 문구를 보인다.
  - Client ID가 비면 `githubAvailable == false`, 네트워크 요청 없음.
- [ ] **Step 1: 실패하는 테스트**(가짜 게시기와 렌더러 주입): `aChangeWaitsForTheQuietPeriod`, `rapidChangesPublishOnlyTheLast`, `experienceOnlyChangesPublishNothing`, `offlineChangesPublishOnceOnRecovery`, `autoPublishOffPublishesNothing`, `noClientIDMeansNoNetwork`.
- [ ] **Step 2–4:** FAIL → 구현 → PASS (`-scheme PokeAIlday`의 앱 테스트 대상 중 이 클래스만).
- [ ] **Step 5:** 커밋 `feat(macos): keep the GitHub profile pet in sync`.

### Task 8: 계약 문서, 배포 점검, 실제 확인

**Files:**
- Modify: `docs/architecture/macos-runtime.md`(사용자가 연결한 뒤 GitHub API로 GIF와 README 블록만 쓰는 네트워크 예외), `docs/guides/macos-controls.md`(펫 메뉴 항목), `THIRD_PARTY_NOTICES.md`(펫 스프라이트가 사용자 README GIF에도 담김), `docs/specs/README.md`(목록), `docs/guides/github-profile-pet.md`("배포 전" 줄 정리), `scripts/release-preflight.py`와 `scripts/test-release-preflight.py`(운영 Info.plist의 `PokeAIldayGitHubClientID`가 비어 있으면 실패), `docs/operations/app-updates.md`(배포 Mac의 Client ID 설정 위치)
- [ ] **Step 1:** 프리플라이트 테스트에 빈 Client ID 실패 사례를 더하고 `python3 scripts/test-release-preflight.py` FAIL → 구현 → PASS.
- [ ] **Step 2:** `make layout-check`(문서 링크) PASS.
- [ ] **Step 3: 실제 확인**(`pokeailday-app-qa` 스킬, 격리 홈): 사용자 본인 계정으로 연결은 사용자 승인 후에만 한다. 처음 연결, 게시, 레벨업 뒤 1분 안 자동 반영, 블록을 옮긴 README 유지, 제거, 연결 해제, 밝은·어두운 테마의 프로필 화면.
- [ ] **Step 4:** 설명서 상태와 검증 기록을 갱신하고 커밋 `docs: record the GitHub profile pet contracts`.
- [ ] **Step 5:** `make macos-test` 전체를 돌리고 결과를 보고한다. 설치된 앱을 `open -g`로 다시 띄운다.

### Task 9: 웹 랜딩 `#github-pet` 섹션

**Files:** Modify `apps/web/src/app/landing-page.tsx`, `apps/web/src/app/messages.ts`, `apps/web/src/app/globals.css`, `apps/web/DESIGN.md`, `apps/web/PRODUCT.md`. Create `apps/web/src/app/github-pet-preview.tsx`.

- 가이드 섹션 다음, 헤더 섹션 메뉴에 항목. 한·영 문구는 `messages.ts`.
- 틀은 다른 섹션과 겹치지 않게: 넓은 README 미리보기 창(창 크림, 이중 테두리, 걷기·점프·춤 CSS `steps()` 애니메이션, 모션 감소에서 정지) 아래에 세 단계 가로 줄, 그 아래 한 줄 안내.
- 검증: `pnpm --dir apps/web build`(정적 빌드), 기존 Playwright 시험, `impeccable shot`으로 라이트·밤, 390px·1280px 확인, `impeccable detect --changed`.
- 커밋 `feat(web): add the GitHub profile pet guide section`. 배포하지 않는다(앱 출시 때 함께).
