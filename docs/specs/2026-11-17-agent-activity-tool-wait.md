# Change spec: 긴 도구 실행 중 펫 활동 유지

Status: Implemented
Owner: char-yb
Approval: 2026-11-17 사용자 결정 — Claude Code가 오래 걸리는 도구(빌드·테스트 Bash 등)를 실행하는 동안 펫이 멈추는 문제. 선택지 중 "도구 실행 중엔 유지(최대 11분)"를 골랐다.
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

Claude Code는 도구 실행이 끝날 때까지 대화 기록에 아무것도 쓰지 않는다. 그래서 60초가 넘는 도구 실행 중에는 펫이 멈췄다. 실제 기록에서는 Bash 실행 중에 219초 동안 기록이 비어 있었다. 도구가 끝난 뒤에도 마지막 관측이 60초보다 오래돼 그 턴이 다시 활동으로 잡히지 않았고, 턴이 끝날 때까지 춤과 XP 적립이 모두 멈췄다.

- 확인된 Claude 턴이 호출한 도구(`tool_use`)의 결과(`tool_result`)가 아직 없으면, 호출 시각부터 최대 11분까지 춤을 유지한다. 11분은 Bash 최대 timeout 10분에 여유를 더한 값이다.
- 도구 결과가 오면 그 시각을 턴의 새 관측으로 친다. 그 뒤 사용량은 원래대로 그 턴의 XP에 포함한다.
- 결과가 11분 안에 오지 않거나, 턴이 완료·취소·API 오류로 끝나거나, 새 프롬프트가 오면 대기 중인 도구를 지운다. 그 뒤로는 기존 60초 규칙을 따른다.
- 서브에이전트(사이드체인) 기록은 지금처럼 무시한다. 메인 턴의 Agent 도구 호출이 대기 중인 도구 호출로 남아 있으므로 서브에이전트 작업 중에도 춤은 유지된다. (2026-11-20 정정: 백그라운드 Agent 호출은 바로 반환돼 이 가정이 깨졌다. [서브에이전트 변경](2026-11-20-subagent-activity.md)에서 사이드체인 기록과 결과 인계 턴을 작업으로 판정하도록 고쳤다.)

Non-goals: Codex 기록 판정 변경, 60초 기본 규칙 변경, 춤 애니메이션 변경.

## Constraints and open decisions

- 권한 승인 대기도 결과가 없는 도구 호출이라 최대 11분 동안 춤을 유지한다. 사용자가 이 단점을 알고 선택했다. 질문·계획 승인 호출은 [후속 변경](2026-11-17-agent-activity-user-wait.md)에서 제외했다. 권한 승인 대기도 [상태 파일 변경](2026-11-17-agent-activity-permission-wait.md)에서 제외했다.
- XP는 도구 대기 시간 자체로 생기지 않는다. 도구 결과 뒤 실제 사용량만 그 턴에 적립한다.
- 활동 판정을 위해 최근 11분 안에 바뀐 기록 파일을 확인한다(이전에는 60초). 바뀌지 않은 파일은 캐시된 상태를 그대로 쓴다. 로그 본문을 저장하거나 업로드하지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentActivityToolWaitTests`(긴 도구 실행 중 활동 유지와 결과 뒤 적립 / 결과가 오지 않으면 11분 뒤 정지 / 결과가 온 도구는 60초 규칙으로 복귀). 수정 전에는 처음 두 테스트가 실패했다. TokenUsageTracking 전체 24개 통과(2026-11-17).
- Verification scope/date and skipped checks: 2026-11-17 단위 테스트만 실행했다. 실제 앱에서 긴 빌드를 돌리며 춤이 이어지는지는 아직 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)
- Unresolved follow-ups and their active destination: 실제 앱 확인.
