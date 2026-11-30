# Change spec: 라운지 프렌들리숍 자판기

Status: Implementing
Owner: char-yb
Approval: 2026-12-01 사용자 요청("여기 음료수 사는 정책과 아이템 구매들도 넣어줘. 원작 하트골드를 그대로 재현해."), 같은 날 질문 답("선반도 자판기로", "자판기 음료 구매")
Current contract: [macOS 조작](../guides/macos-controls.md#라운지)
Related: [라운지 프런티어 로비·프렌들리숍 보강](2026-11-30-lounge-frontier-mart-additions.md)

## Change and acceptance

- 숍 뒷벽의 유리 냉장고(라운지 (56–59, 6), (56–59, 7)에서 위를 보고 말 걸기)와 병 선반(기존 (52–55, 7))이 원작 셀라돈백화점 옥상 자판기(`scr_seq_0794_T07R0106`의 3번)처럼 동작한다. 기존 음료 전용 상점 화면은 없어진다.
- 말을 걸면 "자판기다. 어떤 음료를 살까?"와 함께 왼쪽 위에 음료 메뉴, 오른쪽 위에 소지금 창이 뜬다. 메뉴는 맛있는물 ¥200·미네랄사이다 ¥300·후르츠밀크 ¥350·그만둔다다(`msg_0191_00209…00212`).
- 음료를 고르면 원작 순서대로 판다.
  1. 돈이 모자라면 "돈이 모자란다..." 뒤 대화를 끝낸다.
  2. 가방에 한 개가 들어갈 자리가 없으면 "안타깝게도 가방이 가득 찼다..." 뒤 대화를 끝낸다.
  3. 돈을 내고 소지금 창을 고친 뒤 "덜컹! / {음료}{이/가} 나왔다!"를 보이고 가방 회복 포켓에 한 개를 넣는다.
  4. 1/64 확률로 "덜컹! / 덤으로 {음료}{이/가} 하나 더 나왔다!"가 이어진다. 자리가 있으면 "{음료}{을/를} 얻었다!", "{이름}{은/는} {음료}{을/를} 회복 포켓에 넣었다."로 한 개를 더 넣는다. 자리가 없으면 덤 없이 "가방이 가득 찼다"로 끝낸다(산 한 개는 남는다).
  5. 사고 나면 다시 "자판기다. 어떤 음료를 살까?"와 메뉴로 돌아온다.
- 그만둔다나 Esc는 "음료를 사지 않기로 했다." 뒤 대화를 끝낸다.
- 돈과 음료는 함께 저장된다. 저장에 실패하면 아무것도 바뀌지 않고 "구입을 저장하지 못했다. 돈과 가방은 그대로다."로 끝낸다(원작에 없는 앱의 선택).
- 메뉴는 방향키·Enter·Esc와 클릭으로 고른다. 커서는 앱의 다른 목록처럼 끝에서 반대쪽으로 감긴다.
- 숍 할머니 손님의 시작 칸을 (58, 8)에서 (58, 9)로 옮긴다. 돌아다니는 범위가 유리 냉장고 앞(z 7)에 닿지 않게 하려는 앱의 선택이다.
- 라운지 화면은 라이트 모드로 그린다. 다크 모드에서 대화 창의 ▶ 커서가 흰 바탕에 흰색으로 그려져 보이지 않았다(회복 예/아니요 창도 같다).

Non-goals: 효과음(`SEQ_SE_DP_JIHANKI`, 아이템 팡파르), 원작의 터치스크린 메뉴, 배틀 중 구매.

## Constraints and open decisions

- 한국어 대사는 원작 영어(`msg_0499_T07R0106`, `msg_0040_00025·00027·00089`)를 옮긴 앱 문구다. 한국어판 원문은 저장소에 없다.
- 원작 메뉴 커서가 끝에서 감기는지는 확인하지 않았다(`ScrCmd_MenuExec` → `ov01_021F6ABC`에서 멈춤). 앱의 `GameListNavigation`을 따른다.
- 영어 메뉴의 마지막 줄은 원작 "NO THANKS" 대신 앱에 이미 있는 「그만둔다」 번역 "Not now"를 쓴다(같은 한국어 키).
- 원작 자판기는 잠금 조건이 없다. 기존 음료 판매의 대표 포켓몬 Lv.5 조건은 쓰지 않는다.
- 라운지 대화 상자와 메뉴 창은 기존 라운지 대화(`LoungeDialogue`)와 예/아니요 창을 따른다. 원작 창 위치는 메뉴 (1, 1) 타일, 소지금 (20, 2) 타일이다.

## Evidence and completion

- 원작: `files/fielddata/script/scr_seq/scr_seq_0794_T07R0106.s` 3번 스크립트(`HasEnoughMoneyImmediate` → `HasSpaceForItem` → `SubMoneyImmediate` → `GiveItemNoCheck` → `Random 64` → `std_give_item_verbose`), 공용 스크립트 `scr_seq_0003`의 9번(`msg_0040_00027`)과 33번(`msg_0040_00025`, `00089`).
- 도메인: `TrainerGame.vend(_:bonus:)`가 원작 순서(돈 → 자리 → 결제·한 개 → 덤의 자리)를 따른다. 저장은 `TokenUsageStore.vend`가 `changeLocal` 한 번으로 묶는다. `VendingMachineTests` 4개(가격·덤, 돈을 자리보다 먼저 확인, 자리 없는 덤, 음료만·배틀 밖)가 통과했다. 구현과 같이 써서 수정 전 실패는 보지 않았다.
- 화면: `LoungeMartTests`의 `theShelfAndTheGlassCoolersAreTheVendingMachine`(여덟 자리, 화면이 열리지 않음, 유리 냉장고 렌더 `lounge-mart-glass-cooler.png`)와 `theVendingMachineSellsOneCanAtATimeAndAsksAgain`(한국어·영어, 키보드로 메뉴 → 미네랄사이다 → 덤 여섯 쪽 → 같은 메뉴, Esc, 돈 부족)가 통과했다. 같은 테스트의 ▶ 커서 검사는 다크 모드로 그리게 되돌린 상태에서 실패했고 라이트 고정 뒤 통과했다. 렌더 `lounge-vending-menu-ko.png`, `-en.png`.
- 손님 범위: `guestsKeepTheirRangesClearOfCountersStairsAndEachOther`가 새 서는 자리와 겹쳐 실패했고, 시작 칸을 (58, 9)로 옮긴 뒤 통과했다.
- 2026-12-01 전체: `PetDomain` 628개, `PetPresentation` 780개, `make ui-check`(PNG 412개), `make layout-check`, `git diff --check` 통과. Debug 앱 빌드 성공. 실제 앱에서 자판기로 사 보는 확인은 아직 하지 않았다.
