# Local Token Usage Tracking Design

## Intent

Show the local Claude Code and Codex CLI token activity that will later drive
PokeAIlday experience. The app must not send, save, or display conversation
content.

## Chosen approach

Use local JSONL logs. A server-usage/OAuth approach could expose subscription
quota but would require credentials and network requests; it is not needed for
experience earned from local coding sessions. Reading the logs locally works
offline and keeps all conversation content on the machine.

## Data sources

- Claude Code: `~/.claude/projects/**/*.jsonl`; use only each `assistant`
  record's `message.usage` numeric fields.
- Codex CLI: `~/.codex/sessions/**/*.jsonl`; use only each
  `token_usage_record` record's `payload.usage.total_tokens` value.
- Claude Desktop and ChatGPT consumer-app conversations are not a data source.
  They do not have a supported, request-level local token log that can be
  automatically and safely attributed to XP.

## Rules

- Claude growth tokens include input and output only; cache-read and cache-creation are excluded.
  Repeated message IDs contribute only their increase. Codex cumulative events contribute only
  their increase after subtracting cached input. See [growth v3](2026-11-05-token-growth-v3.md).
- Codex tracked tokens are the reported `total_tokens` values.
- Recursively scan every JSONL session under each supported root. This includes
  independently logged subagents and parallel sessions, regardless of which
  terminal application launched them.
- This guarantee applies only to logs written under the same macOS user's
  supported local roots. Remote SSH hosts, containers, and alternate home
  directories require an explicit future source adapter; they must never be
  silently treated as measured.
- A file is counted once per scan and retained with its byte offset. On later
  scans, read only appended bytes; never replay an already counted record.
- Do not infer de-duplication across distinct session files: each provider
  token-usage record represents independently billed work and must be counted
  once when it appears in its own session log.
- Malformed lines, inaccessible files, and unknown record types are ignored.
- Scan every two seconds while the app runs so the desktop pet can react to
  newly observed supported-agent activity. The per-file byte offset keeps
  steady-state scans incremental; a scan replaces the displayed all-time
  snapshot and does not persist transcript content.
- `GPT` in the UI means Codex CLI. ChatGPT consumer-app usage is out of scope.
- Public product copy must state that Claude Desktop and ChatGPT consumer-app
  conversation tokens are not automatically measured. Separate capped Desktop activity XP is defined in [Desktop companion growth](../archive/specs/2026-11-06-desktop-companion-growth.md).

## Architecture

- `PetDomain` owns `TokenUsageSnapshot` and provider-neutral values.
- `TokenUsageTracking` is an infrastructure module that parses and scans local
  files, depending only on `PetDomain`.
- `PokeAIlday` composes the reader in an observable store.
- `PetPresentation` displays the snapshot but knows nothing about file paths.

The app owns one scan through `TokenUsageScan`. A two-second refresh while a
read is still running is skipped; cancellation suppresses delivery but retains
ownership until the blocking read finishes. No line-size cutoff is added.
See [runtime and memory boundaries](../architecture/macos-runtime.md).

## Non-goals

- OAuth, server quota, pricing, token-cost calculations, user accounts, XP
  awarding, or asset changes.
