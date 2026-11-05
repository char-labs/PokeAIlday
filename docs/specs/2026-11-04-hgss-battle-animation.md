# HGSS battle animation

> Screen layout, native front/back sprites, entry playback and integer-scale dual battle displays are superseded by the [2026-11-05 reproduction spec](2026-11-05-hgss-battle-reproduction.md). The server receipt, outcome and cancellation requirements below remain current. See [research and actual fidelity](../design/hgss-battle-reference.md).

Implement the requested HGSS battle presentation on the fixed 512×384 canvas. Preserve server-owned mechanics. Do not launch the macOS app. Reuse the reference design system and offscreen verification workflow.

## References and fidelity

- Original attack-message/animation sequencing: https://github.com/pret/pokeheartgold/blob/master/files/battledata/script/subscript/subscript_0001_UseMove.s
- Original battle layout and commands: https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_SoulSilver

Reconstruct the two opposing sprites/platforms, HP panels, message box and pixel contact impact. Use quantized sprite movement and an authored impact sprite pattern, not gradients or modern particle blur. ROM animation scripts, sounds and effect atlases are not imported; this is a reference-guided recreation, not verified frame-for-frame equality. Tackle and Wing Attack have dedicated profiles. The subsequent [move-policy implementation](2026-11-04-hgss-move-policy.md) adds named move mappings to shared flame, water, electric, leaf, ice and psychic profiles, with server-authoritative damage and effects. These profiles are authored reconstructions rather than individual ROM animation scripts.

## Server contract

Successful battle commands may append optional `presentation` to the existing save response. It contains command ID, pre-action player/opponent snapshots and an ordered list of move, capture, recovery and faint events. Each event includes side and before/after/maximum HP; capture includes the server's actual shakes and success. This metadata is stored in the existing command receipt, not in the canonical save. Retrying an identical command returns identical metadata; save GET/conflict responses do not replay animations. Old clients and old receipts without this field continue to work.

For move events, `side` is the attacker and HP belongs to the opposite side. For other events, `side` is the affected Pokémon. Four successful catch checks are displayed as three physical ball shakes and success; failed checks display the actual 0–3 shakes. No extra checks or chances are simulated in the client. Bench-target recovery currently emits the active opponent's counterattack, but not an on-stage healing effect for the off-stage target.

## Playback

Commit canonical game state immediately on response; render temporary before-state snapshots while the sequence runs. Never predict damage, catch probability, counterattacks or victory from display strings. Disable further battle input during network requests and playback. Use frame profiles from a bundled, versioned JSON catalog. Unmapped attacks use a generic contact impact while preserving the actual move name. Capture failure then counterattack must preserve event order. A final KO/catch retains its pre-action opponent sprite until playback completes.

Reduce Motion removes lunges, shaking and hit flashes while retaining a brief text/HP update. Cancel tasks on screen exit/background/dismissal; reconcile immediately to canonical state. Reopening or receiving the same receipt must not replay it. Replacing an in-flight presentation cancels the earlier sequence. Missing/malformed metadata or missing profiles must fall back to the current canonical battle view, with no fabricated result.

The desktop pet lives in an AppKit nonactivating panel, so SwiftUI ScenePhase/app activation is not a playback prerequisite. The visible popover may animate while another app is frontmost. Actual app hiding, system sleep, popover dismissal or navigation cancel playback; wake/unhide does not replay a consumed receipt. Missing animation profiles use the bounded generic impact profile; malformed event metadata skips animation while preserving the decoded canonical save.

## Checks

Server tests cover ordered move/counterattack/faint events, actual capture outcome and receipt idempotency. Swift tests cover decoding, timeline boundaries, reduced motion, unknown move fallback, deduplication and offscreen impact rendering. Run API tests, OpenAPI lint, macOS tests/build and layout checks. Do not claim all HGSS move animations or original sound/back sprites are present.

Presentation tests also export `docs/generated/hgss-audit/battle-demo.gif` using illustrative local data. This is a deterministic offscreen animation preview; it does not launch the app or test live network interaction. The original single-screen port used a 244pt stage, 44pt message area and 96pt command area; the reproduction spec now supersedes that layout. Unknown techniques retain their original identifier for the generic impact profile, while the Korean UI displays `알 수 없는 기술` when no registered Korean name exists. No fabricated type effect is assigned.
