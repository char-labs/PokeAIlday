# HGSS full-timeline particle and frame comparison — 2026-11-09

Status: shared corrections implemented; full pixel parity remains unverified. This continues the [approved scope](../specs/2026-11-09-hgss-frame-parity.md), not a new combat rule. No commit, push, installation or release.

## Reference and comparison boundary

Use the [pinned reference identity](2026-11-09-original-frame-reference.md): canonical source ROM SHA1 `4fcded0e2713dc03929845de631d0932ea2b5a37`, adapted renderer fixture `b8cdc0ccd8bbf598c24233409e7bc495ead2fac4`, diagnostic software core SHA256 `2bdaaab15e8072d63c0966005d3060a6bc329469f31c8670b4b3b6aa46fee97e`. These captures invoke the original animation engine in a controlled battle scene; actual battle outcomes have [separate evidence](2026-11-09-hgss-combat-outcome-reference.md).

`HGSS_REFERENCE_PARTICLE_TRACE=1` adds read-only SPL RAM observation to the frontend. It does not replace original update callbacks. Layouts and `gSPLRandomState=0x021d4718` belong to this pinned32-bit fixture; resolve them again before using a rebuilt ROM. Every case reloads the same base and sets SPL seed1. Output includes main-loop ticks, emitter order, parent/child particle lists and RNG state. CSV hashes are checked before state comparison.

State comparisons use the first executed-script main tick as epoch, the last captured display frame of each main tick, and **zero state lag**. They compare17 observed fields: resource, child flag, age/life, XYZ, velocity XYZ, base scale, rotation, texture, color and emitter XYZ. Hidden parents follow source flag22; parent/child list interleave is normalized within each emitter, preserving manager/newest-emitter ordering. Animated scale/alpha, projection, camera, blending and final pixels are not certified by these17 fields. An empty drawn-particle list does not validate hidden state.

Image comparisons rasterize the actual SwiftUI scene at256×192 on every app tick, including endpoints. The native top screen is extracted from256×384 captures. The fixed union of both HUD layouts is excluded; dialogue is below the measured144-pixel stage. Reports retain all remaining differences. Fixed display-lag hypotheses1/2 are reported explicitly, never selected separately per frame or used as a pass threshold. Main-clock, displayed3D pipeline and BG-transfer phases are distinct.

## Proven corrections

| Defect | Source/evidence | Correction |
| --- | --- | --- |
| Audio metadata used60Hz PCM units as30Hz script ticks | Exporter computes `ceil(seconds*60)`; sound2058/2059 values106/91 | Convert SE metadata with ceiling division by2 at the consumer; preserve indefinite sentinel |
| Travel emitter updated once after native deletion | `260DC/260F8`, seed1 Bullet Seed RNG first diverged at tick18 | Delete whole emitter, including younger parents/children, before SPL update when the oldest parent reaches lifetime after travel completion |
| Arc starts one pixel off | `22338` constructor initializes the unmodified source; app evaluated quantized cosine atstep0 | Apply task66 arc only after its first step |
| Orbit changes creation Z | `26698/26628` write X/Y only | Preserve task72 emitter Z |
| Orbit deletion one tick late | `26698` advances interpolation during construction | Enable task72 completion deletion one tick earlier; Magma Storm tick72 changes281→232 drawn particles |
| Fly descent starts one step early | `262E8` applies only explicit packed presteps; `260F8` consumes delay before interpolation | Remove the unsolicited first advancement; retain explicit presteps |

Each correction has a failing regression before its fix. Logs: `/tmp/hgss-frame-timing-red.log`, `/tmp/hgss-emitter-deletion-red.log`, `/tmp/hgss-arc-initial-red.log`, `/tmp/hgss-orbit-depth-red.log`, `/tmp/hgss-orbit-end-red.log`, `/tmp/hgss-fly-initial-red.log`. A method-only Swift Testing filter initially selected zero tests for orbit completion; the red evidence is the subsequent suite run, which executed13 tests and failed the two actor assertions. Zero-test success is not counted.

SE PCM duration still includes audible release, while original `GF_IsAnySEPlaying` checks sequence-player activity. Cry mode metadata mixes PCM lengths with native counter limits; no blanket cry conversion was made. These are remaining exact wait-time gaps, not audio playback work.

## Complete timeline evidence

Raw native datasets remain in the retained OrbStack volume under `captures/particle-state-v1`, `particle-state-expanded-v1` and `particle-fly-v1`; app dumps and reports are under ignored `build/hgss-frame-reference/`. They are QA artifacts, not shipped ROMs, emulator binaries or audio.

The initial8 contexts (Double Kick24, Flamethrower53, Confusion93, Bullet Seed331, both directions) compare650/650 ticks exactly in the17 observed fields after corrections. Expanded captures cover Fly19, Pin Missile42, Supersonic48, Acid51, Fire Blast126, Blast Burn307 and Magma Storm463 in both directions; Fly descent variant1 is captured separately. Across24 contexts, **2,223/2,226 ticks match** in the17 fields;21 contexts have no mismatching ticks. The comparisons pair49,136 drawn particle observations. The three nonmatching ticks remain in the reports. Fly descent now matches180/180 ticks. Native capture manifests, state traces and all7,084 PNG checksums were recomputed successfully.

Actual full-scene exports also cover **2,226/2,226 ticks**, with zero missing images and zero source-opcode mismatch contexts. Each tick is measured under both fixed display-lag hypotheses. Mean per-frame channel RMS is27.264 at lag1 and23.706 at lag2 (0…255 channel units); neither is a parity pass. The maximum at lag2 is213.999: Fire Blast's native white transition versus the app's black transition at tick135. Supersonic's return fade and Magma Storm's return transition also differ substantially. The inspection board `build/hgss-frame-reference/background-tail-inspection.png` preserves these visible failures. Native sprite silhouettes also have black edge texels absent in the app at otherwise matching opaque coordinates. Edge marking was checked in saved GPU state and is disabled in both base/active states; an invented outline was not added.

The stage mask excludes fixed rectangles `(0,0,128,53)` and `(128,80,255,143)`, including the app foe HUD's two-pixel shadow;21,706 pixels are measured per frame. It intentionally excludes HUD text/layout and dialogue, so this does not certify the entire192-pixel screen. The final manifest combines22 variant0 contexts from `full-frame-app-final` and the separately rerendered two corrected Fly descent contexts from `full-frame-fly-corrected`; old pre-Fly-fix descent PNGs are retained but excluded. Reports are `pixel-{selected,expanded,fly}-final-lag{1,2}/comparison.json`, and state reports are `state-selected-final.json`, `state-expanded-final-v2.json`, `state-fly-final-v2.json` under the ignored QA root.

Fire Blast tick74 on both sides and player Blast Burn tick21 disagree at a single main tick, then immediately agree again. RAM is sampled at video boundaries and can observe unfinished original SysTask work; that is a hypothesis, not permission to suppress the mismatches. No corrective app offset or per-frame substitution was applied.

## Reproduction

1. Build the frontend with `-Wall -Wextra -Werror`, preserve the pinned core/ROM and use the existing capture CLI with `HGSS_REFERENCE_PARTICLE_TRACE=1`, `--particle-seed-address 0x021d4718 --particle-seed 1 --tail-frames 120 --max-frames 2400`. Capture the11 selected move IDs with variant0 and move19 with variant1, both sides.
2. Finish a Debug PetPresentation build before compiling either Swift probe against its framework. Pass the resulting `PetPresentationTests.xctest` path explicitly. `scripts/hgss-particle-state-probe.swift TEST_BUNDLE NEW_JSON VARIANT` exports complete selected state timelines. `scripts/hgss-full-frame-probe.swift TEST_BUNDLE NEW_DIRECTORY [MOVE:VARIANT]` exports full SwiftUI frames. The probes refuse existing outputs.
3. Run `python3 scripts/compare-hgss-particle-state.py --reference CAPTURE_DIR --app STATE_JSON --catalog apps/macos/Projects/App/Resources/HGSSMoveEffects/HGSSOriginalMoveEffects.json --output NEW_REPORT`.
4. Run `uv run --with pillow python scripts/compare-hgss-reference.py --reference CAPTURE_DIR --app FRAME_DIR --scripts REFERENCE_SCRIPTS_JSON --output REPORT_DIR --main-tick-lag 2` and separately lag1. Reports measure differences; they do not assert parity.

No telemetry, network model service, combat RNG or save-schema changes are involved.

## Validation

- Broad PetPresentation run after the orbit fixes and before the final Fly correction:430 tests in89 suites passed (`/tmp/hgss-frame-parity-presentation.log`). This is explicitly superseded for final-code coverage by the final run recorded below.
- Original frontend pixel-format/stride self-test passed; frontend source hashes match between checkout and retained reference volume. Native capture state/trace/frame checksum validation passed for24 contexts and7,084 images.
- Pixel comparator mask/alignment self-test, Python compilation, changed-document relative links, `make layout-check` and `git diff --check` passed. The fixed mask includes the app HUD shadow based on its layout/source, without changing mask boundaries per frame.
- The isolated reference container was stopped after capture verification; its named volume and ignored reports are retained.
- No root multi-scheme macOS run, new live-app wall-clock/combat replay, API/server tests, hardware-console capture or all467-move full-timeline pixel certification is claimed. Combat outcomes and per-hit native checks retain their separate prior evidence.

Final-code validation: **432 tests in90 suites passed** (`/tmp/hgss-frame-parity-final-tests.log`, Xcode result `Test-PetPresentation-2026.11.09_15-47-19-+0900.xcresult`). This includes the six correction regressions and the full467-move renderer smoke:978 direction/branch contexts and2,665 actual rasterized samples. Its preserved manifest is `build/hgss-frame-reference/renderer-smoke-final-manifest.json`. The smoke checks rendering, not every-frame original parity.

## Continued corrections after the first handoff

The following evidence supersedes the earlier selected-case measurements for current code; the older captures/reports remain intact.

### Shared register and causal completion defects

Original opcode45 (`ov07_0221D0E8`) copies each native-task argument into the shared register bank at root+0x94 and zeros all remaining slots through9. The app previously passed arguments only to its task object. A later BG transition therefore saw stale register4=0 instead of the original value264 from Fire Blast's native36 packet, selecting black instead of white. The interpreter now preserves the original shared argument writes. The transition's color selector is a byte (`DF1C/ED44/EEC0`, offset0xD); its truncation is checked separately.

Native waits1/50 must observe actual task/manager completion rather than the conservative `emitter life + particle life + child life` allocation bound. Playback now resolves a wait by running the existing deterministic simulator over **only the already-issued script prefix**, with the same RNG, callbacks, manager generations and cleanup rules as final rendering. It records emitter deletion times, then respects VM1100's ordering before the same-priority native tasks/SPL update. Future emitters cannot hold an earlier wait open. Missing/unbounded completion retains the existing conservative fallback rather than inventing a finish. Final motion drops only trailing frames after every simulated emitter has finished.

Regressions failed before the fixes: `/tmp/hgss-shared-register-red.log` (three shared-register assertions) and `/tmp/hgss-causal-wait-red.log` (Supersonic restoration80 vs native55). A first causal run exposed the queue-observation tick54 vs55; source `C410` and `SysTaskQueue_InsertTaskCore/RunTasks` establish the next-tick observation, which was corrected before passing. Current Supersonic restoration55, Flamethrower restoration107 and Magma Storm return104 agree with the observed original command progression. Fire Blast's return color is now white, while a remaining one-tick command/plane phase difference is not waived.

Broad presentation regression: **433 tests in89 suites passed**, excluding the separately run all-move renderer (`/tmp/hgss-causal-wait-presentation.log`). The renderer then passed978 contexts and2,665 rasterized samples (`/tmp/hgss-causal-renderer-smoke.log`); its preserved manifest is `renderer-smoke-causal-manifest.json` under the ignored QA root.

### Repeated whole-timeline measurements

Current exports `full-frame-app-causal` cover24 contexts and2,130 ticks. Every tick was compared at fixed display lag2, with zero missing/source-opcode mismatch contexts. Reports: `pixel-{selected,expanded,fly}-causal-lag2/comparison.json`. Across the **same2,130 common ticks**, mean per-frame RMS changes22.410→16.468. This is a measurement improvement, not pixel certification. On the expanded cases, Supersonic mean RMS is12.83/12.46 (player/opponent), Fire Blast15.38/15.38 and Magma Storm19.42/18.18. The visual board is `build/hgss-frame-reference/causal-background-correction.png` (original / before / after / amplified remaining difference).

The current17-field state comparisons match2,127/2,130 ticks, pairing the same49,136 drawn particle observations as before. The reduced timeline length removes trailing bounds, not active particle samples. Reports: `state-{selected,expanded,fly}-causal.json`.

### The three state mismatches are unfinished original snapshots

A read-only main-queue observer was added to the pinned frontend. `gSystem.mainTaskQueue`'s pointer resides at0x021d1484 in this fixture; queue+44 is `runningTask`, and queue+4 is its sentinel, per `system.h`/`sys_task.h`. Re-resolve these addresses for another build. Set `HGSS_REFERENCE_MAIN_QUEUE_POINTER=0x021d1484`; the CSV retains queue-running state, callback and ARM9 PC without changing original task scheduling.

The four recaptured126/307 direction cases are in `captures/particle-completion-queue-v1`. All three previously mismatching ticks have **mainQueueRunning=1** in the last video frame at that main tick. Fire Blast's callback is0x0221f075; player Blast Burn's is0x02260075. The next tick reaches the queue sentinel and agrees again. `state-queue-causal-v2.json` retains the mismatches and their busy flags. This attributes the isolated observations to unfinished native work; it does **not** manufacture completed snapshots or count them as exact passes. Other busy snapshots are recorded even if their observed fields happen to match.

### Source sheets are exact; screen edges are still a rasterizer issue

`scripts/verify-hgss-picture-sheets.py` reads canonical ROM `a/0/0/4`, applies `pokepic.c::UnscanPokepic_PtHGSS`, and compares both poses, transparency and opaque RGB with the exported entry sheets. **554 Kanto front/back/gender sheets matched with zero differences**, recorded in `picture-source-parity.json`. The canonical ROM hash is retained in that report. Thus the inspected missing black edge texels are not an excuse to modify source PNGs or add an invented outline. Texture coordinates, projection/scan conversion and graphics-plane phase remain to be reproduced in rendering.

### SE/cry timing remains open

The frontend's optional `soundprobe` runs the original play-SE22/end4 handlers in a RAM-only script after the retained37-word initialization prefix. `scripts/capture-hgss-sound-timing.py` records the original NNS player3…6 counts; it emits no WAVs and refuses incomplete timings. `sound-active-selected-v1/v2` did **not** observe an active SE-player transition for the selected1936/1938/2058/2059 probes. The player count layout was checked against the pinned ARM9 count routine (literal0x021e012c, stride0x24), but this fixture/probe does not yet provide a validated active sound span. Its failed assertion is retained, and **no timing JSON was overwritten**. Cry variants were not recalibrated. This is an explicit remaining evidence gap, not an audio or timing pass.

Final byte-width regression failed once before its one-line fix (`/tmp/hgss-background-byte-red.log`:256 must truncate to0,264 remains nonzero). After the fix, **36 tests in3 suites passed** (`/tmp/hgss-causal-final-targeted.log`), covering backgrounds, script registers/waits and complete playback. The433-test broad run and978-context renderer run above precede only this byte-selector correction; the selected24 report contexts have the same zero/nonzero selector under both widths. No all-scheme or new native-app wall-clock pass is implied. Queue observation value2 explicitly means “not configured”; only0/1 is interpreted as observed idle/running.

Final tooling checks: frontend compiled with `-O2 -Wall -Wextra -Werror`, pixel-format/stride self-test passed, and an ordinary original Double Kick capture completed with85 PNGs using the final observer/manifest code (`captures/frontend-causal-final-e2e`, `/tmp/hgss-causal-frontend-e2e.log`). Additional palette/queue captures passed checksums for8 cases and2,944 PNGs. Selected24-context byte-selector equivalence was checked over20 BG events, preserving the current full-timeline measurements after the final selector-width fix. Python compilation, comparator self-test, documentation links, layout and whitespace checks passed. The isolated reference container is stopped after retaining the evidence.
