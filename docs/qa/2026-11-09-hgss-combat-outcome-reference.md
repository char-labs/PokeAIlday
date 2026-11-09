# HGSS combat outcomes and particle timing reference

Status: verification performed; multi-hit presentation parity fails. Product combat behavior was not changed by this verification.

## Scope and evidence

This follows the [original reference audit](2026-11-09-original-frame-reference.md) and the [approved animation intent](../specs/2026-11-07-hgss-original-move-animations.md). It distinguishes actual original battle-controller execution from direct renderer commands.

The original fixture ROM SHA1 remains `b8cdc0ccd8bbf598c24233409e7bc495ead2fac4`, derived from the previously hash-verified canonical build. The software core SHA256 remains `2bdaaab15e8072d63c0966005d3060a6bc329469f31c8670b4b3b6aa46fee97e`. Source and original logic are pinned to `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.

`capture-hgss-battle-outcomes.py` restores the saved original battle-menu state, writes scenario moves and accuracy/evasion stages through published fixture pointers, then uses ordinary A-button inputs. It never issues renderer command2, writes result flags, HP or hit counts, or replaces battle/animation code. These are adapted scenario captures, not an unmodified cartridge playthrough. Move slots retain sufficient PP from the saved fixture; this verifies consumption, not move-specific starting PP capacity.

The frontend's `battle` command records2,200 video frames per case, every-frame battle state/HP/PP/animation trace and every-other-frame PNGs. Field offsets are specific to the pinned original BattleContext/BattleMon layout. Result flags are original `MOVE_STATUS_MISSED=1` and `MOVE_STATUS_NO_EFFECT=8`. Actor0 is Charizard42, actor1 Venusaur100, both male; day/grass Route29. No personal save or shipping app resources contain the emulator/ROM.

## Observed combat results

| Scenario | Original battle result | App local battle result | Verdict |
| --- | --- | --- | --- |
| Charizard Tackle, accuracy−6/evasion+6 | Flag1; no Tackle animation; target HP285 unchanged | With deterministic seed777, miss message; no Tackle animation step; HP unchanged | Outcome/presentation gating agrees |
| Venusaur Earthquake against Flying Charizard | Flag8; no Earthquake animation; player HP123 unchanged | Immunity message; no Earthquake animation step; HP unchanged | Outcome/presentation gating agrees |
| Charizard Double Kick | Two animation starts, two target HP updates285→281→279 | One animation step and one combined damage update | FAIL: per-hit presentation missing |
| Charizard Bullet Seed | This RNG draw selects two hits; two animation starts, HP285→284→283 | One animation step and one combined damage update | FAIL: per-hit presentation missing |

PP is consumed once for each selected move in both implementations. Original and app combat RNG and generated stats differ; damage amounts, RNG streams and hit-count distributions are not certified equal by this table. App local battle execution is recorded by `scripts/hgss-battle-outcome-probe.swift`, compiled against the testing-enabled Debug PetDomain framework. It calls the same `LocalCombat.turn` used by the app and records `LocalBattleStep` output. This is not a new native-window UI recording.

Root cause of the multi-hit failure: `LocalCombat.attack` multiplies one calculated damage value by2 or the selected hit count, applies target HP once, and emits one move announcement. `PetView` plays one receipt for that step. Original battle flow re-enters the move animation and HP update for each hit. A renderer-only repetition would invent intermediate HP and cannot close this gap. Correction needs explicit per-hit combat receipts, with original per-hit critical/damage, substitute, faint, contact-ability, item, stop and PP semantics. This verification does not silently change those domain rules.

The captured Bullet Seed draw is two hits only. Three-to-five hits, early KO, interrupted multi-hit, substitute transitions, contact abilities and other immunity mechanisms remain uncovered by original battle capture.

## Particle RNG and timing experiment

`gSPLRandomState` resolves to `0x021d4718` in this fixture's `main.nef`; this address must be resolved again after any rebuild. An additional eight direct-renderer contexts (moves24/53/93/331 on both sides) set only this presentation RNG to1 before playback, matching the app simulator's seed. This does not normalize combat RNG. The capture manifest records the setup separately.

Twenty-two selected image samples were measured at explicit display alignment hypotheses. The existing comparator default remains lag1; `--main-tick-lag 2` is an additional experiment, not a global runtime timing correction. A ±4-main-tick sweep found lag2 preferable for all selected noninitial dynamic samples. Initial Confusion background is better at lag0/1, showing why one best-fit time shift cannot certify every graphics plane.

| Sample | Original RNG, lag1 RMS | SPL seed1, lag1 RMS | SPL seed1, lag2 RMS |
| --- | --- | --- | --- |
| Flamethrower player tick86 |30.30|26.77|7.27|
| Flamethrower opponent tick86 |34.11|32.02|7.03|
| Confusion player tick25 |23.29|23.29|5.61|
| Confusion opponent tick25 |25.20|25.20|5.66|
| Double Kick player tick6 |47.52|46.36|26.42|
| Bullet Seed player tick22 |45.29|44.39|26.44|

RMS uses the existing fixed stage mask and encoded channels. No parity threshold was introduced. The side-by-side software-rendered Flamethrower images and original combat grids were visually inspected. Random state and display phase explain part of the earlier differences; remaining Double Kick/Bullet Seed differences are substantial. Separate 2D/3D presentation latency and particle/callback ordering still require diagnosis. Do not compensate by shifting all runtime frames or selecting each sample's best offset and declaring it passing.

## Reproduction and validation

Use the retained isolated container and its `/work/captures/` volume. `capture-hgss-battle-outcomes.py --help` lists explicit frontend/core/ROM/base-state/output/control inputs; output must be new. The frontend is built with `gcc -O2 -Wall -Wextra -Werror`, existing libretro headers, `-ldl -lpng`. Its pixel-format/padded-pitch self-test passed.

For normalized particle captures, use `capture-hgss-reference.py` with `--moves 24,53,93,331 --particle-seed-address 0x021d4718 --particle-seed 1 --tail-frames 120` plus the established fixture paths/control. Compare with `compare-hgss-reference.py --main-tick-lag 1` and separately `--main-tick-lag 2`. Both selected comparisons cover8 contexts/22 samples without missing evidence; they are measurements, not passes.

The actual local-combat probe uses seed777 and writes `/tmp/hgss-app-battle-outcomes.json`; the native original captures, manifests, source probe, logs and comparison reports are retained under ignored `build/hgss-frame-reference/` and the named reference volume. PetDomain's targeted `LocalCombatPresentationTests` passed7 tests. This validates existing behavior, not per-hit parity. No product logic or save schema was changed.

Final original dataset `battle-outcomes-v2` completed all four cases (8,800 trace rows,4,400 PNGs). CSV checksums, frame counts, original result flags, HP transitions and single PP consumption were re-read and asserted. Original Double Kick animation starts at display1739/1948 and Bullet Seed at1739/1960. The recorded app probe confirms zero attack animation for its miss/immunity cases and one animation for each multi-hit case; these are explicit parity failures, not skipped tests. Current source scripts reproduce the capture without hardcoded battle-monster pointers.

The final explicit particle-seed option was exercised end-to-end on player Flamethrower (393 captured frames, started/completed both true, exit0). All eight earlier normalized contexts' trace and frame-set SHA256 values were recomputed successfully. Python compilation, comparator self-test, repository layout, changed-document relative links and `git diff --check` passed. No full macOS suite or new native-window playback recording was run for this QA-only change. The owned reference container was stopped; its volume/evidence were retained. No commit or push was performed.

## Subsequent correction

The failure table above is the pre-fix observation. The [per-hit receipt correction and native verification](2026-11-09-hgss-multi-hit-playback.md) supersede its current aggregation status: fixed-two/variable moves now resolve and replay distinct hit states. The original captures remain unchanged evidence; full particle timing/original combat-rule parity is still open.
