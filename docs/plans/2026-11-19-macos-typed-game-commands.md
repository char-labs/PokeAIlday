# macOS 타입 있는 게임 명령 (3단계) 구현 계획

**Goal:** 문자열 게임 명령을 `GameCommand` enum으로 바꿔 인자 누락·오타를 컴파일러가 잡게 한다.

**Spec:** [macOS 앱 구조 단계적 리팩토링](../specs/2026-11-19-macos-architecture-refactor.md) 3절. 앞 단계: [2단계 계획](2026-11-19-macos-online-boundary.md).

## Global Constraints

- 분석 이벤트 값, DEBUG 로그, 서버 요청에 나가는 명령 문자열은 그대로다(`GameCommand.name`).
- 판정·메시지·세이브는 바꾸지 않는다. 매 커밋 PetDomain·PetPresentation·`GameSyncClientTests`·앱 빌드·`make ui-check` 통과.

## Task 1: `GameCommand`와 Domain 판정

- Create `Domain/Sources/GameCommand.swift`: enum(spec 3절 목록), `name: String`, `wire: (item: String?, pokemonID: UUID?, moveSlot: Int?)`. `strike(slot:)`의 `item`은 지금처럼 `String(slot)`, `startGym`·`capture`·`purchase`·`useItem`의 `item`은 `rawValue`.
- Test `GameCommandTests`: 모든 case의 `name`이 이전 문자열과 같다(분석·서버 호환 고정). 먼저 실패를 본다.
- `performLocalCommand(_ command: GameCommand, now:seed:onStep:)`로 바꾸고 `switch command`. 온라인 전용 case는 지금의 `default: break`와 같이 아무것도 하지 않는다.
- Domain·Presentation·App 테스트의 문자열 호출을 타입 있는 호출로 바꾼다.

## Task 2: Store와 온라인 세션

- `performGameCommand(_ command: GameCommand)`; 공개 Store 메서드는 enum을 만든다. `battleCommands`·피드백·차단 문자열 집합은 `GameCommand` 속성(`isBattleAction` 등)으로.
- `OnlineGameSession.performGameCommand(_:)`는 `name`·`wire`로 서버 요청을 만든다.
- 관문 grep: `rg 'performLocalCommand\("|performGameCommand\("|case "(strike|capture|runAway)"' apps/macos` = 0.

Task 1과 2는 서로 없이 컴파일되지 않으면 한 커밋으로 합친다(Ruling으로 기록).

## Task 3: 문서와 관문

- `macos-runtime.md`, `local-single-player.md`(명령 문자열을 언급하면), spec 3절 상태, QA, 볼트 노트.
