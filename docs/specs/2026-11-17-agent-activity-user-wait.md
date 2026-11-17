# Change spec: 사용자에게 질문하는 동안 펫 정지

Status: Implemented
Owner: char-yb
Approval: 2026-11-17 사용자 요청 — Claude나 GPT가 세션 중 질문하고 답을 기다리는 동안에도 펫이 춤춘다. 질문 중인 세션 외에 작업 중인 세션이 없으면 춤을 막는다. CLI와 데스크톱 앱 모두 해당.
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

원인: [긴 도구 실행 유지](2026-11-17-agent-activity-tool-wait.md)가 결과 없는 도구 호출을 최대 11분 동안 작업으로 쳤는데, Claude Code의 질문(`AskUserQuestion`)과 계획 승인(`ExitPlanMode`)도 답이 올 때까지 결과가 없는 도구 호출이다. 실제 기록에서 질문 호출 뒤 답까지 기록이 비어 있음을 확인했다.

- Claude 턴이 `AskUserQuestion`·`ExitPlanMode`를 호출하면 그 세션은 답이 올 때까지 작업 중이 아니다(60초 여유 없이 바로 정지).
- Codex 턴이 `request_user_input`을 호출하면 같은 규칙을 적용한다.
- 답(도구 결과)이 오면 그 시각을 턴의 새 관측으로 치고 춤과 XP 적립을 이어 간다.
- 다른 세션이 작업 중이면(또는 같은 턴에 결과를 기다리는 일반 도구가 있으면) 계속 춤춘다.
- CLI와 데스크톱 앱은 같은 기록 폴더(`~/.claude/projects`, Codex sessions)에 쓰므로 같은 판정을 받는다.

Non-goals: 권한 승인 대기 판정([후속 변경](2026-11-17-agent-activity-permission-wait.md)에서 상태 파일로 처리), 턴을 끝내며 글로 묻는 질문(이미 턴 완료로 정지).

## Constraints and open decisions

- 답이 11분 넘게 오지 않으면 대기 상태를 잊는다. 그 뒤의 답은 새 관측으로 잡히지 않을 수 있다(기존 11분 한도와 같은 제약).
- Codex `request_user_input` 행은 이 기기 기록에 실제 사례가 없어, 같은 기록의 다른 `function_call`/`function_call_output` 행 형태를 근거로 구현했다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentActivityToolWaitTests`에 질문 중 정지와 답 뒤 재개·적립(Claude), 다른 세션 작업 중 유지, Codex 질문 중 정지와 재개 3건 추가. TokenUsageTracking 27개 통과(2026-11-17).
- Verification scope/date and skipped checks: 2026-11-17 단위 테스트만 실행했다. 실제 앱에서 질문 중 정지는 아직 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)
- Unresolved follow-ups and their active destination: 실제 앱 확인, Codex 실제 질문 기록 확인.
