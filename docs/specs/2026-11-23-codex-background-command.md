# Change spec: Codex 백그라운드 명령 실행 중 펫 활동 유지

Status: Implemented
Owner: char-yb
Approval: 2026-11-23 사용자 결정 — Warp의 Codex 세션이 `make macos-test`를 백그라운드로 돌리는 동안 펫이 멈췄다. 두 선택지 중 "열린 턴이 띄운 프로세스가 살아 있는지 확인"을 골랐다("진행해봐"). 같은 날 남은 한계를 없애도록 명령 단위 판정과 "명령이 살아 있는 동안 상한 없음"을 골랐다.
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

Codex는 명령을 백그라운드로 띄우면 도구 호출이 바로 반환되고, 명령이 끝날 때까지 rollout에 아무것도 쓰지 않을 수 있다. 실제 기록에서는 10:57:42 턴 시작, 10:59:22 마지막 기록 뒤 12.9분 동안 기록이 없었다. 그동안 Codex app-server가 띄운 `make macos-test`가 빌드 중이었다. 60초 규칙 때문에 펫은 쉬었다.

Codex는 이 명령을 기록에 남긴다. 호출 결과에 아직 실행 중인 exec 세션 번호(`session_id`, 종료 코드 없음)가 나오고, 끝나면 `item_completed`의 `CommandExecution`(같은 `process_id`)이나 종료 코드가 붙은 결과가 나온다.

- 완료·취소되지 않은 확인된 Codex 턴에서, 기록상 실행 중인 명령이 있고 그 명령의 프로세스가 살아 있으면 춤을 유지한다. 프로세스는 실행 중인 `codex` 프로세스의 직계 자식 중 그 명령을 띄운 호출 시작부터 결과 사이(±1초)에 시작된 것으로 찾는다.
- 명령이 살아 있는 동안에는 시간 상한이 없다(2026-11-23 사용자 결정: 12.9분 빌드가 11분 상한에 걸렸다). 기록이 그 사이 조용해도 그 rollout은 계속 확인한다.
- Codex가 명령 종료를 기록하거나, 프로세스가 사라지거나, 턴이 완료·취소되거나, 사용자 답 대기(`request_user_input`) 중이면 기존 규칙을 따른다.
- 기록상 실행 중인 명령이 없는 턴은 새 자식 프로세스(MCP 서버, 다른 세션의 명령 등)가 있어도 춤추지 않는다. 명령마다 rollout과 시작 시각으로 대조하므로 한 app-server가 여러 세션을 돌려도 다른 세션의 명령으로 춤추지 않는다.
- 코드 모드(JSON 결과)와 일반 exec 호출(`Process running with session ID N` 텍스트) 둘 다 읽는다.

Non-goals: Claude 판정 변경, 토큰 적립 규칙 변경(명령 실행 시간 자체로는 XP가 생기지 않는다).

## Constraints and open decisions

- 개인정보: 프로세스 목록에서 부모 pid, 실행 파일 이름(`codex`), 시작 시각만 읽는다. 명령줄·환경 변수·출력은 읽거나 저장하지 않는다. rollout에서는 exec 세션 번호와 종료 여부만 쓴다.
- 비용: 프로세스 목록은 실행 중인 명령이 있는 Codex 턴이 60초 넘게 조용할 때만, 한 번의 폴링에 한 번 읽는다.
- 다음 턴까지 이어지는 명령(2026-11-23 보완): 턴이 끝나도 실행 중인 명령은 계속 추적한다. 열린 턴이 없으면 쉬고, 다음 턴이 시작되면 그 턴의 신호가 된다. 프로세스가 사라진 명령은 추적에서 지운다.
- 앱 실행 전에 시작된 명령(2026-11-23 보완): 첫 폴더 확인에서 최근 24시간 안에 바뀐 rollout의 끝부분을 읽어, 실행 전 시작돼 아직 열린 턴과 그 턴의 실행 중인 명령을 잡는다. 그 턴은 춤만 추고 적립하지 않는다. 턴 시작이 읽는 끝부분보다 앞에 있으면 잡지 못한다.
- 세션별 정확 식별 검토(2026-11-23): Codex는 명령 환경에 `CODEX_THREAD_ID`(rollout 파일 이름의 thread id)를 넣지만, macOS 27.2는 같은 사용자에게도 다른 프로세스의 환경 변수를 보여 주지 않았다(직접 띄운 자식도 0개). 명령 출력은 터미널(pty)이라 Claude처럼 파일로 가를 수도 없다. 그래서 적용하지 않았다.
- 앱 실행 전 명령: 첫 확인에서만 찾은 rollout은 끝에서 최대 32MB까지, 한 번에 2MB씩 따라잡아 읽는다(Claude와 같은 2026-11-23 보완).
- 남은 한계: Codex app-server 하나가 모든 세션을 돌려 세션별 부모 프로세스를 가를 수 없다. 같은 호출 구간(보통 1~2초)에 다른 자식 프로세스(다른 세션의 명령 포함)가 함께 시작됐다면, 명령이 끝났는데 Codex가 기록하지 않은 동안 그 프로세스로 춤이 이어질 수 있다. 끝나지 않는 명령(개발 서버 등)을 띄운 턴이 끝나지 않으면 계속 춤춘다(상한 없음 결정에 따름). → 2026-11-27 [서버 명령 제외](2026-11-27-service-commands-not-work.md)로 바뀜.
- 명령 승인 대기 중에는 명령이 아직 실행되지 않았으므로 이 신호로 춤추지 않는다.
- 2026-11-23 첫 구현(턴 시작 뒤 시작된 아무 자식이나 최대 11분)은 같은 날 이 명령 단위 판정으로 대체했다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentActivityCodexCommandTests` 9개(명령이 살아 있으면 30분 뒤에도 활동하고 프로세스가 끝나면 정지 / `CommandExecution` 완료 기록·종료 코드 결과로 정지 / 일반 exec 텍스트 / 호출 구간 밖 프로세스 무시 / 실행 중 명령 없는 턴은 새 프로세스 무시 / 완료된 턴·사용자 답 대기에서 정지 / 실제 셸이 띄운 명령을 실제 프로세스 목록으로 판정하고 종료 뒤 정지 — macOS가 복사본 실행을 막으면 건너뜀; 실행 중인 실제 Codex 세션이 끼어들지 않도록 부모 이름은 고유하게 쓴다). 판정 조건을 끄면 8개(명령 없는 턴 테스트 제외)가 실패한다. `make ui-check`(TokenUsageTracking 전체 52개) 3회 연속 통과(2026-11-23).
- Verification scope/date and skipped checks: 2026-11-23 단위·실제 프로세스 테스트. 실제 앱에서 Codex 긴 빌드 중 춤이 이어지는지는 아직 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)
- 보완 근거(2026-11-23): `aCommandStillRunningIntoTheNextTurnKeepsThatTurnDancing`, `aCommandStartedBeforeLaunchDancesWithoutEarning`, `aTurnFinishedBeforeLaunchLeavesNoCommandBehind`. 턴 종료 때 명령을 지우거나, 첫 확인의 24시간 범위나 실행 전 턴 추적을 빼면 해당 테스트가 실패한다.
- Unresolved follow-ups and their active destination: 실제 앱 확인.
