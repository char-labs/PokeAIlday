# Change spec: 지니게 하다와 맡다

Status: Approved
Owner: sumi-0011
Approval: 이슈 [#1](https://github.com/char-labs/PokeAIlday/issues/1). 오너가 2026-11-28 댓글로 화면 1·2·3·5에 동의했다. 2026-11-30 가방 세로 메뉴와 배틀 뒤 도구 처리를 물은 답글에 "넵 확인했습니다! 원작대로 고쳐도 좋을 거 같네요"라고 답하고 `approved` 라벨과 담당자(sumi-0011)를 지정했다. 배틀 뒤 도구 처리는 같은 날 기여자 결정으로 별도 변경으로 나눴다.
Current contract: [로컬 모험](../domain/local-single-player.md), [macOS 조작](../guides/macos-controls.md), [HGSS 인터페이스](../design/hgss-interface.md)

## Change and acceptance

플레이어가 파티 포켓몬에게 가방의 도구를 지니게 하거나 맡을 수 없다. 원작 HGSS 흐름으로 추가한다.

1. 파티 메뉴의 「능력 보기」 다음(대표 펫으로가 있으면 그다음)에 「도구」가 있다. 누르면 「지니게 하다 / 맡다 / 그만두기」로 바뀐다. 「지니게 하다」는 가방을 연다.
2. 필드 가방에서 도구를 열면 원작 가방의 도구 메뉴 화면이 나온다. 위에 설명, 가운데에 고른 도구 칸과 「{도구}를 어떻게 할까요?」 창, 아래에 2×2 버튼(왼쪽 위 「사용한다」, 오른쪽 위 「버린다」, 왼쪽 아래 「건네준다」, 아래 가운데 「이동」)과 오른쪽 아래 「그만둔다」가 있다. 「버린다」·「이동」은 [별도 명세](2026-12-02-bag-item-menu-trash-and-move.md)를 따른다. 쓸 수 없는 도구는 「사용한다」 칸이 비고, 커서는 원작처럼 언제나 왼쪽 위 칸에서 시작한다. 방향키는 원작 `sContextMenuDPadDestinations`를 따른다(↓ 「건네준다」, 「건네준다」에서 ← 「그만둔다」). 「건네준다」는 파티 선택을 연다. 파티의 「지니게 하다」로 연 가방은 원작 `BAG_VIEW_CONTEXT_GIVE_ITEM`처럼 메뉴 없이 고른 도구를 바로 지니게 한다. 2026-12-02 사용자가 처음 구현한 세로 메뉴를 보고 원작 방식을 요청해 바꿨다(사용자 캡처 대조).
3. 빈손에 주면 가방 1개가 줄고 지닌다. 이미 지녔으면 바꿀지 묻고, 예면 옛 도구가 가방으로 간다.
4. 맡으면 가방 1개가 늘고 빈손이 된다. 빈손이면 안내만 한다.
5. 맡거나 바꿀 도구가 가방에 99개 있으면 아무것도 바뀌지 않고 "가방이 가득 찼다"를 보여 준다.
6. 비전머신은 지니게 할 수 없다. 기술머신은 할 수 있다.
7. 가방 목록에 없는 도구(픽업 등)는 맡거나 바꿀 수 없고 이유를 보여 준다. 도구는 그대로 남는다.
8. 배틀 중, 통신대전 참가 화면, 서버 권위 세이브에서는 메뉴가 없고 도메인 명령도 거절한다. 교환으로 받았지만 상대 Mac이 아직 저장하지 않은 포켓몬(`unsettledTrade`)도 거절한다. 그 교환은 되돌려질 수 있어 도구가 복제되거나 사라지기 때문이다(2026-12-01 PR 점검).
9. 지닌 포켓몬의 파티 카드에 원작 표시가 나온다.
10. 가방과 포켓몬은 한 번의 로컬 저장으로 바뀐다. 저장에 실패하면 둘 다 그대로다.

비목표: 배틀 뒤 도구 처리(아래 표, 별도 변경), 학습장치(#2), 픽업 변경과 도구 추가(#3), 야생 지닌 도구, PC 도구 이동, 메일.

## 원작 근거 (`pret/pokeheartgold` `8946577`)

| 항목 | 원작 | 출처 |
| --- | --- | --- |
| 진입 | 파티 「도구」, 가방 GIVE | `party_menu.c` 1615-1660, `bag_app_main.c` 1663-1690 |
| 가방 도구 메뉴 (`e1d5a46`) | 칸 0 사용, 1 버리기·등록, 2 건네주기, 3 이동, 4 취소. 칸 버튼 bag_graphics char 51·cell 22·palette 47 bank 8, 취소 cell 16, 커서 cell 23·17(bank 9), 위치 (48,144)(144,144)(48,176)(144,176)(224,176) | `src/application/bag/bag_app_main.c` `BagApp_PrepareContextMenu`·`sContextMenuDPadDestinations`, `bag_app_sprite.c`, `bag_app_window.c` |
| 주기·바꾸기·맡기 | 위 3~5 | `party_menu.c` 2461-2660, `party_menu_list_items.c` 125-160 |
| 못 지니는 도구 | `prevent_toss`. HM01·HM08은 true, TM02·TM56은 false | `item_data.csv` |
| 문구 | 78·79·82·83·84·85·107 | `msg_0300.json` (한국어는 번역) |
| 지닌 도구 표시 | `plist_gra` 18(NANR)·19(NCER)·20(NCGR)·21(NCLR). 8×8 타일 3개 중 0번(1번 메일, 2번 볼캡슐) | `resdat_00000048·49·51`, `party_menu_sprites.c` 514-538 |
| 표시 위치 | 아이콘 중심 + (8, 8)이 기준점이고 타일은 x −8, y 0에 놓인다. 첫 카드 기준 DS (30,24)~(38,32) | `party_menu.c` 139-155, `plist_gra` 19 |

## 배틀 뒤 도구 (관찰과 원작)

| 상황 | 원작 | 관찰한 앱 동작 (`fe11839`~`1044b42`, 코드 읽기) |
| --- | --- | --- |
| 쓴 나무열매·던진 도구 | 사라진다(`battle_io_command.c` 462) | 사라진다 |
| 탁쳐서떨구기 | 배틀 뒤 돌아온다(같은 곳, `battlerBitKnockedOffItem`) | **영구히 사라진다** (`LocalCombat`, move 282가 파티 개체를 바로 바꿈) |
| 상대 NPC의 도둑질·탐내다 | 실패한다(`battle_command.c` 3095, 통신·프런티어 제외) | **빼앗아 갈 수 있다** (`LocalAbilityLifecycle.steal`에 제한 없음) |
| 상대 NPC의 트릭·바꿔치기 | 실패한다(`battle_command.c` 3880) | **바뀐다** (`LocalAdvancedSupportEffects` 271·415) |

도구를 지니게 할 수 있으면 이 차이로 사용자 도구가 사라진다. 실제 배틀 재현은 아직 하지 않았다.

## Constraints and open decisions

- 저장: `heldItem`은 문자열을 유지하고 스키마를 올리지 않는다. `InventoryItem` 이름을 kebab-case로 바꾼 ID 하나로 잇는다. 지닐 수 있는 도구(비전머신을 뺀 전부)는 모두 `itemNames`에 있어 교환 검증이 거절하지 않는다. 지닐 수 없는 비전머신 중 `hm08`은 `itemNames`에 없다. `HeldItemTests`가 고정한다.
- 그림: 공개 소스에서 추출해 `private-assets`에 넣는다. 서브모듈 변경이 따로 필요하다.
- 배틀 차이 세 건은 별도 변경으로 고친다. 학습장치(#2)보다 먼저 끝낸다. 그 전까지 지닌 도구는 상대 기술로 사라질 수 있다.
- 픽업을 끄는 일은 #3에서 따로 다룬다.

## Evidence and completion

- Targeted checks and acceptance evidence: 도메인 규칙(3~8, ID 매핑)은 `HeldItemTests` 9개(미정산 교환 거절과 지닌 도구 이름의 앱 언어 표시 포함, 둘 다 수정 전 실패 확인). 화면(1·2)은 구현했다. 1의 메뉴 순서는 `HGSSPartyContextMenuTests`, 2의 원작 도구 메뉴는 `BagKeyboardNavigationTests`(방향키 경로, 빈 칸, 원작 버튼 그림 픽셀 확인, 둘 다 수정 전 실패 확인)와 `held-item-bag-menu.png`, 3의 확인창은 `HeldItemPanelTests`가 본다. 저장(10)은 `LocalGameRuntimeTests`에 저장과 저장 실패를 확인했다. 9는 `party-held-item.png`를 카드에 연결했고 `HeldItemPanelTests`가 위치를 본다. 서브모듈은 `main`이 가리키는 커밋을 따른다.
- Verification scope/date and skipped checks: `PetDomain`은 Xcode 26.6에서 빌드·테스트된다. `PetPresentation`과 `LocalGameRuntimeTests`도 2026-11-30 Xcode 27.2에서 실행했다. 화면 2개(`shopSlotDrawsTheOriginalIconPixelForPixel`, `tradeSequenceRendersEveryPhase`)는 변경 전에도 같은 값으로 실패한다. `FloatingPetPanelTests`는 Dock 테스트가 실행마다 1~3개 실패한다. 변경 전에는 1개가 실패했고, 이 모듈은 바꾸지 않았다. `PetView` 이동(파티 ↔ 가방, 맡다)은 `HeldItemPanelTests`가 테스트 저장소로 실제 패널에 키를 넣어 확인한다. 실제 앱은 2026-11-30 격리 프로필의 Debug 빌드에서 키보드로 파티·가방 양쪽 주기, 바꾸기(예·아니요), 맡기, 빈손에서 맡기, 카드 표시, 재실행 뒤 유지를 확인했다. 마우스 조작과 VoiceOver는 앱에서 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: 구현과 같은 PR에서 위 계약 문서를 고친다.
- Unresolved follow-ups and their active destination: 배틀 뒤 도구 처리(이슈 미등록), #2, #3.
