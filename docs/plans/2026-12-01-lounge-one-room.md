# 라운지 한 방 통합 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 라운지의 1층 세 시설과 지하 통신층을 원작 통신방 벽·바닥으로 짠 한 방으로 바꾸고, 통신 접수를 원작처럼 카운터 문과 안쪽 문으로 들어가는 연출로 만든다.

**Architecture:** 변환 스크립트가 원작 조각으로 한 방 장면(`lounge-1F.json`)과 움직이는 문 두 개(`lounge-gate.json`, `lounge-door.json`), 손으로 쓴 걷기 지도(`lounge-layout.json`)를 만든다. Swift 쪽은 층 개념을 하나로 줄이고, 걷기 상태(`LoungeWalker`)에 입장·퇴장 연출(`LoungeEscort`)을 더해 렌더러가 그 상태로 문을 움직인다.

**Tech Stack:** Python 3 + Pillow/ndspy(`build/lounge-tools/bin/python`), Swift 6 + SceneKit + Swift Testing, Tuist.

**Spec:** [docs/specs/2026-12-01-lounge-one-room.md](../specs/2026-12-01-lounge-one-room.md)

## Global Constraints

- 원작 그림만 쓴다. 새 그림 없음. 원작 고정 커밋 `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.
- 방 칸 좌표(스펙 표): 교환 접수원 (7, 4)·카운터 문/안쪽 문 x 8, 배틀 접수원 (11, 4)·문 x 12, 간호사 (15, 4), PC (18, 5), TV x 2…3 z 4, BP 점원 (1, 6) 물건·(1, 8) 기술머신, 석상 x 2…3 z 11, 냉장고 x 17…18 z 7, 숍 카운터 x 17 z 8…10, 숍 점원 (18, 9), 입구 매트 (15, 11).
- 구현 뒤 바뀐 것: PC는 (3, 3), TV는 x 1…2 z 3으로 옮기고 구석에 고정 NPC 둘을 둔다([스펙 D9](../specs/2026-12-01-lounge-one-room.md)). 아래 Task 2의 PC·TV 좌표는 처음 계획 값이다.
- 카운터 문 `c_pc04_op`/`_cl`: 10프레임, 한 프레임 10°, 0→90°(닫기는 역순). 안쪽 문 `p_door_op`/`_cl`: 10프레임, tx = 프레임(0…9), sx = 1 − 프레임/10.
- 효과음 없음(D1). 통신 대전 회복 규칙은 그대로(D2). 접수 문구 "이쪽으로 들어오세요." / "Please come this way."(D3). 카운터 문은 직원 쪽(북쪽)으로 연다(D4). 프런티어 접수원 없음(D5). 손님은 들어올 때마다 11명 중 다음 4명(D6). 카펫·지역 이름 창 없음(D7). 메뉴 이름 "라운지"(D8).
- 문구는 해요체, 한·영 함께(`localization-en.json`). 새 숫자는 `HGSS.Metrics`가 아닌 필드 상수(칸·프레임)라 해당 타입의 `static let`에 둔다.
- 커밋·푸시는 사용자가 요청할 때만 한다(AGENTS.md). 각 Task 끝은 커밋 대신 `git diff --check` 확인이다.

## Review Focus

- 연출 도중 방향키·클릭·`Enter`·`Esc` — 모두 무시되고 연출이 끝까지 간다(Task 3 테스트).
- 교환·대전 화면을 열자마자 닫음(상대 없음) — 안쪽 문에서 다시 걸어 나오고, 보이지 않는 채 멈추지 않는다(Task 3).
- 진행 중 알림으로 교환을 바로 열고 닫음(연출 없이 들어간 경우) — 퇴장 연출 없이 그 자리 그대로다(Task 3).
- 손님이 연출 길(옆걸음 칸·카운터 문 칸)이나 창구 앞 칸으로 걸어 들어감 — 손님 범위가 이 칸들을 피한다(Task 2).
- 연출 중 메뉴로 나갔다가 라운지를 다시 엶 — 입구 매트에서 보이는 상태로 시작한다(Task 3).

---

### Task 1: 변환 스크립트 — 한 방 장면, 문 두 개, 걷기 지도

**Files:**

- Create: `scripts/lounge_one_room.py` (방 조립: 스파이크 `build5.py`의 `slab`·`insert`·`select`·`shift`·`rotate`·`mirror`·`side_counter`를 옮긴다)
- Modify: `scripts/convert-hgss-lounge-scenes.py` (`main`이 `lounge_one_room.build(...)`를 부른다. `ROOMS`·`FLOORS`·`OPENINGS`·`STAFF_TILES`·`OPENED_TILES`·`FLATTENED`·`BOOTHS`·`BOOTH_SIZE`·`COUNTER_TOP`·`SCREEN_*`·`booth_groups`·`kanto_screen`와 1층 조립을 지운다)
- Delete: `scripts/export-lounge-wayfinding-artwork.py`, 그 출력(`lounge-carpet-*.png`, `lounge-area-window.png`)
- Modify: `apps/macos/Projects/App/Resources/ASSET_SOURCES.md` (라운지 절: 한 방 조립, 문 애니메이션 출처 `a/1/0/8` 41·109 → `a/1/0/6` 219·220·35·36, 빠진 방·부스·카펫)

**Interfaces:**

- Produces (파일, `HGSSLoungeArtwork/scenes/`):
  - `lounge-1F.json` — 지금과 같은 `HGSSLoungeFloorMesh` 형식. 세계 좌표는 지금처럼 칸 (x, z)가 16x…16x+16이다(방 칸 = 전역 칸, 원점 이동 없음). 카운터 문 두 개와 안쪽 문 두 개는 넣지 않는다.
  - `lounge-gate.json`, `lounge-door.json` — 같은 형식(`floor` 값은 `"gate"`·`"door"`). 모델 원점 기준 좌표(원점 = 관절 원점).
  - `lounge-layout.json` — `{"source", "tileSize": 16, "floors": {"1F": {"rows": [...], "heights": [[0…]]}}, "doors": {"trade": {"gate": [x, y, z], "door": [x, y, z]}, "battle": {...}}}`. 문 좌표는 세계 좌표 원점 위치.
- `rows`(20 × 13, `.` 바닥, `M` 매트, `#` 막힘)는 손으로 쓴 상수 `LAYOUT_ROWS`다. 스펙 표의 소품·카운터·직원 칸과 의자 줄을 막고, 연출 길(x 8·12의 z 2…5)은 막는다(연출만 지나간다).

- [ ] **Step 1: 문 애니메이션 자기 검사 쓰기** — `lounge_one_room.py`에 `read_joint_animation(path) -> list[dict]`(스파이크 `bca.py`를 옮김)와 `check_door_animations(art)`를 둔다. 단언: `219.bin` 회전이 프레임 k에서 cos(10k°)·sin 크기 sin(10k°)(오차 0.01), `220.bin`은 역순, `35.bin`의 tx == [0…9], sx == [1.0, 0.9, …, 0.1], `36.bin`은 역순.
- [ ] **Step 2: 검사만 실행해 통과 확인** — Run: `build/lounge-tools/bin/python -I -c "import sys; sys.path.insert(0,'scripts'); import lounge_one_room as r; r.check_door_animations(r.ART)"` Expected: 출력 없이 종료 코드 0.
- [ ] **Step 3: `build(art, manifest, light, scenes, texture_files) -> (meshes, materials, layout_floor, doors)` 구현** — 스파이크 v5(`build5.py`, `LINK = 3`, 열 삽입 x 14에 3칸, 행 11 제거, 숍 옆벽 카운터, 문양 이동)를 GZ 0으로 옮긴다. 카운터 문(`counter_pc04`, 원래 방 칸 (4, 5)·(8, 5))과 안쪽 문(`door_wi01`, (5, 2)·(9, 2))은 `DROPPED_PROPS`로 빼고 각 원점 위치(`-178/-114 + 48`, 5, −168; `-168/-104 + 48`, 0, −216 → 세계 좌표는 `+256`)를 `doors`로 돌려준다. 벽 밖 조각(타일 x < 0 또는 > 19)은 버린다.
- [ ] **Step 4: `main` 교체** — 장면 폴더 정리·배우 시트 복사·`exit_arrow`·`shadow`는 그대로 두고, 층 반복 대신 `build`를 한 번 불러 `write_scene(scenes, "1F", …)`, 문 두 개를 `write_scene(scenes, "gate"/"door", …)`, `check_door_animations`, 레이아웃을 쓴다.
- [ ] **Step 5: 변환 실행** — Run: `build/lounge-tools/bin/python scripts/convert-hgss-lounge-scenes.py && python3 scripts/prepare-private-assets.py` Expected: `1F … meshes`, `gate …`, `door …` 줄이 찍히고 `apps/macos/Projects/App/Resources/HGSSLoungeArtwork/scenes/`에 `lounge-B1F.json`·`lounge-carpet-*`·`lounge-area-window.png`가 없다.
- [ ] **Step 6: 걸음 수 기록** — `LAYOUT_ROWS`에서 입구 (15, 11)부터 각 창구 앞 칸(Task 2 `LoungeSpot.all`의 stand)까지 BFS 걸음 수를 스크립트 끝에 출력하고, 그 값을 Task 2 테스트에 그대로 쓴다. 어느 창구든 닿지 않으면 변환이 `assert`로 멈춘다.
- [ ] **Step 7: 확인** — `git diff --check`, `python3 scripts/verify-doc-links.py`.

### Task 2: 한 층 필드 모델 — 창구·손님·문구, 빠지는 것 지우기

**Files:**

- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/LoungeField.swift` (`LoungeFloor`는 `.first` 하나, `arrival(from:)`·계단 처리·`Event.changedFloor`·`FrontierReception`·`LoungeService.reception` 삭제, `LoungeSpot.all`·`LoungePlace.entrance` 교체)
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/LoungeGuide.swift` (`LoungeWanderer.slots`, 손님 고르기, 문구 두 개)
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/LoungeWayfinding.swift` → `LoungeIntro.swift`로 이름 바꿈(`LoungeArea`·`LoungeAreaName`·`LoungeAreaNameWindow`·`LoungeCarpet` 삭제, `LoungeIntro.pages`·`LoungeIntro.seenKey` = 기존 키 문자열)
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSLoungeView.swift` (이름 창 상태·접수원 대사 삭제, 인트로 참조 교체)
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`, `PetView+Panels.swift` (`LoungeIntro`, 손님 회차 `@AppStorage("loungeGuestRound")`)
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Resources/localization-en.json`
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Tests/LoungeOneRoomTests.swift`
- Modify/Delete tests: `HGSSLoungeTests.swift`(계단·통로·부스·로비·접수원·지하 테스트 삭제, 좌표 테스트는 새 좌표로), `LoungeMartTests.swift`(냉장고 하나), `LoungeWayfindingTests.swift` 삭제(첫 안내 두 테스트는 `LoungeOneRoomTests`로 옮김)

**Interfaces:**

- Consumes: Task 1의 `lounge-layout.json`(`floors["1F"]`), `doors`.
- Produces:
  - `LoungePlace.entrance == LoungePlace(floor: .first, tile: (15, 11), facing: .up)`
  - `LoungeSpot.all`(target → stand, facing): 간호사 (15, 4) → (15, 6) up; PC (18, 5) → (18, 6) up; 교환 (7, 4) → (7, 6) up `.trade`; 배틀 (11, 4) → (11, 6) up `.battle`; TV (2, 4) → (2, 5) up; BP 물건 (1, 6) → (3, 6) left `.exchange(.items)`; BP 기술머신 (1, 8) → (3, 8) left `.exchange(.technicalMachines)`; 숍 점원 (18, 9) → (16, 9) right `.shop`; 냉장고 (17, 7) → (16, 7) right `.drinks`
  - `LoungeWanderer.slots: [LoungeTile] = [(5, 7), (6, 10), (9, 9), (13, 8)]` — 시작값. `guestRangesAvoidCountersStandsAndTheEscortPath`가 실패하면 광장(x 3…16, z 6…10) 안에서 옮기고 렌더로 붐비지 않는지 본다.
  - `static func LoungeWanderer.visitors(round: Int) -> [LoungeWanderer]` — `LoungeGuide.allCases`를 `round * 4`부터 원형으로 4명 골라 `slots` 순서로 놓는다(시트는 지금 손님 시트 그대로).
  - `static func LoungeWalker.entry(round: Int) -> LoungeWalker` — 기존 `entry`를 대체. `guides = LoungeWanderer.visitors(round:)`.
  - 문구: `frontierSash` 첫 쪽 "친구랑 대전해서 딴 BP로\n왼쪽 위 BP 창구에서 기합의띠를 바꿨거든.", `frontierBP` 첫 쪽 "BP가 어디서 나오냐고?\n안쪽 통신 카운터에서 친구랑 붙어 보라고.". 첫 안내 `LoungeIntro.pages` = ["라운지에서 회복·PC·상점·BP 교환·통신을\n한 곳에서 이용해요.", "통신은 안쪽 카운터에서\n접수하면 문 안으로 들어가요."]. 영어는 같은 뜻으로 `localization-en.json`에 더한다.

- [ ] **Step 1: 실패하는 테스트 쓰기** — `LoungeOneRoomTests`:
  - `everyCounterIsReachableFromTheEntranceInItsStepCount`: 입구 (15, 11)에서 `LoungeWalker.route`(손님 없음) 길이가 Task 1 Step 6이 출력한 값과 같다(창구마다 하나씩 `#expect`).
  - `guestRangesAvoidCountersStandsAndTheEscortPath`: 각 슬롯의 한 칸 범위(3 × 3) 안에 창구 앞 칸, 입구 매트, 연출 칸 (8, 6)·(12, 6)이 없고, 범위끼리 겹치지 않는다.
  - `eachVisitBringsTheNextFourGuests`: `visitors(round: 0)`은 allCases[0…3], `round: 2`는 [8, 9, 10, 0], 4명 모두 서로 다른 슬롯.
  - `theLayoutHasOneFloorAndNoStairs`: `LoungeLayout.load`의 층이 `["1F"]`뿐이고 `S` 칸이 없다.
  - 첫 안내 두 테스트(`aOneLineNoteStartsOnTheTwoLineNotesFirstLine`, `theFirstVisitNoteShowsOnceTheEntryHasFadedIn`)를 `LoungeIntro`로 옮긴다.
- [ ] **Step 2: 실패 확인** — Run(`apps/macos`): `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:PetPresentationTests/LoungeOneRoomTests test` Expected: 컴파일 실패 또는 걸음 수 불일치로 FAIL.
- [ ] **Step 3: 위 Interfaces대로 구현하고 지울 것 지우기**
- [ ] **Step 4: 통과 확인** — 같은 명령에 `-only-testing:PetPresentationTests/HGSSLoungeTests -only-testing:PetPresentationTests/LoungeMartTests`를 더한다. Expected: 모두 PASS.
- [ ] **Step 5: 확인** — `git diff --check`.

### Task 3: 통신 입장·퇴장 연출

**Files:**

- Create: `apps/macos/Projects/Domains/Pet/Presentation/Sources/LoungeEscort.swift`
- Modify: `LoungeField.swift` (`LoungeWalker`에 `escort` 상태와 `comeOut()`)
- Modify: `HGSSLoungeView.swift` (교환·배틀 대사 → `.escort`, 연출 중 입력 무시, 연출 끝의 `.use`로 `onUse`)
- Modify: `PetView.swift` (`returnToLounge()`에서 `loungeWalker.comeOut()`)
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Tests/LoungeEscortTests.swift`

**Interfaces:**

- Consumes: Task 2의 `LoungeSpot`(교환 (7, 6)·배틀 (11, 6)), `LoungeWalker.framesPerStep`, `LoungeWalker.fadeOut`/`fadeIn`.
- Produces:
  - `struct LoungeEscort: Equatable` — `let service: LoungeService`(`.trade`/`.battle`), `let column: Int`(8 또는 12), `var isEntering: Bool`, `var stage: Stage`, `var frame: Int`
  - `enum LoungeEscort.Stage: Equatable { case sidestep, faceUp, gateOpening, walkIn(Int), gateClosing, walkToDoor, doorOpening, enter, doorClosing, fading, inside }` — 들어갈 때 순서. 나올 때는 `fadingIn, doorOpening, walkOut(Int), doorClosing, gateOpening, walkOut2(Int), gateClosing` 순(원작 `_0222`·`_0288`·`_02A0`).
  - `static let doorFrames = 10`(원작), `static let ticksPerDoorFrame = 1`(60 Hz 한 틱에 한 프레임, 확인하지 못한 값 — 걷기 16프레임과 같은 가정)
  - `var gateAngle: Double`(도, 0…90), `var doorFrame: Int`(0…9) — 렌더러가 읽는다. 연출이 없으면 둘 다 0.
  - `var isPlayerVisible: Bool` — `enter` 끝부터 퇴장 `walkOut` 시작 전까지 false.
  - `LoungeWalker.escort: LoungeEscort?`, `mutating func LoungeWalker.startEscort(_ spot: LoungeSpot)`, `mutating func LoungeWalker.comeOut()`(`escort?.stage == .inside`일 때만 퇴장 시작, 아니면 아무것도 안 함), `Event.use(spot)`은 들어가기 `fading`이 끝난 프레임에 한 번.
  - `isWarping`은 `escort != nil && stage != .inside`일 때도 true(입력 무시).

- [ ] **Step 1: 실패하는 테스트 쓰기** — `LoungeEscortTests`:
  - `enteringTakesTheOriginalStepsAndOpensTheScreenOnce`: 배틀 앞 (11, 6)에서 `startEscort` 뒤 프레임마다 `advance`. `.use(battle)`이 정확히 한 번, 16(옆걸음) + 16(제자리 돌기) + 10 + 32 + 10 + 16 + 10 + 16 + 10 + 6 프레임째에 나온다. 그때 칸 (12, 2), 플레이어 안 보임.
  - `theGateTurnsTenDegreesAFrameAndTheDoorSlides`: `gateOpening` 4프레임째 `gateAngle == 40`, 끝 90, `gateClosing` 끝 0. `doorOpening` 4프레임째 `doorFrame == 4`.
  - `inputDuringTheEscortIsIgnored`: 연출 중 `press(.left)`, `walk(to:)`가 칸·단계를 바꾸지 않는다.
  - `comingOutWalksBackThroughBothDoors`: `inside`에서 `comeOut()` → 연출 끝에 칸 (12, 6), 아래를 보고, `escort == nil`, 보임.
  - `comingOutWithoutGoingInDoesNothing`: 연출 없이 `comeOut()` → 칸·방향 그대로.
  - `theEntryStartsVisibleOnTheMatEvenAfterLeavingInside`: `inside` 상태 뒤 `LoungeWalker.entry(round: 0)`의 `escort == nil`, 칸 (15, 11).
- [ ] **Step 2: 실패 확인** — Run: `-only-testing:PetPresentationTests/LoungeEscortTests` Expected: FAIL(타입 없음).
- [ ] **Step 3: `LoungeEscort`와 걷기 연결 구현** — 옆걸음은 동쪽(`_0BDC`), 각 걸음은 `framesPerStep`, `faceUp`은 제자리 걸음 16프레임(원작 `WalkOnSpotNormalNorth`, 프레임 수는 확인하지 못한 값). 연출 칸은 레이아웃을 보지 않는다.
- [ ] **Step 4: 화면 연결** — `HGSSLoungeView`에서 교환·배틀 대사를 "이쪽으로 들어오세요."(한 쪽)로 바꾸고, 대사가 닫히면 `walker.startEscort(spot)`. `Event.use`에서 `onUse(service)`. `PetView.returnToLounge()` 끝에 `loungeWalker.comeOut()`.
- [ ] **Step 5: 통과 확인** — Run: `-only-testing:PetPresentationTests/LoungeEscortTests -only-testing:PetPresentationTests/HGSSLoungeTests` Expected: PASS.
- [ ] **Step 6: 확인** — `git diff --check`.

### Task 4: 렌더러 — 문 움직임, 손님, 카펫 제거, 감사 렌더

**Files:**

- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSLoungeRenderer.swift` (카펫 노드 삭제, 문 노드 네 개, 손님 노드는 11명 모두 만들고 `walker.guides`에 있는 것만 보임, 플레이어 `isPlayerVisible`)
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSLoungeScene.swift` (필요하면 `HGSSLoungeLayout`에 `doors` 디코딩 — `LoungeLayout`에 `doors: [String: Doors]` 추가가 더 가까우면 그쪽)
- Modify: `LoungeOneRoomTests.swift` (렌더 테스트)

**Interfaces:**

- Consumes: Task 1의 `lounge-gate.json`·`lounge-door.json`·`layout.doors`, Task 3의 `gateAngle`·`doorFrame`·`isPlayerVisible`·`escort.column`.
- Produces: 문 노드 자세 — 카운터 문: 원점에서 y축으로 `-gateAngle`(북쪽으로 열림, D4). 안쪽 문: `position.x = origin.x + doorFrame`, `scale.x = 1 − doorFrame/10`. 연출 중이 아닌 카운터의 문은 닫힌 자세.

- [ ] **Step 1: 실패하는 테스트 쓰기** — `LoungeOneRoomTests`:
  - `theOpenBattleDoorShowsTheDoorway`: 플레이어를 (12, 3)에 두고 `doorFrame` 9로 렌더한 그림과 0으로 렌더한 그림에서, 안쪽 문 화면 영역(문 원점 투영 ±8 DS px)의 픽셀이 70% 넘게 다르다.
  - `theOpenGateLeavesTheCounterGap`: (12, 6)에서 `gateAngle` 90과 0의 카운터 문 영역이 다르다.
  - `oneRoomRendersForReview`: 입구 (15, 11), 광장 (10, 8), 프런티어 앞 (3, 7), 숍 앞 (16, 9), 연출 7장면(스펙 목업 순서)을 `AuditOutput.directory`에 `lounge-one-room-*.png`로 저장.
  - `onlyTheVisitingGuestsAreDrawn`: `entry(round: 1)`로 렌더하면 손님 노드 중 보이는 것이 4개.
- [ ] **Step 2: 실패 확인** — Run: `-only-testing:PetPresentationTests/LoungeOneRoomTests` Expected: FAIL.
- [ ] **Step 3: 구현** — 위 Interfaces대로. 장면 캐시는 층 하나.
- [ ] **Step 4: 통과 확인과 눈으로 보기** — 같은 명령 PASS. 감사 PNG를 열어 스펙 목업 v5와 배치가 같은지, 문이 연출 순서대로 보이는지 본다. D4: 카운터 문이 직원 쪽으로 열리는지 본다.
- [ ] **Step 5: 확인** — `git diff --check`.

### Task 5: 현재 계약·문서 갱신과 전체 확인

**Files:**

- Modify: `docs/guides/macos-controls.md`(라운지 절을 한 방 기준으로 다시 씀: 입구, 벽별 창구, 통신 입장 연출, 손님 4명, 카펫·지하·부스·접수원 문장 삭제, PC 하나)
- Modify: `docs/domain/local-single-player.md`(자판기 "진열장" 위치, BP "포켓슬론 숍 부스" 위치 문장)
- Modify: `docs/specs/2026-12-01-lounge-wayfinding.md`(업데이트 문안 D7로 교체, 카펫·이름 창은 이 스펙이 대체했다는 한 줄)
- Modify: 대체 가리킴 한 줄씩 — `2026-11-30-lounge-v1.md`, `2026-11-30-lounge-pokeathlon-booths.md`, `2026-11-30-lounge-frontier-mart-additions.md`, `2026-12-01-lounge-interactions-and-news.md`, `2026-12-01-lounge-vending-machine.md`, `2026-11-30-lounge-guide-npcs.md`
- Modify: `docs/specs/2026-12-01-lounge-one-room.md`(Status Implementing, `Related plan` 줄, Evidence)

- [ ] **Step 1: 문서 고치기** — 위 목록.
- [ ] **Step 2: 전체 확인** — Run: `apps/macos`에서 `PetPresentation` 스킴 전체 테스트, 저장소 루트에서 `make ui-check`, `make macos-audit-en`, `python3 scripts/verify-doc-links.py`, `git diff --check`. Expected: 모두 통과. 실패하면 출력과 함께 보고한다.
- [ ] **Step 3: 실제 앱 확인** — `pokeailday-app-qa` 스킬대로 Debug 앱(격리 홈): 입구에서 각 창구 이용, 교환·배틀 접수 → 연출 → 화면 → 닫기 → 걸어 나오기(상대 Mac 없이 진입·취소), 매트로 나가기, 다시 들어와 손님이 바뀌는지. 결과를 스펙 Evidence에 적는다. 끝나면 `/Applications/PokeAIlday.app`을 `open -g`로 다시 띄운다.
