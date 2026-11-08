# HGSS 회복 아이템 조사

Status: PP sale policy approved; local revival medicines implemented under the 2026-11-08 spec

기력의조각은 1500원, 기절한 포켓몬을 최대 HP의 절반으로 회복한다.
부활초는 2800원, 기절한 포켓몬을 최대 HP로 회복하지만 친밀도가 감소한다.
부활초 판매 장소는 일반 프렌들리숍이 아닌 금빛시티 지하 약초상이다.

PP에이드(Ether)는 기술 하나 10 PP, PP회복(Max Ether)은 기술 하나 전체 PP,
PP에이더(Elixir)는 모든 기술 각각 10 PP, PP맥스(Max Elixir)는 모든 기술 전체 PP를 회복한다.
이 네 종류는 HGSS 일반 상점 판매품이 아니다. 내부 기준 가격을 실제 판매 단가로 표시하지 않는다.
포인트업(PP Up)은 회복제가 아닌 최대 PP 강화 도구이며 PP에이드와 다른 아이템이다.

현재 코드의 ether/maxEther/ppUp 한국어 이름을 정정했다.
사용자 승인에 따라 원작과 다른 판매 정책을 적용한다: PP에이드 200원, PP회복 500원.
둘 다 배지 0개·레벨 5부터 판매한다. 단일 기술 10 PP / 전부 회복 효과는 유지한다.
기존 보유품 호환을 위해 영문 저장 ID는 유지하며 사용자 화면에는 한국어 이름만 표시한다.
부활초 친밀도 효과는 현재 도메인에 없는 개념이므로 구현 정책을 명시해야 한다.

출처:
- https://www.serebii.net/heartgoldsoulsilver/items.shtml
- https://bulbapedia.bulbagarden.net/wiki/Revive
- https://bulbapedia.bulbagarden.net/wiki/Herb_Shop
- https://bulbapedia.bulbagarden.net/wiki/Ether
- https://bulbapedia.bulbagarden.net/wiki/Max_Ether
- https://bulbapedia.bulbagarden.net/wiki/Elixir
- https://bulbapedia.bulbagarden.net/wiki/Max_Elixir

2026-11-08 사용자 추가 요청으로 기력의조각·부활초를 로컬 프렌들리숍에도 판매한다. 이 판매 장소와 배지 0개·Lv.5 해금은 앱 정책이며 원작 상점 재현 주장과 구분한다. 원작 가격·절반/전체 HP 부활 효과는 유지한다. 친밀도 시스템은 이번 범위에 포함하지 않는다. [구현 사양](2026-11-08-revival-items.md).
