# Change spec: 계속 떠 있는 명령은 펫 활동으로 치지 않기

Status: Implemented
Owner: char-yb
Approval: 2026-11-27 사용자 결정 — AI 작업이 없는데 펫이 돌아다녔다. 원인은 11/19에 다른 Claude 세션이 백그라운드로 띄운 `pnpm dev:only --port 3002` 개발 서버였다. 상한 두기·그대로 두기·서버 명령만 제외 중 "3번으로 분기처리하고 그 외로도 다른 케이스 조사해서 반영해줘. 그리고 Claude뿐만 아니라 Codex, ChatGPT도".
Current contract: [성장 · 확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응)

## Change and acceptance

[Claude](2026-11-23-claude-background-command.md)·[Codex](2026-11-23-codex-background-command.md) 백그라운드 명령은 프로세스가 살아 있는 동안 시간 상한 없이 펫을 춤추게 했다. 누가 끄기 전까지 계속 도는 명령은 작업이 아니므로 제외한다.

1. 명령 문구가 아래에 해당하면 작업이 아니다. Claude는 `run_in_background` Bash의 `command`로 먼저 거르고(Claude Work 포함), Claude·Codex(CLI·ChatGPT 앱의 Codex는 같은 rollout) 모두 명령 프로세스 각각의 실제 명령줄(`ps`가 보여 주는 실행 파일과 인자)로 다시 본다. 그래서 Codex 호출 하나가 서버와 빌드를 함께 띄우면 빌드는 작업으로 남는다.
   - 개발 서버: `npm|pnpm|yarn|bun (run) dev|start|serve|preview(:이름)`, `vite`(`vite build` 제외), `next|nuxt dev|start`, `webpack serve`, `bootRun`, `spring-boot:run`, `uvicorn`, `gunicorn`, `nodemon`, `flask run`, `runserver`, `http.server`, `rails s`, 환경 변수 `…PORT=숫자`, `docker compose up`(`-d` 제외).
   - 따라가기: `tail -f/-F`, `logs -f/--follow`, `--watch`, 명령 맨 앞의 `watch`.
   - 앱 직접 실행: `….app/Contents/MacOS/…`.
2. 문구로 잡히지 않는 서버(`./run.sh` 등): 명령 프로세스와 그 자손 중 하나가 TCP 포트에서 연결을 기다리고(LISTEN), 그 프로세스 묶음이 3분 동안 CPU를 1% 미만으로 쓰면 서버로 본다. 포트를 여는 테스트(내장 서버를 띄우는 통합 테스트)는 CPU를 계속 써서 작업으로 남는다.
3. 끝나기를 기다리는 명령(`sleep`, `until … do sleep`, `gh run watch`, 빌드·테스트)은 지금처럼 작업이다.
4. Codex가 나중에 같은 서버 프로세스를 `write_stdin`으로 확인해도 작업으로 되살리지 않는다.
5. 포그라운드 호출, 대화 턴, 알림 턴 판정은 바꾸지 않는다.

근거 조사(2026-11-27, 이 Mac의 기록): Claude 백그라운드 호출 450건 중 개발 서버(`pnpm dev`, `bootRun`, 포트 환경 변수의 `java`)·앱 직접 실행(`PokeAIlday.app/Contents/MacOS/PokeAIlday` 30건)·`--watch`가 계속 떠 있는 명령이었다. Codex 실행 중 결과 958건은 대부분 빌드·테스트였다.

## Constraints and open decisions

- 원작과 무관한 앱 규칙이다.
- 원리(2026-11-27 조사): 서버는 "포트에서 연결을 기다리며 쉬는 프로세스"다. 이 Mac의 개발 서버는 `zsh` → `pnpm dev:only` → `vite`(포트 3002 LISTEN) → `esbuild` 묶음이었고 8일 동안 CPU를 약 4분 썼다. 포트 대기는 `lsof -iTCP -sTCP:LISTEN`과 같은 커널 정보(`proc_pidinfo(PROC_PIDLISTFDS)` → `proc_pidfdinfo(PROC_PIDFDSOCKETINFO)`의 `TSI_S_LISTEN`), 명령줄은 `ps`와 같은 `sysctl(KERN_PROCARGS2)`, CPU는 `proc_pidinfo(PROC_PIDTASKINFO)`로 읽는다. VS Code의 자동 포트 전달도 실행 중인 프로세스와 포트를 보고 서버를 찾는다.
- 앱 직접 실행·`tail -f`처럼 포트를 열지 않는 것은 명령 문구로만 잡는다. 테스트가 띄우는 테스트용 앱(`….app/Contents/MacOS/…`)이 빌드로 오인되지 않게, 앱 실행 문구는 명령 프로세스 자신의 명령줄에만 적용하고 자손에는 적용하지 않는다.
- 남은 한계: 서버를 띄운 뒤 테스트하고 끄는 한 줄 명령은 문구로 걸려 작업으로 치지 않는다. 포트를 열지 않고 계속 도는 스크립트(예: 직접 만든 감시 루프)는 문구에 없으면 작업으로 친다. 3분보다 짧게 쉬는 서버는 그동안 작업으로 친다. 새 패턴이 보이면 `ServiceCommand.swift`에 더한다.
- 개인정보: 명령 문구와 명령 후보 프로세스(그 세션 에이전트의 자식 중 호출 구간에 시작된 것과 그 자손)의 명령줄·소켓 상태·CPU 시간은 판정에만 쓰고 저장하거나 보내지 않는다. 환경 변수는 읽지 않는다.

## Evidence and completion

- `ServiceCommandTests` 32개(서버·따라가기·앱 실행 19개는 제외, 빌드·테스트·대기 13개는 작업), `ServiceProcessProbeTests` 5개(조용한 포트 대기는 3분 뒤 서버, CPU를 쓰는 포트 대기는 작업, 포트 없이 조용한 대기는 작업, 명령줄만으로 서버, 실제 프로세스로 명령줄·포트 대기·CPU 읽기), `AgentActivityClaudeBackgroundTests.aBackgroundDevServerDoesNotKeepThePetDancing`, `AgentActivityCodexCommandTests.aBackgroundDevServerDoesNotKeepThePetDancingButABuildBesideItDoes`(나중의 `write_stdin`, 같은 호출의 빌드 포함). 판정 연결을 빼면 두 판정 테스트가 실패한다. TokenUsageTracking 전체 71개 통과.
- 실제 개발 서버 프로세스로 프로세스 묶음 4개, 포트 대기 1개(`vite`), 명령줄 판정을 확인했다.
- 이 Mac의 실제 기록·프로세스로 판정기를 돌려, 수정 전에는 그 개발 서버 때문에 활동으로, 수정 후에는 활동 없음으로 나오는 것을 확인했다.
- 실제 앱에서 펫이 멈추는 것은 확인하지 않았다.
