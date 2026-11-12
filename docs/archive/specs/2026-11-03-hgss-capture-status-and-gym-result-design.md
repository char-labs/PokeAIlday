> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/hgss-probability-policy.md](../../domain/battle/hgss-probability-policy.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Feature Spec: HGSS 포획·상태 및 관장전 결과

> Status: Verified
> Owner: PokeAIlday
> Last verified against code: 2026-11-03
> Related plan: `../../plans/2026-11-03-hgss-capture-status-and-gym-result-implementation.md`

포획 난수 생성·결과 대화·로컬 연출은 [2026-11-08 포획 수정 명세](2026-11-08-hgss-capture-playback.md)가 우선한다. 정수 공식과 상태/관장 결과의 기존 계약은 유지한다.

## Intent

야생 포획은 현재의 확률 근사 대신 HGSS(4세대)의 정수 포획 절차를 사용한다. 포켓몬은
비휘발성 상태이상(잠듦·얼음·마비·화상·독)을 저장하며, 상태 해제약은 필드와 야생전에서
동일한 소모 규칙으로 사용한다. 배지는 임의 명령이 아니라 관장전의 확정 결과에서만
획득한다.

## Approaches considered

1. 기존 Double 확률과 임의 0~1 난수 비교를 보강한다. 구현은 작지만 4세대의 정수 반올림과
   네 번의 16-bit 흔들림 판정을 재현하지 못한다.
2. 포획률을 사전 계산한 확률표로 둔다. UI 표시는 쉽지만 HP·상태·볼 조합을 모두 검증할 수
   없고, 새 볼 추가 때 테이블이 급격히 커진다.
3. **선택: 정수/rational 입력으로 수정 포획값 `a`와 흔들림 임계값 `b`를 계산하고, seed에서
   얻은 UInt16 네 개를 비교한다.** HGSS 정책의 검증 가능한 규칙을 직접 표현하며 서버 전투의
   결정론적 난수 계약으로도 이식할 수 있다.

## Scope and observable behavior

- `BattleStatus`는 `sleep`, `freeze`, `paralysis`, `burn`, `poison`을 표현하며 `none`은
  `nil`로 저장한다. 기존 저장 데이터는 상태 없음으로 decode된다.
- 포획 수정값은 다음 순서로 계산한다. 모든 나눗셈은 원본 순서의 정수 내림이며,
  몬스터볼/슈퍼볼/하이퍼볼의 내부 배율은 각각 `10`, `15`, `20`이다.

  ```text
  a = floor(floor(catchRate * ballRate / 10) * (3 * maxHP - 2 * currentHP) / (3 * maxHP))
  sleep/freeze: a = a * 2
  paralysis/burn/poison: a = floor(a * 15 / 10)
  b = floor(1048560 / floorSqrt(floorSqrt(floor(16711680 / a))))
  ```

  `a >= 255`은 즉시 포획 성공이다. 그 외에는 seed에서 파생한 네 UInt16 값이 모두 `b`
  미만일 때만 포획하며, 첫 실패 위치가 흔들림 횟수다. `a == 0`은 즉시 실패한다.

- 상태 보정은 잠듦·얼음 `2×`, 마비·화상·독 `3/2×`, 상태 없음 `1×`이다. 크리티컬 포획과
  규토리 볼은 포함하지 않는다.
- 상점과 가방에는 해독제, 화상치료제, 얼음상태치료제, 잠깨는약, 마비치료제, 만병통치제를
  추가한다. 대응 상태가 없으면 소비하지 않으며, 야생전에서 성공한 사용은 상대 턴을
  진행한다. 가격은 HGSS 기준으로 각각 ¥100, ¥250, ¥250, ¥250, ¥200, ¥600이다.
- `GymBattleResult`는 대상 배지, 승패, 확정 시각을 가진다. `TrainerGame.applyGymBattleResult`
  는 다음 순서의 배지에 대한 승리 결과만 한 번 지급한다. 패배·중복·순서 오류는 상태를
  바꾸지 않는다.
- 포켓몬 roster는 최대 6마리다. 6마리를 보유한 상태의 포획 성공은 새 포켓몬을 임시 보류하고,
  기존 포켓몬 또는 새로 잡은 포켓몬을 사용자가 놓아준 뒤에 roster를 확정한다.

## Constraints and non-goals

- 기존 macOS 앱을 직접 실행하거나 UI 테스트를 실행하지 않는다.
- 상태를 부여하는 기술, 수면 턴·화상/독 도트 피해·마비 행동 불능, 실제 관장 AI/UI는 이번
  범위에 넣지 않는다. 이 기능은 영속·포획·아이템·결과 adapter 계약을 먼저 고정한다.
- 로컬 게임 저장의 Codable 호환성을 유지하며 raw CLI token/log data를 추가로 수집하지 않는다.

## Acceptance criteria

1. 같은 HP·포획률·볼·상태·seed는 언제나 같은 `a`, `b`, 흔들림과 결과를 만든다.
2. 잠듦 포획 수정값은 동일 조건의 상태 없음보다 크며, `a >= 255`는 seed와 무관하게 성공한다.
3. 해제약은 맞는 상태에서만 한 개를 소비하고, 야생전 사용 뒤 상대 공격을 받는다.
4. 기존 JSON은 상태 필드 없이도 decode되고, 새 상태는 encode/decode 후 보존된다.
5. 관장전의 승리 결과만 다음 배지를 지급하며, 실패/순서 오류/중복 결과는 지급하지 않는다.

## Documentation impact

- `docs/domain/battle/hgss-probability-policy.md`의 현재 구현 차이와 상태 지원 범위를 갱신한다.
- 기존 배지·인벤토리 스펙은 결과 adapter와 해제약 상품을 반영한다.
