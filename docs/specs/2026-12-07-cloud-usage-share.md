# Change spec: 웹·클라우드 작업은 세지 않는다고 안내한다

Status: Implemented — 앱·웹 문구와 계약 반영, 안내 패널 렌더 확인
Owner: 사용자
Approval: 2026-12-07 사용자 요청 — "D랑 A 같이 하자", "사용자가 직접 할 일이 없도록", "D는 앱에도 있음 좋은데, 웹에도 작성", 공식 문서 확인 뒤 "보너스 철회, 안내만".
Current contract: [작업 반응](../domain/progression.md)

## 원인

- 앱은 이 Mac에 쌓이는 Claude Code·Codex 기록(JSONL)만 읽는다. Claude 앱의 클라우드 세션, claude.ai/code, Codex Cloud는 원격에서 실행되어 이 Mac에 기록이 없다(2026-12-07 확인: Desktop `claude-code-sessions`에는 `local_`·`deleted_` 세션만 있다).

## Change and acceptance

- 앱: 로컬 모드 첫 포켓몬 안내(`PetView.firstPokemonGuide`)에 "웹·클라우드 작업은 기록이 없어 세지 않아요"를 더한다(한국어·영어). 한국어·영어 모두 패널 안에 들어가야 한다(`StarterBriefcaseVisualTests` `onboarding-local-guide-{ko,en}`).
- 웹: FAQ "ChatGPT나 Claude를 웹에서 써도 포켓몬이 자라나요?" 답(`apps/web/src/app/messages.ts`)에 Claude 앱의 클라우드 세션과 Codex Cloud도 세지 않는다고 적는다(한국어·영어).
- 토큰 계산은 바꾸지 않는다. 사용자가 할 일은 없다.
- Non-goals: 클라우드 작업 사용량 추정, 서버 API 호출, 사용자의 Claude statusline 설정 변경.

## 검토한 대안: 계정 사용률(%) 보너스 — 하지 않음

계정 사용률 상승분 중 로컬 토큰으로 설명되지 않는 몫을 클라우드 작업으로 보고 경험치로 바꾸는 안을 구현했다가 되돌렸다. 공식 문서상 사용률에 일반 채팅이 섞여 클라우드 작업만 가를 수 없고, "일반 채팅은 XP 없음" 계약과 맞지 않는다.

- Codex: 로컬 rollout `token_count`의 `rate_limits.primary`(`used_percent`, `window_minutes`, `resets_at`)가 계정 사용률이다. OpenAI 도움말은 "Starting in December, Plus, Pro, and Business plans' usage allowance will be shared across ChatGPT and Codex"(Instant 채팅 제외), 가격 페이지는 "ChatGPT Work and Codex share pricing, credits, and usage limits", "Local messages and cloud chats share your plan's usage allowance"라고 적는다([도움말](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-usage-limits), [가격](https://developers.openai.com/codex/pricing)).
- Claude: "These limits are shared across Claude and Claude Code, meaning all activity in both tools counts against the same limits"([지원 문서](https://support.claude.com/en/articles/11145838)). Claude Code는 `rate_limits.five_hour/seven_day.used_percentage`를 statusline 명령의 stdin으로만 넘기고([statusline 문서](https://code.claude.com/docs/en/statusline)), 이 Mac의 트랜스크립트에는 그 값이 없었다. 앱이 읽을 수 있는 곳은 Desktop `plan-usage-history.json`(`samples[].u.sd`)뿐이고 2026-11-09~12-05 표본이 15개였다. statusline으로 받으려면 사용자 설정을 바꿔야 한다.
- 측정(2026-12-07, 이 Mac Codex 기록): 세션 안 1%p당 로컬 토큰은 5.6천~16만으로 편차가 컸고, 세션 사이 상승 10건은 모두 동시 로컬 세션이었다.
- 되돌린 구현의 단위 테스트(`CodexCloudUsageTests` 10개)는 통과했지만 제품 결정으로 지웠다. 채팅과 분리된 클라우드 사용량이 로컬에 남는 형식이 나오면 다시 검토한다.

## Evidence and completion

- Targeted checks and acceptance evidence: 2026-12-07 HEAD 기준 별도 worktree에서 `StarterBriefcaseVisualTests/onboardingEntryWelcomeAndConnectionFitDSCanvas()` 통과, `onboarding-local-guide-{ko,en}.png`에서 한국어·영어 모두 한 단어만 넘어가는 줄 없이 패널 안에 들어감. 웹 `prettier --check`, `tsc --noEmit` 통과.
- Verification scope/date and skipped checks: `make ui-check` 전체는 돌리지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/domain/progression.md` 추적 범위 문단, `localization-en.json`, `apps/web/src/app/messages.ts`.
- Unresolved follow-ups and their active destination: 기존 사용자에게는 다음 릴리스 업데이트 안내·라운지 TV 뉴스로 알린다.
