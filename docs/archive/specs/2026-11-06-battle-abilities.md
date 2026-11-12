> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/abilities.md](../../domain/battle/abilities.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS 특성 데이터와 전투 상호작용

> Status: Verified
> Last verified against code: 2026-11-06 (working tree)
> Owner: Product owner
> Related plan: [구현 계획](../../plans/2026-11-06-battle-abilities.md)

## 의도와 현재 기준선

타입 상성만으로 처리하지 못하는 특성 기반 무효·흡수·급소 방지를 구현한다. 실제 기술 실행과 상대 예상 피해 평가가 동일한 순수 특성 규칙을 사용해야 한다. 구현 전 기준선에서는 CombatantState, 종 카탈로그, 개체 저장에 특성이 없었으며 타입 면역만 적용했다. 당시에는 [현재 기술 지원 범위](../../domain/hgss-moves.md)에 기록된 제한이다.

## 추천 구현 범위

현재 151종·HGSS·단일 전투에 존재하는 다음 상호작용을 1차 대상으로 삼는다. 특성 전체 구현으로 표시하지 않는다.

| 특성 | 지원할 효과 |
| --- | --- |
| 부유 | 지진 등 땅 공격 무효. 모래뿌리기 같은 상태 기술까지 일괄 차단하지 않음 |
| 저수 | 물 기술 무효·최대 HP 1/4 회복. HP가 가득 차도 피해 없음 |
| 축전 | 전기 기술 무효·최대 HP 1/4 회복. HGSS의 전기 상태 기술 상호작용도 조사·검증 |
| 타오르는불꽃 | 불꽃 기술 무효·발동 후 자신의 불꽃 공격 강화. HGSS의 얼음 상태/도깨비불 예외와 비중첩 효과 포함 |
| 건조피부 | 물 흡수·불꽃 취약·비 회복/쾌청 피해를 함께 처리하며 물 무효만 구현하고 전체 지원이라고 표기하지 않음 |
| 방음 | 버전 고정 sound 플래그가 있는 지원 기술을 차단. 새 기술을 임의로 지원 처리하지 않음 |
| 전투무장·조가비갑옷 | 급소 방지 |
| 틀깨기 | 이번에 지원하는 상대의 방어 특성 중 HGSS에서 무시 가능한 효과를 기술 실행 중 무시. 자신의 강화 효과·일반 타입 면역까지 지우지 않음 |

유연·불면 등 상태이상 면역, 위협·접촉 반격·날씨 자동 발동·도구·교체·특성 변경/억제 등은 후속 hook 확장 대상으로 구분한다. 초기 조사에서 확인한 사례를 모두 한 번에 구현했다고 주장하지 않는다. 미지원 특성은 식별/보관하되 효과 미지원 표시를 제공한다.

## 데이터·생성·진화

- 기존과 같은 PokeAPI 고정 revision `e5b79b2e15d7c50735a945936afd4cd1cfd94eae`의 `abilities`, `ability_names`, `pokemon_abilities`, `pokemon_abilities_past`, `move_flags` 및 `move_flag_map`에서 재현 가능하게 생성한다. 런타임 외부 API 조회나 포켓몬 이름별 하드코딩은 하지 않는다.
- 현재 세대 목록을 그대로 쓰지 않는다. 과거 특성 슬롯 이력을 적용하여 HGSS의 일반 특성만 사용하고 숨겨진 특성은 제외한다. 예를 들어 현재 팬텀의 특성을 그대로 가져와 부유를 누락하지 않는다.
- 새 개체는 서버가 허용된 일반 슬롯 중에서 특성을 정해 개체 ID와 함께 영속화한다. 같은 개체의 재조회·재시도·기기 이동으로 다시 뽑지 않는다. 포획 시 야생 개체의 특성을 그대로 보존한다.
- 진화는 대응 슬롯을 우선 유지하고, 진화 종에 그 슬롯이 없으면 합법적인 첫 슬롯으로 전환한다. 슬롯·특성 ID·카탈로그 버전으로 검증한다. 원작 PID 바이너리를 복제하는 정책은 아니다.
- 개체 특성은 독립적인 typed 저장 모델로 추가하여 기존 IV/성격이 없는 레거시 개체에 가짜 개체값을 생성할 필요가 없게 한다. 계정별 기존 저장/명령 트랜잭션에 포함하고 별도 과금 DB 서비스는 추가하지 않는다.

## 승인된 기존 포켓몬 전환

**추천:** 기존 보유 포켓몬도 서버가 정규화 시 한 번 배정하고 저장한다. 종·개체 ID·고정 알고리즘 버전으로 슬롯을 결정하여 재시도나 동시 기기에서 다시 뽑히지 않는다. 기존 IV·성격·레벨·HP는 재추첨하지 않는다.

대안: 신규 획득 개체에만 적용하고 기존 보유 개체는 특성 없는 legacy 상태로 유지한다. 저장 전환은 작지만 기존 파티와 신규 개체의 전투 규칙이 달라진다.

## 실행·평가·호환

- 순수 특성 상호작용 판정과 실제 적용을 분리한다. 평가 함수는 HP·PP·강화 상태나 RNG를 바꾸지 않으며 무효/흡수 공격의 예상 피해를 0으로 계산한다. 상대에게 HP를 채워 주는 공격을 약점 기술로 잘못 선택하지 않는다.
- 명중/특성/타입 면역의 순서와 고정 피해·연속 타격 상호작용을 HGSS 근거에 맞춰 테스트한다. 기술이 실패하거나 무효여도 실제 실행의 PP 소비 정책은 정확히 유지한다. 흡수는 연속 타격 횟수만큼 중복 회복시키지 않는다.
- 발동과 회복/강화는 기존 typed 전투 이벤트에 담아 UI에서 이유를 표시한다. 예: “팬텀의 부유로 공격이 통하지 않았다!” HP 변화·특성 메시지·기존 급소/빗나감 연출은 구분한다.
- 파티 상태 UI에 한국어 특성명과 미지원 여부를 표시한다. 기존 야생 출현 알림에서 특성이 노출되지 않게 한다.
- 신규 불변 전투 카탈로그/특성 규칙 버전을 사용한다. 이미 진행 중인 구버전 전투와 저장된 명령 receipt는 기존 규칙을 유지한다. 새 전투부터 특성 효과를 적용한다. 포켓몬의 특성 영속화와 진행 중 전투에서의 효과 활성화는 구분한다.
- 피뢰침/마중물을 최신 세대처럼 무효+능력치 상승으로 구현하지 않는다. 중력·뿌리박기·철구 등 미지원 상호작용 때문에 관련 기술/도구를 조용히 지원 상태로 바꾸지 않는다.

## 검증 및 문서 영향

데이터 생성의 151종 합법 슬롯/과거 이력/숨겨진 특성 제외, 기존 개체의 멱등 배정·동시성·진화·포획 보존, 실제 피해와 예상 피해의 일치, 틀깨기 예외, 흡수/회복/강화의 재전송 중복 방지, 급소 방지 및 기존 레거시 전투 회귀를 검증한다. API 계약/typed snapshot/모듈 경계와 macOS 저장 왕복·offscreen UI를 확인한다. 앱은 직접 실행하지 않는다.

승인 후 `docs/plans/` 계획을 만들고 API 계약, 종/기술/특성 지원표, 상대 선택 정책, 서버 동기화, 사용자 파티 안내를 함께 갱신한다. unsupported 목록을 유지하고 실제 지원 범위를 넘어 제품 주장을 늘리지 않는다.

## 근거

- [고정 데이터 원본](https://github.com/PokeAPI/pokeapi/tree/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv): 실제 pokemon_abilities_past의 generation/slot 기록 존재 확인.
- [부유](https://bulbapedia.bulbagarden.net/wiki/Levitate_(Ability)): 상태 기술 예외와 접지 조건은 별도 규칙.
- [저수](https://bulbapedia.bulbagarden.net/wiki/Water_Absorb_(Ability)#Generation_IV_onward), [축전](https://bulbapedia.bulbagarden.net/wiki/Volt_Absorb_(Ability)#Generation_IV_onward): HP 회복과 세대별 상태 기술 효과.
- [타오르는불꽃](https://bulbapedia.bulbagarden.net/wiki/Flash_Fire_(Ability)#Generation_IV): HGSS 얼음/도깨비불 및 세대 차이.
- [피뢰침](https://bulbapedia.bulbagarden.net/wiki/Lightning_Rod_(Ability)#Generation_IV): 세대 IV의 동작은 최신 세대의 무효/강화와 다름.

## 승인 및 현재 checkout 보완

2026-11-06 사용자가 “추천대로 진행해줘”로 기존 개체의 1회 자동 배정과 설계를 승인했다. 초기 기준선 이후 현재 checkout에는 PvP가 추가되었으므로 새 match에도 동일 특성 규칙을 연결하고 기존 match의 버전은 보존한다. 범위는 여전히 HGSS·151종·단일 활성 포켓몬 전투다.

## 검증 결과

- `make api-lint api-test`: 전체 164개 테스트 통과, 실패·스킵 0. 특성 순수 규칙 9개와 PostgreSQL 통합 6개 포함. 실제 v3 지진/부유·PP 소비, v2 호환, 151종 슬롯과 9개 지원 정의, 서버 배정·중복 요청·포획·진화·클라이언트 변경 거부, 신규 PvP 흡수/재전송 검증.
- `make macos-test`: 6개 scheme 모두 통과. 특성 이벤트 metadata/HP/가짜 타격 방지 테스트 포함. 추가 descriptor 왕복·구버전 호환 테스트 포함 PetDomain 54개 재검증 통과.
- 서명 없는 `PokeAIlday` 앱 build 통과. 실제 펫 앱을 띄우지 않았다.
- `make contract-lint layout-check`, importer `--cache-dir /tmp/pokeailday-ability-csv --check`, 변경 문서 로컬 링크 및 `git diff --check` 통과.
- 현재 정책: [특성](../../domain/battle/abilities.md), [기술](../../domain/hgss-moves.md), [상대 선택](../../domain/battle/opponent-move-selection.md), [PvP](../../domain/battle/pvp.md), [확률 정책](../../domain/battle/hgss-probability-policy.md), [서버/동기화](../../architecture/server-and-sync.md), [macOS 조작](../../guides/macos-controls.md)와 문서 인덱스를 갱신했다.
- 실제 배포/운영 DB migration 적용·기기 간 실사용·OS 알림 수동 검증은 하지 않았다. 특성 전부 지원이나 카트리지 전체 호환을 의미하지 않는다.
