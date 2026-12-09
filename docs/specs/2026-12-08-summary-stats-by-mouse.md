# Change spec: 요약의 능력 페이지를 마우스로 열기

Status: Verified (2026-12-08 화면 테스트, 2026-12-09 배포본 확인)
Owner: char-yb
Approval: 2026-12-08 사용자 요청. "첫번째 화면에서 두번째 화면으로 이동하는거 마우스로도 되게 해줘. 마우스만 써서 저 화면 어케 보나 겁나 헤맸어." 진입점은 사용자 제안대로 "첫번째 화면에서 선택된 포켓몬 한번 더 클릭"이다.
Current contract: [로컬 모험: 요약·학습 화면](../domain/local-single-player.md#요약학습-화면과-펫-크기)

## Change and acceptance

요약의 능력 페이지는 원작의 위 화면이라 터치 버튼이 없다. 그래서 ←/→ 키로만 열 수 있었고, 마우스만 쓰면 들어갈 길이 없었다. 능력 페이지에서 돌아가는 길(머리 띠의 ◀ ▶)은 이미 마우스로 된다.

1. 포켓몬 정보·싸울 기술 페이지의 파티 6칸에서 지금 보고 있는(빨간 테두리) 포켓몬을 한 번 더 누르면 능력 페이지로 바뀐다.
2. 다른 포켓몬을 누르면 지금처럼 그 포켓몬의 요약으로 바뀐다.
3. 키보드 조작(←/→, ↑/↓)은 그대로다.

## Constraints and open decisions

- 원작에 없는 앱의 선택이다. 원작은 위 화면을 터치로 열지 않는다.
- 버튼 줄의 버튼 커서는 능력 페이지로 바뀔 때 풀린다(←/→로 넘길 때와 같다).

## Evidence and completion

- Targeted checks and acceptance evidence: `PetPresentationTests/PartySummaryMouseTests` — 정보·기술 페이지에서 선택된 포켓몬 칸을 마우스로 누르면 화면이 능력 페이지로 직접 그린 화면과 픽셀이 같고 포켓몬은 바뀌지 않음, 다른 칸을 누르면 그 포켓몬으로 바뀜. 수정 전에는 첫 테스트가 두 페이지 모두 실패했다. `PartySummaryKeyboardTests` 통과.
- Verification scope/date and skipped checks: 2026-12-08 오프스크린 창에 보낸 마우스 이벤트로 확인했다. 2026-12-09 배포한 v0.3.9 앱(격리 홈)에서 정보·기술 페이지 모두 보고 있는 포켓몬을 다시 눌러 능력 페이지가 열리고, 다른 포켓몬을 누르면 그 요약으로 바뀌는 것을 봤다([설치·업데이트 QA](../qa/2026-11-23-macos-install-upgrade.md#039-배포본-추가-확인2026-12-09)).
- Current contracts/tests/ADR/QA updated: [로컬 모험: 요약·학습 화면](../domain/local-single-player.md#요약학습-화면과-펫-크기).
- Unresolved follow-ups: 없음.
