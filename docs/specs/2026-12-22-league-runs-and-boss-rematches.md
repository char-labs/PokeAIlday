# Change spec: 사천왕 연속 도전과 그린·레드 재도전

Status: Implemented (실제 앱 확인 남음)
Owner: char-yb
Approval: 2026-12-22 사용자 요청. "사천왕, 목호 도전 시 중간에 누군가에게 패배된다면, 일러스트(썸네일)와 대표 포켓몬 정보는 기존 그린/레드처럼 노출되지만 다시 처음부터 도전", "사천왕, 목호까지 승리했다면 일러스트와 대표 포켓몬은 계속 노출되고, 계속 도전할 수 있도록", "그린은 기존 체육관 관장처럼 재도전 시기가 있어야하고, 레드는 원작 하트골드처럼 재도전할 주기를 리서치해서 그대로".
Current contract: [로컬 모험](../domain/local-single-player.md), [관장 재대결](2026-11-24-gym-leader-rematch.md), [성도 지방](2026-12-17-johto-generation.md)

## Change and acceptance

1. 사천왕과 목호는 일목 → 독수 → 시바 → 카렌 → 목호 순서로 이어서 이긴다. 중간에 지거나 포기하면 일목부터 다시 시작한다.
2. 한 번 배틀을 시작한 상대는 진 뒤에도 모습·이름·대표 포켓몬이 보인다. 아직 만나지 않은 다음 상대는 실루엣과 "???"다.
3. 목호까지 이기면 다섯 명 모두 `승리`로 남고, 일목부터 다시 도전할 수 있다. 횟수와 요일 제한은 없다. 새 도전에서 일목을 이기면 그 도전의 승리만 표시한다.
4. 그린은 첫 승리 뒤 매주 일요일 18:00~23:59에 재대결한다. 한 번 이기면 다음 주까지 `승리`로 남고, 져도 소지금을 잃지 않으며 같은 시간대에 다시 도전할 수 있다.
5. 레드는 이기면 사라지고, 목호를 이길 때마다 다시 도전할 수 있다. 지면 그대로 남는다. 돌아올 때 목호 승리 대화 끝에 "은빛산 정상에 누군가 다시 나타났다는 소문이 들린다…"가 나온다.
6. 사천왕전을 포기하려 하면 "사천왕 도전은 처음부터 다시 시작해요."를 함께 알린다.
7. 목호를 이기면 파티 모두의 HP·PP·상태 이상이 회복된다(2026-12-22 사용자 요청). 사천왕을 이겼을 때는 회복하지 않는다.

## 원작 근거 (pret/pokeheartgold e1d5a46)

- 레드: `scr_seq_0107_D41R0108.s`가 승리 뒤 `SetFlag FLAG_UNK_25F`로 레드를 숨기고, 명예의 전당 `scr_seq_0825_T10R0701.s`의 `_01B4`가 등록할 때마다 조건 없이 `ClearFlag FLAG_UNK_25F`를 한다. 요일이나 시간 조건은 없다.
- 회복: `src/game_clear.c`가 명예의 전당 뒤 `HealParty`를 부른다.
- 그린: `files/tel/pmtel_book.json`의 `PHONE_CONTACT_BLUE`는 일요일 밤이다. 앱의 밤 칸(18~24시)으로 옮겼고, 초련과 같은 칸이다.
- 그린 재대결 파티는 트레이너 727(Lv.67~72)이다. 성격·특성은 `trainer_data.c`의 계산을 쓴다. 거대코뿌리는 첫 대결처럼 코뿌리로, 괴력몬의 헤롱헤롱은 앱에 없어 지진으로 바꿨다. 대사는 `msg_0533` 34·35번을 옮겼다(한국어 ROM 문구와 대조하지 않음).

## 원작에 없는 앱의 선택

- 도전 중에 앱을 닫거나 회복해도 진행은 유지된다.
- 사천왕·목호의 재도전 파티는 첫 도전과 같다. 이미 원작 재대결에 맞춰 레벨을 올린 파티다.
- 그린·레드는 재도전에서도 상금을 주지 않는다. 그린은 회복약을 쓰지 않는다(관동 관장 재대결과 같음).
- 그린 재대결은 macOS 알림을 보내지 않는다.

## 저장

선택 필드 `leagueWins`(이번 도전의 승리 수)와 `redReturned`를 더한다. `leagueWins`가 없는 이전 세이브는 이긴 사천왕까지의 진행을 이어 가고, 목호를 이미 이겼으면 일목부터 새로 도전한다. 레드를 이미 이긴 세이브는 업데이트 뒤 목호를 한 번 더 이겨야 레드가 돌아온다.

## Evidence

- `PetDomainTests`: `JohtoBossTests/aLossRestartsTheLeagueAndLanceBringsRedBack`, `SpecialTrainerTests/greenComesBackOnSundayEveningsWithTheOriginalRematchParty`, `SpecialTrainerTests/redComesBackOnlyAfterTheLeagueIsCleared`.
- `PetPresentationTests/JohtoBadgeCasePageTests`: 진 뒤, 모두 이긴 뒤, 그린·레드 승리와 레드 복귀 카드의 한·영 렌더와 커서 위치.
