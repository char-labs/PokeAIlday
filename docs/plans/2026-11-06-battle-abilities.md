# HGSS 특성 구현 계획

승인: 사용자가 2026-11-06 기존 보유 개체도 한 번 자동 배정하는 추천 설계를 승인했다. [설계](../archive/specs/2026-11-06-battle-abilities.md)를 따른다. 현재 checkout을 사용하며 앱 직접 실행·커밋/푸시는 하지 않는다.

1. PokeAPI 고정 CSV와 과거 슬롯 이력을 처리하는 재현 가능한 importer/reference 및 새 불변 `hgss-battle-v3` migration을 추가한다. 현재 V14는 이미 PvP가 사용하므로 V15부터 사용한다. catalog typed ability/slot/sound 정보를 검증하며 v1/v2는 default empty로 읽고 보존한다.
2. pure Battle 특성 규칙을 추가한다. 실행과 예상 피해/보조 기술 평가에 공유하고, 흡수/강화/급소 방지/틀깨기/건조피부 날씨 및 typed 발동 이벤트를 검증한다. CombatantState의 optional trait를 v3에서만 구성해 기존 전투/기존 PvP match는 비활성 상태를 유지한다.
3. SavePokemon의 독립 SaveAbility descriptor와 서버 할당 서비스를 추가한다. 신규 생성은 기존 RNG, 기존 개체는 ID+버전 기반 결정적 1회 배정, 진화는 슬롯 대응을 사용한다. 이동/포획은 같은 descriptor를 보존한다. 기존 IV/성격/HP를 재추첨하지 않는다. 게임 명령·활동·전체 세이브 정규화의 기존 트랜잭션/receipt와 잠금을 사용하고 클라이언트 변경을 거부한다.
4. 현재 checkout에 이미 추가된 PvP의 신규 match 구성/결과 저장에도 공통 trait를 연결한다. 참가자/turn/seed/receipt 구조는 유지하고 과거 match는 변경하지 않는다. 새 특성 때문에 실제 PvP 경로가 야생과 달라지지 않도록 회귀 검증한다.
5. API 계약과 Swift optional descriptor 저장, 파티 특성 표시 및 특성 발동/회복 연출을 추가한다. 야생 알림에는 정체/특성 정보를 넣지 않는다. fake/offscreen 테스트·모델 왕복·앱 빌드만 사용한다.
6. importer 재현/151종 과거 이력, pure engine/selector, 실제 DB의 멱등 배정·포획·진화·재전송·기존/신규 전투 및 PvP, 전체 API/lint/contract/layout, macOS checks를 실행한다. 현재 지식 문서와 지원 범위를 갱신하고 diff와 링크를 확인한다.

## 구현 및 검증 기록

- 데이터/importer/V15, 공통 특성 엔진/선택기, 서버 개체 배정·포획·진화·PvP, typed 계약 및 macOS 저장·표시 구현 완료.
- 특성 순수 규칙 9개와 PostgreSQL 통합 6개 테스트 통과. 기존 날씨·상대 선택 테스트는 원래 검증하려는 v1/v2 전투를 명시적으로 고정하고 활성 학습 체크포인트 기대값만 v3에 맞췄다.
- `make api-lint`, `make contract-lint layout-check`, importer `--check` 통과.
- `make macos-test` 전체 통과(DesktopPetWindow 2, PetDomain 53, TokenUsageTracking 11, PetPresentation 60, AppUpdates 8, GameNotifications 5). 추가 GameAbility 왕복 테스트 포함 PetDomain 재검증 54개 통과.
- macOS `PokeAIlday` scheme의 서명 없는 build 통과. 실제 앱 실행·실제 OS 알림·배포는 수행하지 않았다.
- 전체 API 재검증 164개 통과(실패/스킵 0). 스펙 Verified 및 현재 지식 문서/링크/diff 검토 완료. 커밋/푸시하지 않음.
