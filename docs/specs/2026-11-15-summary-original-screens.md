# 포켓몬 요약 화면 원작 재현, 배틀 기술 커서 기억, 실행 도중 턴 애니메이션

- 상태: Implemented — 2026-11-15 사용자 요청과 결정. 실제 앱 조작 확인이 남아 있다.
- 관련: [2026-11-07-summary-learning-layout.md](2026-11-07-summary-learning-layout.md)(같은 원작 그림을 쓰는 기술 배우기 화면)

## 1. 요약 화면 (PartyPokemonSummaryView)

사용자 요청: 원작 HGSS 요약 화면(능력·싸울 기술)을 픽셀 단위로 분석해 그대로 옮긴다.

- 원작 그림: NARC `a/1/6/2`, palette 0. `scripts/export-hgss-summary-artwork.py`가 내보낸다.
- 결정(사용자 선택): 앱 캔버스는 512×384 하나이므로, 탭마다 원작 화면 한 장을 쓴다.
  - 상태 탭: 아래 화면 map 12(파랑, `summary-info-tabs`). 도감 No.·이름·타입(원작 아이콘)·성격·상태, 경험치, 다음 레벨까지, EXP 바.
  - 능력치 탭: 위 화면 map 19(빨강, `summary-learn-info`). HP와 HP 바, 공격~스피드, 특성 이름과 설명, 이름판(볼·이름·성별), Lv., 스프라이트, 마킹, 지닌 물건. 성격이 올리는 능력치는 빨강, 내리는 능력치는 파랑으로 쓴다(원작과 같다).
  - 기술 탭: 아래 화면 map 17(빨강, `summary-moves-tabs`). 타입 아이콘·기술 이름, PP, 빨간 선택 테두리.
- 결정(사용자 선택): 아래 화면 페이지의 오른쪽 파티 6칸에는 파티 아이콘을 두고, 누르면 그 포켓몬의 요약으로 바뀐다. 그 아래에 원작 9-slice 버튼(`pc-button`)으로 "회복"과 "대표로/대표 중/진화"를 두고, 파란 "취소"는 돌아가기다. 탭 버튼은 정보(PC)·기술(볼)이다. 배틀 중 파티에서 연 요약도 같다: 파티 6칸이 보이고, 정보·능력 페이지에서 위아래로 다른 포켓몬을 본다(2026-12-22 사용자 제보: 배틀 중에는 칸이 비어 있었음). 앱에 리본이 없으므로 리본 탭은 눌러도 반응하지 않는다.
- 능력 페이지는 원작의 위 화면이라 버튼 줄이 없다. 머리 띠의 ◀ ▶ 버튼과 ←/→ 키로 페이지를 넘긴다.
- 좌표: DS 픽셀 ×2. 측정값(예: HP 바 내부 DS 80..127 × 42..44, EXP 바 내부 72..135 × 155..156, 파티 칸·탭·취소 영역)은 코드의 상수와 주석에 있다.
- 특성 설명(2026-11-16 사용자 요청으로 한국어 추가): 영어 UI는 HGSS 메시지 문구, 한국어 UI는 `scripts/import-ability-descriptions.py`가 고정 PokeAPI 리비전에서 만든 `local-ability-descriptions-ko.json`을 쓴다. PokeAPI에 HGSS 한국어판 문구가 없어 75개 모두 X·Y(버전 그룹 15) 문구이며, 두 줄 줄바꿈을 그대로 둔다.
- 한계: 기술 탭의 콘테스트 표시(빨간 칸)는 원작 그림에 고정돼 있다.

## 2. 배틀 기술 커서 기억

사용자 요청: 배틀에서 "싸운다"를 고르면 그 포켓몬이 마지막으로 쓴 기술에 커서가 있어야 한다.

- `PetView`가 포켓몬 ID별로 마지막 기술 칸을 기억한다(앱 실행 동안). 그 칸이 PP 0 등으로 고를 수 없으면 첫 번째로 고를 수 있는 칸으로 간다. 발버둥은 기억하지 않는다.
- 2026-12-03 사용자 결정(이슈 #10): 원작대로 바꾼다. HGSS는 배틀 데이터 안에 배틀러 자리마다 커서 하나를 둔다(`BattleInput_CursorSave_FightMenu`). 그래서 배틀 하나 동안만 기억하고, 교체해도 같은 칸을 유지하며, 그 칸에 기술이 없는 포켓몬은 첫 칸에서 시작한다(`BattleInput_CursorMove_FightMenu`). 새 배틀은 첫 칸에서 시작한다. 같은 배틀 안의 기억은 이전에도 동작했다. 이슈 스크린샷은 PP가 모두 찬 새 배틀의 첫 턴이었다. 테스트: `BattleMoveCursorTests`.

## 3. 실행 도중의 Claude 턴

사용자 결정: 앱이 Claude 작업 도중에 켜져도 펫이 뛴다. 애니메이션만 켜고 보상은 바꾸지 않는다.

- `AgentActivityReader`는 실행 뒤에 프롬프트 행을 하나도 읽지 않은 Claude 기록에서 assistant 행을 보면 `resumed` 턴으로 활동을 표시한다. 턴이 끝나는 행(`end_turn`, `turn_duration` 등)이나 새 프롬프트가 오면 지운다.
- 보상(`isEligibleUsage`)은 `foreground` 턴만 보므로, 실행 전에 시작된 턴의 토큰은 지금처럼 보상되지 않는다.

## 검증

- PetDomain 366개(모든 특성의 한·영 설명 존재 테스트 포함), PetPresentation 496개, TokenUsageTracking 21개(새 테스트 `claudeTurnInProgressAtLaunchAnimatesWithoutEarning` 포함), LocalizationTests 통과.
- 시각 감사 스냅샷: `docs/generated/hgss-audit/{ko,en}-summary-{condition,stats,moves}.png`.
