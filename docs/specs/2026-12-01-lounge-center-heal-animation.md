# Change spec: 라운지 간호순 회복 연출

Status: Implementing
Owner: char-yb
Approval: 2026-12-01 사용자 요청("원작 하트골드처럼 포켓몬센터에서 치료하듯이 치료 애니메이션과 연출을 그대로 분석해서 재현 및 구현해줘")
Current contract: [macOS 조작 — 라운지](../guides/macos-controls.md#라운지)
Related: [라운지 한 방](2026-12-01-lounge-one-room.md)(D1 효과음 없음), [라운지 1차](2026-11-30-lounge-v1.md)(회복 게이지)

## Change and acceptance

원작 간호순 스크립트(`pret/pokeheartgold` e1d5a46 `files/fielddata/script/scr_seq/scr_seq_0003.s` `scr_seq_0003_002`, `_01AA`, `_0216`, `_023A`)와 회복 기계 연출(`asm/overlay_02_02248728.s` `PokecenterAnimRun`)을 라운지 회복 카운터에서 그대로 재현한다. 회복 게이지 규칙(준비가 끝나야 맡길 수 있음)은 그대로다.

1. "포켓몬을 쉬게 하겠습니까?"에서 `예`를 고르면 YES/NO 창이 닫히고, 주인공이 회복 자세(`SPRITE_BANZAIHERO`/`HEROINE`, `PLAYER_TRANSITION_HEAL`)로 바뀌어 볼을 건넨다(`PlayerGive`, 21프레임).
2. "그럼 포켓몬을 잠시 맡겠습니다."(`msg_0040_00001`)가 뜨고, 입력을 받지 않은 채 간호순이 서쪽을 본다(`FaceWest`).
3. 회복 기계(`machine_pc02`) 위 여섯 자리(`ov02_02253D90`)에 파티 수만큼 볼(`pc_mb`)이 하나씩 놓인다. 볼 하나마다 14프레임을 기다린다.
4. 마지막 볼 뒤 13프레임이 지나면 볼(`pc_mb` 텍스처 1→2→3→4, 4프레임씩, 68프레임)과 기계 화면(`pc_moni` 1→2→3→2, 4프레임씩, 73프레임)이 함께 깜빡인다. 원작은 이때 회복 징글(`SEQ_ME_ASA`, 약 2.1초)을 울리고 애니메이션과 징글이 모두 끝날 때까지 기다린다. 볼이 사라지고 화면은 처음 그림으로 돌아간다.
5. 간호순이 남쪽을 보고 회복한다. "오래 기다리셨습니다! / 맡기신 포켓몬은 모두 건강해졌습니다."(`msg_0040_00002`)를 넘기면 주인공이 볼을 받고(`PlayerReceive`, 21프레임) 걷는 모습으로 돌아온다.
6. 간호순이 인사하고(`NurseJoyBow`: 인사 그림 8프레임 뒤 남쪽, `Delay4`) "또 오십시오!"(`msg_0040_00003`)로 끝난다.
7. 연출 중에는 방향키·`Enter`·`Esc`·클릭을 받지 않는다. 대사 페이지는 평소처럼 넘긴다.
8. 앱 저장 결과가 회복이 아니면(이미 건강함, 저장 실패) 4번까지는 같고 5번의 대사만 그 결과 문구로 바뀐다. 이미 건강하면 "맡기신 포켓몬은 모두 건강합니다."를 보인다.

프레임 수는 원작 필드의 30Hz 프레임이다. 라운지는 60Hz로 틱하므로 두 배로 센다(`LoungeWanderer`와 같다).

## Decisions

- **소리.** 라운지에는 효과음이 없다(한 방 D1, 효과음은 따로 정함). 볼을 놓을 때의 `SEQ_SE_DP_BOWA`와 징글 `SEQ_ME_ASA`는 울리지 않는다. 기다리는 시간은 원작대로 애니메이션(73프레임)과 징글 중 긴 쪽, 곧 73프레임이다.
- **그림 근거.** 주인공 회복 자세의 프레임 순서는 `asm/overlay_01_sprite_data.s`의 `ov01_02206F1C`(애니메이션 0: 0…20, 1: 21…41)와 `files/data/mmodel/mmodel/mmodel_00000291.json`(4프레임마다 텍스처), 간호순 인사는 `ov01_02207114`와 `mmodel_00000288.json`(64프레임부터 텍스처 8)이다. 텍스처 번호는 NSBTX 안의 이름 사전순이다(`banzaihero.1, .10, .11, .12, .2…`, `pcwoman1.1, .10…, .17, .2…`). 그래서 건네기는 시트 1~6번, 받기는 7~12번, 인사는 간호순 시트 17번이다.
- **파티 수.** `PartyCountNotEgg` 대신 앱 파티 수(알 없음)를 쓴다.
- **저장 시점.** 원작은 `HealParty`를 기계 연출 뒤에 부른다. 앱도 기계가 멈출 때 회복을 저장하고 그 결과로 5번 대사를 고른다.
- **모니터.** `machine_pc03` 화면은 간호순 바로 뒤라 라운지 카메라에서는 가장자리만 보인다. 배치는 한 방 명세 그대로 둔다.
  - 2026-12-03 정정(사용자 요청 "이 기기 asset이 맞는지 원작 하트골드와 비교"): 모델은 원작 그대로였으나 배치가 달랐다. 원작 포켓몬센터(`MAP_FRONTIER_ACCESS_POKECENTER_1F`)는 간호사(`pcwoman1`, (8, 11)) 중심에서 `machine_pc02`를 (−22, 0, −18), `machine_pc03`을 (0, +32.27, −23.32)에 두고 회전이 없다. 라운지는 둘 다 높이 0, 한 칸 뒤에 두어 모니터(두께 3, 높이 −13…9인 얇은 화면)가 바닥과 볼 받침 속에 묻혀 깜빡임이 보이지 않았다. 이제 변환기(`heal_props`)가 원작 배치와 간호사 위치를 읽어 라운지 간호사 (15, 4) 기준 같은 상대 위치에 둔다. 모니터는 간호사 뒤 벽 위에 걸리고, 볼 기준점은 (226, 0, 54)가 된다. 확인: `LoungeHealingTests.theBallsAndTheMonitorFollowPokecenterAnimRun`, 렌더 `lounge-heal-machine.png`.
  - 같은 날 이어진 지적("원래 이게 맞나?"): 회복 카운터로 가져온 통신방 오른쪽 카운터에 딸린 유리 칸막이(`p_screen`, 라운지 x 14.25…14.75, z 2.71…4.83, 높이 0…21.8)가 볼 받침(x 13.25…15.0, z 2.12…4.56) 한가운데를 세로로 지나가 기계가 갈라져 보였다. 원작 포켓몬센터에는 그 자리에 칸막이가 없고, 볼 받침 뒤 10단위에 벽이 있다. 변환기에서 이 칸막이를 뺐다. 다른 통신 카운터의 칸막이는 그대로다. 렌더 `lounge-heal-machine.png`에서 볼 여섯 자리가 있는 기계가 온전히 보인다.

## Verification

- 변환기 검사: `scripts/convert-hgss-lounge-scenes.py`의 `heal_machine`이 `animations/7.bin`(`pc_mb`, 68프레임)·`8.bin`(`pc_moni`, 73프레임)의 키프레임을 읽어 위 순서와 같은지 확인하고, 볼 모델(`lounge-heal-ball.json`), 텍스처 프레임(`lounge-heal-ball-1…4.png`, `lounge-heal-monitor-1…4.png`)과 앵커·오프셋(`lounge-heal.json`)을 내보낸다.
- `LoungeHealingTests`: 단계별 틱 수(볼 n개일 때 총 길이), 볼 위치, 텍스처 프레임, 주인공·간호순 그림, 연출 중 입력 무시, 결과 대사와 끝 대사, 렌더(`lounge-heal-*.png`).
- `PetPresentation` 전체, `make ui-check`, `make layout-check`.
- 실제 앱: 남은 확인. 패널 창 자동 조작이 이 환경에서 닿지 않는다.
