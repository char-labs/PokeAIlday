# 야생 포켓몬 정책 게시

1. 기존 카탈로그를 복제해 새 버전의 JSON을 준비한다. 종족값·포획률을 바꿀 때에는
   원본 URL과 리비전, 변경 근거를 `docs/domain/pokemon-catalog.md`에 기록한다.
2. `WildRules`의 범위·중복·완전성 검증과 API 테스트를 새 데이터로 통과시킨다.
3. PostgreSQL 트랜잭션에서 새 version/category=`wild-pokemon`/definition 행을 INSERT한다.
   기존 행은 수정하지 않는다. `active-wild-ruleset` 포인터를 새 version으로 갱신한다.
4. `/v1/store/catalog`의 version, 상품 가격, 잠금 조건과 `/v1/game-policy`의 파티 한도를 확인한다.
5. macOS 앱을 다시 시작하거나 로그인 시 정책을 새로 받는다. 실제 구매 시 서버는 항상
   현재 버전을 검사하므로 오래된 표시값으로 싸게 구매할 수 없다.
6. 롤백은 포인터를 이전 version으로 돌린다. 소유 개체·진행 중 조우는 저장된 이전
   버전을 계속 참조하므로 이전 rulesets 행을 삭제하지 않는다.

일반 배수형 볼과 기존 아이템의 가격·잠금·효과 수치는 데이터로 변경한다.
새 아이템 ID를 UI에 표시하려면 클라이언트가 그 ID를 지원해야 한다. 규토리 볼처럼
조건별 계산이 필요한 새 알고리즘은 서버·클라이언트 계약을 함께 확장한다.
