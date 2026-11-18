# TM/HM 디스크 아이콘 디테일

2026-11-18 사용자 요청으로 기술머신 아이콘을 다듬는다. HGSS의 17개 타입 팔레트 대응을 참고하고 디스크 도형은 앱에서 직접 그린다. TM과 HM은 같은 타입일 때 색을 공유한다. HM에는 작은 걸쇠를 더해 목록과 기술 학습 화면에서 구분한다. 포켓 탭은 중립 색상과 공통 도형을 사용한다.

가방 목록, 상세, 파티 학습 화면에 같은 픽셀 렌더러를 쓰고, 17개 타입과 같은 타입의 TM/HM을 비교한다. [HGSS 아이콘 매핑](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/item.c#L463) · [PokeAPI 아이템 이미지 참조](https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/items).

pret 매핑의 TM 92개와 HM 8개를 PokeAPI의 HGSS 머신·기술 타입과 대조해 17개 팔레트 대응을 검증했다. 가방 렌더링 테스트 21개가 통과했다. 테스트는 32·42·44pt에서 17개 타입이 구분되는지, 물 타입 TM/HM이 색을 공유하는지와 HM 걸쇠가 구분되는지 확인했다. 가방과 파티 학습 화면의 렌더링을 확인했다.

현재 규칙은 [관장별 보상과 아이콘](../../domain/battle/kanto-gyms-and-encounters.md)에 기록했다.
