# Change spec: 하트비늘과 기술 떠올리기

Status: Approved — 2026-11-26 사용자 승인(결정 4건과 드롭 조건·확인 단계·호환 위험·번역 문구 포함). 1단계부터 구현한다.
Owner: char-yb
Approval: 2026-11-26 사용자 요청: "원작 하트골드처럼 원래 알고 있었던 기술이나 본래 기술을 다시 떠올릴 수 있는 정책으로 시스템을 만들고 싶어. 하트비늘 asset도 찾아서 원작 그대로 재현. 아이템 구현부터 하고 지금 모든 포켓몬에 적용할 수 있도록."
Current contracts: [로컬 모험](../domain/local-single-player.md), [성장](../domain/progression.md), [macOS 조작](../guides/macos-controls.md#가방과-프렌들리숍), [HGSS 인터페이스](../design/hgss-interface.md)
Related: [진화의 돌 도구](2026-11-24-evolution-stone-items.md), [진화의 돌 사용](2026-11-24-evolution-stone-use.md), [클라이언트·서버 책임](2026-11-09-client-server-responsibilities.md)

## 목표

- 하트비늘을 원작 데이터·이름·설명·아이콘 그대로 가방의 도구 주머니에 넣는다.
- 하트비늘 1개로 파티 포켓몬 한 마리가 기술 1개를 떠올린다. 떠올릴 수 있는 기술은 원작 규칙을 그대로 쓰고, 1세대 151종 모두에 적용한다.
- 로컬 세이브에서만 동작한다. 서버·OpenAPI는 바꾸지 않는다(서버 권위 세이브에서는 막는다).

비목표: 알 기술·기술머신 기술 떠올리기, 기술 지우기 할아버지(비전 기술 잊기), 사랑동이·바위깨기 같은 원작 필드 획득 경로 재현, 온라인 명령 추가.

## 원작 근거 (`pret/pokeheartgold` `e1d5a460`, HEARTGOLD)

| 항목 | 원작 | 출처 |
| --- | --- | --- |
| 떠올릴 기술 | 현재 종·폼의 레벨업 기술표에서 습득 레벨 ≤ 현재 레벨인 기술. Lv.1 기술 포함. 지금 아는 4개와 중복은 제외. 알·TM·가르침 기술은 보지 않음. 기술표 순서(레벨 오름차순), 원작은 최대 20개(앱은 상한 없음) | `src/move_relearner.c:17-60` `MoveRelearner_GetEligibleLevelUpMoves`, `include/pokemon.h:17-26` |
| 비용·차감 | 기술 1개에 하트비늘 1개. 실제로 배운 뒤에만 차감, 기술 화면에서 포기하면 차감 없음 | `scr_seq_0948_T30R0601.s:104-176` |
| 막는 경우 | 하트비늘 없음, 알, 떠올릴 기술 없음 | 같은 스크립트, `msg_0635_T30R0601.json` |
| 기술 4개일 때 | 기술 화면 안에서 잊을 기술을 고른다. 3개 이하면 첫 빈 칸 | `asm/overlay_68.s` `ov68_021E6CD8`, `msg_0747.json` |
| 배운 기술의 PP | 최대 PP, 포인트업 0 | `ov68_021E614C`(1026-1063) |
| 하트비늘 데이터 | `ITEM_HEART_SCALE` 93, 가격 100, 도구 주머니, 필드·배틀 사용 함수 없음(가방에서 "사용한다" 없음) | `include/constants/items.h:368`, `item_data.csv:95` |
| 이름·설명(영어) | "Heart Scale" / "A pretty, heart-shaped scale that is extremely rare. It glows faintly in the colors of the rainbow." | `msg_0222.json:377`, `msg_0221.json:745-750` |
| 아이콘 | `item_icon` NARC 18, NCGR 138 + NCLR 139(32×32, 4bpp) | `src/item.c:228` |
| 기술 화면 그림 | 오버레이 68, NARC `a/1/1/0`(BG 0~4, OBJ 5~11), 분류·위력·명중·PP·설명·"TEACH"/"RETURN" | `asm/overlay_68.s` `ov68_021E7DFC`, `msg_0747.json` |
| 원작 획득 | 바위깨기 10%(하늘의은총·대운 20%), 사랑동이 야생 지닌 도구 50%, 숨겨진 도구 2곳, 포켓슬론 돔 1000점(수·일) | `rock_smash_item.c:36`, `personal.json:29143`, `hidden_items.h:29,149`, `scrcmd_mart.c:240-336` |

한국어 원문은 고정 소스에 없다. "하트비늘"은 앱 `local-ability-metadata.json`의 기존 이름을 쓰고, 대사·라벨은 영어 원문을 옮긴 번역으로 표시한다(원문과 같은지 확인하지 않음).

## 변경과 수용 기준

### 1단계: 하트비늘 도구

1. `InventoryItem.heartScale`을 도구 주머니(`.items`)에 더한다. 이름 "하트비늘"/"Heart Scale", 설명은 원작 문구, 아이콘은 원작 `item_icon_138/139`를 `scripts/export-hgss-revival-items.py` 파이프라인으로 추출한 32×32 그림(private-assets).
2. 필드 가방에서 하트비늘을 고르면 "사용한다"로 기술 떠올리기를 연다(결정 B). 배틀 가방에는 나오지 않는다.
3. 세이브는 기존 `inventory.stacks`에 들어간다. 스키마 버전은 올리지 않는다. 하트비늘을 가진 세이브를 이전 앱이 읽으면 진화의 돌과 같이 읽기 실패(백업으로 넘어감)한다. 이 위험은 진화의 돌 때와 같은 방식으로 받아들인다.
4. 획득은 야생 배틀 승리 드롭 10%(결정 A). 드롭 판정은 배틀 결과와 같은 로컬 저장에 들어간다.

### 2단계: 기술 떠올리기

1. 대상: 파티의 포켓몬. 떠올릴 기술이 없으면 원작 문구 "그 포켓몬에게 떠올리게 할 수 있는 기술은 없는 것 같구나"를 보여 주고 차감하지 않는다.
2. 목록: 위 원작 규칙에서 20개 상한만 뺀다(2026-11-27 사용자 결정: "최대 20개 제약사항 빼. 제약사항은 없을거야", 원작에 없는 앱의 선택). 1세대 151종 모두 `LocalMoveCatalog`의 레벨업 기술표를 쓰고, 380개 기술이 모두 실행 가능하므로 모든 종에 적용된다. 진화 전 단계에서만 배우는 기술도 지금 레벨까지면 넣는다(결정 F, 2026-12-17부터. 이전에는 원작처럼 넣지 않았다).
3. 기술 화면: 기술마다 타입·분류·위력·명중·PP·설명을 보여 주고 "떠올린다"/"돌아가기"를 둔다(결정 C). 확정 전 "{포켓몬}에게 {기술}을 떠올리게 하겠습니까?" 예/아니요를 묻는다(회복 도구 확인과 같은 앱의 선택).
4. 기술이 4개면 기존 잊기 흐름(`MoveLearningPanel`)으로 잊을 기술을 고른다. 비전 기술은 `MachineLearning.canForget` 기준을 따른다. 잊기를 포기하면 아무것도 바뀌지 않는다.
5. 확정: 하트비늘 1개 차감, 기술 추가(최대 PP, 포인트업 0), 같은 기술이 학습 대기열에 있으면 빼기를 한 번의 로컬 저장으로 한다. 저장에 실패하면 차감하지 않는다. 배틀 중·서버 권위 세이브에서는 열지 않는다.
6. 떠올린 기술은 교환 검증(`PokemonLegality`)을 통과해야 한다(레벨업 기술이므로 통과).

## 결정 (2026-11-26 사용자)

- **A. 획득: 야생 배틀 승리 드롭.** 원작 바위깨기에서 도구가 나왔을 때 하트비늘일 확률 10%를 빌려, 야생 포켓몬을 쓰러뜨려 이긴 배틀마다 10%로 하트비늘 1개를 얻는다(포획·도망·패배는 제외). 승리 결과 문구 뒤에 "하트비늘을 손에 넣었다!"를 보여 준다. 10%와 승리 조건은 이 스펙의 선택이다(원작에 야생 승리 드롭은 없다). 프렌들리숍에서는 팔지 않는다.
- **B. 진입: 가방에서 하트비늘 "사용한다".** 원작은 가방에서 쓸 수 없고 NPC에게 건넨다. 이 앱은 진화의 돌과 같은 필드 가방 흐름으로 연다(원작에 없는 앱의 선택). 배틀 가방에는 나오지 않는다.
- **C. 화면 (2026-11-27 변경, 아래 C2가 대신한다):** ~~기존 기술머신 화면 흐름 + 원작 기술 화면의 정보.~~ `MachineTeachingPanel`의 파티 → 기술 → 확인 → 완료 흐름을 넓혀 "떠올릴 기술 고르기" 단계를 넣는다. 그 단계는 원작 오버레이 68이 보여 주는 항목(타입·분류 아이콘, 분류·위력·명중·PP, 기술 설명, "떠올린다"/"돌아가기")을 기존 HGSS 컴포넌트로 그린다. 원작 NARC `a/1/1/0` 배경 추출과 화면 배치 재현은 하지 않는다.
- **C2. 화면: 원작 오버레이 68 두 화면 (2026-11-27 사용자 결정, C를 대신한다).** 요청: "하트비늘 사용 시 원작대로 UI들을 사용할 수 있도록 해줘. 사용한다를 하면 기존 포켓몬 파티에서 좀 더 디벨롭해서 보여줄 수 있도록 해줘." 선택: 두 화면을 위아래로(512×768, 배틀 화면과 같은 높이), 파티는 HGSS 파티 카드.
  - 아래 화면: NARC `a/1/1/0` 멤버 1(글자) + 2(화면) + 0(팔레트). 위 띠에 "TEACH WHICH MOVE?"(창 6,1,0,30×3), 왼쪽 기술 목록 4칸(칸 32px, 위 띠에 타입 아이콘 OBJ (22, 40+32k) 중심과 기술 이름, 아래 흰 칸에 PP), 오른쪽 CATEGORY·POWER·ACCURACY(창 17,4/6/8, 값 28,6/8, 분류 아이콘 OBJ (236,40))와 설명(창 17,10, 15×10), 아래 위·아래 화살표(OBJ (0,168)·(40,168), 넘길 수 없으면 회색)와 RETURN/TEACH 버튼(터치 영역 x120–183·192–255, y166–191). 커서는 OBJ 멤버 6·7 셀 6~8. 멤버 3은 칸 상태(보통·회색·노랑)와 두 번째 버튼 조각.
  - 위 화면: 멤버 1 + 4. 포켓몬 앞모습(중심 52,128), 이름·Lv.(창 2,2,5,9×8), "LEARNED MOVES"(창 2,1,0,20×3), 아는 기술 4칸(창 2,19,5,10×16, 타입 아이콘 OBJ (134, 48+32k)).
  - 문구: `msg_0747` 22~25(CATEGORY·POWER·ACCURACY·PP), 33(---), 34 RETURN, 35 TEACH, 36 TEACH WHICH MOVE?, 38 Lv., 39 LEARNED MOVES. 한국어는 번역이다.
  - 파티 고르기(원작은 파티 메뉴): 아래 화면은 원래 HGSS 파티 카드 2×3 그대로이고, 떠올릴 기술이 없는 포켓몬만 흐리게 보인다(고르면 원작 문구로 알린다). 위 화면은 커서가 있는 포켓몬의 앞모습과 아는 기술(위 화면 그림 그대로). 앱의 선택이다(2026-11-27 사용자: 기술 수 표시는 빼고 원래 파티 UI로).
  - 4개일 때 잊기·예/아니요는 기존 공용 흐름(`MoveLearningPanel`)을 쓴다. 원작 화면과 픽셀을 맞춘 캡처는 없다(소스 좌표로 배치).
- **E. 기술 목록의 RETURN (2026-12-03 사용자 결정).** 사용자 지적 "배울 수 있는 기술 리스트에서 esc하니까 이 화면이던데… 좀 다른 화면 같거든?". 원작 오버레이 68의 RETURN(B)은 기술 떠올리기를 끝내고 대화로 돌아간다. 앱은 목록에서 `Esc`·「돌아가기」를 누르면 파티 고르기로 돌아가던 것을, 기술 떠올리기를 끝내고 가방으로 돌아가게 바꿨다(사용자 선택 "가방으로 돌아가기"). 확인: `MoveRelearnerPanelTests.arrowKeysReachTeachAndReturn`, `givingUpOnTheMoveReturnsWithoutTeaching`.
- **D. 처음 방문 소개는 재현하지 않는다.** 처음부터 바로 포켓몬을 고른다.
- **F. 진화 전 단계의 레벨업 기술도 떠올린다 (2026-12-17 사용자 결정, 원작에 없는 앱의 선택).** 요청: "하트비늘로 배울 수 없는게 생각보다 많네. 하지만 이 서비스에서는 배울 수 있게 하고 싶어. 가디도 그렇고 다른 포켓몬들도." 원작 `MoveRelearner_GetEligibleLevelUpMoves`는 현재 종의 기술표만 본다. 앱은 현재 종과 그 진화 전 단계(레벨·돌·교환 진화, `PokemonLegality.lineage`)의 레벨업 기술 중 습득 레벨 ≤ 현재 레벨인 기술을 레벨 순으로 보여 준다(같은 레벨이면 현재 종 기술표 순서 먼저). 교환 검증이 받아 주는 레벨업 기술 집합(`PokemonLegality.levelUpMoves`)과 같아서 떠올린 기술은 교환에서도 통과한다. 예: 윈디는 가디의 화염방사를, 라이츄는 피카츄의 번개를 떠올린다. 확인: `HeartScaleTests.evolvedSpeciesRememberPreEvolutionMovesUpToTheirLevel`, `everyKantoSpeciesListsEveryForgottenLevelUpMoveAndAllArePlayable`(151종 Lv.100 목록 = 교환 검증 집합 − 아는 기술).

## 영향 범위

- Domain: `Inventory.swift`, 새 `MoveRelearner.swift`, `TrainerGame` 확정 함수, 야생 승리 처리(`TrainerGame+LocalBattleTurn.swift`)의 드롭, `LocalMoveCatalog` 조회.
- App: `TokenUsageStore+GameCommand.swift`, Presentation 프로토콜 `TokenUsageViewState.swift`.
- Presentation: `MachineTeachingPanel` 확장 또는 같은 흐름의 새 패널, `PetView+Panels.swift` 분기(`.items`가 지금 모두 돌 패널로 감), `HGSSItemBrowser.swift` 아이콘 이름·도구 주머니 아이콘, `ItemEffectDescription.swift`.
- 문구: `game-text-en.json`(`scripts/import-hgss-english-text.py`의 `ITEMS`에 93), `localization-en.json`.
- 그림: private-assets `ItemSprites/`, `ASSET_SOURCES.md`, `scripts/public-art.py`, `HGSSVisualAuditTests` 스프라이트 크기 목록.
- 분석: `AnalyticsTransition.actionKinds`에 떠올리기를 넣을지 `product-value-metrics` 정의와 함께 정한다(기본은 넣지 않음).
- 현재 계약: `local-single-player.md` 도구 절, `progression.md` 학습 경로, `macos-controls.md` 가방 절, `hgss-interface.md` 패널 규칙.

## Evidence

- 2026-11-26 1단계 구현: `InventoryItem.heartScale`(도구 포켓, 원작 영어 이름·설명 `game-text-en.json`, 한국어 설명은 원문 번역), 원작 아이콘 `item-heart-scale.png`(item_icon 138/139, 32×32, private-assets), 야생 승리 드롭(`TrainerGame+LocalBattleTurn.swift`, 픽업 판정 뒤 같은 난수열). 2단계 전까지 가방의 "사용한다"는 비활성이다.
- 테스트: `HeartScaleTests`(시드 200개에서 드롭 횟수·문구·수량 일치, 세이브 왕복과 도구 포켓), `HGSSVisualAuditTests` 아이콘 32×32. `PetDomain` 495개, `PetPresentation` 630개 통과, `PokeAIlday` Debug 빌드 성공.
- 2026-11-27 2단계 구현: `MoveRelearner.swift`(`relearnableMoves`, `relearnMove`), `TokenUsageStore.relearnMove`(로컬 저장 실패 시 차감 없음), `MoveRelearnerPanel`(파티 → 기술 목록과 세부 정보 → 공용 `MoveLearningPanel` 배우기·잊기 흐름). 배우기 화면의 첫 문구는 원작 `msg_0747_00015`처럼 "{포켓몬}은 {기술}을 떠올리고 싶다!"("wants to remember the move")이고(2026-11-27 사용자 결정), 확인 단계는 별도 문구 대신 공용 흐름의 "새로운 기술을 배우겠습니까?"/"다른 기술을 잊게 하겠습니까?" 예/아니요를 쓴다. 대사는 원작 `msg_0635_T30R0601` 12~14, `msg_0747` 11·14의 영어를 쓰고 한국어는 번역이다.
- 테스트: `HeartScaleTests` 7개(이상해씨 Lv.20 목록 [33, 45, 73, 22], 라이츄의 피카츄 전용 기술 제외, 151종 Lv.100에서 잊은 레벨업 기술이 모두 나오고 실행 가능, 차감·최대 PP·포인트업 0, 빈 칸 채우기), `MoveRelearnerPanelTests` 4개(키보드로 4개일 때 잊기까지, 떠올릴 기술 없음, 포기 시 차감 없음, 한·영 렌더 `move-relearner-*.png`). `PetDomain` 500개, `PetPresentation` 634개 통과, `PokeAIlday` Debug 빌드 성공.
- 2026-11-27 실제 앱 확인(`main` af6373f Debug 빌드, 격리 홈, `pokeailday-app-qa`, 키보드 조작). 세이브: 이상해씨 Lv.5 두 마리. A는 몸통박치기·덩굴채찍·씨뿌리기·독가루(4개, 울음소리를 잊음), B는 몸통박치기만. 하트비늘 2개.

  | 항목 | 결과 |
  | --- | --- |
  | 도구 포켓의 원작 아이콘·"하트비늘 ×2", 설명(원작 문구 + 효과 설명)과 **사용한다** | 통과 |
  | 위 화면 "배운 기술"(앞모습·Lv.·기술 4칸), 아래 화면 HGSS 파티 카드 2장 | 통과 |
  | A 선택 → 아래 화면 목록에 울음소리만, 분류 아이콘·위력 ---·명중 100·설명, 다음/이전 화살표 비활성, 떠올리기·돌아가기 | 통과 |
  | "떠올리고 싶다!" → "4개 알고 있으므로…" → "다른 기술을 잊게 하겠습니까?" 예 → 잊을 기술 목록 → 독가루 → "독가루를 잊게 하겠습니까?" 예 → "1, 2, ... 짠!" 메시지 상자 → 가방, ×1 | 통과 |
  | 다시 열면 A 카드가 흐리고, 고르면 "미안하구나... 떠올릴 수 있는 기술은 없는 것 같구나." | 통과 |
  | B 선택 → 울음소리 → 예 → 위 화면 2칸째에 울음소리, "이상해씨는 울음소리를 배웠다!" → 가방, 하트비늘 0 | 통과 |
  | 종료 뒤 세이브: A [몸통박치기, 덩굴채찍, 씨뿌리기, 울음소리 40/40], B [몸통박치기, 울음소리 40/40], 포인트업 0, `heartScale` 없음 | 통과 |

- 실제 앱에서 찾은 차이 2건(2026-11-27 사용자 요청으로 고침): ① 마지막 쪽이 레벨업과 같은 "배웠다!"였다. 원작 `msg_0747_00014`를 따라 "{포켓몬}은 잊고 있던 {기술}을 떠올렸다!"로 바꿨다(`MoveRelearnerPanel.receipt`, 영어 "remembered the move … it had forgotten!"). ② "떠올릴 수 있는 기술은 없는 것 같구나" 안내가 떠 있으면 `→`가 안내만 닫고 커서는 그대로였다. 방향키는 안내를 닫고 바로 커서를 옮긴다(`Enter`는 닫기만). 테스트: `lastReceiptPageSaysRemembered`, `arrowMovesPastTheNothingToRememberLine`(수정을 되돌리면 실패 확인). 고친 뒤 실제 앱(73fcb59 Debug, 같은 세이브)에서 다시 확인했다: 4개 경우 "독가루를 잊었다!" → "그리고..." → "잊고 있던 울음소리를 떠올렸다!", 1개 경우 마지막 쪽도 "떠올렸다!", 흐린 카드 안내에서 `→` 한 번에 안내가 닫히고 다음 카드로 커서가 옮겨짐, 종료 뒤 세이브의 기술과 하트비늘 0개가 맞음.
- 보지 못한 것: 야생 승리 드롭(조우가 활동 틱에서만 생김, `HeartScaleTests`로만 확인), 마우스 조작, 영어 실제 앱, 결과 문구 중 "잊었다"·"그리고..." 쪽(접근성 트리에 글자가 없어 화면으로 첫 쪽만 봄). `make ui-check` 전체 렌더도 남았다. 이전 확인(08:13 빌드, 단일 화면)은 이 구현 이전이라 기록하지 않았다.

- 2026-11-27 결정 C2 구현: `scripts/export-hgss-move-relearner-artwork.py`(NARC `a/1/1/0` 위·아래 화면, 빈 칸, TEACH 버튼 띠, 화살표, 커서, private-assets `HGSSMoveRelearnerArtwork/`), `MoveRelearnerPanel` 두 화면(512×768, `PetView.usesRelearnerCanvas`), 파티는 원래 `HGSSPartyCard`(떠올릴 기술이 없으면 흐리게). 타입·분류 아이콘은 기존 `HGSSBoxArtwork`·`HGSSSummaryArtwork` 원작 그림을 쓴다. 테스트: `MoveRelearnerPanelTests` 5개(두 화면 파티·스크롤 목록 렌더 추가), `PetPresentation` 638개 통과. 원작 캡처와 픽셀 비교는 하지 않았다(소스 좌표 배치).

- 2026-11-27 결과 문구: 떠올리면 공용 `MoveLearningReceipt` 문구("1, 2, ... 짠!" → 잊었다 → "그리고..." → 배웠다)를 떠올리기 화면의 메시지 상자 하나에서 Enter로 넘기고, 마지막 쪽에서 가방으로 돌아간다. 떠올리기 화면이 열려 있는 동안 `PetView`의 기술 배움 안내는 띄우지 않는다(두 상자가 겹친 사용자 지적). 테스트: `fourMovesRememberThroughTheForgetFlow`.

- 2026-11-27 방향키: 원작 overlay 68 커서 표(목록 마지막 칸에서 아래로 RETURN)를 따라, 마지막 기술에서 `↓`로 아래 줄(다음·이전 화살표, 떠올리기, 돌아가기)에 커서(OBJ 셀 7·8)를 두고 `←`·`→`로 옮긴다. 파티는 `GamePartyNavigation`으로 돌아가기까지 간다. 테스트: `arrowKeysReachTeachAndReturn`.

- 2026-11-27 드롭 확률 하향(사용자 결정): "하트비늘 야생 포켓몬을 통해 얻는 확률 좀만 낮추자 6.66 퍼센트정도". 결정 A의 10%를 1/15(약 6.67%)로 낮췄다. 원작 근거 없음(앱의 선택). 테스트: `HeartScaleTests.wildVictoryDropsOneHeartScaleAboutOneInFifteen`.

- 2026-11-27 전체 버튼 방향키 점검(사용자 요청): `Presentation/Sources`의 버튼을 화면별로 키 처리와 대조했다. 마우스로만 누를 수 있던 곳을 고쳤다 — 기술머신·진화의 돌 화면의 돌아가기(목록 다음 칸), 업데이트 화면의 보조 버튼(다시 확인·다운로드 취소·지원 안내·나중에/앱 종료), 로컬 설정(알림 설정·언어·업데이트 확인), 배틀 포켓몬 고르기의 취소·도망/포기. 테스트: `ButtonKeyboardReachTests`(수정 전 3개 실패 확인). 남은 것: 온라인 전용 화면(`AccountPanel`·`PvpBattlePanel`·`BattleInvitationPanel`, 로컬 앱에서 숨김), 파티 정원 초과 해결 버튼(로컬 저장에서는 거의 생기지 않음), 진화 취소는 `⌘C` 단축키.

## 검증 계획

- `PetDomain`: 야생 승리 드롭(고정 시드로 10% 경계, 포획·도망·패배 제외), 떠올릴 기술 목록(레벨 경계, Lv.1 기술, 아는 기술 제외, 진화 전 기술 포함(결정 F), 20개 상한), 차감과 저장 실패 시 롤백, 4개일 때 교체와 포기, PP·포인트업, 대기열 정리, 교환 검증 통과, 하트비늘 세이브 왕복.
- `PetPresentation`: 진입·목록·잊기·완료 흐름의 키보드·마우스(`presentation-tests.md`), 하트비늘 아이콘 크기, 한·영 렌더(`make ui-check`, `make macos-audit-en`).
- 실제 앱: `pokeailday-app-qa`로 하트비늘을 넣은 세이브에서 3개 이하·4개 경우를 한 번씩 확인.
