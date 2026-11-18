# Change spec: 가방 포켓 통합과 최근 획득 순 정렬

Status: Verified
Owner: char-yb
Approval: 2026-11-18 사용자 요청 — "가방 창에서 PP와 회복은 회복으로 통일하고 정렬은 최근 얻은 순으로 나열해줘."
Current contract: [로컬 싱글플레이 — 회복 도구 화면](../domain/local-single-player.md#회복-도구-화면-2026-11-07)

## Change and acceptance

- 메뉴 가방과 배틀 가방은 볼·회복 두 포켓만 둔다. PP에이드·PP회복·포인트업은 회복 포켓에 함께 표시한다. 좌우 방향키는 두 포켓을 순환한다.
- 각 포켓은 가장 최근에 얻은 도구부터 나열한다. 이미 가진 도구를 다시 얻어도(현재는 구입) 맨 앞으로 온다. 모두 써서 없어진 도구를 다시 얻으면 맨 앞에 나온다.
- 순서 기록이 없는 도구(이 변경 이전 저장, 새 게임 시작 도구)는 기록된 도구 뒤에 기존 도감 순으로 놓는다.
- PP 도구의 사용 흐름(포켓몬 선택 후 기술 선택)과 포인트업의 사용 불가 표시는 그대로다.

Non-goals: 프렌들리숍은 볼·회복·PP 세 포켓을 유지한다. PvP 배틀 패널의 도구 목록은 바꾸지 않는다. HGSS 원작의 가방 정렬(획득 순 뒤에 추가)과 다르다는 점은 사용자 요청으로 받아들인다.

## Constraints and open decisions

- 저장: `Inventory`에 `recentItems`(최근 얻은 순 도구 식별자 목록)를 추가한다. 없으면 빈 목록으로 읽어 예전 세이브와 호환된다. 서버 세이브 역직렬화는 모르는 필드를 보존하므로 서버 변경은 없다.
- 도구 분류(`InventoryCategory.pp`)는 PP 사용 판정에 쓰이므로 유지하고, 가방 표시에서만 회복 포켓으로 합친다(`InventoryItem.bagPocket`).

## Evidence and completion

- Targeted checks: `InventoryBagOrderTests`(포켓 통합, 최근 순, 다 쓴 뒤 재획득, 저장·상한 보정 후 순서 유지, 순서 없는 예전 세이브). 2026-11-18 PetDomain 395개, PetPresentation 521개 테스트 통과.
- Skipped: 실제 앱 화면 확인은 하지 않았다.
- Current contract updated: [로컬 싱글플레이](../domain/local-single-player.md) 가방 포켓 문단.
