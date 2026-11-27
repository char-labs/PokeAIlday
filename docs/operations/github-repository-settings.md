# GitHub 저장소 설정 (오너용)

[기여 가이드](../../CONTRIBUTING.md)의 절차를 GitHub 설정으로 강제하는 방법이에요. 목표는 다음 세 가지예요.

- `main`은 PR로만 바뀌고, 오너 승인과 CI 통과가 필요하다.
- Write 권한의 기여자는 `main`에 직접 푸시하거나 PR을 머지할 수 없다.
- 오너(저장소 Admin)는 지금처럼 머지하고 직접 커밋할 수 있다.

## 먼저 확인할 것: 요금제

브랜치 규칙(Rulesets, 브랜치 보호)은 **공개 저장소**라면 Free 요금제에서도 쓸 수 있어요. **비공개 저장소**에서는 GitHub Team 이상이 필요해요. 2026-11-27 기준 `char-labs`는 Free 요금제이고 이 저장소는 비공개예요. 그래서 아래 설정은 저장소를 공개하거나 Team으로 올린 뒤에 적용할 수 있어요.

## 1. 기여자 권한

| 기여자                          | 권한            | 할 수 있는 것                                  |
| ------------------------------- | --------------- | ---------------------------------------------- |
| 처음 오는 사람, 대부분의 기여자 | 권한 없음(포크) | 이슈 작성, 포크에서 작업 후 PR                 |
| 꾸준히 기여하는 사람            | Write           | 저장소 안에 브랜치를 만들고 PR, 이슈 라벨 정리 |
| 오너                            | Admin           | 승인, 머지, 설정                               |

**Settings → Collaborators and teams → Add people**에서 Write로 초대해요. Maintain·Admin은 주지 않아요.

Write 권한만으로는 브랜치 규칙이 없으면 PR을 머지하고 `main`에 직접 푸시할 수 있어요. 그래서 아래 2번의 규칙이 꼭 필요해요.

## 2. `main` 브랜치 규칙 (Ruleset)

**Settings → Rules → Rulesets → New ruleset → New branch ruleset**

| 항목               | 값                                               |
| ------------------ | ------------------------------------------------ |
| Ruleset name       | `main`                                           |
| Enforcement status | Active                                           |
| Bypass list        | **Add bypass → Repository admin** (Always allow) |
| Target branches    | **Add target → Include default branch**          |

켤 규칙:

| 규칙                                                               | 설정                                                 | 이유                                                                                                                                  |
| ------------------------------------------------------------------ | ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| **Restrict updates**                                               | 켬                                                   | **핵심이에요.** 우회 목록(Admin)만 `main`을 바꿀 수 있어요. PR 머지도 `main`을 바꾸는 일이라 Write 기여자는 머지 버튼을 쓸 수 없어요. |
| Restrict deletions                                                 | 켬                                                   | `main` 삭제 금지                                                                                                                      |
| Block force pushes                                                 | 켬                                                   | 기록 덮어쓰기 금지                                                                                                                    |
| Require a pull request before merging                              | Required approvals `1`                               | 오너 승인 없이는 머지 불가                                                                                                            |
| ↳ Dismiss stale pull request approvals when new commits are pushed | 켬                                                   | 승인 뒤 새 커밋을 올리면 다시 승인 필요                                                                                               |
| ↳ Require review from Code Owners                                  | 켬                                                   | [CODEOWNERS](../../.github/CODEOWNERS)의 오너 승인이 필요                                                                             |
| ↳ Require approval of the most recent reviewable push              | 켬                                                   | 마지막 푸시를 다른 사람이 승인해야 함                                                                                                 |
| ↳ Require conversation resolution before merging                   | 켬                                                   | 리뷰 댓글이 모두 해결돼야 함                                                                                                          |
| Require status checks to pass                                      | `changes`, `macos`, `web`, `api`, `contract`, `docs` | CI 통과 필요. 바뀐 경로가 없어 건너뛴 작업은 통과로 쳐요.                                                                             |

Admin은 우회 목록에 있어서 오너는 지금처럼 `main`에 직접 커밋하고 머지할 수 있어요. 다만 Restrict updates는 머지도 막기 때문에, 오너가 머지할 때도 PR 화면에 "Merging is blocked"와 **Merge without waiting for requirements to be met (bypass rules)** 체크박스가 보여요. 이 표시는 정상이에요. 승인과 CI 통과를 직접 확인한 뒤 체크하고 머지해요. 오너가 올린 PR은 승인해 줄 사람이 없으니 같은 방법으로 머지해요.

### 같은 설정을 명령으로 만들기

```sh
gh api -X POST repos/char-labs/PokeAIlday/rulesets --input - <<'JSON'
{
  "name": "main",
  "target": "branch",
  "enforcement": "active",
  "bypass_actors": [{ "actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always" }],
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "update", "parameters": { "update_allows_fetch_and_merge": false } },
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "pull_request", "parameters": {
        "required_approving_review_count": 1,
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": true,
        "require_last_push_approval": true,
        "required_review_thread_resolution": true } },
    { "type": "required_status_checks", "parameters": {
        "strict_required_status_checks_policy": false,
        "required_status_checks": [
          { "context": "changes" }, { "context": "macos" }, { "context": "web" },
          { "context": "api" }, { "context": "contract" }, { "context": "docs" } ] } }
  ]
}
JSON
```

`actor_id: 5`는 Repository admin 역할이에요.

### 예전 방식(Branch protection rules)을 쓴다면

**Settings → Branches → Add classic branch protection rule**, Branch name pattern `main`:

- Require a pull request before merging, Require approvals `1`, Dismiss stale approvals, Require review from Code Owners
- Require status checks to pass
- **Restrict who can push to matching branches**를 켜고 오너만 넣어요. 이 옵션은 조직 저장소에만 있고, PR 머지도 막아요.
- Do not allow bypassing the above settings는 끈 채로 둬요. 켜면 오너도 직접 커밋할 수 없어요.

Ruleset과 예전 방식을 함께 쓰면 두 규칙이 모두 적용돼요. 하나만 쓰는 게 관리하기 쉬워요.

## 3. 그 밖의 설정

**Settings → General → Pull Requests**

- Automatically delete head branches 켬
- Always suggest updating pull request branches 켬
- 머지 방식은 오너가 고르면 돼요. 커밋을 단위로 남기려면 Merge commit이나 Rebase, PR 하나를 커밋 하나로 남기려면 Squash만 켜요.

**Settings → Actions → General → Fork pull request workflows from outside collaborators**

- **Require approval for first-time contributors** 이상으로 둬요. 처음 온 사람의 PR은 오너가 확인한 뒤에 CI가 돌아요.

**라벨** (이슈 템플릿이 쓰는 라벨이에요. 없으면 템플릿의 라벨은 무시돼요)

```sh
gh label create "status: needs-triage" --color FBCA04 --description "오너 검토 전. 작업 시작 금지"
gh label create "status: approved"     --color 0E8A16 --description "범위 합의됨. 담당자가 작업"
gh label create "status: needs-info"   --color D4C5F9 --description "오너 질문에 답 필요"
```

## 4. 설정 확인

Write 권한의 테스트 계정으로 확인해요.

1. `main`에 직접 푸시하면 거절돼요.
2. 테스트 계정이 연 PR에서 머지 버튼이 막혀 있어요. 승인과 CI가 통과한 뒤에도 막혀 있어야 해요.
3. 오너 계정에서는 같은 PR을 승인 뒤 머지할 수 있어요.

## 5. 에셋 저장소 (`char-labs/PokeAllDay-assets`)

`private-assets` 서브모듈은 원작 그림을 담고 있어서 **본 저장소를 공개해도 비공개로 둬야 해요.** 그래서 이 저장소에 브랜치 규칙을 걸려면 GitHub Team 이상이 필요해요. 기여 절차는 이 저장소의 `CONTRIBUTING.md`에 있어요.

| 설정        | 값                                                                                                                                                            |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 기여자 권한 | 원작 그림을 다루는 사람만 Write로 초대해요. 포크 PR을 받으려면 Settings → General → Allow forking을 켜요(조직 설정에서도 비공개 저장소 포크를 허용해야 해요). |
| Ruleset     | 본 저장소 2번과 같아요. 이 저장소에는 CI가 없어서 **Require status checks to pass**만 빼고 `required_status_checks` 규칙도 빼요.                              |
| 이슈        | Settings → General → Features에서 Issues를 꺼요. 이슈는 본 저장소에서만 받아요.                                                                               |

에셋 저장소의 `CONTRIBUTING.md`와 `.github/`는 그림이 아니어서 `make private-assets`가 본 저장소로 복사하지 않아요. 릴리스 사전 점검(`scripts/release-preflight.py`)도 이 파일들은 비교하지 않아요.

## 강제되지 않는 것

- "승인된 이슈에서만 작업한다"는 GitHub 설정으로 막을 수 없어요. 오너가 리뷰할 때 PR의 `Closes #`가 `status: approved` 이슈를 가리키는지 확인해요.
- Admin 권한을 가진 사람은 우회 목록에 있어서 규칙을 지나갈 수 있어요. Admin은 오너만 가져요.
