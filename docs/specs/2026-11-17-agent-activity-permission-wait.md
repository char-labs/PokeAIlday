# Change spec: 권한 승인 대기 중 펫 정지

Status: Implemented
Owner: char-yb
Approval: 2026-11-17 사용자 요청 — 권한 승인 대기 중에도 춤을 멈춘다. [질문 대기 정지](2026-11-17-agent-activity-user-wait.md)의 후속.
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

대화 기록에서는 권한 승인 대기와 실행 중인 도구를 구분할 수 없다. 대신 Claude Code가 프로세스마다 쓰는 상태 파일 `~/.claude/sessions/<pid>.json`을 본다. 사용자 입력에 막혀 있으면 `status`가 `waiting`이고 `waitingFor`에 이유(`approve Bash`, `input needed`, `dialog open` 등)가 들어간다(Claude Code 2.1.319 바이너리에서 확인).

- 상태 파일의 `status`가 `waiting`인 세션(`sessionId` = 기록 파일 이름)은 작업 중으로 치지 않는다. 승인해서 상태가 바뀌면 기존 규칙(도구 대기 최대 11분, 60초 침묵)으로 바로 돌아간다.
- 다른 세션이 작업 중이면 계속 춤춘다.
- 상태 파일의 `pid`가 살아 있지 않으면 무시한다(비정상 종료로 남은 파일이 이어받은 세션을 막지 않게).
- Orca는 프로필마다 Claude 설정 폴더를 따로 쓴다. 기록 폴더(`projects`)는 `~/.claude/projects`로 링크하지만 상태 파일은 `~/Library/Application Support/orca/claude-profiles/<프로필>/home/sessions`에 쓰므로 이 폴더들도 읽는다(2026-11-29 추가, `AgentActivityToolWaitTests.aPermissionPromptInAnOrcaProfileStopsTheDance`).
- XP 적립 규칙은 바뀌지 않는다.

Non-goals: Codex 승인 대기(Codex에는 도구 대기 유지 규칙이 없어 기록이 60초 조용하면 이미 정지한다).

## Constraints and open decisions

- 상태 파일은 Claude Code 내부 형식이라 버전에 따라 바뀔 수 있다. 파일이나 필드가 없으면 이전 동작(최대 11분 유지)으로 돌아갈 뿐 다른 판정에는 영향이 없다.
- 읽는 값은 `pid`·`sessionId`·`status`뿐이고 저장하거나 업로드하지 않는다.
- 데스크톱 앱 세션이 같은 상태 파일을 쓰는지는 확인하지 못했다(이 기기의 상태 파일은 모두 CLI).

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentActivityToolWaitTests.aPermissionPromptStopsTheDanceUntilItIsApproved`(대기 중 정지 / 다른 세션 작업 시 유지 / 승인 뒤 재개 / 죽은 프로세스의 파일 무시). TokenUsageTracking 28개 통과(2026-11-17).
- Verification scope/date and skipped checks: 2026-11-17 단위 테스트만 실행했다. 실제 권한 프롬프트에서 상태 파일이 `waiting`으로 바뀌는지와 앱 동작은 아직 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)
- Unresolved follow-ups and their active destination: 실제 앱 확인, 데스크톱 앱 세션 확인.
