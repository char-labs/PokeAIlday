# 서버 소유 게임 정책

> **부분 대체 — 2026-11-09:** 서버가 성장·상점·조우·포획·NPC/관장전 정책을 최종 판정한다는 후속 목표는 [새 책임 명세](2026-11-09-client-server-responsibilities.md)를 따른다. 아래 구현/검증은 보존된 기존 경로의 이력이다. 인증·멱등성·PvP 서버 판정과 복구 등 모순되지 않는 원칙은 유지한다. [새 서버 설계 초안](2026-11-09-online-services-design.md)은 로컬 포켓몬 참가·교환·동기화 A/B를 제안하며 아직 계약/코드에 반영되지 않았다. A의 저장본 선택과 B의 동시 진행 합산 모두 미결정이다.

> Status: Roster, wild stats, ball purchases and capture commands implemented; remaining progression rules staged
> Owner: PokeAIlday
> Last verified against code: 2026-11-03 (API compile, macOS build, OpenAPI lint)

## 결정

게임의 보유 한도, 상점 해금·가격, 회복·상태 규칙, 포획 확률, 보상, 배지 조건은 서버가
정책 버전과 함께 소유한다. macOS와 웹은 서버 정책을 조회해 표시와 입력 가능 상태를 만들며,
정책을 최종 판정하지 않는다.

초기 계약은 공개 `GET /v1/game-policy`다. 현재 응답은 roster 최대 보유 수를 제공하고 서버의
세이브 쓰기가 같은 값을 검증한다. 환경 변수 `GAME_POLICY_ROSTER_MAXIMUM_POKEMON_COUNT`는
서버 정책 값이며 1~6 범위만 허용한다.

## 이행 순서

1. 정책 조회와 세이브 경계 검증: roster 한도부터 적용한다.
2. 상점·인벤토리: 클라이언트의 `purchase`를 `POST /v1/store/purchases` 명령으로 대체한다.
3. 야생 포획·회복: `POST /v1/battles/{id}/actions`에서 서버 seed와 정책 버전으로 판정한다.
4. 배지·보상·진행: 서버 도메인 이벤트가 각 aggregate를 갱신하고 클라이언트는 read model을 반영한다.

전체 JSON 세이브 동기화는 이행 기간에만 남는다. 아직 서버 명령으로 이전하지 않은 상태를
기기 간에 전달하지만, 서버가 이미 이관한 필드는 JSON 세이브로 변경할 수 없게 만든다.

2026-11-04 구현: 상점은 `GET /v1/store/catalog`, 명령은 `POST /v1/game/commands`로
통합했다. 야생 개체값·성격·능력치, 볼과 회복 아이템 구매·사용, 포획 후 파티 교체는
서버 응답을 사용한다. 상세 운영 정책은 `docs/domain/pokemon-catalog.md`를 따른다.

## 호환성

- 정책을 받지 못한 macOS 앱은 마지막으로 받은 값 또는 앱 기본값 6으로 표시한다. 서버 저장은
  항상 현재 서버 값을 다시 검증한다.
- 이전 세이브가 이미 한도를 넘으면 서버는 자동 삭제하지 않는다. 동일하거나 줄어드는 수량의
  저장만 허용해 사용자가 직접 roster를 정리하도록 한다.
- 정책 버전을 올릴 때는 클라이언트가 모르는 필드를 무시할 수 있게 additive response만 먼저
  배포한다. 강제 마이그레이션은 API 최소 버전과 별도 공지를 함께 제공한다.

## 수용 기준

1. macOS와 웹은 같은 `/v1/game-policy` 응답으로 roster 한도를 표시할 수 있다.
2. API는 정책을 위반한 새 세이브를 `422`로 거부한다.
3. 한도를 넘은 기존 세이브는 자동으로 손실되지 않으며, 수량 감소를 저장할 수 있다.
4. 신규 비즈니스 규칙은 클라이언트 상수로만 추가하지 않고 정책 조회와 서버 명령 검증을 함께 추가한다.
