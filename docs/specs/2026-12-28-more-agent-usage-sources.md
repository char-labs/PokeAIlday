# Change spec: Antigravity·Gemini CLI·Copilot CLI·OpenCode·Cursor 작업도 추적한다

Status: Implemented — 다섯 도구를 실제 프로그램으로 확인함. Windows 감지 지연 수정을 VM에서 확인함. Cursor 승인 대기와 Antigravity IDE 실물, 앱 안내 문구 배치 확인 남음
Owner: 사용자
Approval: 2026-12-28 사용자 요청 — "Antigravity, gemini, cursor 등등 관련 AI 작업도 토큰 Reader에 읽혀 기존 Claude와 Codex, GPT와 동일하게 추적", 이어서 [PokeRoam](https://github.com/hardwoong/PokeRoam)을 가리키며 "이것도 동일하게 추적하는 거 같은데, 한번 참고해서… 기존 로직에서 참조해가지고 개발해줘". 같은 날 이어진 요청으로 1.0.0 포함, Windows 앱, 앱·웹 문구를 범위에 넣었다: "1,2 둘다 적용하고, web에서도 추가한 것에 대한 작업도 해줘. 너무 AI 도구들이 많으면 한 단어로 포괄해서 작업해도 좋아". Copilot CLI는 같은 날 "GitHub Copilot CLI도 진행"으로 더했다.
Current contract: [성장과 작업 반응](../domain/progression.md), [실행/스캔 수명](../architecture/macos-runtime.md)
Related plan: 없음

## Change and acceptance

다섯 도구의 작업도 Claude Code·Codex처럼 펫이 춤추고, 유효 토큰이 경험치와 야생 조우 게이지에 들어간다. Copilot CLI를 뺀 목록은 PokeRoam이 읽는 목록과 같다.

| 도구                  | 읽는 기록                                                                                                                              | 유효 토큰                                                                                       | 턴 끝                                                |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- | ---------------------------------------------------- |
| Antigravity (CLI·IDE) | `~/.gemini/antigravity{,-cli,-ide,-insiders,-acp}/brain/*/.system_generated/logs/transcript_full.jsonl`, Orca `agy-sessions/*/brain/…` | `output_tokens`(생각 포함). 필드가 없는 이전 버전은 추정                                        | 도구 호출이 없는 응답                                |
| Gemini CLI            | `~/.gemini/tmp/*/chats/**/*.jsonl`                                                                                                     | `tokens.output + tokens.thoughts`                                                               | 도구 호출이 없는 응답                                |
| GitHub Copilot CLI    | `~/.copilot/session-state/*/events.jsonl`                                                                                              | `session.usage_record`의 `outputTokens`(생각 포함). 없으면 `assistant.message`의 `outputTokens` | 도구 호출이 없는 응답, `abort`                       |
| OpenCode              | `~/.local/share/opencode/opencode*.db`의 `message`·`session_message`                                                                   | `tokens.output + tokens.reasoning`                                                              | `finish`가 `tool-calls`가 아닌 응답                  |
| Cursor (IDE)          | `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`의 `bubbleId:*`                                                   | `tokenCount.outputTokens`. 0이면 추정                                                           | `turnDurationMs`, 취소된 도구 호출. 없으면 60초 침묵 |

1. 출력만 센다. 입력·캐시를 빼는 이유는 Claude와 같다([2026-12-15](2026-12-15-codex-input-weight.md)). 분당 감쇠 한도는 모든 도구가 함께 쓴다.
2. 추정은 응답이 쓴 글·생각·도구 인자의 UTF-8 바이트 ÷ 4다(PokeRoam과 같은 비율). 사용자의 글은 세지 않는다.
3. 앱 실행 전에 쓰인 기록은 적립하지 않는다. 실행 전에 시작한 턴은 춤추되 적립하지 않는다. 같은 응답이 다시 기록되면 늘어난 만큼만 적립한다.
4. 도구 실행 중에는 최대 11분, 그 밖에는 마지막 기록 뒤 60초까지 춤춘다. 사용자 답을 기다리는 호출(Gemini `ask_user`·`exit_plan_mode`, Antigravity `ask_question`, Copilot `ask_user`)과 Copilot·Cursor의 승인 대기에는 쉰다.
5. 없는 도구는 비용 없이 건너뛴다. DB는 바뀌었을 때만, 1초에 한 번까지 읽기 전용으로 연다.

Non-goals: Cursor 서버 사용량 조회(세션 토큰이 필요하다), 도구 설정에 훅 추가, Cursor를 전면에 둔 시간의 조우 적립, 보존된 온라인 경로(`readObservation`)와 분석 이벤트 변경.

Windows(`apps/windows/src/others.rs`·`sqlite.rs`)는 같은 규칙을 쓰고 다음만 다르다.

- 경로: `%USERPROFILE%\.gemini\…`, `%USERPROFILE%\.copilot\session-state`, `%USERPROFILE%\.local\share\opencode`, `%APPDATA%\Cursor\User\globalStorage`, Orca는 `%APPDATA%\orca\agy-sessions`와 `%USERPROFILE%\.gemini\sessions`.
- SQLite는 Windows 10부터 들어 있는 `winsqlite3.dll`을 실행 중에 찾아 쓴다. 새 의존성이 없고, 이 파일이 없는 PC에서는 OpenCode·Cursor만 빠진다.
- 폴더 변경 알림으로 깨어나 읽는다. 열어 둔 파일의 쓰기는 알림이 늦거나 오지 않는다. 기록 파일을 열어 두는 도구는 Codex(rollout)와 OpenCode·Cursor(DB)이고, Claude Code·Gemini CLI·Antigravity CLI·Copilot CLI는 쓸 때마다 닫는다(이 Mac에서 `lsof`로 확인, Codex는 [recorder.rs](https://github.com/openai/codex/blob/main/codex-rs/rollout/src/recorder.rs)).
  - 이 파일들에서 턴이 진행 중일 때만 2초마다 다시 확인한다. Codex 턴은 조용해진 뒤에도 11분까지 확인한다.
  - 쉬는 동안에는 고정 주기 타이머를 두지 않고 다음 순간에 한 번 확인한다: 프롬프트마다 열고 닫는 파일(Codex `history.jsonl`, OpenCode `%USERPROFILE%\.local\state\opencode\prompt-history.jsonl`)이 바뀔 때, 앞 창이 바뀔 때, 감시하지 못한 폴더가 있을 때만 도는 기존 30초 재확인 때. `history.jsonl`에서는 마지막 줄의 세션 ID만 써서 다시 이어진 rollout을 찾는다.
  - 프롬프트 기록을 쓰지 않는 실행(IDE 확장, `codex exec`, `opencode run`)이 쉬는 동안 열어 둔 파일에서 새 턴을 시작하면 다음 30초 재확인까지 늦게 춤출 수 있다. 감시할 폴더가 모두 있는 PC에는 이 재확인이 없어, 앞 창이 바뀌거나 늦은 변경 알림이 올 때까지 늦어질 수 있다. 쓰지 않는 도구의 폴더가 하나라도 없으면 재확인이 돈다.
- 실행 전부터 있던 대화인지는 실행 전 시각의 줄로 판단한다. 조용한 턴은 하루 뒤 잊는다.

문구: 도구 이름을 모두 나열하지 않고 "AI 코딩 도구"로 묶는다. 정확한 목록과 Cursor 추정 안내는 웹의 지원 표에만 적는다. 검색용 웹 제목은 그대로 두고 설명에 Cursor를 더했다.

## Constraints and open decisions

- 원문은 길이를 재는 데만 쓰고 저장·전송하지 않는다. 네트워크·자격 증명을 쓰지 않는다.
- Cursor는 실제 토큰을 로컬에 남기지 않는다. 2026-03 Cursor 직원 답변은 `tokenCount`가 "best-effort"이며 믿을 수 없다고 하고([스레드](https://forum.cursor.com/t/cursordiskkv-table-records-always-show-0-for-tokencount/155984)), 사용자들은 늘 0이라고 보고한다. 그래서 Cursor 적립은 사실상 추정값이고, 화면에 나오지 않는 생각은 빠져 실제보다 적다. `cursor-agent` CLI는 이 DB에 쓰는지 확인하지 못했다. 실행 위치를 "Cloud"로 둔 Cursor 작업은 Cursor의 가상 머신에서 돌고 이 DB에 대화를 남기지 않으므로([관찰 기록](https://github.com/seanthegeek/doubleagent/blob/main/research/cursor.md), 3.26.13) 읽을 수 없고, 지원 범위에 넣지 않는다.
- PokeRoam과 다르게 한 곳: Antigravity는 protobuf DB 대신 토큰과 턴 경계가 함께 있는 JSONL을 읽는다. Gemini CLI는 0.39부터 쓰는 `.jsonl`을 읽고 이전 `.json`은 읽지 않는다. Cursor DB는 전체를 훑지 않고 새 행만 읽는다.
- Copilot CLI는 권한 요청과 응답을 적으므로 승인 대기 중에 쉰다. Cursor는 승인을 기다리는 호출을 `loading`과 `additionalData.reviewData.status: "Requested"`(질문은 `additionalData.status: "pending"`)로, 대기 중에 멈춘 턴을 `reviewData.status: "None"`으로 적으므로 같은 규칙을 쓴다. 형식은 [codealong](https://github.com/codealong/codealong/blob/main/.claude/rules/cursor.md)과 doubleagent가 macOS·Windows·Linux에서 관찰한 기록을 따랐다. 대화 머리글의 `hasBlockingPendingActions`는 15초 넘게 늦고 도구 실행 중에도 켜진다는 보고가 있어 쓰지 않는다. MCP 호출의 승인은 구분되는 기록이 없을 수 있다. 나머지 세 도구의 승인 대기는 도구 실행과 구분되는 기록이 없어 최대 11분 춤춘다. 도구 실행 중에 OpenCode가 강제로 종료돼도 기록이 `running`으로 남아 같다. 정상적으로 중단하면 바로 쉰다.
- Copilot CLI: 명령을 거절하면 `abort` 뒤에 `permission.completed`가 적히므로, 중단 뒤의 행은 턴을 다시 열지 않는다. 서브에이전트의 행은 같은 파일에 `agentId`와 함께 적혀 별도의 턴으로 읽는다. `COPILOT_HOME`으로 옮긴 폴더는 [Claude·Codex와 같은 방식](2026-12-02-agent-home-discovery.md)으로 실행 중인 `copilot`에서 찾아 읽고 기억한다. 늦게 찾은 폴더의 이전 턴은 적립하지 않는다. 1.0 이전의 `session-state/<id>.jsonl`은 읽지 않는다.
- `agy` 1.4.8은 토큰 수를 글자로 적었고 1.6.1은 숫자로 적는다. 둘 다 읽는다. Gemini CLI는 열기만 해도 `<session_context>`로 시작하는 `user` 행을 쓰므로 프롬프트로 보지 않는다. Antigravity의 `CANCELED` 응답은 턴의 끝이다. 데스크톱 앱은 `~/.gemini/antigravity`에 CLI와 같은 파일·필드(`output_tokens` 포함)를 쓰고([관찰 기록](https://github.com/seanthegeek/doubleagent/blob/main/research/antigravity.md), macOS·Windows·Linux 2.23), IDE는 같은 구조를 `antigravity-ide`에 둔다고 여러 프로젝트가 읽지만 실제 IDE 기록을 관찰한 자료는 찾지 못했다. 2.0 이전 IDE의 암호화된 `.pb` 대화는 읽지 않는다.
- 형식 근거: [Gemini CLI 기록 타입](https://github.com/google-gemini/gemini-cli/blob/main/packages/core/src/services/chatRecordingTypes.ts), 실제 `agy` 기록을 적은 [cc-switch](https://github.com/farion1231/cc-switch/blob/main/docs/agy-integration-zh.md)·[TokenEconomizer](https://github.com/microsoft/TokenEconomizer/blob/main/tokeneconomizer/trace/antigravity.py), OpenCode·Cursor는 [tokscale](https://github.com/junhoyeo/tokscale)·[superdense](https://github.com/Nimrobo/superdense/blob/main/packages/core/src/adapters/cursor.ts).

## Evidence and completion

- Targeted checks and acceptance evidence:
  - `TokenUsageTracking` 스킴 109개 테스트 통과(새 테스트 `OtherAgentActivityReaderTests` 포함). 이력 제외, Antigravity 도구 결과, OpenCode 프롬프트 재기록, Cursor 제자리 갱신 규칙을 하나씩 깨뜨리면 해당 테스트가 실패한다.
  - Cursor는 WAL 연결을 연 채 쓰는 상태에서도 읽고, 그 뒤 쓰기를 막지 않는다(`cursorIsReadWhileItHoldsItsDatabaseOpen`).
  - 실제 Cursor 세션(2026-12-28, Mac 앱 3.36.4, 앱 이름 "Grok Build", 실행 위치 "This Mac", Auto 모델): 첫 확인에서 응답 ID에 콜론이 있어(`<질문>/s:1`, `<질문>/t:<도구 호출>`) 응답 행을 모두 버리고 0토큰을 적립하는 결함을 찾아 두 앱에서 고쳤다. `rawArgs`는 빈 문자열이고 인자는 `params`에 있다. 고친 뒤 두 리더가 똑같이 439토큰(도구 인자 215바이트, 답변 1,540바이트)을 셌고, 70초 도구 실행 동안 작업 중을 유지하다가 답변이 끝나자 바로 쉬었다. `tokenCount`는 실제로 0이었다. Windows 리더는 이 Mac에서 같은 DB를 읽혀 확인했다. 행 구조는 `cursorWorksWhileAToolRunsAndRestsWhenTheTurnEnds`에 남겼다.
  - 실제 프로그램 확인(2026-12-28, 이 Mac의 격리 홈, 로그인 없이 가짜 모델 서버에 연결): Antigravity CLI 1.6.1 268토큰, 백그라운드 명령이 있으면 479토큰, Gemini CLI 0.74.1 268토큰, OpenCode 1.19.6 248토큰, OpenCode 2.6.7과 2 베타(0.0.0-beta-19271, `session_message` 표) 248토큰. 서버가 보낸 값과 같고 답변이 끝나면 바로 쉬었다. Windows 리더도 같은 기록에서 같은 값을 셌다(OpenCode는 2 베타의 기록).
  - 중단: OpenCode는 `MessageAbortedError`가 적혀 바로 쉬고, Antigravity(`GENERIC` `CANCELED`)와 Gemini CLI(도구 `cancelled`)는 60초 뒤 쉰다.
  - Copilot CLI 1.0.116(같은 방식, 오프라인 모드): 248토큰, 서브에이전트에 맡기면 496토큰으로 Copilot이 끝에 보여 주는 합계와 같았다. 승인·질문 대기 중에 쉬고, 승인하면 다시 춤추고, 중단·거절하면 바로 쉬었다. 열기만 하면 기록이 생기지 않는다. Windows 리더도 같은 기록에서 같은 값을 셌다. 로그인한 실제 계정의 기록(18토큰)도 두 리더에서 Copilot의 표시와 같았다. 행 순서는 `copilotEarnsItsOutputAndRestsWhileItAsksOrIsStopped`에 남겼다.
  - 이 확인에서 찾아 두 앱에서 고친 결함: Gemini CLI를 열기만 해도 60초 춤추던 문제. `openingGeminiIsNotWork`, `antigravityCountsWrittenAsTextAndCancelledAnswersAreRead`로 남겼다.
  - 앱 화면(Debug 빌드, 격리 홈·별도 번들 ID, 이상해씨): 실제 Gemini CLI·Antigravity CLI·OpenCode와 실제 구조를 따른 Cursor 행으로 확인했다. 작업하는 동안에만 펫이 움직이고 끝나면 멈췄다. 저장된 토큰은 1,024 늘어 합계(268+268+248+120+120)와 같고, 야생 조우 게이지도 0에서 11로 올랐다.
  - Copilot CLI와 펫 앱 화면(Debug 빌드, 격리 홈): 기본 폴더와 `COPILOT_HOME`으로 옮긴 폴더에서 한 번씩 실행했다. 두 번 모두 작업하는 동안에만 펫이 움직였고, 저장된 토큰은 496(248×2) 늘었다.
  - Cursor에서 명령 실행 중 정지(3.36.4): 도구의 `status`가 `cancelled`가 되고 `turnDurationMs`는 적히지 않는다. 이때 60초 더 춤추던 것을 두 앱에서 고쳐 바로 쉰다(같은 행 순서의 테스트로 확인).
  - Cursor 승인 대기: 위 관찰 기록의 행 순서로 요청·허용·거절·대기 중 정지를 두 리더의 테스트로 확인했다(`cursorRestsWhileACallWaitsForTheUser`). 고치기 전에는 두 테스트 모두 실패했다.
  - 1GB DB(메시지 5만 행, 버블 20만 행)에서 `sqlite3`로 잰 조회 시간: OpenCode 첫 조회 57ms, Cursor 조회 각 2ms 이하.
  - Debug 앱 빌드 성공.
  - Windows: `make windows-check` 통과(코어 테스트 658개, 호스트·x64 Windows 대상 clippy). `others/tests.rs`가 macOS와 같은 사례를 다룬다. ARM64 릴리스 exe 링크 성공.
  - Windows 감지 지연(2026-12-28, Windows 11 ARM64 VM, 1.0.0 릴리스 작업에서 측정): 실제 도구 대신 기록 파일을 연 채 쓰는 스크립트를 썼다. 수정 전 exe는 SHA-256 `803996ff124d…`, 수정 후는 배포용 빌드 `b2938b3c9b1c7b6097c745a0318c02fadafbb88b27e55e8de333c8e365f12c37`이다. 2초 안팎이 잴 수 있는 최솟값이다.

    | 경우(춤 시작 / 쉼)                                   | 수정 전                    | 수정 후                                                                |
    | ---------------------------------------------------- | -------------------------- | ---------------------------------------------------------------------- |
    | Codex, 프롬프트 기록 없음                            | 40초 안에 춤추지 않음(2회) | 22.6 / 4.1초, 22.5 / 4.1초                                             |
    | Codex, 프롬프트 기록 있음                            | 40초 안에 춤추지 않음(2회) | 2.2 / 4.2초, 2.1 / 4.2초                                               |
    | OpenCode(`synchronous = NORMAL`), 프롬프트 기록 없음 | 24.0 / 4.0초, 24.2 / 4.0초 | 22.6 / 4.1초, 22.6 / 4.2초                                             |
    | OpenCode(`synchronous = NORMAL`), 프롬프트 기록 있음 | 23.8 / 4.0초(유효 1회)     | 2.1 / 4.2초, 2.1 / 4.2초                                               |
    | Cursor(1회)                                          | 재지 않음                  | 작업 2.1초, 승인 대기에서 쉼 4.1초, 허용 뒤 춤 2.0초, 중단 뒤 쉼 4.2초 |

    수정 전 OpenCode의 한 회는 다른 시험과 겹쳐 뺐다. 프롬프트 기록이 없을 때의 22~24초는 30초 재확인까지 남은 시간이다. 시험 환경에는 없는 폴더가 있었으므로, 감시할 폴더가 모두 있는 PC에서 얼마나 걸리는지는 재지 않았다.

  - Windows soak(같은 수정 후 exe, 도구 폴더와 DB가 있는 상태, 1회): 통과. CPU는 쉴 때 0.395%, 작업 중 2.5%, 작업 뒤 쉴 때 0%였고 작업 중 메모리는 544KB 늘었다. 이전 빌드의 쉴 때 CPU는 0.394%였지만 도구 폴더가 없는 조건이라 직접 비교할 수 없다. 같은 exe로 두 번 더 돌려 통과했다(쉴 때 0.199%·0.049%, 작업 중 2.612%·2.309%).
  - Windows `COPILOT_HOME`(같은 exe, VM): `copilot.exe`라는 이름의 프로세스에 지정하자 28.4초 뒤 `agent-homes.json`에 경로가 저장됐다.
  - 문구: `PetDomain` 924개 테스트 통과, 앱과 테스트 전체 컴파일 성공, 웹 빌드·`device.test.mjs` 통과. 한국어·영어 홈을 1280px·375px 헤드리스로 확인했다(가로 넘침 없음).

- Verification scope/date and skipped checks: 2026-12-28. 확인하지 못한 것: 실제 Cursor 창의 승인 대기(이 Mac의 설정에서는 명령이 묻지 않고 실행됐다), Windows에서 `COPILOT_HOME`으로 옮긴 폴더의 기록에 춤추는지(폴더를 찾아 저장하는 것은 확인), Antigravity IDE·데스크톱 앱(CLI만 확인), 로그인한 계정의 실제 모델 응답, `agy` 1.4.8 실물(다른 프로젝트가 남긴 기록의 형식만 따랐다). 창이 뜨는 `PetPresentation`·앱 테스트는 돌리지 않아 새 안내 문구의 앱 화면 배치도 확인 전이다. Windows는 VM 한 대에서 모의 기록으로만 쟀고, 실제 도구와 실물 PC로는 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장과 작업 반응](../domain/progression.md), [실행/스캔 수명](../architecture/macos-runtime.md), [Windows 앱](2026-12-06-windows-app.md), `README.md`, 온보딩·조작 가이드, `apps/web/PRODUCT.md`.
- Unresolved follow-ups and their active destination: 이 명세에 둔다. Cursor 승인 대기와 Antigravity IDE 실물 확인, 앱 안내 문구 배치, 1.0.0 `latest.json`·`updates.json` 문구(1.0.0 릴리스 작업). 웹은 1.0.0 공개와 함께 배포한다. 먼저 배포하면 0.4.6 사용자에게 없는 기능을 안내하게 된다.
