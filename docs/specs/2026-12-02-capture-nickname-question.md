# Change spec: 포획 뒤 이름 질문을 원작 배틀 화면으로

Status: Implementing
Owner: char-yb
Approval: 2026-12-02 대화. 사용자가 포획 뒤 이름 질문 화면의 빈 여백을 지적하고, 다음 장면으로 넘어가는 페이드와 질문 UI를 원작 그대로 재현해 달라고 요청했다. 도감 등록 화면은 빼기로 골랐다.
Current contract: [포켓몬 닉네임](2026-11-16-pokemon-nickname.md), [HGSS 인터페이스](../design/hgss-interface.md)

## 원작 근거

고정 커밋 `e1d5a46` `src/battle/battle_command.c` `Task_GetPokemon`:

- 잡은 뒤 윗화면을 검게 페이드아웃한다(`PaletteData_BeginPaletteFade(…, 5, …, 1, 0, 16, RGB_BLACK)`). 이미 잡아 본 종(`STATE_GET_POKEMON_ALREADY_CAUGHT`)은 배틀 HUD를 지우고(`ov12_02237CC4`), 배틀 배경을 다시 그리고(`ov12_02237D00`), 잡은 포켓몬 앞모습 하나를 DS (128, 72)에 둔 채 페이드인한다(16 → 0).
- `ov12_02237D00`은 BG3 그림(NARC 7 `3 + 배경 번호`)과 화면(2번)·팔레트를 NARC에서 새로 읽는다. 발판을 BG3에 옮겨 넣는 `BattleSystem_SetBackground`를 다시 거치지 않으므로 이 화면의 배경에는 발판이 없다(앱 그림 `battlefield-general-0-intro`). 2026-12-03 사용자 지적 "백그라운드가 원작과 다른데"로 발판 있는 배경을 바로잡았다.
- 이어서 배틀 메시지 창에 「{포켓몬}에게 이름을 붙이겠습니까?」(msg 0x364), 아래화면에 배틀 두 버튼 메뉴(`BATTLE_MENU_YES_NO`, `battle_input.c`)를 띄운다. 버튼 영역은 DS (8, 40)–(248, 96)이 「예」, (8, 112)–(248, 168)이 「아니요」이고, B는 「아니요」다.
- 「예」면 두 화면을 검게 페이드아웃하고(`0xF`) 이름 입력 화면을 연다.
- 페이드는 2프레임마다 2단계씩 진행해 16프레임에 끝난다(`src/palette.c` `SelectedPaletteData_SetTimedFadeParams`, wait 1 → step 2).

## Change and acceptance

1. 포획 성공 뒤 기존 배틀 종료 페이드아웃이 끝나면, 이름 질문 화면이 검은 화면에서 16프레임 동안 8단계로 페이드인한다.
2. 윗화면: 야생 배틀 배경(발판·HUD 없음), 가운데(DS 128, 72)에 잡은 포켓몬 앞모습, 배틀 메시지 창에 질문.
3. 아래화면: 배틀 아래화면 바탕에 「예」·「아니요」 두 버튼(원작 영역). 기본 커서는 「예」. `↑`·`↓`로 옮기고 `Enter`로 고른다. `Esc`는 「아니요」. 마우스로 올리면 커서가 옮겨지고 누르면 고른다.
4. 「예」: 두 화면이 16프레임 동안 검게 페이드아웃한 뒤 이름 입력 화면을 연다. 「아니요」: 바로 질문을 끝낸다.
5. 움직임 감소 설정에서는 페이드 없이 바로 바뀐다.

비목표: 도감 등록 문구와 도감 화면(앱에 도감 없음, 처음 잡은 종도 이미 잡아 본 종 경로를 쓴다). 질문 시점(앱은 배틀 대화가 끝난 뒤 묻는다, 닉네임 명세 그대로).

## Constraints and open decisions

- 원작에 없는 앱의 선택: 원작은 윗화면만 페이드아웃하지만, 앱의 기존 배틀 종료 페이드는 두 화면을 함께 어둡게 한다. 그래서 질문 화면도 두 화면이 함께 페이드인한다.
- 원작에 없는 앱의 선택: 아래화면 두 버튼은 원작 그림을 추출하지 않고 앱 배틀 명령 화면의 바탕(`HGSSCommandBackdrop`)과 버튼(`HGSSCommandButtonStyle`)으로 그린다. 버튼 색은 원작 근거 없음(앱 파랑).
- 세이브 형식은 바뀌지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `CaptureNicknameQuestionTests`(BagKeyboardNavigationTests.swift)가 렌더에서 포켓몬 자리 DS (128, 72), 배틀 배경, 아래화면 두 버튼(DS y 40–96, 112–168)과 그 사이 빈칸을 재고, `Enter`(예), `↓`+`Enter`(아니요), `Esc`(아니요)를 본다. 이전 화면에는 이 구성이 없어 테스트가 컴파일되지 않는다.
- Verification scope/date and skipped checks: 2026-12-02 `PetPresentation` 831개 통과(별도 DerivedData). 페이드 타이밍은 테스트하지 않았고, 실제 앱에서 포획부터 이름 입력까지 진행하는 확인은 하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: 이 명세. [닉네임 명세](2026-11-16-pokemon-nickname.md)의 포획 직후 질문 순서는 그대로다.
- Unresolved follow-ups and their active destination: 도감 등록 화면은 별도 요청 때.
