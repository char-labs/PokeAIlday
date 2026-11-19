# Obsidian 하네스와 빠른 UI 검사 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 하네스 정본을 Obsidian 볼트에 두고 Claude Code·Codex 둘 다 인식하게 연결하며, 반복된 UI·릴리스 수정을 규칙·측정 테스트·스크립트로 막는다.

**Architecture:** 볼트 `projects/PokeAIlday/harness/`가 정본이다. `make claude-setup`이 Python 연결 스크립트로 `.claude/`·`.agents/`·`.codex/`에 링크·복사·생성한다. 판정은 모델이 아니라 저장소 스크립트(`ui-check.py`, `release-preflight.py`)와 Swift 렌더 측정 테스트가 한다.

**Tech Stack:** Python 3 표준 라이브러리(`unittest`), POSIX sh, Make, Swift Testing, xcodebuild, Vercel CLI(`npx vercel`).

**Spec:** [2026-11-19-harness-vault-and-ui-check.md](../specs/2026-11-19-harness-vault-and-ui-check.md)

## Global Constraints

- 볼트 경로 기본값 `~/Documents/Obsidian Vault/projects/PokeAIlday/harness`, 환경 변수 `POKEAILDAY_HARNESS_VAULT`로 바꿀 수 있다.
- 스킬 이름 `pokeailday-ui-check`, `pokeailday-release`, `pokeailday-hgss-parity`; 에이전트 `ui-qa`.
- 스킬 프런트매터는 `name`·`description`만, 규칙 프런트매터는 `paths`만. 규칙 60줄 이하, SKILL.md 200줄 이하, description 1,024자 이하·3인칭.
- 볼트가 없으면 안내 한 줄과 종료 코드 0. 기존 `.claude/skills/` 항목은 건드리지 않는다.
- 하네스 산출물은 git이 무시한다: `/.agents/`, `/.codex/`, `/.claude/agents/`, `/.claude/rules/`.
- Python 테스트는 저장소 관례대로 `scripts/test-<이름>.py`의 `unittest`.
- 커밋·푸시·배포는 사용자가 요청할 때만(AGENTS.md). 각 태스크는 끝에 `git diff --check`만 한다.

## Review Focus

- 볼트에서 스킬을 지우거나 이름을 바꾸면 저장소의 옛 링크가 깨진 채 남는다 → 연결 스크립트가 볼트를 가리키는 깨진 링크만 지운다(Task 1 테스트 `test_removes_stale_vault_links_only`).
- `.claude/skills/`에 같은 이름의 공용 스킬 링크가 이미 있다 → 덮어쓰지 않고 경고한다(Task 1 `test_keeps_existing_entry_with_same_name`).
- 바뀐 파일이 Swift가 아니거나 테스트 파일 자체다 → 테스트 파일이면 그 스위트를 돌린다(Task 2 `test_changed_test_file_selects_its_suite`).
- `origin/main`이 없는 클론(새 clone, 오프라인) → `HEAD`만 기준으로 작업 트리 변경을 본다(Task 2 `test_falls_back_without_upstream`).
- 측정 도우미가 투명·반투명 픽셀을 잉크로 셀 때 → 알파 0 픽셀은 잉크가 아니다(Task 3 `pixelMeasureIgnoresTransparentPixels`).

---

### Task 1: 볼트 연결 스크립트

**Files:**

- Create: `scripts/link-harness.py`
- Create: `scripts/test-link-harness.py`
- Modify: `scripts/setup-claude-context.sh` (끝에 `python3 "$ROOT_DIRECTORY/scripts/link-harness.py"`)
- Modify: `.gitignore` (위 네 경로)
- Modify: `Makefile` 도움말 `make claude-setup  Link shared skills and the Obsidian harness for Claude Code and Codex`

**Interfaces:**

- Produces: `install(root: Path, vault: Path) -> list[str]`(사람이 읽을 로그 줄), `agent_toml(markdown: str) -> str`, `resolve_vault() -> Path`, `main() -> int`.

- [ ] **Step 1: 실패하는 테스트**: 임시 디렉터리에 볼트(`skills/a/SKILL.md`, `agents/ui-qa.md`, `rules/r.md`)와 저장소 루트를 만든다.
  - `test_links_skills_for_both_tools`: `.claude/skills/a`, `.agents/skills/a`가 볼트 `skills/a`를 가리키는 링크
  - `test_links_and_converts_agents`: `.claude/agents/ui-qa.md` 링크, `.codex/agents/ui-qa.toml`의 `tomllib` 파싱 결과가 `name == "ui-qa"`, `description`이 프런트매터 값, `developer_instructions`가 본문, `model_reasoning_effort == "medium"`, `model` 키 없음
  - `test_copies_rules_for_claude_and_links_for_codex`: `.claude/rules/r.md`는 실제 파일(링크 아님)이고 내용 같음, `.agents/rules`는 볼트 `rules` 링크; 볼트에서 지운 규칙은 `.claude/rules`에서도 사라짐
  - `test_is_idempotent`: 두 번 돌린 뒤 트리가 같음
  - `test_keeps_existing_entry_with_same_name`: `.claude/skills/a`가 다른 곳을 가리키는 링크면 그대로, 로그에 `Kept`
  - `test_removes_stale_vault_links_only`: 볼트 안 없는 경로를 가리키는 `.claude/skills/old` 링크는 지우고, 볼트 밖을 가리키는 깨진 링크는 남김
  - `test_missing_vault_is_a_noop`: 볼트가 없으면 `main()`이 0, 아무 파일도 안 생김
- [ ] **Step 2: 실행해 실패 확인**: `python3 scripts/test-link-harness.py` → `ModuleNotFoundError`/실패
- [ ] **Step 3: 구현**: `importlib`로 하이픈 파일명을 불러 테스트한다(`test-hgss-pokemon-entry.py` 방식). TOML은 `developer_instructions = """…"""`로 쓰고 본문의 `"""`와 `\`는 이스케이프한다. 프런트매터는 `---` 사이 `key: value` 줄만 읽는다(PyYAML 없이).
- [ ] **Step 4: 통과 확인**: `python3 scripts/test-link-harness.py` → `OK`
- [ ] **Step 5**: `git diff --check`

### Task 2: `make ui-check`

**Files:**

- Create: `scripts/ui-check.py`, `scripts/test-ui-check.py`
- Modify: `Makefile` (`ui-check` 대상, 도움말 `make ui-check      Run render and geometry tests for changed macOS UI files`)

**Interfaces:**

- Produces: `changed_files(root: Path) -> list[str]`(`git diff --name-only origin/main...HEAD` + `git diff --name-only HEAD` + 추적 안 된 파일; `origin/main` 없으면 앞의 것 생략), `select_suites(changed: list[str], root: Path) -> dict[str, list[str]]`(스킴 → `Target/Suite` 목록), `main() -> int`.
- 스킴 규칙: `…/Pet/Presentation/Sources/*.swift` → `PetPresentation`: 그 파일의 `struct|class|enum|extension` 타입 이름을 쓰는 `Presentation/Tests/*.swift`의 스위트 + `PetPresentationTests/HGSSVisualAuditTests`; `…/Pet/Presentation/Tests/X.swift` → `PetPresentationTests/X`; `…/Platform/DesktopPetWindow/**` → `DesktopPetWindow` 전체; `…/Platform/TokenUsageTracking/**` → `TokenUsageTracking` 전체. 스위트 이름은 테스트 파일 이름.

- [ ] **Step 1: 실패하는 테스트**(임시 루트에 가짜 Sources/Tests 파일)
  - `test_presentation_source_selects_referencing_suites`: `Sources/HGSSMenuButtonLabel.swift`(`struct HGSSMenuButtonLabel`)와 그것을 쓰는 `Tests/MenuTests.swift`, 안 쓰는 `Tests/OtherTests.swift` → `{"PetPresentation": ["PetPresentationTests/HGSSVisualAuditTests", "PetPresentationTests/MenuTests"]}`
  - `test_changed_test_file_selects_its_suite`
  - `test_platform_sources_select_whole_scheme`: DesktopPetWindow·TokenUsageTracking → 값이 빈 목록(전체)
  - `test_non_ui_changes_select_nothing`: `docs/x.md`, `services/api/...` → `{}`
  - `test_falls_back_without_upstream`: `origin/main`이 없는 임시 git 저장소에서 `changed_files`가 작업 트리 변경만 돌려줌
- [ ] **Step 2: 실패 확인**: `python3 scripts/test-ui-check.py`
- [ ] **Step 3: 구현**: `main`은 선택이 비면 `ui-check: 해당 없음 (UI 소스 변경 없음)` 출력 후 0. 아니면 `tuist generate --no-open`을 생략하고(데워진 워크스페이스 가정, 없으면 실행) 스킴마다 `xcodebuild -workspace apps/macos/PokeAIlday.xcworkspace -scheme <S> -destination 'platform=macOS' [-only-testing:…] test`를 돌린 뒤 `docs/generated/hgss-audit*/`에서 시작 시각 이후 수정된 PNG를 출력. 실패한 스킴이 있으면 1.
- [ ] **Step 4: 통과 확인**: 단위 테스트 `OK`; `HGSSMenuButtonLabel`이 있는 파일에 빈 줄을 더한 상태로 `time make ui-check` → 선택된 스위트만 돌고 PNG 경로 출력, 5분 이내. 빈 줄 되돌린 뒤 `make ui-check` → "해당 없음".
- [ ] **Step 5**: `git diff --check`

### Task 3: 렌더 측정 도우미

**Files:**

- Create: `apps/macos/Projects/Domains/Pet/Presentation/Tests/PixelMeasure.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Tests/HGSSVisualAuditTests.swift` (`menuButtonKeepsEqualInsetsAroundIconAndBadge`, `menuHeadingCentresTitleOnTheIcon`)

**Interfaces:**

- Produces: `struct PixelMeasure { init(_ image: CGImage); func color(x: Int, y: Int) -> NSColor?; func rows(inColumns: Range<Int>, where: (NSColor) -> Bool) -> [Int]; func columns(inRows: Range<Int>, where: (NSColor) -> Bool) -> [Int]; func span(_ indices: [Int]) -> ClosedRange<Int>? }`. 색은 deviceRGB, 알파 0은 `where`에 넘기지 않는다.

- [ ] **Step 1: 테스트** `PixelMeasureTests`: 10×10 투명 이미지에 (2…4, 3…6) 검은 사각형 → `rows(inColumns: 0..<10, where: isDark) == [3,4,5,6]`, `columns(...) == [2,3,4]`, `span([3,4,5,6]) == 3...6`; `pixelMeasureIgnoresTransparentPixels`: 전부 투명이면 `rows(..., where: { _ in true }) == []`
- [ ] **Step 2**: 두 메뉴 테스트의 지역 `color`/`rows` 클로저를 `PixelMeasure`로 바꾼다. 기대값은 그대로.
- [ ] **Step 3: 확인**: `xcodebuild … -scheme PetPresentation -only-testing:PetPresentationTests/PixelMeasureTests -only-testing:PetPresentationTests/HGSSVisualAuditTests test` 통과. 이어서 `HGSS.Metrics.menuSpacing`을 1 늘려 같은 명령 → 두 메뉴 측정 테스트 중 적어도 하나가 실패하는지 확인하고 되돌린다(늘린 값과 실패 테스트 이름을 spec에 기록).
- [ ] **Step 4**: `git diff --check`

### Task 4: 릴리스 사전 점검

**Files:**

- Create: `scripts/release-preflight.py`, `scripts/test-release-preflight.py`

**Interfaces:**

- Produces: `check(root: Path) -> list[str]`(실패 이유 목록, 빈 목록이면 통과), `main() -> int`.
- 점검: ① `git -C private-assets rev-parse HEAD` == `git rev-parse :private-assets` ② private-assets `ls-files`의 각 파일이 루트 같은 경로 파일과 바이트 같음 ③ `apps/macos/Projects/App/Project.swift`의 `"POKEAILDAY_UPDATES_ENABLED": "YES"` ④ 같은 파일의 `MARKETING_VERSION` 값이 `AppVersionNotice.swift`에 `case "<버전>":`로 있고, 그 case의 `L10n.t("…")` 문자열이 모두 `localization-en.json` 키 ⑤ `git status --porcelain`이 비었음.

- [ ] **Step 1: 실패하는 테스트**(임시 git 저장소와 private-assets 하위 저장소 대신, ①②⑤는 `check`에 넣을 수 있는 작은 함수 `stale_assets(root) -> list[str]`, `version_notice_missing(root) -> list[str]`, `updates_disabled(root) -> bool`로 나눠 파일 픽스처로 테스트)
  - `test_flags_stale_asset_copy`, `test_flags_updates_disabled`, `test_flags_missing_version_notes`, `test_flags_untranslated_note`, `test_passes_on_consistent_tree`
- [ ] **Step 2: 실패 확인**
- [ ] **Step 3: 구현**
- [ ] **Step 4: 확인**: 단위 테스트 `OK`; 실제 저장소에서 `python3 scripts/release-preflight.py` → 통과(작업 트리가 더러우면 ⑤만 실패하는 게 맞음)
- [ ] **Step 5**: `git diff --check`

### Task 5: `make web-deploy`

**Files:**

- Create: `scripts/web-deploy.sh`
- Modify: `Makefile` (`web-deploy`, 도움말 `make web-deploy    Build the web locally and deploy it to Vercel production (owner only)`)

- [ ] **Step 1: 구현**: `set -eu`; `trap`으로 끝날 때 `rm -rf .vercel apps/web/.vercel .env.local apps/web/.env.local apps/web/.gitignore`와 `git checkout -- .gitignore`(CLI가 고친 경우만, `git diff --quiet .gitignore` 확인). `make private-assets` → `npx -y vercel@latest link --yes --project pokeailday --scope ybchars-projects` → `pull --yes --environment=production` → `build --prod` → `deploy --prebuilt --prod`. 끝에 `pokeailday.com`·`pokeailday.vercel.app`의 `/releases/latest.json`을 `cmp`로 `apps/web/public/releases/latest.json`과 비교하고 `pokeailday.vercel.app/`이 308인지 확인. 로그아웃 상태면 `npx vercel login` 안내 후 1.
- [ ] **Step 2: 확인**: `sh -n scripts/web-deploy.sh`. 실제 배포는 하지 않는다(사용자 요청 때 실행).

### Task 6: 저장소 문서 연결

**Files:**

- Modify: `AGENTS.md` (Agent and hook policy 아래 단락)
- Modify: `docs/operations/agent-development-harness.md` (하네스 층 표, 볼트 연결, Codex 경로, `ui-check`, `release-preflight`, `web-deploy`)
- Modify: `docs/specs/README.md`(이 spec 줄), spec Status `Implementing`, spec의 `release-preflight.sh` → `scripts/release-preflight.py`
- Modify: `docs/operations/app-updates.md` 릴리스 순서 앞에 `python3 scripts/release-preflight.py`, 배포에 `make web-deploy`

- [ ] **Step 1: `AGENTS.md` 단락**(영어, 기존 문체):

```
## Local harness (optional)

`make claude-setup` installs the owner's harness from the Obsidian vault when it exists. Claude Code loads `.claude/rules/` itself. Other agents: before editing these paths, read the matching rule in `.agents/rules/`; skip this when the folder is absent.

| Path | Rule |
| --- | --- |
| `apps/macos/Projects/Platform/DesktopPetWindow/**`, pet display views | `pet-window.md` |
| `apps/macos/Projects/Domains/Pet/Presentation/Sources/**` | `hgss-ui-layout.md` |
| `apps/macos/Projects/Platform/TokenUsageTracking/**` | `session-activity.md` |
| `**/localization-*.json`, `**/L10n.swift` | `localization.md` |
```

- [ ] **Step 2: 확인**: `make layout-check` 통과, `git diff --check`

### Task 7: 볼트 하네스 내용

**Files (볼트, git 밖):** `~/Documents/Obsidian Vault/projects/PokeAIlday/harness/`

- `README.md`: 하네스 정의(spec의 층 표), 작성 규칙 7개, 평가 시나리오 3개와 실행 명령, 바꾼 뒤 `make claude-setup` 재실행
- `rules/pet-window.md`, `rules/hgss-ui-layout.md`, `rules/session-activity.md`, `rules/localization.md`: 프런트매터 `paths`(AGENTS.md 표와 같은 경로), 본문은 "반복된 것(근거 커밋 해시)", "지킬 것", "확인" 세 절. 확인 절은 `make ui-check` 또는 스킴 테스트 명령
- `skills/pokeailday-ui-check/SKILL.md`, `skills/pokeailday-release/SKILL.md`, `skills/pokeailday-hgss-parity/SKILL.md`
- `agents/ui-qa.md`: 프런트매터 `name`, `description`, `tools: Read, Glob, Grep`, `model: sonnet`; 본문은 입력(PNG 경로·규칙·바뀐 화면), 금지(빌드·앱 실행·파일 수정), 출력 형식(P0/P1 목록, 각 항목에 PNG 이름·기대값·실제값·고칠 곳)

- [ ] **Step 1**: 파일 작성. 근거 커밋은 `git log --format='%h %s' --grep=<키워드>`로 찾아 넣는다.
- [ ] **Step 2: 설치 확인**: `make claude-setup` 두 번 → spec 기준 1의 경로가 생기고, `git status --short`에 하네스 파일 없음, 기존 공용 스킬 링크 수 그대로(`ls .claude/skills | wc -l` 전후 비교 + 3).
- [ ] **Step 3**: 메모리 `hgss-parity-iterate-to-zero.md`에 "절차는 볼트 스킬 `pokeailday-hgss-parity`" 한 줄.

### Task 8: 두 도구에서 평가

- [ ] **Step 1: Claude**: 시나리오마다 `claude -p --permission-mode plan "<시나리오>. 어떤 스킬을 쓰고 첫 행동이 무엇인지만 답하고 파일은 바꾸지 마."` → 기대한 스킬과 첫 행동인지 기록
- [ ] **Step 2: Codex**: 같은 문장을 `codex exec --sandbox read-only "<…>"`로. 그리고 `codex exec --sandbox read-only "이 저장소에서 쓸 수 있는 pokeailday 스킬과 커스텀 에이전트, HGSS 화면을 고치기 전에 읽을 규칙 파일을 말해 줘"`
- [ ] **Step 3**: 틀린 시나리오가 있으면 해당 스킬 `description`을 고치고(트리거 단어 앞으로) 그 시나리오만 다시. 결과 표를 spec Evidence에 기록하고 Status를 확인 범위에 맞게 갱신.
- [ ] **Step 4**: 최종 `git diff --check`, `git status`; 커밋은 사용자에게 묻는다.
