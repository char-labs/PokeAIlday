# 전투 도메인

## 로컬 v0.1.0

현재 macOS 앱은 Swift `LocalCombat`과 저장된 난수 상태로 싱글플레이 결과를 판정한다.
아래 Kotlin 서버 권위/PvP 원칙은 보존된 온라인 구현에 해당한다. 두 엔진의 완전한 동등성을
주장하지 않는다. 로컬 지원 기술·제약과 데이터 버전은 [로컬 정책](../local-single-player.md)을 따른다.

전투는 HGSS 기반의 기술, 능력치, 타입, PP, 상태 이상, 포획 규칙을 사용한다. 원작 규칙과 PokeAIlday 제품 규칙의 경계, 외부 검증 근거, 현재 구현 차이는 [HGSS 확률·규칙 정책](hgss-probability-policy.md)에 정리한다. 현재 데이터화 범위와 남은 작업은 [정책·백로그](../../PRODUCT_POLICY_BACKLOG.md)를 따른다.

## 공통 원칙

- Battle Core는 UI, HTTP, WebSocket, DB에 의존하지 않는 순수 Kotlin 도메인이다.
- 관장/NPC전과 PvP는 같은 행동·턴·난수·이벤트 모델을 사용한다.
- 서버가 행동 유효성, 턴 순서, 난수, 피해, 보상을 확정한다.
- 클라이언트는 이벤트를 표시·애니메이션하며 결과를 결정하지 않는다.

| 문서                                              | 책임                                      |
| ------------------------------------------------- | ----------------------------------------- |
| [결정론적 난수](deterministic-rng.md)             | 시드 커밋, 공정성, 재현                   |
| [상태와 명령](state-and-commands.md)              | 턴 전이, 멱등성, 충돌                     |
| [HGSS 확률·규칙 정책](hgss-probability-policy.md) | 포획·조우·배틀 확률, 제품 규칙, 외부 근거 |

- [사용자 배틀 신청: 현재 구현 범위와 정책](invitations.md)
- [실전 PvP: 서버 판정, 세션 복구와 장애 보상](pvp.md)
- [상대 기술 선택: 상성 반영 예상 피해](opponent-move-selection.md)

- [HGSS 특성: 데이터, 무효·흡수·급소 방지와 호환성](abilities.md)

- [관동 8체육관·검증된 배지·야생 출현](kanto-gyms-and-encounters.md)

- [관장 이미지·VS·투척·결과 표시 명세](../../archive/specs/2026-11-06-gym-leader-presentation.md)
