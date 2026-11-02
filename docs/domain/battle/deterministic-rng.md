# 결정론적 전투 난수

관장/NPC전과 PvP의 명중, 급소, 피해 변동, 상태 이상 등 난수 결과를 서버가 미리 정해진 흐름으로 계산한다. 결과는 재현 가능해야 하지만 전투 중 미래 난수는 사용자에게 노출되지 않아야 한다.

1. 서버가 암호학적으로 안전한 `battleSeed`를 생성한다.
2. `seedCommit = SHA-256(battleId || battleSeed || rulesetVersion || rngAlgorithmVersion)`을 저장·공개한다.
3. 관장/NPC 파티·AI 선택도 같은 시드와 명시적 목적 키로 결정한다.
4. `battleSeed` 원문은 DB에 평문으로 보관하지 않고 서버 비밀키로 암호화한다.

각 난수는 전역 RNG가 아니라 다음 키에서 독립적으로 도출한다.

```text
HMAC-SHA-256(battleSeed, battleId:turn:phase:rollIndex:purpose)
```

`purpose`는 `accuracy`, `critical`, `damage`, `status`처럼 고정한다. 새 난수 호출이 추가돼도 다른 목적의 과거 난수 결과가 밀리지 않는다. 각 `battle_event`는 난수 목적과 roll index, 결과를 기록하고, 전투 종료·포기·만료 후 시드를 공개한다.

Pokerogue는 난수 시드 기반 전투의 참고 사례일 뿐이다. AGPL-3.0 코드와 별도 라이선스 문서/에셋은 가져오지 않고 이 알고리즘은 독립 구현한다.
