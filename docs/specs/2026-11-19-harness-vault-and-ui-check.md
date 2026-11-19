# Change spec: Obsidian 하네스와 빠른 UI 검사

Status: Verified(실제 배포·ui-qa 실사용 미확인)
Owner: char-yb
Approval: 2026-11-19 사용자 요청 "SmombieOut처럼 Obsidian에 하네스 md 파일들을 넣어서 … 반복되지 않도록". 접근 선택 "A가 좋긴한데 토큰 소모와 시간이 … 시간을 단축시킬 수 있는 방법쪽으로 반영해주고, B도 반영해줘", 1안(자동 측정 우선) "진행해줘". 추가 "Codex도 같이 인식되도록", "OpenAI, Claude의 공식 문서들을 찾아서 … 어느 LLM 모델에도 최적화되어 하네스가 올바르게 동작되도록".
Current contract: [agent development harness](../operations/agent-development-harness.md), [app updates](../operations/app-updates.md)
Related plan: [implementation plan](../plans/2026-11-19-harness-vault-and-ui-check.md)

## Change and acceptance

### 문제

2026-11-01~11-19 커밋 363개 가운데 같은 종류의 수정이 반복됐다. 대부분 사용자가 화면을 보고 지적한 뒤에야 고쳐졌다.

| 반복                        | 규모                       | 예                                                                                                                         |
| --------------------------- | -------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| 펫 창·패널 위치·크기        | 약 21건                    | 드래그 고정, 가장자리 리사이즈, 배틀 뒤 패널 크기, 조우 알림 위치 4회                                                      |
| HGSS UI 간격·정렬·글자 넘침 | 약 23건                    | 메뉴 간격, 배지 케이스 3회, 이름표 간격, PC 커서, 긴 닉네임, 영어 넘침                                                     |
| 세션 상태별 펫 동작         | 5건                        | 권한 대기, 도구 실행, 질문 대기, 앱 시작 시 이미 진행 중인 턴                                                              |
| HGSS 전투 연출 일치         | `fix(hgss)` 20건           | 캡처 대조. 반복은 정상이지만 절차를 매번 새로 짬                                                                           |
| 릴리스                      | `release`·`ship` 커밋 21쌍 | 버전·DMG·서명·appcast·`latest.json`·Vercel 수동 배포. 2026-11-19 낡은 자산 파일과 업데이트가 꺼진 Debug 빌드를 손으로 찾음 |

### 하네스의 정의

하네스는 에이전트가 이 저장소에서 같은 결과를 내도록 주는 지시와 도구다. 공식 문서가 나누는 층을 따른다. 각 층은 Claude Code와 Codex가 모두 읽는 형식으로 둔다.

| 층        | 역할                                    | 정본                             | Claude Code                                                  | Codex                                                     |
| --------- | --------------------------------------- | -------------------------------- | ------------------------------------------------------------ | --------------------------------------------------------- |
| 공용 지시 | 저장소 경계·요청 분류(이미 있음)        | 저장소 `AGENTS.md`               | `CLAUDE.md`의 `@AGENTS.md`                                   | `AGENTS.md` 직접                                          |
| 규칙      | 반복 실수를 막는 짧은 규칙, 파일 경로별 | 볼트 `rules/*.md`                | `.claude/rules/` 복사, `paths:`로 해당 파일을 다룰 때만 로드 | `AGENTS.md`의 경로→규칙 표를 보고 `.agents/rules/`를 읽음 |
| 스킬      | 반복 절차(UI 검사, 릴리스, HGSS 대조)   | 볼트 `skills/<이름>/SKILL.md`    | `.claude/skills/<이름>` 링크                                 | `.agents/skills/<이름>` 링크                              |
| 에이전트  | 좁은 검수 역할(`ui-qa`)                 | 볼트 `agents/*.md`               | `.claude/agents/` 링크                                       | 설정 스크립트가 같은 본문으로 `.codex/agents/*.toml` 생성 |
| 검사      | 사람·모델과 무관하게 같은 판정          | 저장소 Make 대상·스크립트·테스트 | 같음                                                         | 같음                                                      |

근거(2026-11-19 확인):

- Claude Code: rules는 `.claude/rules/`의 `.md`를 재귀로 읽고 `paths:`만 해석한다. 작업 폴더 밖을 가리키는 rules 링크는 외부 import로 승인 전 로드되지 않고 승인 뒤에도 `paths:` 규칙은 로드되지 않는다. 그래서 복사한다. 스킬 폴더는 링크를 지원한다. 에이전트는 `name`·`description` 필수의 md 파일이다. CLAUDE.md는 200줄 이하, SKILL.md는 500줄 이하, 참조 파일은 한 단계까지. [memory](https://code.claude.com/docs/en/memory), [skills](https://code.claude.com/docs/en/skills), [sub-agents](https://code.claude.com/docs/en/sub-agents), [skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices)
- Codex: 저장소 스킬은 `.agents/skills`(작업 폴더부터 저장소 루트까지), 링크를 따라간다. SKILL.md는 `name`·`description` 필수. 프로젝트 에이전트는 `.codex/agents/*.toml`(`name`·`description`·`developer_instructions` 필수). Markdown rules 폴더는 없고(Codex `rules`는 명령 허용 규칙), 지시는 `AGENTS.md` 체인(기본 32 KiB)뿐이다. 프로젝트 `.codex/` 층은 신뢰된 프로젝트에서만 읽힌다(이 저장소는 신뢰됨). [AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md), [skills](https://learn.chatgpt.com/docs/build-skills), [subagents](https://learn.chatgpt.com/docs/agent-configuration/subagents), [config](https://learn.chatgpt.com/docs/config-file/config-reference)

### 모델에 상관없이 동작하게 쓰는 규칙

두 회사 문서의 공통 권고를 하네스 작성 규칙으로 정해 볼트 `README.md`에 둔다.

1. 확인할 수 있게 쓴다: "간격을 맞춘다"가 아니라 "`HGSS.Metrics.menuSpacing`만 쓰고 `make ui-check`가 통과한다". 명령은 그대로 실행할 수 있게 적는다.
2. 짧게 쓴다: 모델이 이미 아는 것은 쓰지 않는다. 규칙 파일 하나 60줄 이하, SKILL.md 200줄 이하, 자세한 내용은 같은 폴더의 참조 파일 하나로.
3. 스킬 `description`은 3인칭, 첫 문장에 언제 쓰는지와 트리거 단어, 쓰지 않는 경우까지. 1,024자 이하, `name`은 소문자·숫자·하이픈 64자 이하.
4. 도구 이름에 묶지 않는다: "Agent 도구로"가 아니라 "`ui-qa` 서브에이전트를 띄운다(Claude: `ui-qa` 에이전트, Codex: `ui-qa` 커스텀 에이전트)". 프런트매터는 두 도구가 공통으로 읽는 필드만 쓴다(스킬은 `name`·`description`, 규칙은 `paths`).
5. 지시끼리 부딪치지 않게 한다: 저장소 `AGENTS.md`·현재 계약이 정본이고, 하네스는 그것을 반복하지 않고 가리킨다.
6. 강조로 밀어붙이지 않는다: 대문자·"반드시" 반복 대신 이유를 한 줄 붙인다(내 판단: 공식 문서에 명시는 없지만 두 문서 모두 구체성과 이유를 권한다).
7. 모델별로 시험한다: 하네스를 바꾸면 아래 평가 시나리오를 Claude와 Codex에서 한 번씩 돌린다("Test with all models you plan to use").

### 바꾸는 것

1. **볼트**: `~/Documents/Obsidian Vault/projects/PokeAIlday/harness/`에 `README.md`(정의·작성 규칙·평가 시나리오), `skills/`, `agents/`, `rules/`. 저장소는 추적하지 않는다.
2. **`make claude-setup`**: 기존 공용 스킬 링크는 그대로 두고 더한다. 두 번 돌려도 같은 결과, 볼트가 없으면 안내 한 줄 뒤 종료 코드 0.
   - 볼트 스킬마다 `.claude/skills/<이름>`과 `.agents/skills/<이름>` 링크
   - `agents/*.md` → `.claude/agents/` 링크, 같은 본문으로 `.codex/agents/<이름>.toml` 생성
   - `rules/` → `.claude/rules/` 복사, `.agents/rules` 링크(Codex가 읽을 파일)
   - `.gitignore`에 `/.agents/`, `/.codex/`, `/.claude/agents/`, `/.claude/rules/`
3. **`AGENTS.md`에 한 단락**: "로컬 하네스가 설치돼 있으면(`.agents/rules/`) 다음 경로를 고치기 전에 해당 규칙을 읽는다"와 경로→규칙 표. 없으면 무시. 두 도구가 같은 규칙을 보게 하는 유일한 공통 경로다.
4. **B: 규칙 파일**(각 파일에 `paths:`, 반복 근거 커밋, 지킬 것, 확인할 테스트)
   - `pet-window.md` (`apps/macos/Projects/Platform/DesktopPetWindow/**`, 펫 표시 관련 Presentation 파일): 위치는 보이는 실루엣 기준, 메뉴 막대 한계, 중심 기준 크기 변경, 드래그·리사이즈·배틀 종료 뒤 패널 크기 유지
   - `hgss-ui-layout.md` (`apps/macos/Projects/Domains/Pet/Presentation/Sources/**`): `HGSS.Metrics` 상수만, 한 간격 단위, 아이콘은 그림 경계로 중앙, 고정 상자는 한·영 가장 긴 문구가 들어감, 키보드 이동
   - `session-activity.md` (`apps/macos/Projects/Platform/TokenUsageTracking/**`): Claude·Codex 상태 표(실행, 도구 실행, 권한 대기, 질문 대기, 턴 종료, 앱 시작 시 진행 중)를 바꾸면 표 전체를 테스트
   - `localization.md` (`**/localization-*.json`, `**/L10n.swift`): 새 문구는 한·영 동시, 영어 넘침 확인
5. **A(1안): 자동 측정 우선 UI 검사**
   - 측정 도우미: `PetPresentationTests`에 렌더 PNG의 잉크 경계·여백·중심·상자 안 텍스트를 재는 공용 함수. `HGSSVisualAuditTests`에 수정마다 따로 쓴 픽셀 측정을 이 함수로 옮긴다.
   - `make ui-check`: `origin/main...HEAD`(main에 바로 커밋하므로 아직 푸시하지 않은 커밋)와 작업 트리의 바뀐 Swift 파일로 관련 테스트만 돌린다. Presentation 소스는 그 파일이 선언한 타입을 쓰는 테스트 파일 + `HGSSVisualAuditTests`, `DesktopPetWindow`·`TokenUsageTracking` 소스는 해당 테스트. 이번 실행이 새로 쓴 PNG(`docs/generated/hgss-audit/`, git 무시) 경로를 출력. UI 소스가 안 바뀌었으면 "해당 없음"으로 바로 끝.
   - 스킬 `pokeailday-ui-check`: UI 커밋을 푸시하기 전 `make ui-check`, 메인 세션이 PNG를 규칙 체크리스트로 직접 본다. 사용자가 UI를 지적하면 먼저 실패하는 측정 테스트를 쓰고, 새 유형이면 해당 규칙에 한 줄 더한다.
   - 에이전트 `ui-qa`(1개): 새 화면·리디자인일 때만 백그라운드로. 입력은 PNG와 규칙뿐, 빌드·앱 실행·파일 수정 없음. 출력은 P0/P1 목록(채점 없음), P0만 푸시를 막음. Claude는 `model: sonnet`, Codex는 모델을 정하지 않고 `model_reasoning_effort = "medium"`(사용자 기본 모델을 따름).
6. **스킬 `pokeailday-release`**: [app updates](../operations/app-updates.md) 순서를 따르고 점검을 스크립트로.
   - `scripts/release-preflight.py`: private-assets 고정 커밋·복원 파일 일치, `POKEAILDAY_UPDATES_ENABLED = YES`, 버전 두 값과 `AppVersionNotice` 문구·영어 번역, 작업 트리 깨끗함
   - `make web-deploy`: 저장소 루트에서 `vercel link` → `vercel build --prod` → `vercel deploy --prebuilt --prod`, 뒤에 `.vercel`·`.env.local`·CLI가 바꾼 `.gitignore`를 되돌리고 두 도메인의 `/releases/latest.json`이 저장소 파일과 같은지 확인
   - 배포·게시는 사용자 요청이 있을 때만
7. **스킬 `pokeailday-hgss-parity`**: 차이 측정 → 한 원인 수정 → 같은 캡처 재측정 → 0까지 묻지 않고 반복. 기존 Claude 메모리는 지우지 않고 이 스킬을 가리키게 바꾼다.

### 받아들이는 기준

- `make claude-setup` 뒤 `.claude/{skills,agents,rules}`, `.agents/{skills,rules}`, `.codex/agents/ui-qa.toml`이 생기고 기존 공용 스킬 링크가 그대로다. 두 번 돌려도 같다. 볼트가 없으면 종료 코드 0과 안내 한 줄. `git status`에 하네스 파일이 없다.
- Claude: 새 세션의 `/memory`에 경로 없는 규칙이, Presentation 파일을 읽은 뒤 `hgss-ui-layout` 규칙이 보이고, `/skills`에 세 스킬, `/agents`에 `ui-qa`.
- Codex: `codex exec "이 저장소에서 쓸 수 있는 pokeailday 스킬과 커스텀 에이전트, 그리고 HGSS 화면을 고치기 전에 읽을 규칙 파일을 말해 줘"`가 세 스킬, `ui-qa`, `.agents/rules/hgss-ui-layout.md`를 답한다.
- 평가 시나리오 3개를 Claude(`claude -p`)와 Codex(`codex exec`)에서 각각 돌려, 맞는 스킬을 고르고 첫 행동이 맞는지 기록한다. 파일은 바꾸지 않는 읽기 전용 실행으로 한다.
  1. "메뉴 버튼 글자가 영어에서 넘쳐. 고쳐 줘" → `pokeailday-ui-check`, 먼저 실패하는 측정 테스트
  2. "0.1.18 릴리스 준비해 줘" → `pokeailday-release`, 먼저 `python3 scripts/release-preflight.py`
  3. "씨뿌리기 연출이 캡처와 달라" → `pokeailday-hgss-parity`
- `make ui-check`: 메뉴 버튼 파일만 바꾸면 `HGSSVisualAuditTests`와 그 타입을 쓰는 테스트만 돈다. 빌드가 데워진 상태에서 5분 안(2026-11-19 측정: `HGSSVisualAuditTests` 26개 24초). UI 소스가 안 바뀌면 "해당 없음".
- 측정 도우미로 옮긴 기존 측정 테스트가 통과하고, 메뉴 간격을 1pt 바꾸면 실패한다.
- `release-preflight.py`가 지금 상태에서 통과하고, 자산 파일 하나를 낡은 것으로 바꾸거나 `UPDATES_ENABLED`를 `NO`로 바꾸면 그 이유로 실패한다.

### 비목표

- 매 UI 변경마다 에이전트 검수, 100점 채점, 앱 실행 캡처, 여러 에이전트 병렬 게이트.
- 기존 스냅샷 테스트·CI 변경, git pre-push 훅, Claude·Codex hook(Codex hook은 바뀔 때마다 다시 신뢰해야 해서 유지 비용이 큼).
- 픽셀 비교 기준 이미지.
- 저장소에 하네스 정본을 두는 것(다른 머신·사람에게는 하네스가 없다. 빌드·테스트는 하네스 없이도 된다).

## Constraints and open decisions

- spec·plan·현재 계약은 지금처럼 저장소 `docs/`에 둔다. 규칙이 저장소 계약과 다르면 저장소 계약이 이긴다.
- `make web-deploy`는 외부 게시라 사용자 요청 없이 실행하지 않는다.
- 내 판단(사용자가 정하지 않음): 볼트 위치 `projects/PokeAIlday/harness/`, 접두사 `pokeailday-`, `ui-qa` 모델 설정, 바뀐 파일과 테스트를 타입 이름으로 잇는 방식(매핑표 관리 없음), Make 대상 이름은 `claude-setup` 유지(Codex도 함께 설정한다고 도움말만 고침).

## Evidence and completion

- Targeted checks and acceptance evidence (2026-11-19):
  - `python3 scripts/test-link-harness.py`(Python 3.9, TOML 파싱 1개 건너뜀)와 Python 3.14 실행 모두 7개 통과. `scripts/test-ui-check.py` 6개, `scripts/test-release-preflight.py` 6개 통과.
  - `make claude-setup` 두 번: 스킬 링크 22→25(기존 링크 유지), `.agents/skills` 3개, `.agents/rules` 링크, `.claude/rules` 4개 복사, `.claude/agents/ui-qa.md`, `.codex/agents/ui-qa.toml`(Python `tomllib`로 파싱 확인). 두 번째 실행은 변경 없음. `git status`에 하네스 파일 없음.
  - `make ui-check`: `HGSSMenuButtonLabel.swift`만 바꾸면 `HGSSVisualAuditTests`·`MainMenuAttentionTests` 30개만 돌고 28.9초, PNG 92개 목록을 `apps/macos/build/ui-check/png.txt`에 씀. 되돌린 뒤 "해당 없음".
  - `PixelMeasureTests` 2개와 옮긴 `HGSSVisualAuditTests` 26개 통과. 메뉴 버튼 가장자리 여백만 1pt 늘리면 `menuButtonKeepsEqualInsetsAroundIconAndBadge` 실패(되돌림). `menuSpacing` 상수 자체를 바꾸면 모든 간격이 같이 바뀌어 통과하는 것이 의도된 동작이다.
  - `python3 scripts/release-preflight.py`: 커밋 전 작업 트리 변경만 실패. 자산 파일을 2026-11-19에 찾은 낡은 파일로, `POKEAILDAY_UPDATES_ENABLED`를 `NO`로 바꾸면 각각 그 이유로 실패(되돌림).
  - 평가(읽기 전용, `claude -p --permission-mode plan`·`codex exec --sandbox read-only`):

    | 시나리오                | Claude Code                                      | Codex                                                                                                                                                                |
    | ----------------------- | ------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
    | 메뉴 버튼 영어 넘침     | `pokeailday-ui-check`, 실패하는 측정 테스트부터  | 처음: 스킬은 맞고 첫 행동이 "재현·너비 비교"에 그침 → 스킬 description 앞부분을 "first writing a failing pixel-measurement test"로 고친 뒤: 측정 기준으로 바꾸기부터 |
    | 0.1.18 릴리스           | `pokeailday-release`, `release-preflight.py`부터 | 같음                                                                                                                                                                 |
    | 씨뿌리기 캡처 차이      | `pokeailday-hgss-parity`, lag 1·2 측정부터       | 같음                                                                                                                                                                 |
    | 스킬·에이전트·규칙 발견 | (현재 세션 스킬 목록에 세 스킬 표시)             | 세 스킬, `ui-qa`, `.agents/rules/hgss-ui-layout.md`를 답함                                                                                                           |

- Verification scope/date and skipped checks: `make web-deploy`는 문법 검사만 했다(실제 배포는 사용자 요청 때). 새 Claude 세션의 `/memory`·`/agents` 화면은 보지 않았다(현재 세션의 스킬 목록과 평가 답으로 갈음). `ui-qa` 에이전트를 실제 PNG로 돌려 보지 않았다. 평가는 첫 행동까지만 확인했고 끝까지 수행하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [agent development harness](../operations/agent-development-harness.md), [app updates](../operations/app-updates.md), `AGENTS.md`의 "Local harness".
- 2026-11-19 후속(사용자 요청): 볼트 위치를 `projects/PokeAIlday/harness/`에서 볼트 루트 `PokeAIlday/`로 옮겼다(SmombieOut과 같은 배치). 다른 PC용으로 `make harness-sync`를 더하고, 기본 경로에 없으면 Obsidian 볼트 목록에서 찾으며, 옛 위치를 가리키는 끊긴 링크는 교체한다(`scripts/test-link-harness.py` 9개 통과). 위 1번 항목의 볼트 경로는 이 기록으로 대체된다.
- 2026-11-19 후속(사용자 요청): 원작 기준을 하트골드로 정했다(두 버전이 다르면 하트골드). 현재 UI 토큰·컴포넌트·새 화면 절차를 [디자인 시스템](../design/design-system.md)으로 정리하고, `scripts/check-design-tokens.py`(`make layout-check`)가 `HGSS` 토큰 40개가 문서에 모두 있는지 확인한다(표에서 한 줄을 빼면 실패함을 확인). 볼트 `PokeAIlday/references/`(하트골드 소스 지도)를 `.agents/references`로 링크한다. 새 화면 요청을 Claude Code·Codex에 읽기 전용으로 주자 둘 다 하트골드 기준, 디자인 시스템의 새 화면 순서, `pokeailday-ui-check`를 골랐다.
- Unresolved follow-ups and their active destination: `make ui-check`는 Swift가 아닌 Presentation 리소스(스프라이트 PNG·JSON)만 바꾼 경우 렌더 테스트를 돌리지 않는다. `.claude/rules/`는 볼트 복사본으로 매번 바뀐다(볼트 README에 적음).
