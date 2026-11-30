# PP 도구의 기술 고르기 화면

상태: 구현·검증 완료 (2026-11-20, 사용자 요청: 원작 하트골드 화면과 동작 그대로)

## 필드

원작 근거: `pret/pokeheartgold` `e1d5a46`의 `src/party_menu_items.c` `PartyMenu_SelectMoveForPpRestoreOrPpUp`, `PartyMenu_Subtask_SelectMove`.

- 포켓몬을 고르면 파티 화면을 그대로 두고, 파티 메뉴 창(`HGSSContextMenuWindow`)에 기술 이름과 "남은 PP/최대 PP" 4개, "그만두기"를 띄운다(사용자 요청 2026-11-20, 원작 창보다 넓다). 창은 고른 포켓몬의 반대쪽 열에 연다.
- 안내는 "어느 기술을 회복할까요?"(`msg_0300_00041` "Restore which move?"), 포인트업은 "어느 기술의 PP를 올릴까요?"(`msg_0300_00042`).
- PP 도구는 기절한 포켓몬을 포함한 모든 포켓몬을 고를 수 있고, PP가 1이라도 모자란 기술이면 회복량보다 적게 모자라도 쓸 수 있다(최대치에서 멈춘다, `ppItemsRestoreAFaintedPokemonsMovesByAnyMissingAmount`). PP가 가득 찬 기술을 고르면 배틀과 같은 "사용해도 효과가 없다!"를 띄운다. 다음 키에 안내를 닫고 그 키를 그대로 처리하므로 방향키로 다른 기술을 바로 고를 수 있다(사용자 요청 2026-11-20). "그만두기"·취소는 포켓몬 선택으로 돌아간다.
- PP 회복은 배틀과 같이 목록의 PP를 한 프레임에 1씩 올리고 "PP가 회복되었다."를 띄운 뒤, 다음 입력에 도구를 쓰고 가방으로 돌아간다. 포인트업은 바로 적용한다.

## 배틀

원작 근거: 하트골드의 `files/pbr/b_plist_gra.narc`는 pokeplatinum `res/prebuilt/battle/graphic/b_plist_gra.narc`와 바이트가 같다. 배치는 pokeplatinum `src/battle_sub_menus/battle_party*.c`의 `BATTLE_PARTY_SCREEN_RESTORE_MOVE_PP`, 커서는 하트골드 `src/battle/battle_cursor.c`(`a/0/0/8` 팔레트 80, 캐릭터 250, 셀 251, 애니 252).

- 포켓몬을 고르면 배틀 파티의 "Restore which move?" 화면(`HGSSBattleRestorePPScreen`)을 연다. 배경은 화면 8·9, 기술 버튼 4개(128×48)에 기술 이름·타입 아이콘·"PP 현재/최대", 빈 칸은 비활성 버튼, 위쪽에 포켓몬 아이콘·이름·성별·타입, 아래 메시지 상자와 돌아가기 버튼이다.
- 커서는 원작 빨간 꼭짓점 4개이며 6프레임마다 바깥으로 0·1·2·1px 움직인다. 방향키는 `sRestoreMovePPScreenCursorPositions`를 따른다(기술 2×2 → 아래로 돌아가기, 돌아가기에서 위는 직전 기술).
- 안내는 "어느 기술을 회복하겠습니까?"(94 "Restore which move?")다.
- 기술을 고르는 동안에는 하단 안내 옆의 돌아가기 버튼을 사용한다. 배틀에서 효과 없음·PP 회복 결과가 나오면 전체 하단을 결과창으로 덮고 다음 입력을 기다린다.
- PP가 가득 찬 기술: "사용해도 효과가 없다!"(81 "It won’t have any effect.")를 띄우고 가방으로 돌아간다. 턴을 쓰지 않는다. 돌아가기는 포켓몬 선택, 포켓몬 선택에서 취소는 가방으로 돌아간다.
- 회복할 기술을 고르면 같은 화면에서 "PP가 회복되었다."(`BattleParty_Text_ItemRestoredPP` "PP was restored.")를 띄우고, 기술 버튼의 PP를 1프레임(1/60초)에 1씩 회복된 값까지 올린다(`BattlePartyTask_UseRestorationItem`). 그다음 버튼·클릭 입력에 도구를 쓰고 배틀로 돌아간다.
- 그림은 `scripts/export-hgss-battle-party-artwork.py`로 `HGSSBattlePartyArtwork/`에 뽑고 `private-assets`에 고정한다.

## 한국어 문구 근거

하트골드 한국어판 ROM 문구는 확보하지 못했다. 배틀 파티 화면은 같은 `battle_party` 뱅크를 쓰는 한국어판 플라티나 ROM 문구를 따른다. 근거는 그 ROM에서 읽은 줄을 테스트로 고정한 팬 프로젝트 [ksiwon/radiant-platinum](https://github.com/ksiwon/radiant-platinum) `01888ce`의 `src/ui/battle/romText.test.ts`(94 "어느 기술을 회복하겠습니까?")와 `docs/PARITY.md` §2.26(81 "사용해도 효과가 없다!")이다. 하트골드 한국어판과 같은지는 확인하지 않았다.

- 같은 근거로 배틀의 다른 물음도 맞췄다. 도구 대상 고르기는 "어느 포켓몬에게 쓰겠습니까?"(7 "Use on which Pokémon?"), 교대 화면은 기절 교대·일반 교대 모두 "포켓몬을 선택해 주십시오"(6 "Choose a Pokémon.", `BattlePartyText_…`의 `PrintSelectOptionText`가 도구 모드가 아니면 늘 이 줄을 쓴다)다. 이전의 "교대할 포켓몬을 선택하세요"·"기절한 포켓몬을 교대해 주세요"는 원작에 없는 구분이라 없앴다.
- "PP가 회복되었다."(87)는 위 자료에도 없어 앱의 "{name}의 HP가 회복되었다!" 문구에 맞춘 추정 문구다.
- 필드 파티 메뉴의 "어느 기술을 회복할까요?"는 다른 뱅크라 바꾸지 않았다. 필드의 효과 없음 안내는 사용자 요청으로 배틀 문구 "사용해도 효과가 없다!"를 같이 쓴다.

## 원작과 다른 점

- 원작의 회복 효과음(`SEQ_SE_DP_KAIFUKU`)은 앱에 메뉴 효과음이 없어 재생하지 않는다.
- 배틀 중 포켓몬 선택은 이전처럼 필드 파티 화면을 쓴다.

## 검증

- `HGSSVisualAuditTests.ppItemMoveListUsesThePartyMenuWindow`, `battleRestorePPScreenUsesTheBattlePartyArtwork`: 한국어·영어 렌더 확인.
- `battleRestorePPCursorFollowsTheOriginalStops`: 커서 이동 표.
- `battleRestorePPCountsUpOnePointPerFrame`: 카운트업 값(구현 전 실패, 구현 후 통과).
- PetPresentation 전체 통과.
