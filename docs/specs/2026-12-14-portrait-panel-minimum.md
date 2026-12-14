# Change spec: 세로 모니터에서 게임 패널을 더 작게

Status: Implemented
Owner: 사용자
Approval: 2026-12-14 사용자 요청("버티컬 모니터나 좌우 간격이 좁은 해상도가 인식되면 줄여줄 수 있도록 해줘")
Current contract: [macOS 조작](../guides/macos-controls.md)
Related plan: 없음

## Change and acceptance

패널 최소 크기는 "사용 가능한 높이의 20%"였다. 1440×2560 세로 모니터(사용 가능 높이 약 2,535pt)에서는 메뉴 패널이 624×507pt보다 작아지지 않았다.

1. 최소 높이를 사용 가능한 영역의 **짧은 변**의 20%로 정한다. 세로 모니터는 너비, 가로 모니터는 높이가 기준이다.
2. 1440pt 너비 세로 모니터에서 메뉴 패널 최소 높이는 288pt(355×288pt)다.
3. 가로 모니터의 한도(최소·최대)는 바뀌지 않는다.

바꾸지 않는 것: 확대 범위(0.8~2.4배), 최대 90% 한도, 기본 크기, 메뉴·배틀이 같은 확대 비율을 함께 쓰는 것.

## Constraints and open decisions

- 배틀 패널도 같은 규칙을 따른다. 1440pt 너비 세로 모니터에서 배틀 패널의 최솟값은 기본 하한 0.8배로 내려간다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PetDisplayPreferencesTests.panelZoomLimitsFollowTheScreenSize`에 세로 화면(1440×2535) 경우를 더했고, 수정 전에는 실패하고 수정 후에는 통과했다. `PetDisplayPreferencesTests`와 `HGSSGameShellMetricsTests`는 모두 통과했다.
- Verification scope/date and skipped checks: 2026-12-14 단위 테스트만 돌렸다. 실제 세로 모니터에서 패널 크기를 조절해 보지는 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/guides/macos-controls.md` 패널 크기 조절
- Unresolved follow-ups and their active destination: 세로 모니터 실기 확인
