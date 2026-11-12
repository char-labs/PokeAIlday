> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Agent Activity Pet Animation Design

> 현재 macOS 앱의 춤과 전면 앱 기반 보상은 [2026-11-11 작업 반응 정책](2026-11-11-confirmed-agent-activity.md)을 따른다. 아래 내용은 이전 정책이며, 서버 호환 동작과 기존 저장값은 보존한다.

> 2026-11-06 변경: Desktop의 활동·성장 제외 문구는 [동행 성장 설계](2026-11-06-desktop-companion-growth.md)로 대체한다. 정확한 Desktop 토큰은 미측정이며, 앱 활성·유휴 기반 춤과 제한된 활동 XP를 지원한다. 아래 기존 설계는 CLI 경로의 기준을 보존한다.

## Intent

Make the floating pet visibly react when supported local coding-agent work
produces new token-usage records. The feedback must feel playful without
claiming that PokeAIlday can observe an arbitrary prompt submission.

## Chosen approach

Use a token-reader observation containing the all-time token snapshot and the
positive token amount parsed since its previous scan. The app establishes a
baseline at launch, then treats later positive observations as recent agent
activity for four seconds. It scans every two seconds while the floating pet is
running; scans remain incremental and never retain transcript text.

The presentation receives one provider-neutral `isAgentActive` boolean. It
uses a continuous SwiftUI dance (vertical bounce, gentle rotation, and small
pixel-style activity marks) and honors Reduce Motion. The normal resting
sprite remains the fallback for every species.

## Sprite policy

- Reuse the bundled Gen 1 sprite sheets; do not download or generate Pokémon
  art for this feature.
- The source atlas does contain multiple pose frames, but their raw order has
  no application-owned semantic animation contract.
- The MVP therefore uses the already verified resting frame plus view
  transforms. A future, manually reviewed per-species animation manifest may
  opt selected species into frame swapping.
- Pixel activity marks are composed from SwiftUI primitives, so no additional
  asset provenance is needed.

## Rules

- A new valid Claude Code or Codex CLI usage record begins or extends the
  four-second activity window.
- The initial snapshot only establishes the baseline; historical records must
  not trigger an activity animation on launch.
- Nested and parallel session logs participate because the existing recursive
  reader observes every supported JSONL file.
- A malformed, inaccessible, truncated, or zero-token record must not make the
  pet active.
- "Active" means new supported usage was observed, not that a prompt-click was
  directly observed. Claude Desktop and ChatGPT consumer apps remain outside
  this signal.
- Changes to token totals still drive game progress. A scan that leaves game
  state unchanged must not issue an unnecessary save/sync.

## Non-goals

- Process inspection, keyboard capture, terminal scraping, prompt/response
  collection, or consumer-app token measurement.
- A full semantic animation set for all 151 species.
