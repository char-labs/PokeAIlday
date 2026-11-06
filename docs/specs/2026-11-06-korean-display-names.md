# 한국어 표시명 누락 수정

상태: Approved — 사용자 요청으로 UI에 노출되는 영문 식별자를 한국어 표시명으로 변환한다.

- 성격 25종은 고정된 PokeAPI nature_names.csv 한국어 이름을 사용한다. careful은 신중이다.
- 포켓몬 상세, 회복 도구 대상/기술 선택, 포켓몬 교체/놓아주기 및 접근성 안내는 기존 PokemonDisplayName을 사용한다.
- 저장 식별자와 능력치 계산은 변경하지 않는다. 미상 성격은 기록 없음으로 표시한다.
- HP, PP, EXP, Lv. 및 고유 서비스명/키보드 키 표기는 유지한다.
- 검증: 성격 카탈로그 25종 전체 매핑, 기존 저장의 문자열/누락 값, 도메인·표시 계층 테스트와 Release 빌드.

출처: https://github.com/PokeAPI/pokeapi/blob/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv/nature_names.csv

## 검증 결과

- 2026-11-06: PetDomain 92개, PetPresentation 83개 테스트 통과. Release 빌드 및 설치 앱 서명 검증 통과.
- 실제 설치 앱에서 `성격 신중`, `이상해씨 상태`와 데스크톱 펫 접근성 이름 `이상해씨` 확인. 기존 저장 데이터를 수정하거나 새로 시작하지 않았다.
- 로그: `/tmp/korean-display-domain.log`, `/tmp/korean-display-ui.log`, `/tmp/korean-display-build.log`.
- 지닌 특성 카탈로그의 표시명이 모두 한국어인 것도 검사했다. 서비스명/키 이름과 게임 약어는 의도된 표기다.
