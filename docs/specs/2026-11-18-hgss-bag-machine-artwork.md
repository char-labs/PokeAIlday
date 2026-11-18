# Change spec: 가방 포켓 아이콘과 TM/HM 원작 그래픽

Status: Verified(실제 앱 화면 미확인)
Owner: char-yb
Approval: 2026-11-18 사용자 요청 — 기술머신 에셋을 원작 하트골드와 동일하게 하고(TM·HM 글자 부분 포함), 가방 상단은 회복·볼·기술머신 아이콘만 두고 글자는 없앤다. 참고 화면은 HGSS 가방 아래 화면(도구 포켓).
Current contract: [관장별 보상](../domain/battle/kanto-gyms-and-encounters.md), [가방 조작](../guides/macos-controls.md#가방과-프렌들리숍), [HGSS 인터페이스](../design/hgss-interface.md)

## Change and acceptance

- 가방 상단 포켓은 원작 순서(회복 → 볼 → TM/HM)로 원작 포켓 아이콘만 표시한다. 열린 포켓은 원작의 선택 팔레트, 나머지는 기본 팔레트를 쓴다. 아이콘은 원작처럼 32 DS px 간격으로 놓는다. 배틀 가방은 회복·볼 두 포켓이다.
- TM/HM 디스크는 앱이 그린 도형 대신 원작 도구 아이콘(TM 디스크·HM 디스크와 기술 타입별 팔레트)을 목록·상세·기술 가르치기 화면에 쓴다.
- TM/HM 목록 칸은 원작 `BagApp_PrintItemNameAndMaybeQuantityOnWindow`처럼 첫 줄에 기술명만 쓰고, 둘째 줄에 TM은 원작 "No." 글리프와 두 자리 번호, 그 오른쪽(48 DS px)에 수량을 쓴다. HM은 원작 "HM" 표식과 번호를 쓰고 수량은 쓰지 않는다.
- 원작 그래픽이 없는 공개 소스 빌드에서는 기존 앱 그림으로 대체한다.
- 2026-11-18 추가 요청: 볼·회복 포켓의 설명 띠를 없애고(칸 이름과 중복, 설명은 항목을 열면 대화창에 표시), 볼·회복 칸도 TM/HM과 같은 칸(높이·아이콘 폭·첫 줄 이름, 회색 띠 오른쪽 ×수량)으로 맞춘다. 메뉴 버튼은 포켓 아이콘 줄 가운데·격자 오른쪽 끝에 고정하고, 남는 세로 공간은 머리줄·격자·아래 줄 사이에 고르게 나눈다.
- 2026-11-18 추가 요청: 빈 포켓(TM/HM 포함)은 안내문 없이 빈 칸 화면만 보인다. 가방의 빈 볼·회복 포켓에 붙어 있던 상점 이동 안내도 없앤다. 상점의 상품 불러오기 실패 안내는 오류 상태라 유지한다.

Non-goals: 가방 아래 화면 전체 배경(포켓별 배경색, 칸 판, 페이지 화살표, 그만둔다 버튼)과 회복·볼 도구 아이콘은 이번에 바꾸지 않는다. 상점은 그대로다.

## Constraints and open decisions

- 그래픽은 pret/pokeheartgold 고정 커밋에서 `scripts/export-hgss-bag-artwork.py`로 추출해 `apps/macos/Projects/App/Resources/HGSSBagArtwork/`에 둔다. 다른 원작 그래픽처럼 비공개 에셋 저장소(`private-assets`)에 함께 올려야 다른 체크아웃에서 복원된다.
- 기술명 글꼴은 원작 비트맵 폰트가 아니라 기존 Galmuri 대체 글꼴이다.

## Evidence and completion

- Targeted checks: `HGSSVisualAuditTests.bagUsesTheOriginalPocketIconsAndMachineArtwork`(포켓 아이콘 6장·TM/HM 26장 존재와 32×32 크기, TM/HM 포켓 렌더링), `InventoryBagOrderTests`(포켓 순서). 2026-11-18 PetPresentation 537개, PetDomain 401개 테스트 통과.
- Skipped: 실제 앱 화면 확인은 하지 않았다. 렌더링 결과는 `docs/generated/hgss-audit/bag-original-*.png`로 확인했다.
- Current contracts updated: 관장별 보상(디스크 아이콘), 가방 조작 가이드, HGSS 인터페이스, `ASSET_SOURCES.md`.
