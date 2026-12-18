# HGSS 디자인 시스템

PokeAIlday macOS 화면을 새로 만들거나 고칠 때 쓰는 토큰·컴포넌트·절차다. 값의 정본은 코드 `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSInterface.swift`이고, 이 문서는 그 토큰마다 언제 쓰는지를 적는다. 화면별 치수·근거·검증 기록은 [HGSS interface reference system](hgss-interface.md), 배틀은 [HGSS battle reference](hgss-battle-reference.md)에 있다.

`python3 scripts/check-design-tokens.py`(`make layout-check`에 포함)는 `enum HGSS`·`extension HGSS`에 있는 토큰이 이 문서에 모두 적혀 있는지 확인한다. 토큰을 더하면 아래 표에도 한 줄을 더한다.

## 기준: 하트골드

- 원작 기준은 **포켓몬스터 하트골드**(DS, 2009/2010)다. 하트골드와 소울실버가 다른 곳(타이틀·버전 전용 그림·출현 등)은 하트골드를 따른다. 두 버전이 같은 GUI는 그대로 쓴다.
- 코드와 그림의 출처는 `pret/pokeheartgold`의 고정 커밋 `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`이다. 그림 출처와 해시는 `apps/macos/Projects/App/Resources/ASSET_SOURCES.md`에 적는다.
- 캡처 비교는 하트골드 ROM 캡처로 한다([프레임 대조 기록](../qa/2026-11-09-hgss-frame-parity.md)).
- 원작 화면에 없는 앱 화면(계정, 업데이트 안내, 데스크톱 펫 셸)도 하트골드 화면의 부품·색·글자로 만든다. 새 시각 언어를 만들지 않는다.
- 원작과 다르게 둔 것(한국어 글꼴 Galmuri, 작은 계단형 모서리, 앱 전용 화면)은 [hgss-interface.md](hgss-interface.md)에 차이로 적혀 있다. 새 차이를 만들면 같은 곳에 적는다.

## 단위

| 토큰                  | 값                     | 쓰는 곳                                                     |
| --------------------- | ---------------------- | ----------------------------------------------------------- |
| `HGSS.ds(n)`          | DS 논리 픽셀 n → 2n pt | 모든 크기·간격. 원작 좌표를 그대로 옮길 때 이 함수로 감싼다 |
| `HGSS.Metrics.canvas` | 256×192 DS = 512×384pt | 한 화면. 배틀은 위아래 두 화면                              |
| `HGSS.nineSlice`      | 모서리 `inset` DS 픽셀 고정 | 늘어나는 원작 창·버튼 그림(`HGSSNineSlice`). macOS 14에서 `resizable(capInsets:)` 테두리가 얇아져 직접 그린다 |

화면 하나는 고정 크기이며 창 크기에 따라 다시 배치하지 않는다. 데스크톱 패널은 `HGSSGameShellMetrics`가 바깥 크기(532×(캔버스+48)pt, 기본 표시 배율 0.625)를 정하고 캔버스는 줄이지 않는다.

## 간격·크기

| 토큰                            |  DS |  pt | 쓰는 곳                                                           |
| ------------------------------- | --: | --: | ----------------------------------------------------------------- |
| `HGSS.Metrics.inset`            |   2 |   4 | 화면 가장자리 여백, 프롬프트 바 안쪽 세로 여백                    |
| `HGSS.Metrics.gap`              |   4 |   8 | 같은 묶음 안 요소 사이 기본 간격                                  |
| `HGSS.Metrics.menuSpacing`      |   6 |  12 | 메뉴 행의 테두리→아이콘→제목→배지→테두리, 메뉴 머리의 아이콘→제목 |
| `HGSS.Metrics.buttonHeight`     |  22 |  44 | 틀 있는 버튼 최소 높이                                            |
| `HGSS.Metrics.menuButtonHeight` |  24 |  48 | 메뉴 항목·돌아가기·파티 선택 메뉴 버튼                            |
| `HGSS.Metrics.buttonLabelInset` |   4 |   8 | `pc-button` 나인슬라이스 테두리 안쪽 글자 여백                    |
| `HGSS.Metrics.badgePageArrow`   |   9 |  18 | 배지 화면 머리의 페이지 화살표(관동 ↔ 성도 ↔ 사천왕 ↔ 보스)                       |
| `HGSS.Metrics.leagueFigureWidth` |  22 |  44 | 사천왕 페이지에서 이름 옆 인물 그림의 정사각형 칸(넓은 그림은 이 칸에 맞춰 줄어들고, 목호도 같은 크기) |
| `HGSS.Metrics.itemHeader`       |  32 |  64 | 가방·상점 주머니/금액 머리                                        |
| `HGSS.Metrics.itemSlot`         |  36 |  72 | 가방·상점 칸 높이                                                 |
| `HGSS.Metrics.itemGrid`         | 116 | 232 | 세 줄 칸 영역                                                     |
| `HGSS.Metrics.itemFooter`       |  28 |  56 | 가방·상점 아래 띠                                                 |
| `HGSS.Metrics.partySlot`        |  42 |  84 | 파티 카드 최소 높이                                               |
| `HGSS.Metrics.partyRowGap`      |   6 |  12 | 파티 카드 줄 간격                                                 |
| `HGSS.Metrics.partyStagger`     |   9 |  18 | 파티 오른쪽 열 단차                                               |
| `HGSS.Metrics.dialogueLine`     |  16 |  32 | 원작 메시지 창 한 줄 간격(`FONT_SYSTEM`)                          |
| `HGSS.Metrics.dialogueInset` | 12 | 24 | 대화창 좌우 글 여백 |
| `HGSS.Metrics.dialogueVerticalInset` | 8 | 16 | 대화창 위아래 여백(틀 포함) |
| `HGSS.Metrics.itemIcon`         |  32 |  64 | 원작 item_icon OBJ를 정확히 2배로 그리는 크기                      |
| `HGSS.Metrics.loungeMenuWidth`  | 120 | 240 | 라운지 자판기 메뉴 창(음료 이름과 가격 한 줄)                      |
| `HGSS.Metrics.moneyBox`  | 152, 8, 80×32 | 304, 16, 160×64 | 필드 소지금 창(원작 타일 (20, 2), 10×4 타일 창의 틀 위치와 안쪽 크기) |
| `HGSS.Metrics.fieldWindowFrame`  | 8 | 16 | 필드 창 틀 한 타일(`hgssFieldWindow()`, `a/0/3/8` 0번) |

한 묶음의 간격은 한 토큰으로 맞춘다. 한 곳만 숫자를 바꾸면 그 묶음 전체가 어긋난다.

## 모서리

| 토큰                  |  pt | 쓰는 곳                    |
| --------------------- | --: | -------------------------- |
| `HGSS.Radius.control` |   4 | 버튼, 선택된 행, 아이템 칸 |
| `HGSS.Radius.panel`   |   4 | 정보 패널, 대화 상자       |
| `HGSS.Radius.shell`   |   8 | 게임 패널 바깥 테두리      |
| `HGSS.Radius.bar`     |   2 | HP·EXP·다운로드 막대       |

모서리는 `HGSSFrame`(2pt 계단)으로만 그린다. 둥근 `RoundedRectangle`을 쓰지 않는다. 원작 그림(파티 카드, 스프라이트, 배틀 HUD)은 원래 모양을 유지한다.

## 글자

| 토큰                                                       | 값                                     | 쓰는 곳                                                                        |
| ---------------------------------------------------------- | -------------------------------------- | ------------------------------------------------------------------------------ |
| `HGSS.text(.body)`                                         | Galmuri11 Regular 22pt                 | 본문                                                                           |
| `HGSS.text(.secondary)`                                    | Galmuri9 Regular 18pt                  | 수량·가격 같은 보조 숫자                                                       |
| `hgssDialogue()`                                           | Galmuri11 20pt, 중간 굵기, 줄 간격 4pt | 버튼·메뉴 라벨                                                                 |
| `hgssDialogue(compact: true)`                              | 같은 모양 18pt                         | 프롬프트 바, 가방 수량                                                         |
| `HGSSDialogueText` | Galmuri11 20pt, 줄 시작 간격 32pt | 게임 대사와 질문. 명시적 줄바꿈·자동 줄바꿈·진화 대사의 순차 출력을 처리한다 |
| `HGSS.font(size, bold:)`                                   | Galmuri11 임의 크기                    | 위 역할에 맞지 않는 원작 고정 크기(HP 라벨 등)만                               |
| `hgssFit(lines:minimumScale:)`                             | 줄 수 제한 후 축소                     | 고정 상자 안 한두 줄 글자. `lineLimit`·`minimumScaleFactor`를 직접 쓰지 않는다 |
| `HGSS.Fit.gentle` / `HGSS.Fit.standard` / `HGSS.Fit.tight` | 0.8 / 0.7(기본) / 0.6                  | `hgssFit`의 최소 축소 비율                                                     |
| `HGSSFittingText`                                          | 16 → 14 → 12pt, 그다음 스크롤          | 고정 패널 안 여러 문단                                                         |

원작 숫자 비트맵이 있는 곳(파티 레벨·HP)은 글꼴 대신 `HGSSPartyNumber`를 쓴다.

## 대화창을 추가할 때

- 시설 직원·안내 NPC·배틀·기술 학습처럼 화면 하단에 대사만 보이면 `HGSSDialogueWindow(text:showsContinue:)`를 쓴다. 다음 페이지가 있을 때만 진행 표시를 켠다. 진행 입력과 선택지는 해당 화면이 처리한다. 글은 창 왼쪽에서 24pt 안쪽에서 시작하고, 오른쪽은 진행 표시 자리를 포함해 32pt를 비운다. 원작 프린터 위치(타일 (2, 19), 32pt)보다 8pt 왼쪽이며, 2026-12-02 사용자 요청에 따른 원작에 없는 앱의 선택이다(`BattleLearningVisualTests.dialogueTextStartsTwentyFourPointsIn`).
- 선택지 옆이나 상점의 대화창에는 `HGSSDialogueText(text:).hgssDialoguePanel()`을 쓴다. 기본 글 영역은 64pt이며, 필드 대화와 같은 테두리에 좌우 24pt·위아래 16pt 여백을 둔다. 첫 줄은 글 영역의 왼쪽 위에서 시작한다. 한 줄 대사는 아래 줄을 비워 두고, 두 줄 대사는 같은 위치에서 시작해 둘째 줄을 32pt 아래에 찍는다.
- 화면 위나 아래에 붙는 대화창은 `HGSSDialogueWindow`처럼 화면 양 끝까지 채운다. 원작 창 위치(DS x 8~240 등)의 좌우 여백을 남기지 않는다. 오른쪽에 버튼이 붙는 창은 왼쪽 끝부터 버튼 앞까지 채운다(2026-12-03 가방, 2026-12-06 상점·BP 교환·통신 대전·교환·트레이너 설정, `HGSSVisualAuditTests.expectEdgeToEdgeWindow`). 원작 그림에 창이 그려진 이름 짓기 화면은 예외다.
- PC·이름 입력·진화처럼 그림에 창이 포함된 화면은 `HGSSDialogueText(text:).hgssDialogueArea()`를 그림 안쪽에 놓는다. 진화·이름 입력 그림은 `hgssSymmetricDialogueArtwork()`로 오른쪽 테두리를 왼쪽과 같은 두께로 그린다. 진행 표시는 그 위에 따로 그린다. 순차 출력은 `visibleCharacters`로 표시할 글자 수를 전달한다. 글자가 나타나는 동안 줄 위치가 유지된다.
- 대화 중 예/아니요 같은 선택은 원작 필드처럼 대화창 위 오른쪽에 `HGSSFieldChoices`로 띄운다(한 줄 16px, 커서 ▶). 흰 사각형(`HGSSFrame` 채움)이나 `HGSSButtonStyle` 버튼으로 새 선택 창을 만들지 않는다. 원작 그림으로 그리는 상점·PC·파티 메뉴는 그 그림을 쓴다.
- 제목·상품 설명·버튼이 함께 있는 복합 창은 대사 부분에 `HGSSDialogueText`를 쓴다. 긴 본문은 `lines: nil`로 모두 표시한다. 목록 조작 안내에는 `HGSSPromptBar`를 쓴다.

## 색

| 토큰                                               | 쓰는 곳                             |
| -------------------------------------------------- | ----------------------------------- |
| `HGSS.ink`                                         | 기본 글자, 테두리, 막대 바탕        |
| `HGSS.paper`                                       | 밝은 패널 바탕                      |
| `HGSS.slate`                                       | 비활성 버튼, 요약 라벨              |
| `HGSS.coral`                                       | 선택된 버튼, 요약 틀, 볼 윗면       |
| `HGSS.selection`                                   | 칸 선택 외곽선(빨강)                |
| `HGSS.shopBlue` / `HGSS.shopSlot`                  | 상점·PC 머리와 칸                   |
| `HGSS.medicineOrange`                              | 약 주머니, 파티 순서 바꾸기 출발 칸 |
| `HGSS.ballGold`                                    | 금색 강조(배지, 관장, 가격)         |
| `HGSS.aqua`                                        | 셸·체육관 밝은 청록                 |
| `HGSS.green` / `HGSS.darkGreen` / `HGSS.menuGreen` | 셸·메뉴·업데이트 화면 녹색 계열     |
| `HGSS.selectedGreen`                               | 선택 녹색(현재 쓰는 곳 없음)        |
| `HGSS.badgeCase`                                   | 배지 케이스·배지 수여 장면 남색     |
| `HGSS.typeColor(_:)`                               | 포켓몬 타입 표시                    |

화면 하나에만 쓰는 원작 팔레트 값은 그 파일에 두고 출처(NCLR·팔레트 번호 또는 캡처)를 주석으로 단다. 두 화면 이상에서 같은 색을 쓰면 `HGSS`로 올리고 이 표에 적는다.

### 스타팅 가방 예외

[스타팅 가방 개편](../specs/2026-12-18-starter-briefcase-redesign.md)의 두 가방 화면과 레드 보상 화면에만 쓴다. 배경은 미리 그린 판(`StarterCasePlates`)이고, 그 위의 볼·고리·손가락 커서·창·글자는 앱이 그린다.

| 토큰 | 쓰는 곳 |
| --- | --- |
| `HGSS.StarterCase.caseRing` | 고른 가방 아래 빛 고리, 레드 보상 볼의 빛살 |
| `HGSS.StarterCase.ballRing` | 고른 볼의 고리(가방 안과 레드 보상 같은 색·거리). 모든 고리는 `HGSS.ink` 테두리를 두른다 |
| `HGSS.StarterCase.ribbon` / `HGSS.StarterCase.ribbonShade` | 레드 보상 리본 띠와 꼬리 |
| `HGSS.StarterCase.dexChip` | 도감 카드의 번호 칩 |

## 컴포넌트

새 화면은 아래 부품을 먼저 쓴다. 맞는 부품이 없을 때만 새로 만들고, 두 화면 이상에서 쓰면 이 표에 더한다.

| 컴포넌트                                                   | 파일                         | 쓰는 곳                                             |
| ---------------------------------------------------------- | ---------------------------- | --------------------------------------------------- |
| `HGSSFrame`                                                | `HGSSFrame.swift`            | 계단형 모서리의 채움·외곽선·마스크                  |
| `HGSSButtonStyle`                                          | `HGSSInterface.swift`        | 틀 있는 버튼(파랑·선택 코랄·비활성 슬레이트)        |
| `HGSSChoiceTabs`                                           | `HGSSInterface.swift`        | 같은 줄의 선택 탭                                   |
| `HGSSPromptBar`                                            | `HGSSInterface.swift`        | 아래 안내 문구 + 돌아가기                           |
| `HGSSKeyHint` / `HGSSKeycap` (`HGSSPromptBar(keycaps: true)`) | `HGSSKeyHint.swift`    | ← → Enter Esc를 키캡으로 그리는 안내 (스타팅 가방, 레드 보상). 키캡은 테두리 버튼(`HGSSButtonStyle`)의 작은 형태: 같은 깎은 모서리·`HGSS.buttonBlue`·윗광·잉크 테두리, 흰 글자, 높이 24pt |
| `HGSSHPBar`                                                | `HGSSInterface.swift`        | HP 막대(50% 초과 녹색, 20% 초과 황색, 그 이하 적색) |
| `HGSSBallMark`                                             | `HGSSInterface.swift`        | 작은 몬스터볼 표시                                  |
| `HGSSMenuButtonLabel`, `HGSSMenuHeading`, `HGSSMenuIcon`   | `HGSSMenuButtonLabel.swift`  | 메뉴 행과 패널 머리(40×26 아이콘 칸)                |
| `HGSSFittingText`                                          | `HGSSFittingText.swift`      | 고정 패널 안 긴 문단                                |
| `HGSSResourceSprite`                                       | `HGSSItemBrowser.swift`      | 원작 스프라이트를 최근접 보간으로 정수 배율 표시    |
| `HGSSItemBrowser`                                          | `HGSSItemBrowser.swift`      | 가방·상점의 주머니, 여섯 칸, 페이지                 |
| `HGSSPartyGrid`, `HGSSPartyCard`, `HGSSPartyNumber`        | `HGSSPartyGrid.swift`        | 파티 2열 카드와 숫자                                |
| `HGSSPartyContextMenu`                                     | `HGSSPartyContextMenu.swift` | 파티 오른쪽 아래 작은 선택 창                       |
| `hgssFieldWindow()`, `HGSSFieldChoices`                    | `HGSSFieldWindow.swift`      | 원작 필드 창 틀(`a/0/3/8` 0번): 메뉴·소지금 창, 대화 위 예/아니요 등 선택 창 |
| `HGSSBattleHUD`, `HGSSStatusBadge` | `HGSSBattleHUD.swift`        | 배틀 정보·대화·상태 판                              |
| `HGSSGameShell`                                            | `HGSSGameShell.swift`        | 데스크톱 패널 바깥 틀(캔버스는 줄이지 않음)         |
| `HGSSKeyboardHelp`                                         | `HGSSKeyboardHelp.swift`     | `?`/F1 도움말                                       |

`pc-button` 나인슬라이스(PC 보관함)처럼 원작 그림 틀을 쓰는 부품은 글자를 `HGSS.Metrics.buttonLabelInset` 안쪽에 둔다.

## 새 화면·부품을 만드는 순서

1. **하트골드 원작을 찾는다.** 같은 기능의 원작 화면을 `pret/pokeheartgold` 소스·그림이나 하트골드 캡처에서 찾는다. 찾는 곳은 하네스 `references/`(설치 후 `.agents/references/`)에 정리돼 있다. 원작에 없는 화면이면 가장 가까운 원작 화면 하나를 골라 그 부품을 쓴다.
2. **치수를 DS 좌표로 적는다.** 원작 좌표를 `HGSS.ds(_:)`로 옮긴다. 256×192 안에서 세로 예산이 맞는지 더해 본다(예: 가방 `2+32+4+116+8+28+2=192`).
3. **부품과 토큰을 고른다.** 위 컴포넌트 표, 간격·글자·색 토큰에서 고른다. 새 숫자가 필요하면 `HGSS.Metrics`에 이름을 붙이고 이 문서에 한 줄을 더한다.
4. **글자는 가장 긴 문구로 확인한다.** 한국어와 영어 중 긴 쪽이 고정 상자에 들어가야 한다(`hgssFit`, `HGSSFittingText`).
5. **키보드로 다 쓸 수 있게 한다.** 방향키·Enter/Space·Esc로 모든 동작에 닿아야 한다([조작 가이드](../guides/macos-controls.md)).
6. **재서 확인한다.** `HGSSVisualAuditTests`(또는 화면 테스트)에 렌더 테스트를 더하고 `PixelMeasure`로 간격·정렬을 잰다. 푸시 전 `make ui-check`, 영어는 `make macos-audit-en`.

## 하지 않는 것

- SF Symbols, 시스템 버튼·목록 스타일, 둥근 모서리, 그림자·흐림·그라데이션 같은 macOS 기본 모양을 게임 화면에 쓰지 않는다.
- 원작 그림을 정수가 아닌 배율로 늘리지 않는다(픽셀 폭이 달라진다).
- 게임 패널 안에서 바탕화면 펫의 블랙/화이트 스프라이트(`PokemonSprites`)를 쓰지 않는다. 포켓몬은 배틀과 같은 HGSS 정면 스프라이트(`HGSSBattleSpriteStore`, `PetView.frontSpriteView`)를 2배로 그린다(2026-12-14).
- 창 크기에 맞춰 화면을 다시 배치하지 않는다(2026-11-18 사용자 결정).
- 두 화면(768pt) 내용을 메뉴 크기(384pt) 패널에 그리지 않는다. 패널 높이와 내용 높이는 `PetView.panelIsDualScreen` 하나로 정하고, 두 화면 뷰는 그 값을 만드는 캔버스 플래그(`usesBattleCanvas` 등) 안에서만 그린다(2026-12-03).
- 원작에 없는 기능을 원작 화면에 끼워 넣지 않는다(예: 없는 주머니, 없는 분류 툴바).
