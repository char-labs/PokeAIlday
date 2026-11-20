# 상대를 쓰러뜨린 턴의 턴 끝 처리, 시작 소지금 5,000원

상태: 구현·검증 완료 (2026-11-20, 사용자 요청)

## 쓰러뜨린 턴의 순서

원작 근거: `pret/pokeheartgold` `e1d5a46`의 `src/battle/battle_controller_player.c`. `BattleControllerPlayer_UpdateFieldCondition`과 `BattleControllerPlayer_UpdateMonCondition`은 매 단계 처음에 `TryFaintMon`(쓰러짐) → `ov12_0224DD18`(경험치 `BATTLE_SUBSCRIPT_GRANT_EXP`) → `ov12_0224D7EC`(배틀 종료 판정) 순서로 확인하고, 그다음에 날씨·독·화상 같은 턴 끝 효과를 처리한다.

- 기술이나 반동으로 상대가 쓰러지면 경험치를 먼저 받는다.
- 야생 포켓몬이거나 관장의 마지막 포켓몬이었다면 그대로 배틀이 끝난다. 독·화상·날씨·씨뿌리기·특성·미래예지 같은 턴 끝 처리는 하지 않는다.
- 관장에게 포켓몬이 남아 있으면 경험치 뒤에 턴 끝 처리를 하고(독 데미지 등), 그다음 관장이 다음 포켓몬을 낸다.
- 그 턴 끝 처리로 내 포켓몬이 쓰러지면 "쓰러졌다!" 뒤 다음 포켓몬을 고른다. 남은 포켓몬이 없으면 패배다.
- 구현: `LocalCombat`의 턴 끝 블록을 `endOfTurn` 하나로 합치고, 상대가 쓰러졌으면 실행하지 않는다. 관장 포켓몬이 남았을 때만 `playerConditions["deferred-end-turn"]`에 순서를 남기고, `TrainerGame.finishLocalTurn`이 경험치 지급 뒤 `LocalCombat.finishDeferredEndOfTurn`으로 실행한다. 한 명령 안에서 소비되므로 세이브 형식은 바뀌지 않는다.

## 시작 소지금

- 새 모험의 소지금은 5,000원이다(이전 3,000원, 원작 HGSS 시작 금액과 같았다). 기존 세이브와 백업은 저장된 금액을 그대로 쓴다.

## 검증

- `TrainerGameBattleExperienceTests`: `knockingOutAWildPokemonEndsTheBattleBeforePoisonDamage`, `knockingOutTheLastTrainerPokemonWinsBeforePoisonDamage`, `knockingOutATrainerPokemonWithOthersLeftGrantsExperienceThenPoisonThenSendOut`는 구현 전 실패, 구현 후 통과. `poisonFaintAfterTheExperienceReceiptAsksForTheNextPokemon`은 구현 뒤 추가.
- `TrainerGameTests.aNewAdventureStartsWithFiveThousand` 변경 전 실패, 변경 후 통과. 기본값에서 계산하던 금액 기대값(도메인 4곳, 앱 4곳)을 2,000원 올렸다.
- PetDomain 433개, PetPresentation 559개 통과. `GameSyncClientTests`는 이전부터 실패하던 작업 감지 3건 외 통과.
