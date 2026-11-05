# PvP 실패와 보상 운영

## 자동 복구

5초 간격 스케줄러와 참가자의 조회·명령이 DB의 활성 전투를 확인한다. 프로세스 메모리에
타이머나 유일한 명령 사본을 두지 않는다. 앱 종료·서버 재시작은 새 난수나 별도 전투를 만들지 않는다.

1. 선택 접수 커밋이 실패하면 소비하지 않는다. 앱은 동일 명령 UUID로 재전송한다.
2. 판정 저장에 예외가 발생하면 먼저 잠금 안에서 전투의 턴·버전을 다시 확인한다.
   이미 다음 턴이나 종료로 진행됐다면 커밋된 결과를 유지한다.
3. 진행되지 않았다면 별도 트랜잭션에 `RESOLUTION_FAILED`와 `pvp_failures`의 오류 종류를 저장한다.
4. 보상 트랜잭션은 이전에 커밋된 소비 원장만 반환하고 양측 전투 자원을 시작 전으로 복구한다.
   `VOID`도 함께 커밋하므로 반복 실행이 환불을 늘리지 않는다.
5. DB 자체가 불능이면 `pvp_recovery_pending` 로그를 남기고 503을 반환한다. DB가 살아나면
   영속 선택을 다시 판정하거나 저장된 실패 표시의 보상을 완료한다. DB에 쓸 수 없는 동안의
   실패 기록 영속성은 서버 로그 보관에 의존한다. 외부 로그 수집 시스템은 이 변경에 포함하지 않는다.

## 조사

로그 키는 `pvp_resolution_failed`, `pvp_recovery_pending`이다. 배틀 ID, 턴, 상태 버전,
예외 종류와 stack frame으로 찾는다. 예외 message와 원본 JSON을 기록하지 않아 시드·저장본
바인딩이 로그에 섞이지 않게 한다. DB가 정상일 때 `pvp_failures`의 전투 ID와 대조한다.

조회 예시(운영자의 읽기 전용 접근):

```sql
SELECT id, status, updated_at FROM pvp_matches WHERE id = '<battle-id>';
SELECT turn_number, error_code, created_at FROM pvp_failures
WHERE battle_id = '<battle-id>' ORDER BY created_at;
```

`state`에는 암호화된 시드와 참가자 스냅샷이 있으므로 일반 로그로 출력하지 않는다.
기존 `pokeailday.battle.seed-encryption-key`를 재시작 사이에도 보존한다. 활성 전투가 있는 동안
이 키를 삭제·교체하거나 `pvp-v1`의 난수 호출 순서를 변경하지 않는다.
수동으로 인벤토리 수량을 증가시키거나 `VOID`를 `ACTIVE`로 되돌리지 않는다.
정상 기권·시간 초과에는 환불하지 않는다. API/DB가 복구됐는데도 활성 실패가 남으면
오류 종류와 배틀 ID로 저장/보상 실패를 조사한다. 고장난 저장본을 정상 결과로 위장하지 않는다.
