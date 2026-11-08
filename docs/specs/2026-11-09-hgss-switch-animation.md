# HGSS switch / send-out playback

Status: Verified within the documented scope on 2026-11-09; approved by the user's implementation request. See QA for native coverage and original-frame limitations.

Observed: local switching emits only a new Pokemon snapshot and one text page; no recall, ball or entry motion. Preserve prior uncommitted changes and real saves.

Scope: immutable local transition receipts for voluntary recall/send-out, fainted replacement (send-out only), forced drag-out, Baton Pass (already departed, send-out only), and gym opponent replacements. Snapshot outgoing appearance before temporary forms restore and incoming state before hazards/entry abilities. Preserve Pursuit interception, one opponent action for voluntary switches, no free opponent action for faint replacements, hazards/abilities/XP participation and atomic save/duplicate command behavior. Rejected switches emit no successful transition. Do not animate recall of an already fainted Pokemon.

Visual thesis: one continuous recall -> offscreen HUD -> ball arc/open -> original front/back sprite release -> HUD slide-in. Use existing original NARC8 ball cells. Source SwitchMon sub0009 waits72 frames after send-out before sliding the healthbar and then checks hazards. Reconstruct travel/scale/flash motion; do not claim exact overlay07 frame parity or Korean verbatim copy. Auto-advance cosmetic transition pages after playback, lock duplicate inputs, respect reduced motion, never reroll or spend a ball. No audio. Record an optional captureBall for future catches, existing saves default visually to Poke Ball without migration.

Sources: pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd sub0009 SwitchMon, sub0091 ForceSwitchOrFlee and sub0114 BatonPass. Existing original ball provenance: Resources/CaptureBalls/HGSSCaptureBalls.json.

Verify domain variants, order before hazards/entry effects, forms/Pursuit, no extra turn/stock, save failure, pure timeline phases, reduced motion, renderer actor sides and ball variants. Build and native isolated voluntary/fainted replacement E2E; save screenshots and update current knowledge. Initial wild encounter entrance remains the existing scene transition; no initial-encounter rewrite or trainer portrait animation.

Implementation and scoped verification evidence: [QA](../qa/2026-11-09-hgss-switch-animation.md). Original-frame equivalence remains unclaimed.
