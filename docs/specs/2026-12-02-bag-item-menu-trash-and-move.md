# Change spec: 가방 도구 메뉴의 버린다와 이동

Status: Implementing
Owner: char-yb
Approval: 2026-12-02 사용자 요청. 원작 가방 도구 메뉴 캡처(「버린다」·「건네준다」·「이동」·「그만둔다」)를 보여 주고 "원작 하트골드 방식을 채택해", "참고해서 그대로 재현해줘"라고 했다.
Current contract: [로컬 모험 — 가방](../domain/local-single-player.md), [HGSS 인터페이스](../design/hgss-interface.md)

## Change and acceptance

필드 가방의 도구 메뉴(원작 `BagApp_PrepareContextMenu`) 2×2 칸 중 1번(오른쪽 위)과 3번(아래 가운데)이 비어 있었다. 원작대로 채운다.

1. 「버린다」(칸 1): TM/HM 포켓에는 없다. 2개 이상이면 원작 수량 화면(`BAG_BG_LAYOUT_TRASH`)이 열린다. 도구 칸 아래 「× 001」 창과 자리별 위아래 화살표, A 「버린다」, B 「그만둔다」가 있다. 화살표는 상점 수량과 같다(↑↓ 1개 순환, ←→ 10개). 개수가 100 미만이면 백의 자리, 10 미만이면 십의 자리 화살표를 숨긴다. 1개뿐이면 수량 화면 없이 바로 묻는다.
2. 「{도구}를 {n}개 버려도 괜찮습니까?」에 「예」면 「{도구}를 {n}개 버렸다.」를 보이고, 그 창을 닫을 때 가방에서 뺀다(`BagAppMainTask_CompleteToss_WaitButton`). 「아니요」나 수량 화면의 B는 목록으로 돌아간다.
3. 「이동」(칸 3): TM/HM·나무열매 포켓에는 없다. 「{도구}를 어디로 옮길까요?」를 띄우고, 다른 도구를 이름만 있는 얇은 판으로 바꾼다(`BAG_BG_LAYOUT_MOVE`). 이름은 판 왼쪽에 붙고(`sItemNameWindowParam`, DS x 32), 마지막 도구 뒤의 빈 칸은 점선 없이 지운다(`sMoveModeFillBgParam`). 커서로 칸을 골라 A를 누르면 도구를 원래 자리에서 빼서 그 칸에 끼운다(`MoveItemSlotInList`). B는 순서를 그대로 두고, 도구가 있던 페이지로 돌아간다.
4. 이동한 순서는 저장된다. 그 뒤에 새로 얻은 도구는 지금처럼 맨 앞에 온다([최근 순 명세](2026-11-18-bag-pockets-and-recent-order.md)).

Non-goals: 원작 칸 1의 「등록」(Y 버튼 등록)은 앱에 등록 기능이 없어 넣지 않는다. 앱에 없는 중요한 도구 포켓의 버리기 금지 규칙은 다루지 않는다.

## Constraints and open decisions

- 저장: 이동은 `Inventory.recentItems`의 순서만 바꾼다. 새 필드가 없어 예전 세이브와 서버 역직렬화는 그대로다.
- 배틀 중과 서버 모험은 거절한다(`TrainerGame.tossItem`, `moveBagItem`).
- 한국어 문구는 원작 한국어판과 대조하지 못했다. 영어는 msg_0010(00001 TRASH, 00075 MOVE, 00046, 00054, 00055)을 따른다.

## Evidence and completion

- 원작 근거(pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`): `src/application/bag/bag_app_main.c` `BagApp_PrepareContextMenu`, `BagApp_ItemContextMenu_Trash`, `BagAppMainTask_Toss_SelectQuantity`, `BagAppMainTask_MoveItem`, `bag_app_sprite.c` 템플릿, `src/bag.c` `MoveItemSlotInList`. 그림은 bag_graphics char 51·cell 49·palette 47 bank 8의 cell 25·27(화살표), 37(A 버린다), 39(B 그만둔다)를 `scripts/export-hgss-bag-artwork.py`로 뽑았다.
- Targeted checks: `InventoryBagOrderTests`(이동 순서·저장, 버리기 개수와 TM 거절, 둘 다 수정 전 실패 확인). `BagKeyboardNavigationTests`(버리기 수량→확인→결과, 1개는 바로 묻기·아니요·Esc, 이동·취소와 이동 중 빈 칸 점선 없음(수정 전 실패 확인), TM 포켓 빈 칸). 화면: `bag-item-menu.png`, `bag-trash-quantity.png`, `bag-trash-confirm.png`, `bag-trash-done.png`, `bag-move.png`.
- Skipped: 실제 앱에서 세이브에 남는지는 확인하지 않았다.
