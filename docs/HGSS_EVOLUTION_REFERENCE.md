# HGSS 진화 연출 참고

- 현재 계약: 진화 장면은 원작 HGSS의 상태 기계·파티클·배경·메시지 창을 그대로 재생한다. 근거와 프레임 순서는 [변경 스펙](specs/2026-11-16-hgss-evolution-scene.md)에 있다.
- 원작 근거: pret/pokeheartgold `asm/unk_020755E8.s`(`sub_02075E14`)와 같은 상수를 쓰는 pret/pokeplatinum `src/evolution.c`. 그래픽은 `scripts/export-hgss-evolution-artwork.py`가 고정 커밋에서 내보내며(`HGSSEvolutionArtwork/`), 다른 HGSS 원본 에셋처럼 저장소에 넣지 않고 `private-assets`로 배포한다.
- 구현: `HGSSEvolutionTimeline`(프레임 → 창·배율·페이드·문구), `HGSSEvolutionArtwork`(파티클 시뮬레이션과 구간 길이), `HGSSEvolutionScreen`(30 Hz 재생, 확인·취소).
- 앱 결정: 진화 가능 시 펫 옆 `오잉..?` 말풍선(미니 펫에서는 70% 크기), 진화 장면은 레벨업한 배틀 턴 직후 또는 펫 클릭 시 자동으로 열림([변경 스펙](specs/2026-11-16-forced-evolution-flow.md)), 시작 문구는 Enter 또는 클릭을 기다린 뒤 연출 시작, 완료 문구를 넘기면 대기 중인 기술 제안, 원작 B 취소를 `⌘C`(와 화면 버튼)로 매핑, 종 변경 순간 데스크톱 펫의 반짝임, 동작 줄이기 시 문구와 교체만 표시. 효과음·BGM과 아래 화면은 없다.
- 참고 영상: [Evolution of Pokémon Evolution Animations (1996–2019)](https://www.youtube.com/watch?v=bBMg3NCtXOQ&t=197s), 03:17부터 하트골드·소울실버 구간. 원작의 B 버튼 취소는 [포켓몬 공식 진화 안내](https://diamondpearl.pokemon.com/en-au/trainersguide/fundamentals/raising/)에서도 설명한다.
- 이전 계약(2026-11-16까지): 영상의 프레임·UI 파일을 쓰지 않고 SwiftUI 효과로 재구성했다. 사용자 요청으로 원작 그래픽 재현으로 바꿨다.
