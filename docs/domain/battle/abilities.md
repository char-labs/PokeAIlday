# HGSS 특성

서버의 불변 `hgss-battle-v3` 규칙에 1세대 151종의 HGSS 일반 특성 슬롯을 저장한다. 현대 세대의 특성 교체와 숨겨진 특성을 사용하지 않는다. 예를 들어 팬텀은 부유다. 정의된 75개 특성 중 아래 9개만 전투 효과를 지원하며 나머지는 `supported: false`로 표시한다.

| 특성                  | 지원 효과                                                                          |
| --------------------- | ---------------------------------------------------------------------------------- |
| 부유                  | 땅 타입 공격 피해 무효. 모래뿌리기 등 변화 기술은 제외                             |
| 저수 / 축전           | 물 / 전기 기술을 흡수하고 최대 HP의 1/4 회복. 축전은 전기자석파도 흡수             |
| 타오르는불꽃          | 불꽃 기술 무효 및 불꽃 피해 1.5배, 중첩 불가. 4세대처럼 얼어 있을 때 발동하지 않음 |
| 건조피부              | 물 흡수, 불꽃 기술 위력 1.25배, 비에서 턴 종료 HP 1/8 회복, 햇살에서 1/8 피해      |
| 방음                  | 카탈로그에 소리 플래그가 있는 상대 기술 차단                                       |
| 전투무장 / 조가비갑옷 | 급소 방지                                                                          |
| 틀깨기                | 지원하는 상대 방어 특성 무시. 타입 자체의 무효 상성은 유지                         |

실제 실행과 상대의 예상 피해 기반 기술 선택이 같은 판정을 사용한다. 무효 공격도 PP와 턴을 소비한다. 흡수는 다단 공격에서도 한 번만 처리한다. 회복량은 정수 절삭하며 최소 1, 최대 HP를 넘지 않는다. 발동은 서버의 `ability` 이벤트에 기록하고 클라이언트는 서버가 확정한 HP와 문구만 표시한다.

## 영속화와 호환성

`SavePokemon.ability`는 카탈로그 버전, 종 번호, 슬롯, 특성 ID·식별자·표시 이름·지원 여부를 가진 서버 소유 데이터다. 새 야생 개체는 기존 서버 RNG로 슬롯을 한 번 뽑고 포획 시 그대로 보존한다. 기존 개체는 정규화한 UUID와 종 번호 및 `hgss-ability-slot-v1`의 SHA-256으로 한 번 배정한다. 다음 서버 명령·활동·세이브 정규화 시 기존 트랜잭션에 함께 저장하며, macOS는 누락된 개체가 있으면 기존 학습 새로고침 경로를 사용한다. IV·성격·레벨·HP를 재추첨하지 않는다.

진화는 대응하는 슬롯을 보존하고 그 슬롯이 없으면 첫 합법 슬롯을 쓴다. 클라이언트가 특성을 바꾸는 전체 세이브는 거부한다. 재전송은 기존 명령 영수증을 반환한다. 신규 야생·관장전과 PvP는 v3를 사용한다. 진행 중 v1/v2 전투와 특성이 없는 기존 PvP 스냅샷은 이전 판정을 유지한다.

macOS 파티 상태 페이지에 특성 이름을 표시하고 미지원 효과는 명시한다. 야생 출현 알림에는 종이나 특성을 공개하지 않는다.

## 데이터와 제한

[Importer](../../../scripts/import-hgss-abilities.py), [정규화 데이터](../../../database/reference/hgss-abilities.json), [V15](../../../database/migrations/V15__hgss_abilities.sql)는 고정된 [PokeAPI CSV](https://github.com/PokeAPI/pokeapi/tree/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv)의 과거 슬롯 이력을 역적용한다. 재현 검사는 `python3 scripts/import-hgss-abilities.py --check`로 실행한다. 초기 캐시가 없으면 원본을 내려받는다.

판정 참고: [부유](<https://bulbapedia.bulbagarden.net/wiki/Levitate_(Ability)>), [축전](<https://bulbapedia.bulbagarden.net/wiki/Volt_Absorb_(Ability)>), [타오르는불꽃](<https://bulbapedia.bulbagarden.net/wiki/Flash_Fire_(Ability)>), [건조피부](<https://bulbapedia.bulbagarden.net/wiki/Dry_Skin_(Ability)>), [방음](<https://bulbapedia.bulbagarden.net/wiki/Soundproof_(Ability)>), [틀깨기](<https://bulbapedia.bulbagarden.net/wiki/Mold_Breaker_(Ability)>). 세대별 순서 참고는 Pokémon Showdown의 battle-actions와 gen4 abilities이며, Kotlin 규칙은 별도 구현이다.

지닌 도구, 특성 변경·억제, 중력·뿌리박기, 다대다 교체전 및 나머지 66개 특성 효과는 지원하지 않는다. 관련 미지원 기술을 임의로 활성화하지 않는다. [승인 스펙](../../archive/specs/2026-11-06-battle-abilities.md).
