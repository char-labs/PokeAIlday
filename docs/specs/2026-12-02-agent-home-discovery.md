# Change spec: 실행 중인 Claude·Codex의 기록 폴더를 찾아 추적한다

Status: Implemented; 실제 앱 확인(실제 alias Codex·Orca Codex·Orca Claude·cmux alias·재시작 뒤 기억한 폴더) 완료, Orca 관리 Codex 계정(기록 공유 켬·끔)·hardlink·별도 Claude 설정 권한 대기 포함
Owner: 사용자
Approval: 2026-12-02 사용자 요청 — "코덱스 alias, Orca 추적이 안되는 현상" 제보 확인과 수정, Warp·tmux·cmux 등 다른 터미널 점검. 실행 중인 `claude`·`codex` 프로세스에서 `CODEX_HOME`·`CLAUDE_CONFIG_DIR` 두 변수만 로컬에서 읽는 방식을 승인했다.
Current contract: [macOS 런타임 스캔](../architecture/macos-runtime.md), [작업 반응](../domain/progression.md)

## 원인

- 앱은 고정 경로만 읽었다: Codex `~/.codex/sessions`, Orca `codex-runtime-home/home/sessions`; Claude `~/.claude/projects`, 상태 파일 `~/.claude/sessions`와 Orca `claude-profiles/*/home/sessions`.
- Codex는 `$CODEX_HOME/sessions`, Claude Code는 `$CLAUDE_CONFIG_DIR/projects`에 기록한다. 이 값을 바꾸는 경로는 다음과 같다.
  - alias·셸 함수(`CODEX_HOME=… codex`).
  - Orca 계정별 Codex 홈 `codex-accounts/<id>/home`. 기록 공유가 꺼졌거나 링크에 실패하면 `sessions`가 실제 폴더다.
  - Orca Claude 프로필 `claude-profiles/<id>/home`. `projects` 링크가 없거나 다른 볼륨이면 실제 폴더다.
  - cmux 에이전트 프로필(창마다 `CLAUDE_CONFIG_DIR`·`CODEX_HOME` 지정).
- Warp·tmux·Terminal은 이 값을 바꾸지 않는다. 터미널 종류가 아니라 이 두 변수가 추적 여부를 정한다.
- Orca는 `~/.codex/sessions`의 rollout을 `codex-runtime-home/home/sessions`에 hardlink로 잇는다. 두 폴더를 경로로만 구분해 읽어 같은 기록을 두 번 셀 수 있었다.

## Change and acceptance

- 기본 경로로 만든 리더는 같은 사용자의 실행 중인 `claude`·`codex` 프로세스(npm으로 설치한 `node` 실행 포함)에서 `CODEX_HOME`·`CLAUDE_CONFIG_DIR`만 읽는다. 다른 환경 변수는 읽은 즉시 버리고 저장·전송하지 않는다.
- 3초마다 프로세스를 확인한다. 찾은 폴더의 `sessions`(Codex)·`projects`와 `sessions`(Claude 상태 파일)를 기존 경로와 함께 읽는다. 실제 경로가 같은 폴더는 한 번만 읽는다.
- 찾은 폴더 경로(경로만)를 앱 설정 `agentHomeFolders`에 남겨 다음 실행에도 첫 스캔부터 읽는다. 사라진 폴더는 불러올 때 뺀다. 몇 초 만에 끝나는 실행이 프로세스 확인 사이에 끝나도, 한 번 본 폴더라면 놓치지 않는다.
- 같은 파일(장치·inode가 같은 hardlink·링크)은 한 번만 센다.
- 처음 스캔 뒤에 찾은 폴더의 지난 기록은 새 토큰으로 지급하지 않는다. 그 뒤에 늘어난 기록과 앱 실행 뒤 시작한 턴은 기존 규칙대로 센다.
- 원격(SSH)·WSL에서 실행한 에이전트는 이 Mac에 파일이 없어 추적하지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AgentHomeDiscoveryTests` 6개 — 두 변수만 남기는 해석(npm `node`, 버전 이름 네이티브 Claude, 다른 프로그램·상대 경로 제외), alias Codex 턴으로 춤, Orca 프로필 자체 `projects`와 상태 파일(권한 대기 시 쉼), 나중에 찾은 폴더의 지난 기록은 기준점·이후 증가분만 지급, hardlink 미러 한 번만 계산(스냅샷·확인 토큰), 재시작 뒤 프로세스 없이 기억한 폴더 읽기. 폴더 추가·기준점·중복 제거를 각각 빼면 해당 테스트가 실패하는 것을 확인했다.
- Verification scope/date and skipped checks: 2026-12-02 `TokenUsageTracking` 스킴 전체(83개, 폴더 기억 추가 뒤 84개) 통과. 이 Mac의 실행 중 프로세스로 `AgentHomes.running()`을 돌려 `~/.codex`, Orca `codex-runtime-home/home`, Orca Claude 프로필 홈을 찾았다(약 10ms). 처음 구현은 네이티브 Claude를 놓쳤다(커널 이름이 `2.1.322` 같은 버전). 이 확인으로 고치고 테스트에 넣었다. `make ui-check`의 `PetPresentation` 단계는 다른 작업의 컴파일 오류(`HGSSEncounterFieldScene.tufts`)로 실패했다. 같은 날 다른 세션 작업이 고쳐진 뒤 `make ui-check` 통과(PetPresentation 251개, TokenUsageTracking 83개).
- 실제 앱 확인(2026-12-02, Debug 빌드, 격리 홈, 설치판 세이브 사본): 가짜 에이전트는 `sleep`만 하는 바이너리를 `codex`·`claude` 이름으로 컴파일해 `CODEX_HOME`·`CLAUDE_CONFIG_DIR`을 임시 폴더로 주고 실행했다(복사한 `/bin/sleep`은 macOS가 SIGKILL로 막았다). 이 세션도 같은 Mac에서 작업 중이라 춤으로는 구분할 수 없어, 세이브의 `processedTokens` 증가량으로 판정했다.

  | 항목                                          | 경로                                          | 결과                               |
  | --------------------------------------------- | --------------------------------------------- | ---------------------------------- |
  | 앱 실행 전 지난 기록                          | 별칭 Codex 폴더의 11월 1일 rollout(50억 토큰) | 통과: 30초 동안 464,524,827 그대로 |
  | alias `CODEX_HOME` Codex 턴                   | 별칭 폴더 새 rollout, 열린 턴에 9억 토큰      | 통과: 1,364,524,827(+900,000,000)  |
  | 별도 `CLAUDE_CONFIG_DIR` Claude 턴            | 그 폴더 `projects` 트랜스크립트, 3억 토큰     | 통과: 1,664,524,827(+300,000,000)  |
  | hardlink 한 번만 계산, 프로필 권한 대기 시 쉼 | —                                             | 아래 실제 환경 확인으로 옮김       |

- 실제 환경 확인(2026-12-02, 같은 Debug 앱·격리 홈). 진짜 `codex` 0.173.0·`claude` 2.1.333을 실행했다. 이 Mac에서 다른 세션도 동시에 토큰을 써서, 증가량이 턴 토큰과 정확히 같을 때만 통과로 적었다. Linux 컨테이너(OrbStack)는 macOS 앱인 PokeAIlday·Orca·cmux를 띄울 수 없어 쓰지 않았다.

  | 환경                                            | 실행                                                                                                                                                                                       | 결과                                                                                                                                                |
  | ----------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------- |
  | 실제 zsh alias                                  | `alias codex-work='CODEX_HOME=… codex'` 뒤 `codex-work exec`                                                                                                                               | 통과: rollout 3,840 = 앱 증가 3,840. 단 첫 실행이 5분 멈춘 사이 폴더를 먼저 찾은 조건이었다                                                         |
  | Orca Codex(시스템 계정)                         | `orca agent launch --agent codex`, `codex-runtime-home/home`에 기록                                                                                                                        | 통과: 턴 26,742 = 앱 증가 26,742                                                                                                                    |
  | Orca 관리 Codex 계정                            | `orca account add --agent codex` 뒤 `orca agent launch --agent codex`, `CODEX_HOME=codex-accounts/<id>/home`(기록 공유 켬, `sessions`는 `~/.codex/sessions` 링크)                          | 통과: 턴 26,794 = 앱 증가 26,794                                                                                                                    |
  | Orca 관리 Codex 계정, 기록 공유 끔(제보자 상황) | "Share Codex history across accounts"를 끄고 `orca agent launch --agent codex`. 계정 홈의 `sessions`가 실제 폴더가 되고 `~/.codex`에 사본·hardlink 없음                                    | 통과: 턴 22,011은 다른 세션 670과 섞여 앱 증가 22,681. 같은 폴더에 열린 턴 6억 토큰을 쓰자 앱 증가 600,000,611(다른 세션 611). 확인용 파일은 지웠다 |
  | Orca Claude(프로필 `CLAUDE_CONFIG_DIR`)         | `orca agent launch --agent claude`                                                                                                                                                         | 응답 확인. 턴이 작아 다른 세션 토큰과 구분하지 못했다                                                                                               |
  | cmux 터미널의 alias                             | 사용자가 cmux 새 작업 공간에서 alias로 `codex exec`                                                                                                                                        | rollout은 alias 폴더에 기록(3,840). 앱 증가 6,893에 다른 세션이 섞여 따로 떼지 못했다                                                               |
  | 짧은 실행, 처음 보는 폴더(3초 주기)             | 새 `CODEX_HOME`으로 3초 만에 끝나는 `codex exec`                                                                                                                                           | 통과: rollout 3,841 = 앱 증가 3,841, 폴더가 설정에 저장됨                                                                                           |
  | 재시작 뒤 기억한 폴더                           | 앱 재시작, 그 폴더의 프로세스 없이 열린 턴 5억 토큰 기록                                                                                                                                   | 통과: 앱 증가 500,000,000                                                                                                                           |
  | hardlink 한 번만 계산                           | 격리 홈의 `~/.codex/sessions`와 Orca `codex-runtime-home/home/sessions`에 같은 inode rollout(링크 2개), 열린 턴 7억 토큰                                                                   | 통과: 앱 증가 700,000,000(두 번 세지 않음). 사용자 실제 기록에도 이런 쌍이 있음                                                                     |
  | 별도 `CLAUDE_CONFIG_DIR` 권한 대기              | 진짜 `claude` 2.1.334를 새 설정 폴더·수동 권한 모드로 실행, `touch`로 권한 요청. 앱과 같은 `AgentActivityReader`·`AgentHomeDiscovery`를 그 폴더만 보게 묶은 확인 프로그램으로 1초마다 판정 | 통과: 상태 파일 `waiting`/`permission prompt` 동안 쉼, 승인 뒤 춤, 턴 끝에 쉼, 토큰 적립. 펫 화면은 이 Mac의 다른 세션 때문에 춤이 섞여 보지 않았다 |

  10초 주기였을 때 cmux 실행에서 빈틈을 찾았다. 3초 만에 끝나는 실행은 프로세스 확인 사이에 끝날 수 있고, 앱을 다시 켜면 찾은 폴더를 잊었다. 3초 주기와 폴더 기억으로 고쳤다(`aFolderSeenOnceIsReadAfterARelaunchWithoutItsProcess`). Orca 관리 Codex 계정은 기록 공유를 켠 상태와 끈 상태를 모두 봤다. 확인 뒤 Codex 계정 선택은 `system`으로 되돌렸다. cmux에는 별도 프로필 설정이 없다. 실행할 때 준 `CLAUDE_CONFIG_DIR`·`CODEX_HOME`을 기억했다가 세션 복원 때 다시 넣는다(cmux `Sources/Workspace.swift`, `RestorableAgentSession.swift`). 그래서 cmux 터미널의 alias 실행과 같은 경로이고, 같은 `CODEX_HOME`·`CLAUDE_CONFIG_DIR` 경로라 위 확인으로 갈음했다. 확인에 쓴 `auth.json` 사본, 별도 Claude 설정 폴더의 로그인(`/logout`)과 Debug 앱의 `agentHomeFolders` 값은 끝난 뒤 지웠다.

- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/architecture/macos-runtime.md` 스캔 문단.
- Unresolved follow-ups and their active destination: 원격(SSH)·WSL 에이전트 추적은 범위 밖이다.
