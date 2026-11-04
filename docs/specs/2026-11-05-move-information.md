# 기술 정책과 한국어 설명

Status: Implemented; 31 domain tests and Debug build passed; UI walkthrough pending

범위는 현재 기획인 관동 151종이다. HGSS version group 10의 레벨업 기술만 사용한다.
기술머신·교배·가르침 기술과 다른 세대 포켓몬은 포함하지 않는다.

- 파티 상세의 기술 행을 누르면 설명을 연다.
- 습득창은 새 기술과 기존 기술의 설명 버튼을 제공한다. 설명 열기는 교체하지 않는다.
- 설명에는 한국어 이름·타입·분류·위력·명중·남은/최대 PP를 표시한다.
- 한국어 설명은 PokeAPI 고정 revision의 move_flavor_text, language 3을 사용한다.
  HGSS가 없으면 가장 이른 한국어 설명을 사용하고 다른 버전 자료임을 표시한다.
- 전투 수치는 기존 HGSS 카탈로그를 유지한다. 설명이 존재해도 모든 전투 효과 지원을 의미하지 않는다.

데이터 생성: scripts/import-move-descriptions.py
원본: https://github.com/PokeAPI/pokeapi/tree/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv
검증: 151종 커버리지·기술 참조·설명 누락·PP 일치 테스트.
