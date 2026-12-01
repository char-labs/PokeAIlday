# Change spec: 라운지 프런티어 로비·프렌들리숍 보강

Status: Implementing
Owner: char-yb
Approval: 2026-11-30 사용자 요청("여기 NPC도 추가해줘… 준비중에 있다는 멘트", "전광판… 1세대로 변경이 가능하면 그렇게 수정", "전광판 양옆에 어두운 느낌… 제거", "왼쪽 사이드에서 TV쪽 사이드 이동이 안돼… 자유롭게 이동", "점원 아래 방향도 말을 걸 수 있게", "음료수 칸에 대화를 시도하면 음료수 회복 아이템들도 살 수 있게", 작업은 서브에이전트로 나눠 진행)
Current contract: [macOS 조작](../guides/macos-controls.md#라운지), [로컬 게임 규칙](../domain/local-single-player.md#도구와-회복)
Superseded in part: 프런티어 접수원 세 명(D5)·두 번째 음료 선반·유리 냉장고·로비 TV 자리는 [라운지 한 방](2026-12-01-lounge-one-room.md)에서 빠지거나 옮겼다.
Related: [라운지 1차](2026-11-30-lounge-v1.md), [BP](2026-11-30-lounge-frontier-bp.md), [포켓슬론 숍 부스](2026-11-30-lounge-pokeathlon-booths.md), [안내 NPC](2026-11-30-lounge-guide-npcs.md)

## Change and acceptance

### A. 프런티어 로비 그림·이동

- 포켓슬론 숍 부스 뒷벽의 전광판에는 지금 2세대 스타팅(치코리타·리아코·브케인)이 있다. 이를 1세대 스타팅(이상해씨·파이리·꼬부기)으로 바꾼다. 같은 원작 화면 그림에 원작 HGSS 포켓몬 그림을 합성한다. 사용자가 명시적으로 요청했으므로 합성 그림을 허용한다. 출처는 `ASSET_SOURCES.md`에 적는다.
- 전광판 양옆의 어두운 줄무늬 판을 없앤다.
- 부스가 로비 이동을 막지 않게 한다. 로비 왼쪽 편에서 TV가 있는 오른쪽 편까지 방향키와 클릭으로 막힘 없이 오갈 수 있어야 한다. 부스 점원과 BP 교환은 그대로 동작한다.

### B. 프렌들리숍

- 점원에게 지금처럼 오른쪽 칸에서 말을 걸 수 있고, 점원 아래(카운터 앞) 칸에서 위를 보고도 말을 걸 수 있다. 클릭으로 걸어갈 때는 지금처럼 가까운 칸을 고른다.
- 숍의 음료 진열장에 말을 걸면 음료 회복 도구를 산다. 원작 자판기 음료(맛있는물·미네랄사이다·후르츠밀크)를 원작 HGSS 가격과 회복량으로 판다. 산 음료는 가방 회복 포켓에 들어가고, 필드와 배틀에서 기존 HP 회복 도구처럼 쓴다. 2026-12-01부터 상점 화면 대신 원작 자판기로 판다([라운지 프렌들리숍 자판기](2026-12-01-lounge-vending-machine.md)).

### C. 프런티어 접수원

- 원작 배틀타워 로비 접수대 세 곳(원작 이벤트 `D31R0201`의 BFSW1·BFSM·WIFISF 자리)에 접수원을 세운다. 접수대 앞에서 위를 보고 Enter를 누르거나 접수원을 클릭하면 말을 건다.
- 대사는 원작 접수원 인사 말투를 따른다. 배틀프런티어 도전은 아직 준비 중이라고 알린다. 도전 화면이나 규칙은 열지 않는다(후속 작업).

Non-goals: 배틀타워 도전 규칙, 새 효과음. 자판기 덤은 2026-12-01 자판기 명세에서 넣었다.

## Constraints and open decisions

- 원작 그림은 고정 리비전 `pret/pokeheartgold e1d5a46`의 리소스로 만들고, 리소스 번호를 기록한다. 합성 그림(A의 전광판)만 예외이며 사용자 요청에 근거한다.
- 새 도구는 세이브 호환을 깨지 않아야 한다(이전 세이브에는 없는 도구일 뿐이다).
- 영어 문구는 HGSS 영문판 표기를 쓰고, 대화창(2줄, Galmuri11 20pt, 440pt)에 들어가야 한다.
- 각 작업 결과의 근거와 확인은 아래에 작업별로 적는다.

## Evidence and completion

- A: 전광판의 포켓몬 셋은 원작 데리고 걷는 포켓몬 그림(`MMODEL_FOLLOWER_MON_*` 450·454·457의 `tsure_poke.13`·`.14`를 좌우로 뒤집은 것)과 픽셀이 맞았다. 변환 스크립트가 같은 틀·같은 자리에 297·301·304(이상해씨·파이리·꼬부기)를 그린다. 색은 전광판이 원래 그림을 바랜 정도의 70%로 바랬다. 그대로 다 바래면 파이리가 주황 트랙에 묻혔다. 양옆 어두운 판과 뒷벽 줄은 뺐다. 이동 문제의 원인은 통행 격자가 아니라 부스의 높은 뒤쪽이었다. 부스 뒤 로비 줄(z 10…12)을 가려 18칸에서 주인공이 전혀 보이지 않았다. 부스를 6×3칸으로 줄이고 전광판을 카운터 위로 내렸다. 자세한 근거와 막은 칸은 [포켓슬론 숍 부스](2026-11-30-lounge-pokeathlon-booths.md#evidence-and-completion)에 있다. `HGSSLoungeTests` 29개가 통과했다(새 테스트 2개는 수정 전 실패). 감사 렌더는 `lounge-frontier-lobby-*.png`이다. 실제 앱 확인은 하지 않았다. 사용자가 실제 앱에서 왼쪽 부스 남쪽에서 서쪽으로 가는 줄을 지나갈 수 없다고 다시 알렸다. 원인은 로비 남서쪽 높은 검은 블록이었다. 블록을 바닥 높이로 내리고 앞 바닥 두 줄을 열었다(같은 부스 명세에 근거). 2026-12-01에 오른쪽 부스 남동쪽 아래로도 갈 수 없다고 알렸다. 남동쪽에도 같은 블록이 있어 같은 방법으로 열었다.
- B: 점원 두 번째 자리 (50, 12)↑(카운터 (50, 11) 너머, 원작에 없는 앱의 선택), 클릭은 경로가 짧은 자리로 간다. 음료 진열장은 숍 방 소품 48 `shelf_fs04`(병 텍스처 `fs_s02`, `placements.bin` 방 좌표 (4–7, 2–3) = 라운지 (52–55, 6–7))이고, (52–55, 8)에서 위를 보고 말을 건다. 원작 D32FS0101에는 이 자리 이벤트가 없어 말 걸기는 앱의 선택이고, 둘째 줄은 원작 자판기 질문(msg_0499_T07R0106_00003)이다. 음료 가격·회복량은 `item_data.csv` 30–32행(맛있는물 ¥200/50, 미네랄사이다 ¥300/60, 후르츠밀크 ¥350/80), 아이콘은 `src/item.c` `sItemNarcIds`의 item_icon 043/044·045/046·047/048을 `export-hgss-revival-items.py`로 뽑았고(private-assets `ItemSprites/item-{fresh-water,soda-pop,lemonade}.png`, `HGSSRevivalItemSprites.json`), 한국어 이름은 `local-ability-metadata.json` itemNames, 영어 이름·설명은 `import-hgss-english-text.py`(msg 222/221 30–32). 테스트: `PetDomainTests/DrinkItemTests`(구입·99개·배틀 잠금·필드/배틀 회복·기절/HP 가득·이전 세이브), `PetPresentationTests/LoungeMartTests`(두 자리 키보드·클릭, 진열장 키보드·클릭, 음료만 파는 목록, 한·영 렌더 `docs/generated/hgss-audit*/lounge-drink-shop-*.png`). 점원은 말을 걸어도 오른쪽을 본 채다(원작은 `FacePlayer`).
- C: 원작 `zone_event/240_D31R0201.json`의 BFSW1 (11, 5)·BFSM (15, 5)·WIFISF (19, 5)를 방 위치 (0, 2)를 더한 라운지 (11, 7)·(15, 7)·(19, 7)에 아래를 보고 세웠다. 시트는 `lounge-actor-frontier-female`(모델 109)·`lounge-actor-frontier-male`(108)·`lounge-actor-wifi-reception`(102)이고, 바로 앞 칸 (x, 8)에서 위를 보고 말을 건다. 대사는 세 쪽이다. 첫 쪽은 원작 인사(`msg_0096_D31R0201_00000`·`00020`·`00036`의 "Welcome to the Battle Tower!")를 앱의 시설 이름으로 바꿨다. 둘째 쪽은 같은 메시지의 담당 안내(싱글·더블, 멀티, Wi-Fi 배틀룸)이고, 영어는 원작 줄바꿈 그대로다. 셋째 쪽은 앱의 문구로, 배틀프런티어 도전은 아직 준비 중이니 다음에 다시 와 달라고 한다. 도전 화면은 열지 않는다. 가장 긴 줄은 한국어 422pt, 영어 435pt(Galmuri11 20pt, 440pt 기준)다. 프런티어 손님의 반경은 새 자리와 겹치지 않아 옮기지 않았다. `HGSSLoungeTests`에 `theFrontierReceptionistsStandBehindTheLobbyCounters`(자리·시트·카드 클릭·입구에서 클릭으로 걸어가 한 번 말 걸기)와 `aFrontierReceptionistTalksThenReturnsControl`(키보드로 열기·중간 취소·쪽 넘기기·마지막 쪽 뒤 이동 재개)을 더했다. 두 테스트는 자리를 넣기 전에 실패했다. 한·영 렌더는 `docs/generated/hgss-audit*/lounge-reception-*.png`이다. 실제 앱 확인은 하지 않았다.
- 통합 확인(2026-11-30): 세 작업을 합친 상태에서 `PetDomain` 624개와 `PetPresentation` 773개가 통과했다. `make ui-check`(PNG 390장)와 `git diff --check`(본 저장소·private-assets)도 통과했다.
- 실제 앱 확인: 아직 하지 않았다. Debug 앱(격리 홈)을 새 빌드로 띄워 사용자 확인을 기다린다.
