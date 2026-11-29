# Change spec: Claude 백그라운드 명령과 알림 턴의 펫 활동

Status: Implemented
Owner: char-yb
Approval: 2026-11-23 사용자 결정 — [Codex 백그라운드 명령 변경](2026-11-23-codex-background-command.md)이 Claude에도 적용되는지 확인한 뒤 "1,2번 진행"(알림 턴을 작업으로 치기, 백그라운드 명령이 도는 동안 춤). 같은 날 남은 한계 중 "명령 정확 식별", "앱 실행 전 명령 더 깊이 읽기", "Claude Work는 기록만으로 판정"을 골랐다.
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

Claude Code는 백그라운드 Bash(`run_in_background`)를 띄우면 바로 반환하고 턴을 끝낸다. 명령이 끝나면 알림 턴(`turnOrigin: task_notification`, `promptSource: system`)을 시작해 이어서 일한다. 실제 기록에서 00:45:29에 턴이 끝나고 11분 뒤 알림이 왔다. 그동안 펫은 쉬었고, 알림 턴은 사용자 턴으로 치지 않아 춤도 토큰 적립도 없었다.

1. 알림 턴은 프롬프트처럼 확인된 작업으로 친다. 춤추고 그 턴의 사용량을 적립한다. 다른 시스템 시작 턴(`system` 등)은 지금처럼 치지 않는다.
2. 백그라운드 Bash가 실행 중이면 턴이 끝났어도 춤춘다. 결과의 `toolUseResult.backgroundTaskId`로 명령을 잡고, 같은 `<task-id>`의 알림이 오면 끝난 것으로 본다. 명령 프로세스는 그 호출부터 결과 사이(±1초)에 시작된 자식 프로세스로 찾고, 사라지면 쉰다. 부모는 상태 파일(`~/.claude/sessions/<pid>.json`)이 가리키는 그 세션의 Claude 프로세스이고, 상태 파일이 없을 때만 이름이 `claude`인 아무 프로세스다. 시간 상한은 없다(Codex 변경과 같은 결정).
3. 사용자 답 대기(AskUserQuestion, ExitPlanMode)와 권한 대기(상태 파일 `waiting`) 중에는 명령이 돌아도 쉰다.

Non-goals: 포그라운드 도구 11분 규칙 변경, 백그라운드 명령 실행 시간 자체에 대한 XP.

## Constraints and open decisions

- Codex 규칙과의 차이: Codex는 열린 턴이 있을 때만 명령으로 춤추고, Claude는 턴이 끝나도 알림이 올 때까지 춤춘다. 두 도구가 백그라운드 명령을 다루는 방식이 달라서다(Codex는 턴 안에서 결과를 확인하고, Claude는 턴을 끝내고 알림을 받는다).
- 이전 동작과의 충돌: 2026-11-11 첫 구현 테스트(`claudePromptCreditsWorkAndLateUsageWithoutRestartingDance`)가 알림 턴을 확인되지 않은 턴의 예로 썼다. 문서화된 근거는 없었고, 이번 결정으로 그 예를 `system` 턴으로 바꿨다.
- 개인정보: 프로세스 목록에서 부모 pid, 실행 파일 이름(`claude`), 시작 시각을 읽는다. 명령 후보(그 세션 Claude 프로세스의 자식 중 호출 구간에 시작된 것)에 한해 열린 파일 경로를 읽어, 결과에 적힌 그 명령의 출력 파일(`tasks/<id>.output`)과 같은지만 비교하고 버린다. 기록에서는 백그라운드 작업 id, 출력 파일 경로, 알림의 `<task-id>`만 쓴다.
- 세션별 부모(2026-11-23 보완): 상태 파일로 세션과 Claude 프로세스를 짝지어, 다른 Claude 세션의 명령으로는 춤추지 않는다.
- 앱 실행 전에 띄운 명령(2026-11-23 보완): 첫 폴더 확인에서 상태 파일에 살아 있는 세션의 기록을 수정 시각과 상관없이 읽는다. 실행 전 행은 명령 추적에만 쓰고 적립하지 않는다. 기록 끝부분(2MB)보다 앞에서 띄운 명령은 잡지 못한다.
- Claude Desktop Code: 내장 CLI(`Application Support/Claude/claude-code/<버전>/claude`)도 이름이 `claude`라 같은 규칙이 적용될 것으로 보이지만, 실행 중인 Desktop 세션이 없어 확인하지 않았다. Claude Work는 VM(`claude-code-vm`) 안에서 명령을 돌려 Mac의 프로세스 목록에 보이지 않으므로 2번이 적용되지 않는다(1번은 적용된다).
- 명령 정확 식별(2026-11-23 보완): 백그라운드 명령의 셸은 출력 파일을 표준 출력으로 연다. 후보가 그 파일을 열고 있지 않으면 명령이 아니다. 열린 파일을 읽을 수 없으면 시작 시각 판정을 따른다. 커널은 `/private/tmp/…`로, Foundation은 `/tmp/…`로 쓰므로 `/private`를 떼고 비교한다.
- 앱 실행 전 명령 더 깊이 읽기(2026-11-23 보완): 첫 확인에서만 찾은 기록(앱 실행 전에 마지막으로 쓰인 살아 있는 세션)은 끝에서 최대 32MB까지 읽는다. 한 번에 2MB씩, 다 읽을 때까지 매 확인 이어서 읽는다.
- Claude Work(2026-11-23 보완): VM 안 프로세스를 볼 수 없으므로, 기록상 실행 중인 백그라운드 명령은 알림이 오거나 호출 결과 뒤 11분이 지날 때까지 춤춘다. 그 사이 명령이 끝나도 알림이 없으면 최대 11분 춤출 수 있다.
- 남은 한계: 출력 파일을 열 수 없는 환경에서는 같은 세션의 같은 호출 구간(1~2초)에 다른 자식이 함께 시작되면 알림 전까지 그 프로세스로 춤이 이어질 수 있다. 32MB보다 앞에서 띄운 명령은 잡지 못한다. 끝나지 않는 명령(개발 서버 등)은 프로세스가 살아 있는 동안 계속 춤춘다(상한 없음 결정에 따름). → 2026-11-27 [서버 명령 제외](2026-11-27-service-commands-not-work.md)로 바뀜.

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentActivityClaudeBackgroundTests` 5개(턴이 끝난 뒤 30분에도 활동하고 프로세스가 사라지면 정지 / 알림 턴이 명령을 끝내고 춤추며 사용량 300 적립 / 호출 구간 밖 프로세스 무시 / 포그라운드 호출은 명령 아님 / 실제 셸이 띄운 명령을 실제 프로세스 목록으로 판정하고 종료 뒤 정지 — macOS가 복사본 실행을 막으면 건너뜀). 실제 프로세스 테스트는 이 Mac에서 돌고 있는 Claude 세션의 자식이 끼어들어 한 번 실패했다. 그래서 부모 이름을 고유하게 바꿨고, 기본 이름 `claude`로의 연결은 코드 한 줄로만 확인했다. 명령 판정을 끄면 4개, 알림 턴 판정을 끄면 알림 테스트가 실패한다. `make ui-check`(TokenUsageTracking 전체 52개) 3회 연속 통과(2026-11-23).
- Verification scope/date and skipped checks: 2026-11-23 단위·실제 프로세스 테스트. 실제 앱에서 Claude 백그라운드 빌드 중 춤을 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)
- 보완 근거(2026-11-23): `onlyTheSessionsOwnClaudeProcessCountsWhenItIsKnown`, `aLiveSessionsCommandStartedBeforeLaunchDancesWithoutEarning`. 세션 pid 대조, 살아 있는 세션 기록 찾기, 실행 전 행의 명령 추적을 각각 빼면 해당 테스트가 실패한다. TokenUsageTracking 전체 57개 통과.
- 보완 근거(2026-11-23 2차): `aProcessThatDoesNotHoldTheTaskOutputIsNotTheCommand`, `theOpenFileCheckSeesARealProcessOutput`(실제 프로세스), `aClaudeWorkCommandDancesUntilItsNotificationForElevenMinutesAtMost`, `aLiveSessionIsReadDeeperThanTheUsualTailForACommandStartedBeforeLaunch`. 출력 파일 대조, `/private` 정규화, Work 판정, 깊이 읽기, 따라잡는 기록 유지를 각각 빼면 해당 테스트가 실패한다. 이 세션의 실제 기록(5.8MB)·상태 파일·프로세스로 백그라운드 `sleep`을 띄워 세 번째 확인에서 춤으로, 끈 뒤 쉼으로 판정되는 것을 확인했다. TokenUsageTracking 전체 61개 통과.
- 보완 근거(2026-11-29): Claude Code 2.1.332는 포그라운드 Bash가 시간 제한(`timeout`)이나 서브에이전트 180초 상한을 넘기면 백그라운드로 옮긴다("Command was moved to the background (ID: …)"). 이 호출에는 `run_in_background`가 없어 명령으로 잡히지 않았다. 서브에이전트가 긴 `xcodebuild test`를 이렇게 넘기고 알림을 기다리는 동안 펫이 쉬었다. 2번의 기준대로 결과의 `backgroundTaskId`가 있는 Bash 호출은 모두 명령으로 잡는다. 실제 기록에서 이 id를 돌려준 도구는 Bash뿐이었다(93건). 옮겨진 명령의 셸도 출력 파일을 연 채 그 호출 시각에 `claude`의 자식으로 시작됐다(lsof 확인). `aCommandMovedToTheBackgroundKeepsThePetDancing`(실제 두 결과 문구)이 수정 전 실패하고 수정 뒤 통과한다. `aForegroundCallStartsNoBackgroundCommand`는 실제 포그라운드 결과처럼 `backgroundTaskId`가 없는 형태로 픽스처를 바로잡았다. TokenUsageTracking 전체 74개 통과.
- Unresolved follow-ups and their active destination: 실제 앱 확인, Claude Desktop Code 세션에서 2번 확인.
