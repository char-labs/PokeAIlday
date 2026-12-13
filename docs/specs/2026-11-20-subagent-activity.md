# Change spec: 서브에이전트 작업의 펫 반응과 토큰 보상

Status: Implemented
Owner: char-yb
Approval: 2026-11-20 사용자 결정 — 평일 17:45 자동화(`claude -p`)가 백그라운드 서브에이전트를 쓰는 동안 펫이 멈췄다. "서브에이전트가 일하는 것도 토큰 보상 받게 해줘", "Claude Desktop과 GPT 앱도 인식 반응해야 해".
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

백그라운드 Agent 호출은 바로 반환돼 메인 턴이 끝난다. 서브에이전트는 자기 기록(사이드체인)에서 일하고, 결과는 `turnOrigin: peer`, `isMeta`, `origin.handback: true`인 새 턴으로 메인에 돌아온다. 이전 판정은 둘 다 무시해서, [도구 대기 변경](2026-11-17-agent-activity-tool-wait.md)이 가정한 "서브에이전트 작업 중에도 춤 유지"가 깨졌다.

- Claude 서브에이전트 기록(`isSidechain`)과 결과 인계 턴(`origin.handback`)을 사용자 프롬프트 턴과 같이 판정한다. 춤추고, 그 턴의 사용량을 XP로 적립한다.
- 결과 인계가 아닌 다른 세션의 `peer` 메시지는 지금처럼 작업으로 치지 않는다. (2026-12-13 [사용자 결정](2026-12-13-scheduled-turn-activity.md)으로 바뀌어 지금은 작업으로 친다.)
- Codex(CLI·ChatGPT 앱) 서브에이전트는 자기 rollout에 턴과 사용량을 남겨 이미 같은 규칙으로 감지·적립된다. 부모 턴 복사본에는 사용량 줄이 없어 중복 적립되지 않는다. 회귀 테스트로 고정한다.
- Claude Desktop의 Claude Code와 로컬 Claude Work는 같은 형식의 기록을 같은 판정으로 읽는다.

Non-goals: 60초·11분 규칙 변경, 춤 애니메이션 변경, Claude Chat 감지(로컬 턴 기록 없음).

## Constraints and open decisions

- 서브에이전트는 끝을 기록하지 않는다. 마지막 기록 뒤 최대 60초 더 움직일 수 있다.
- 2026-11-20 자동화 기록 재현: 수정 전 6,801 토큰, 수정 후 13,958 토큰(서브에이전트 4,839 + 결과 인계 턴 2,318 추가).

## Evidence and completion

- Targeted checks: `AgentActivitySubagentTests`(Claude 백그라운드 서브에이전트 춤·적립 / 조용해진 서브에이전트 되살림 / 결과 인계 턴 춤·적립 / 다른 peer 메시지 무시 / Codex 서브에이전트 rollout 춤·적립). 수정 전 Claude 테스트 3개 실패. TokenUsageTracking 전체 38개 통과(2026-11-20).
- Skipped: 실제 앱 화면 확인, Claude Desktop·Claude Work의 서브에이전트 실제 기록(로컬에 표본 없음).
