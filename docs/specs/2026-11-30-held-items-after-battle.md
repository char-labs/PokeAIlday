# Change spec: 배틀이 끝난 뒤의 지닌 도구

Status: Implementing
Owner: sumi-0011
Approval: 이슈 [#1](https://github.com/char-labs/PokeAIlday/issues/1). 2026-11-30 오너 댓글 "넵 확인했습니다! 원작대로 고쳐도 좋을 거 같네요". 지니게 하다·맡다와 따로 다루는 것은 같은 날 기여자 결정이다.
Current contract: [로컬 모험](../domain/local-single-player.md)

## Change and acceptance

상대의 기술 때문에 플레이어의 도구가 영구히 사라질 수 있었다. 원작 HGSS처럼 고친다.

1. 탁쳐서떨구기로 떨어진 도구는 그 배틀 동안 없고, 승리·도망·패배 등 배틀이 끝나면 돌아온다. 떨어뜨린 야생 포켓몬을 잡으면 그 도구를 지닌 채 온다. 배틀 도중 저장하고 다시 열어도 같다.
2. 떨어뜨린 포켓몬은 그 배틀에서 도둑질·탐내다·트릭·바꿔치기로 다른 도구를 얻지 못한다. 픽업은 [별도 변경](2026-12-01-turn-off-pickup.md)으로 모든 포켓몬에서 멈춘다.
3. 야생 포켓몬과 NPC 트레이너의 도둑질·탐내다는 도구를 빼앗지 못하고 트릭·바꿔치기는 실패한다.
4. 플레이어가 쓰는 같은 기술은 전처럼 성공한다. 통신대전에서는 양쪽 모두 성공한다.

비목표: 쓴 나무열매, 내던지기, 쪼아대기·벌레먹음은 원작도 도구가 사라지므로 그대로다. 파티 메뉴와 가방 UI는 [지니게 하다와 맡다](https://github.com/char-labs/PokeAIlday/pull/4)에서 다룬다.

## 원작 근거 (`pret/pokeheartgold` `8946577`)

| 항목 | 출처 |
| --- | --- |
| 떨어진 도구는 파티에 다시 쓰지 않음 | `battle_io_command.c` `BattleIOCmd_UpdatePartyMon`, `battle_command.c` `BtlCmd_TryKnockOff` |
| 다시 나와도 빈손 | `overlay_12_0224E4FC.c` 145 |
| 상대편의 빼앗기·바꾸기 실패(통신·프런티어 제외), 떨어진 포켓몬 제외 | `battle_command.c` `BtlCmd_TryStealItem`, `BtlCmd_TrySwapItems` |

## Constraints and open decisions

- `GamePokemon`에 옵셔널 `knockedOffItem` 하나를 더한다. 세이브 스키마 버전은 올리지 않으며, 값은 배틀 중에만 있다.
- 배틀을 끝내는 모든 경로가 거치는 `TrainerGame.battle`의 `didSet`에서 되돌린다.
- 통신대전은 두 앱의 버전·빌드가 정확히 같을 때만 시작하므로(`LinkBattleSession`) 배포된 버전끼리는 서로 다른 규칙이 만나지 않는다. 버전을 올리기 전의 개발 빌드는 배포판과 번호가 같을 수 있어 예외다.
- 배틀 전용 값이므로 교환과 통신대전에는 싣지 않고, 받은 값도 지운다.
- 세이브를 읽을 때 배틀을 버리는 경로는 없다(`TrainerGame+Codec`). 그래서 읽은 뒤 따로 되돌리지 않는다.
- 도둑질(168)은 관동 카탈로그에서 배우는 포켓몬이 없고 현재 실행되지 않는다. 탐내다와 같은 코드라 규칙은 같다.

## Evidence and completion

- Targeted checks and acceptance evidence: `BattleHeldItemTests` 11개(포획, 탁쳐서떨구기를 버티며 쓴 기합의띠 포함). 구현 전에 1~3과 교환 테스트가 실패하는 것을 확인했다. 패배로 끝나는 배틀은 같은 `didSet`을 거치지만 따로 테스트하지 않았다.
- Verification scope/date and skipped checks: 2026-11-30 Xcode 26.6 `PetDomain` 스킴 전체 통과. `make macos-test`와 앱 확인은 Xcode 27.2가 없어 하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/domain/local-single-player.md`, `docs/domain/local-ability-support.md`.
- Unresolved follow-ups and their active destination: 서버 권한 배틀(`services/api`)은 범위 밖이다.
