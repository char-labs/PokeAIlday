# Change spec: 라운지 첫 안내에 시설 위치·NPC 안내, 옆벽 창구 앞 카펫

Status: Implementing
Owner: char-yb
Approval: 2026-12-06 사용자 요청. "라운지 처음 진입하면 가이드를 알려주는 대화가 있는데, 그 대화 중 NPC에게 대화를 걸면 꿀팁이나 조언을 얻을 수 있다고 말해주면 좋을 거 같아. 아직 PC가 어딨고, TV가 무슨 역할하는 지, 우측이 상점인지를 몰라. 상점과 배틀포인트교환소 앞에는 카펫이 있음 좋겠는데 좌우 회전된 카펫으로 추가되면 좋겠어." 같은 날 첫 안내는 "위치 + NPC 2쪽 추가", 카펫은 "점원마다 하나씩"을 골랐다.
Current contract: [macOS 조작 — 라운지](../guides/macos-controls.md#라운지)
Related: [라운지를 한 방으로](2026-12-01-lounge-one-room.md)(D7 첫 안내, 공간 구성), [라운지 설정](2026-12-03-lounge-setting.md)

## Change and acceptance

### 첫 안내

1. 라운지 첫 안내는 다섯 쪽이다. 새로 넣는 쪽은 ②·③이다.
   1. 라운지에서 회복·PC·상점·BP 교환·통신을 / 한 곳에서 이용해요.
   2. 오른쪽은 상점, 왼쪽은 BP 교환소예요. / PC는 회복 카운터 옆에 있어요.
   3. 라운지 사람들에게 말을 걸면 / 꿀팁이나 조언을 들을 수 있어요.
   4. 통신은 안쪽 카운터에서 / 접수하면 문 안으로 들어가요.
   5. 라운지를 사용하고 싶지 않다면 / 설정에서 끌 수 있어요.
2. 이미 안내를 본 Mac도 새 안내를 한 번 더 본다(본 기록 키를 `lounge-intro-seen-v3`로 올린다. 2026-12-03 설정 쪽을 더할 때 v2로 올린 것과 같은 방식).
3. 영어 번역을 넣고, 두 언어 모두 기존 안내 상자 안에 들어간다.

### 옆벽 창구 앞 카펫

4. 원작 입구 매트(`d_mat01`, 숍 텍스처, 가로 28 × 세로 16)를 90° 돌려 세로로 긴 카펫(가로 16 × 세로 28)으로 놓는다. 점원 앞 플레이어가 서는 칸마다 하나씩, 모두 세 장이다: BP 교환 물건 (3, 6), 기술머신 (3, 8), 상점 (16, 9). 왼쪽 벽과 오른쪽 벽은 서로 반대로 돌려 무늬가 마주 본다.
5. 카펫은 바닥 장식이다. 걷기·말 걸기·입구 매트의 나가기 동작은 바뀌지 않는다.

## Non-goals

- NPC 대사, 시설 배치, 입구 매트는 바꾸지 않는다.
- 원작 HGSS의 옆벽 창구에는 카펫이 없다. 돌린 매트는 원작 소품을 쓴 앱의 선택이다.

## Evidence and completion

- 2026-12-06 `LoungeOneRoomTests/theFirstVisitNoteNamesThePlacesAndTheGuests()`: 다섯 쪽, 새 두 쪽 문구, 영어에 한글이 없고 두 줄 이내, 키 `lounge-intro-seen-v3`. 문구를 넣기 전에는 실패했다.
- 2026-12-06 `LoungeOneRoomTests/theSideWallClerksHaveATurnedMatBeforeThem()`: 장면 `lounge-1F.json`에서 16 × 28로 돌린 매트가 (3, 6)·(3, 8)·(16, 9)에 있고 입구 매트(28 × 16)는 하나다. 변환 전 장면에서는 실패했다.
- 장면은 `scripts/convert-hgss-lounge-scenes.py`(`turn`, `centred`)로 다시 만들었다. 다시 만든 PNG는 픽셀이 같아 커밋 파일로 되돌렸고, 바뀐 파일은 `lounge-1F.json` 하나다.
- 렌더: `docs/generated/hgss-audit/lounge-one-room-frontier.png`·`lounge-one-room-mart.png`(점원 앞 카펫), `lounge-intro-1…5.png`, 영어 `hgss-audit-en/lounge-intro-2.png`(상자 안에 들어감).
- `PetPresentation` 전체 884개 통과. 실제 Debug 앱에서는 아직 보지 않았다.
