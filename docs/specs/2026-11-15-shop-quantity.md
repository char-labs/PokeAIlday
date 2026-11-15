# Change spec: 프렌들리숍 구매 수량

Status: Implemented; 실제 앱 화면 확인 남음 — 2026-11-15 사용자 요청: 원작 HGSS처럼 여러 개를 한 번에 사고, 방향키 조작도 재현한다.

## 원작 HGSS
상품을 고르면 "몇 개 사겠습니까?"와 `×01` 수량 상자, 합계 금액이 나온다. 위/아래는 1개, 좌/우는 10개씩 바꾼다. 결정하면 "n개 해서 ¥합계입니다. 괜찮겠습니까?" 예/아니요를 묻고 구입한다.

## 변경
- 도메인: `TrainerGame.purchasableQuantity(of:)` = min(소지금 ÷ 가격, 99 − 보유 수), 잠긴 상품은 0. `purchase(_:quantity:)`는 전부 살 수 있을 때만 사고, 아니면 아무것도 바꾸지 않는다.
- 화면(로컬 모험): 상품 선택 → 수량 상자(`↑↓` ±1 순환, `←→` ±10 끝에서 멈춤, 마우스 −10/−1/+1/+10) → 확인(기본값 예) → 구입. `Esc`는 확인에서 수량 상자로, 수량 상자에서 상품 목록으로 돌아간다.
- 살 수 있는 개수가 0이면(잔액 부족) 기존 안내를 그대로 보여 준다.
- 서버 모험은 명령에 수량이 없어서 지금처럼 1개씩 산다.
- 비목표: 몬스터볼 10개 구입 시 프리미어볼 증정(앱에 프리미어볼이 없다).

## 검증
- `TrainerGameTests.shopQuantityIsCappedByMoneyAndBagAndBuysAllOrNothing`
- `ShopKeyboardTests.quantityStepsLikeTheHGSSShop`, `shopEntryWithACeilingAsksQuantityThenConfirms`(Enter → →(11) ↑(12) Enter Esc ↓(11) Enter Enter → 11개 구입)
- 남은 확인: 실제 앱의 수량 상자 배치.
