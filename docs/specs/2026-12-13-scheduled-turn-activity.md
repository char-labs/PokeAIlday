# Change spec: 예약 실행·다른 세션 메시지로 시작한 Claude 턴의 펫 활동

Status: Implemented
Owner: char-yb
Approval: 2026-12-13 사용자 결정 — 다른 작업트리 세션이 일하는데 설치판 펫이 움직이지 않는 원인을 확인한 뒤 "춤추고 토큰도 적립"을 골랐다. 같은 날 다른 세션이 보낸 메시지로 시작한 `peer` 턴도 "똑같이 춤추고 적립"하라고 했다. 이 결정은 [서브에이전트 명세](2026-11-20-subagent-activity.md)의 "결과 인계가 아닌 `peer` 메시지는 작업으로 치지 않는다"를 바꾼다(그 명세에 이유는 적혀 있지 않았다).
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

Claude Code의 `/loop`·예약 깨우기는 정한 때가 되면 저장한 프롬프트로 새 턴을 시작한다. 이 턴의 첫 줄은 `turnOrigin: scheduled`, `promptSource: system`, `isMeta: true`다. 앱은 사람이 입력한 프롬프트, 백그라운드 작업 알림, 서브에이전트 인계로 시작한 턴만 작업으로 쳐서, 2026-12-13 실제 기록(Claude Code 2.1.337)에서 예약 턴이 14분 넘게 도구를 쓰는 동안 펫이 쉬었다.

1. 예약 실행으로 시작한 턴과 다른 세션이 보낸 메시지로 시작한 턴(`turnOrigin: peer`, `promptSource: system`, `isMeta: true`)은 백그라운드 작업 알림 턴처럼 확인된 작업으로 친다. 춤추고 그 턴의 사용량을 적립한다.
2. 턴이 끝나면(`end_turn`, `turn_duration`) 지금처럼 쉰다. 앱 실행 전에 시작한 이런 턴은 지금처럼 춤추되 적립하지 않는다.

바꾸지 않는 것: 그 밖의 시스템 시작 턴, Codex 규칙, 사용자 답·권한 대기.

## Constraints and open decisions

- 예약 턴의 `turnOrigin: scheduled`는 턴의 첫 줄에만 붙는다. 사용자 기록 전체에서 8줄이었고 모두 턴 시작 줄이었다(`isMeta: true` 프롬프트 7줄, 대화 압축 뒤 이어 가는 줄 1줄).
- `peer` 줄은 사용자 기록 전체에서 53줄이었고 모두 `promptId`가 있는 턴 시작 줄이었다. 36줄은 앞 턴이 끝난 뒤, 17줄은 진행 중인 턴 가운데 들어왔다. 가운데 들어온 메시지는 작업 중에 미리 입력해 둔 사람 프롬프트와 같이 새 턴 시작으로 친다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentActivityClaudeBackgroundTests.aSystemStartedTurnDancesAndEarnsLikeAPrompt`(예약·`peer` 두 경우), `AgentActivitySubagentTests.aPeerMessageThatIsNotAHandBackIsWork`(이전 결정을 지키던 테스트를 새 결정으로 바꿈).
- Verification scope/date and skipped checks: 2026-12-13 `TokenUsageTracking` 85개 통과. 새 테스트는 각 수정 전 실패했다(춤도 적립도 없음). 같은 날 실제 기록(다른 작업트리의 예약 턴, Claude Code 2.1.337)을 앱과 같은 설정의 리더로 읽으면 수정 전에는 20초 넘게 내내 쉼, 수정 후에는 첫 확인 뒤 계속 작업 중이었다. 설치판 앱에서 펫이 춤추는 것은 보지 않았다(다음 빌드).
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/domain/progression.md` 확인된 작업과 펫 반응.
- Unresolved follow-ups and their active destination: 없음.
