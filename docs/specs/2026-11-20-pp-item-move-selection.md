# PP 도구의 기술 고르기 화면

상태: 구현·검증 완료 (2026-11-20, 사용자 요청: 원작 하트골드 화면과 동작 그대로)

## 필드

원작 근거: `pret/pokeheartgold` `e1d5a46`의 `src/party_menu_items.c` `PartyMenu_SelectMoveForPpRestoreOrPpUp`, `PartyMenu_Subtask_SelectMove`.

- 포켓몬을 고르면 파티 화면을 그대로 두고, 파티 메뉴 창(`HGSSContextMenuWindow`)에 기술 이름 4개와 "그만두기"를 띄운다. PP 숫자는 표시하지 않는다. 창은 고른 포켓몬의 반대쪽 열에 연다.
- 안내는 "어느 기술을 회복할까요?"(`msg_0300_00041` "Restore which move?"), 포인트업은 "어느 기술의 PP를 올릴까요?"(`msg_0300_00042`).
- PP 도구는 모든 포켓몬을 고를 수 있다. PP가 가득 찬 기술을 고르면 "효과가 없을 것 같다."(`msg_0300_00102`)를 띄우고 다음 버튼·클릭에 가방으로 돌아간다. "그만두기"·취소는 포켓몬 선택으로 돌아간다.

## 배틀

원작 근거: 하트골드의 `files/pbr/b_plist_gra.narc`는 pokeplatinum `res/prebuilt/battle/graphic/b_plist_gra.narc`와 바이트가 같다. 배치는 pokeplatinum `src/battle_sub_menus/battle_party*.c`의 `BATTLE_PARTY_SCREEN_RESTORE_MOVE_PP`, 커서는 하트골드 `src/battle/battle_cursor.c`(`a/0/0/8` 팔레트 80, 캐릭터 250, 셀 251, 애니 252).

- 포켓몬을 고르면 배틀 파티의 "Restore which move?" 화면(`HGSSBattleRestorePPScreen`)을 연다. 배경은 화면 8·9, 기술 버튼 4개(128×48)에 기술 이름·타입 아이콘·"PP 현재/최대", 빈 칸은 비활성 버튼, 위쪽에 포켓몬 아이콘·이름·성별·타입, 아래 메시지 상자와 돌아가기 버튼이다.
- 커서는 원작 빨간 꼭짓점 4개이며 6프레임마다 바깥으로 0·1·2·1px 움직인다. 방향키는 `sRestoreMovePPScreenCursorPositions`를 따른다(기술 2×2 → 아래로 돌아가기, 돌아가기에서 위는 직전 기술).
- PP가 가득 찬 기술: "효과가 없을 것 같다."를 띄우고 가방으로 돌아간다. 턴을 쓰지 않는다. 돌아가기는 포켓몬 선택, 포켓몬 선택에서 취소는 가방으로 돌아간다.
- 그림은 `scripts/export-hgss-battle-party-artwork.py`로 `HGSSBattlePartyArtwork/`에 뽑고 `private-assets`에 고정한다.

## 원작과 다른 점

- 원작은 기술 버튼에서 PP를 1씩 올린 뒤 "PP를 회복했다."를 보여 준다. 앱은 사용 즉시 배틀 화면으로 돌아가 결과를 배틀 메시지로 보여 준다.
- 배틀 중 포켓몬 선택은 이전처럼 필드 파티 화면을 쓴다.

## 검증

- `HGSSVisualAuditTests.ppItemMoveListUsesThePartyMenuWindow`, `battleRestorePPScreenUsesTheBattlePartyArtwork`: 한국어·영어 렌더 확인.
- `battleRestorePPCursorFollowsTheOriginalStops`: 커서 이동 표.
- PetPresentation 전체 통과.
