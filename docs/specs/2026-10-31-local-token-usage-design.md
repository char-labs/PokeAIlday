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

## Rules

- Claude tracked tokens are the sum of input, output, cache-read, and
  cache-creation token fields present in assistant usage records.
- Codex tracked tokens are the reported `total_tokens` values.
- Malformed lines, inaccessible files, and unknown record types are ignored.
- Scan every 30 seconds while the app runs. A scan replaces the displayed
  all-time snapshot; it does not persist transcript content.
- `GPT` in the UI means Codex CLI. ChatGPT consumer-app usage is out of scope.

## Architecture

- `PetDomain` owns `TokenUsageSnapshot` and provider-neutral values.
- `TokenUsageTracking` is an infrastructure module that parses and scans local
  files, depending only on `PetDomain`.
- `PokeAIlday` composes the reader in an observable store.
- `PetPresentation` displays the snapshot but knows nothing about file paths.

## Non-goals

- OAuth, server quota, pricing, token-cost calculations, user accounts, XP
  awarding, or asset changes.
