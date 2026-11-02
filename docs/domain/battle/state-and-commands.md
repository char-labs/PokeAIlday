# 전투 상태와 명령

`battle`은 `battle_id`, `status`, `turn`, `state_version`, `ruleset_version`, `rng_algorithm_version`, `seed_commit`, `deadline_at`을 가진다. 현재 전장 상태는 스냅샷으로 저장하고, 모든 확정 변화는 `battle_event(sequence)`로 추가한다.

모든 행동 명령은 `battleId`, `commandId`, `actorId`, `expectedTurn`, `expectedStateVersion`, `action`을 포함한다. 서버는 하나의 짧은 트랜잭션에서 전투 행을 잠그고 명령 멱등성·플레이어·턴·상태 버전을 검사한 뒤 Battle Core를 실행한다. 결과 이벤트와 스냅샷을 함께 커밋한다.

| 상태 | 서버 결과 |
| --- | --- |
| 같은 `commandId` 재도착 | 최초 확정 결과 반환 |
| 이전 state version | `409 STALE_BATTLE_VERSION`과 이벤트 커서 반환 |
| 상대 턴 행동 | `409 NOT_YOUR_TURN` |
| 전투 종료 뒤 행동 | `409 BATTLE_CLOSED` |
| 턴 마감 뒤 행동 | `409 TURN_EXPIRED` |

턴 타이머는 클라이언트가 아닌 서버가 판정한다. 만료 정책은 PvP 출시 설계에서 자동 패배, 행동 보류, AI 대행 중 하나로 확정한다.
