# Windows app rules

Read this before changing anything under `apps/windows/`. The product scope is in [the Windows spec](../../docs/specs/2026-12-06-windows-app.md); the language decision is [ADR-0003](../../docs/adr/0003-windows-app-language.md).

The pet is always running. A change that adds a bottleneck, a side effect, a slow leak or a moment where Windows marks the app "Not responding" is a defect even if the feature works. Every slice must keep these rules and pass the checks below before it is called done.

## Never stall the UI thread

- The UI thread only runs the message loop and quick handlers. File reads, DPAPI sealing, `sync_all`, directory walks, network, `sleep`, `join` and waiting on a channel belong to a worker (`watch.rs` reads transcripts, `saver.rs` writes the save). The only joins on the UI thread are on exit and session end (`Saver::finish`).
- Never hold the `APP` borrow across a call that runs a modal loop or pumps messages (`TrackPopupMenu`, `DestroyWindow`, `MessageBox`, `TaskDialogIndirect`). Release it, run the call, then borrow again (`show_menu`). A message that cannot borrow must not be lost: `WM_APP_USAGE` is re-posted.
- Workers talk to the UI only with `PostMessageW`, never `SendMessageW`.

## No polling, no wasted wake-ups

- No fixed-interval timers at rest. Timers exist only while needed (dance while working and visible, the coalesced save) and use `SetCoalescableTimer`. When a turn goes quiet is decided by the transcript thread, which waits only until the next such moment (`Activity::next_change`) or a command process's exit handle.
- Folders are watched with `ReadDirectoryChangesW`. Only a folder that does not exist yet is retried, every 30 s. Writes to a file that stays open (Codex rollouts, OpenCode and Cursor databases) are announced late or never: `watch.rs` asks those files every 2 s only while a turn in them is open, and at rest only on a prompt-history change, a foreground change or that retry.
- Stop drawing when hidden, when the display is off and when the session is locked. Slow down on battery or energy saver.

## Bounded memory, released resources

- Launch records transcript sizes only (`Scan::Baseline`); history is never parsed, except one bounded tail read (2 MiB) of live or recently changed transcripts to restore running commands (`catch_up`), which earns nothing. Per-file state is compacted after 11 quiet minutes and dropped when the file is deleted. Keep the leak tests in `usage.rs` passing when the reader changes.
- Keep one decoded picture (the current species, unscaled). Scaled pixels and every GDI object made in `draw` are released before it returns.
- Every handle, power/session registration, timer and tray icon created has a matching release on the exit path (`App::close`, `Watch::drop`).
- The exe must load on every Windows 10 build. Look up any API newer than Windows 10 1507 with `GetProcAddress` and fall back (`window_dpi`); a static import of one stops the app from starting at all. Version behaviour is listed in the spec under "Windows 버전별 동작".
- No async runtime, no GUI framework, no new dependency without a reason the spec records.

## Failures stay contained

- A worker panic must not take down the app: keep the default `panic = "unwind"` profile. Do not `unwrap` values from files, transcripts, the save or Win32 calls; skip and continue.
- A failed save keeps the previous file and retries; progress stays in memory.

## Checks

- Mac or any OS: `make windows-check` (core tests, clippy for both the host and the Windows target).
- Windows: `apps/windows/scripts/soak.ps1` runs the release build in an isolated profile, writes transcript rows, and fails on a hang (no reply within 2 s), memory or handle growth, idle CPU, or an exit that does not save. Run it on a Windows machine or VM for every `apps/windows/**` change; there is no CI. Report its numbers in the slice's QA note.
- If a change cannot be measured on Windows yet, say so in the handoff; do not claim the efficiency criteria are met.
- A version bump in `Cargo.toml` adds that version's Lounge TV news (`update.rs` `NEWS_BY_VERSION`, with English in `l10n.rs`); `the_tv_shows_this_version_s_news` fails without it.
