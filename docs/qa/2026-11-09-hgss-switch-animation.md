# Switch playback verification

Scope: [spec](../archive/specs/2026-11-09-hgss-switch-animation.md), local macOS build.

## Evidence

- PetDomain:264 tests passed, including4 new switch receipt tests. Voluntary recall/send identity and ball, pre-hazard snapshot, one opponent move, unchanged inventory; faint replacement/Baton Pass without duplicate recall; rejected selections; legacy captureBall decode.
- GameSyncClientTests:20 tests passed, including new switch transaction/queue/repeated-input/save test. Existing atomic-save failure coverage remains green.
- Targeted presentation:6 tests passed across switch/capture timelines, including18 switch scene renders. Both actor sides, recall/drag/send phases, HUD timing72, reduced motion; shared original ball sprite extraction keeps capture tests green.
- Release build passed. Installed canonical app executable and PetDomain framework SHA256 match build product; deep strict codesign verification passed. App launched and real party panel observed. Real save was not replaced with QA data.
- Isolated `com.pokeailday.macos.switchqa` native UI: Charizard→Pikachu→Charizard voluntary switching. Recall, old HUD exit, ball opening, incoming sprite and HUD return observed in sequential screenshots; opponent Splash once; Return through effect page returns commands.
- Isolated faint replacement: Charizard HP0/pending switch→Pikachu from Great Ball; no old recall; command screen returns automatically. Opponent Splash PP remains40 and pending switch clears.
- Screenshots/fixtures: `build/ux-review/switch/`. `native-sequence-1.png` old HUD exit; `native-sequence-3.png` ball opening; `native-sequence-4.png` incoming HUD; `native-fainted-1.png` Great Ball; `native-fainted-2.png` sprite release; `native-fainted-5.png` commands. Renderer images use `render-*.png`.
- `git diff --check` passed. Impeccable detector scanned3 Swift files; regex-only scan has no browser contrast/layout coverage. Native pixel inspection supplies visual evidence.

- Full `make macos-test` passed: all7 schemes, including all467 moves rendered for both actors (934 actor/move variants). Log `/tmp/switch-full-macos.log`.

## Source and limits

Pinned pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`: sub0009 SwitchMon, sub0091 ForceSwitchOrFlee, sub0114 BatonPass. Source sequences reviewed; original NARC8 ball cells reused. Travel/scaling/flash are reconstructed in the native renderer; not an exact overlay07 task interpreter. No audio. Korean recall text is localized intent, not certified Korean ROM transcription. Initial encounter entry and trainer portrait throw animation are outside this slice. Gym replacement/forced switch/Baton Pass are wired and covered by domain regression plus both-side timeline renders, but not separately exercised through native UI in this run.

## 2026-11-09 follow-up

[Current follow-up evidence](2026-11-09-battle-follow-ups.md) supersedes the old native blockers/coverage gaps and historical missing-task lists where explicitly stated. Original-frame parity remains unclaimed.
