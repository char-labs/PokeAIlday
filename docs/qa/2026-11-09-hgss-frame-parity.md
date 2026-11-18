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

## Display timing by layer

Rebuilt the canonical and controlled reference ROMs in the OrbStack Debian 12 amd64 container. Their SHA-1 values match the earlier reference identities. The fresh software core uses the same DeSmuME source revision and has SHA-256 `4642e696d50044fb115f07717b8b98af7d2c5d11fb000f43d3156e64dd97fc3e`. The rebuilt core has a different binary hash from the earlier diagnostic core. The canonical boot and frontend self-test passed.

Captured 2,504 native video frames for Supersonic, Flamethrower, Confusion and Foresight on both sides with SPL seed 1. Retaining both native video frames per main tick exposed different presentation timing. At the last video frame of each main tick, Supersonic's background fade and Confusion's background best match the app at offset +1. The Flamethrower particle region and the Foresight lens before the flash best match at +2 on both sides. The first video frame of the next main tick can show the same pixels. Supersonic's player-side particle region also favors +2. The corresponding opponent-side region did not contain measurable particle motion.

The app samples SPL particles and their projection, and move OBJ sprites, one main tick earlier when rendering animated playback. This delays their visible changes relative to the background. The comparison keeps offset +1 fixed for the whole scene. Across the same 870 app ticks and eight contexts, with no missing frames or source-opcode mismatches, mean per-frame channel RMS improved from 17.525 to 15.304. The selected `HGSSOriginalMovePlaybackTests` and `HGSSClonePictureSnapshotTests` passed 22 tests. Baseline and corrected comparisons, full frames and manifests are under ignored `build/hgss-frame-reference/`.

A static baseline crop also exposed a one-pixel vertical difference in the player Charizard. Comparing the crop with the app image shifted down one pixel lowers mean channel error from 14.945 to 3.247. The opponent Venusaur crop already favors zero shift. This crop measurement alone cannot distinguish an incorrect player position from viewport or texel sampling and does not establish a common coordinate correction.

The static shift is specific to the saved pre-move frame. A read-only fixture probe observed player and opponent logical picture centers (64,113) and (192,56), Y offsets 0/0 and shadow heights 0/−1. The app's metadata gives the same centers after applying the shadow height. During Supersonic's first eight captured video frames (1327–1334), the Charizard crop matches best at zero shift, with mean channel error 0.88. A DeSmuME shader trace at (84,76) and (84,77) after restoring the base state sampled player atlas coordinates (60,3) and (60,4), producing black and orange respectively. Applying a permanent one-pixel player offset would break those matching frames. Animated, scaled and rotated edges remain open.

The Fly descent trace identified the cause of the intermittent one-pixel edge shift. The original menu's `ov12_0226203C` task writes a −1, 0 or +1 picture Y offset. A normal menu exit calls `ov12_02262014` to clear that task and offset. The controlled fixture now calls the same function before invoking the animation task. Its new SHA-1 is `9b1ddb931f91b943c4e3104aec6440016704801a`. With the new reference, all 88 player-side Fly ticks favor zero vertical shift in the Charizard crop, up from 51. Mean crop channel error falls from 10.398 to 5.784. Both directions completed and all 176 app ticks were measured. Rotating Flail still differs during its active rotation, so this rules out the menu motion in the tested cases and leaves rotated rasterization open.

Replaying the eight timing contexts against the revised fixture preserved the improvement. At fixed offset +1 the same 870 app ticks had mean RMS 12.067 before the app timing change and 9.188 after it. Reports are `menu-exit-before/comparison.json`, `menu-exit-after/comparison.json` and `menu-exit-fly-lag1/comparison.json` under the ignored QA directory.

## SE start and completion

On a fresh boot of the controlled fixture, direct `PlaySE(1936)` returned 0 and the voice never became active. The control SE 1502 started and ended in the same boot. Loading the original `GROUP_SE_BATTLE` succeeded and changed SE 1936 to a successful start with 29 active main ticks. SE 1938, 2058 and 2059 then completed with 97, 36 and 36 active main ticks. The fixture now loads that group once when the battle scene becomes ready.

The RAM-only play-SE probe independently measured 58, 194, 72 and 72 active display frames after a save and restore. The sound-group fixture SHA-1 is `44c65e6b65e619c1c0ee653c3125236bb6bcfcc9`. Its rebuilt ELF places the NNS player count at `0x021e014c` and SPL RNG at `0x021d4738`. The manifest records the measured build and the frontend now observes the same RNG address used for seeding. The four measured lengths replace waveform-derived estimates in the timing catalog and its exporter. Other sound IDs and cry modes retain their prior values pending native measurements.

## Cry wait measurement

The diagnostic fixture `7ad94f5b8f93acd7082e048e28f900d006e9d3b5` samples the original `IsCryFinished` return value in the battle loop during the unmodified move scripts. Its nonzero result tracks an active wave-out or one or more active sequence players. Both actor directions were observed for Growl, Roar, Hyper Voice, Howl and Chatter. The command-to-inactive spans include startup and are stored in main ticks for the tested male Charizard and Venusaur. The measured mode/tick pairs are 0/29, 3/29, 4/16, 6/31, 7/12, 8/28, 9/14 and 10/30. Growl's second cry starts at tick 18 and the native script reaches its end command at tick 48. The old app values put those at ticks 17 and 74. Raw traces are under `build/hgss-frame-reference/cry-active/`. The other species still use the earlier estimates.

## Rotation task and full comparison

The Flail quad trace showed that rotation interpolation drifted over successive legs. In `ov07_02228E70`, each initialization falls through to apply the first step in the same callback. The app had inserted a hold at every leg. The corrected task retains the first display tick and each leg's completion callback, and the subsequent script command now starts at tick 38 after the rotation task begun at tick 4. For player Flail ticks 5–36, mean channel error in the picture crop fell from 33.583 to 9.105. The residual includes projected-corner and scan conversion differences.

The full-frame app probe now accepts any `MOVE:VARIANT` and `all` for the 467 default-variant moves on both sides. The first full-range shard snapshot measured 1,216 app ticks across 23 completed native contexts with no gaps. Full comparison retains the captured traces and reports differences at a fixed +1 main tick alignment. The 467-move renderer smoke test completed separately from the original frame comparison.

The full sound batch measured every finite SE in the catalog, 263 of 263, with active spans from 8 to 290 display frames. Three looping entries retain their stop-dependent duration. The cry batch called the original `PlayCryEx` and observed `IsCryFinished` for all 1,208 Kanto species/mode pairs. It recorded no missing transitions. Timed cry stops take one additional main tick when called from the animation task. Short cries that finish before the timer keep the directly measured length. This was checked through the original scripts with Charizard, Venusaur, Pidgey, Metapod and Jynx. The app and asset exporter now use the same measured values. `scripts/hgss-measured-move-timing.json` carries the source hashes and values.

## Full default-variant comparison result

The OrbStack run captured 271,814 native images for all 467 moves on both sides. The final app manifest contains 934 contexts and 78,747 sampled ticks. Every sample has a corresponding reference image at fixed last-display-frame offset +1. All 934 native runs completed. The audit found zero missing images, missing contexts or source-opcode mismatches. The final app export reuses PNGs only when the source script and all command ticks match, and the final timeline still requests that tick. The final pass reused 78,741 PNGs from the optimized build and rendered six additional PNGs.

Leaf Storm was the last coverage gap. The reference count trace shows SE 2122 and subsequent repeated SE 2119 use one occupied player, then release it at tick 97. The SDAT gives both sequences the same priority and the same one-slot SE player. The app now replaces the earlier sequence when the new one starts on that player. It processes scheduled and explicit stop actions in time order. Leaf Storm's final app timeline is 126 ticks on either side, and the complete comparison has no capture gaps.

Mean per-frame channel RMS across the masked stage is 11.148, with median 6.000. Eleven frames matched exactly in that mask. The largest context means include Megahorn, Giga Impact and Assist. Megahorn still shows a diagonal background where the reference is already black at one sampled tick. This run covers the default animation variant on either side in the controlled Charizard/Venusaur battle. Pixel parity, alternate branches, HUD/dialogue and natural combat outcomes have separate acceptance criteria.

Reports are in `build/hgss-frame-reference/verified-comparison-*/comparison.json`. The final Swift checks passed 52 sound and sprite-track tests. `git diff --check`, the reference frontend self-test and timing catalog consistency checks passed. The root layout check stops at the pre-existing root `Projects` directory, which the layout script expects to be absent.

## Megahorn, Giga Impact and Assist follow-up

Megahorn opcode 85 creates a priority-4097 brightness task and continues the animation VM in the same tick. The app had inserted the full 13-tick brightness lifetime into the command clock. Removing that wait reduced the two-sided mean stage RMS from 69.23 to 27.22 across 160 measured app ticks. Iron Tail, the other opcode-85 user, fell from 12.38 to 7.75. The brightness callback still restores the blend registers on completion.

Giga Impact uses background group 5 with palette cycling enabled. The original overlay dispatch selects controller 0 and palette 1. The exporter had skipped this group, leaving the base magenta palette active. The generated controller entry and three index images restored the cycle. The two-sided mean stage RMS fell from 50.53 to 9.40 across 184 measured app ticks. The original and app still show differences in the return fade.

Assist uses a separate linear-congruential RNG for its paw sprites. The original comparison seeded SPL only. The same-fixture reference was recaptured with the Assist RNG seeded to the app's presentation seed 0. The instrumented trace confirms 48 constructor draws and 12 flight draws. With this reference, the unchanged app's mean stage RMS is 6.457, compared with 48.026 on the unmatched seed. These two figures compare different reference captures.

The seed address is `0x021d1928` in the pinned sound-group fixture. Integer OAM coordinates, 8.8 affine sampling and the original overlap priority reduced the matched-seed RMS to 1.722. The app now executes the final script command at tick 51, matching the original. The final comparison covered 104 ticks across both sides.

The three follow-up reports are in `build/hgss-frame-reference/{megahorn-verified,giga-verified,assist-final-verified}/comparison.json`. All 448 sampled ticks had reference images. The app release library built successfully. The targeted XCTest run stopped during compilation at the extra `experienceDisplayLevel` argument in the separate `BattleExperienceExitTests.swift` changes.

## Lunge and return fade follow-up

Megahorn is the only script that uses tasks 47 and 48. The Pokepic buffer presents their preceding pose. Both sides of the original show the first windup motion at tick 6, the first forward lunge at tick 23 and the first target displacement at tick 25. The target shake offsets accumulate against the current X, producing the repeating offsets [4, 4, 0, 0] relative to the knockback position. The app now follows those timings and offsets without extending the script waits.

Fresh OrbStack captures use the pinned sound-group fixture and SPL seed 1, matched to the app. The Megahorn comparison at fixed display offset +1 measured 160 ticks with no missing frames. Whole-stage mean RMS went from 27.22 to 14.15. The Release library built and both isolated lunge tests passed. The Xcode test target was blocked by a separate `LocalBattleFightPolicyTests.swift` compile error involving `forcedAction`. The report is in `build/hgss-frame-reference/lunge-seeded-fixed/comparison.json`.

For Giga Impact, `ov07_0221E3B8` restores the battle background and starts the reverse palette fade in the same callback. The app now follows that ordering. The script ends at tick 90 on both sides, matching the original. Over the 182 ticks common to both app runs, mean stage RMS fell from 9.48 to 8.16, with no gaps or opcode mismatches. In the return background region (native x137..<190, y0..<12, app ticks 81–88), mean absolute channel difference fell from 20.23 to 2.03 on each side. Reports are in `build/hgss-frame-reference/fade-seeded-{baseline,shipped}/comparison.json`.

The shared transition exposed that the app was releasing the script wait one tick early for the native shake task 11 and the palette task 34. The VM now observes those task completions on the next pass. Task 34 partner selectors keep their existing timing when the native constructor skips them in singles.

The final release build limited the retirement offset to opcode 1. All 22 targeted Xcode tests passed. The final cross-check measured Megahorn at 12.79 RMS over 158 ticks after its return fade also shortened by one tick. Assist stayed at 1.72 RMS over 104 ticks with the matched original seed. These reports are in `build/hgss-frame-reference/fade-shipped-crosscheck-{224,274}/comparison.json`.

## Full Release rerun and ranked fixes

The fresh arm64 Release export rendered 78,687 frames across 934 default-variant contexts for all 467 moves. The comparator used the pinned OrbStack originals at display offset +1 and the separately matched Assist LCG reference. It found no missing contexts, frames or script-opcode mismatches. The masked stage mean RMS was 10.742. Baseline reports and ranking are under `build/hgss-frame-reference/all-final-comparison-*/` and `all-final-ranking.json`.

Each priority move was exported from the patched app and compared to a fresh seeded OrbStack capture. Shared task changes also went through canary comparisons.

| Move | Original behavior restored | Mean stage RMS before and after |
| --- | --- | ---: |
| Cosmic Power (322) | Task 34 resolves fixed roles against physical slots even when the move targets its user. In singles, missing partner roles fall back to slot 0. | 39.55 → 9.39 |
| Earthquake (89) | The main BG palette uses five-bit blending. Scroll leads Pokepic motion by one tick, and the script ends at tick 184. | 38.64 → 2.85 over the shared ticks |
| Magnitude (222) | Task 28 configures the shake on its initial callback. The first move appears at tick 2 and the script ends at tick 44. | 38.40 → 12.08 over the shared ticks |
| Submission (66) | The Pokepic orbit starts on its next displayed pose and signs the horizontal amplitude before rounding. | 38.07 → 3.41 |
| Transform (144) | OBJ mosaic displays the next register update while retaining the original destination texel's transparency. The probe now supplies the committed transformed appearance used by the app. | 36.67 → 4.15, including the probe correction |
| Mean Look (212) | The managed eye advances two animation ticks per callback. The script now ends at tick 150. | 16.14 → 5.20 over the shared ticks |
| Thrash (37) | The orbit uses signed integer offsets at half amplitude. The Pokepic shake displays one tick after its update, and opcode 1 observes task 36 retirement on the next pass. | 34.67 → 6.36 across the measured runs |

The patch reports are under `build/hgss-frame-reference/final-*-verified/`. The initial and final comparison scopes are controlled Charizard/Venusaur renderer fixtures, with masked HUD and dialogue.

Extreme Speed's shared native callbacks were retiring one queue pass before opcode 1 observed them. The script now ends at native tick 172. Its RMS fell from 33.49 to 15.65 before the subsequent shared blink correction. Double Team's native blink starts on the callback after construction and the task retires at tick 101, allowing the script to end at tick 102. Bulk Up presents the preceding Pokepic pose and rasterizes the original integer quad, including integer texture sampling. Its RMS fell from 31.99 to 4.49 and the script ends at tick 42.

The post-patch full Release run covered 78,629 samples and all 934 contexts without gaps, at mean stage RMS 8.005. Double Team reached 17.43 RMS after delaying the first clone pose and blink. The largest mean increase in that run was move 255, from 16.88 to 18.11. Reports are under `all-reranked-comparison-*/` and `all-reranked-ranking.json` in the QA output.

Rock Slide (157), the largest residual in that run, exposed a random stream error. Native cylinder emission selects its radial direction first, including at zero radius and length. The app previously consumed three random draws for a generic zero-position direction and then discarded it. The correction matched the original RNG state on every occupied tick on both sides and reduced RMS from 30.60 to 12.68. Fifteen of the seventeen observed particle fields matched throughout. Fixed-point Y position and Y velocity still differ. The fresh pixel and state reports are `final-rockslide-157-verified/comparison.json` and `rock-slide-fixed-particle-diff.json`.

Fake Out (252) fades the palette backdrop outside WIN0 along with the visible stage and advances its hand sprite two NANR ticks per callback. The script now ends at native tick 62. Mean RMS on the shared 126 samples fell from 29.93 to 8.74. Howl (336) uses the native shadow-height anchor for task 42, retains the anchor through the reverse interpolation setup, and draws the integer Pokepic quad. Both sides measured 27.56 → 16.69 RMS across 98 samples. All seven sampled consumers of the shared affine path improved. Their fresh target reports are `final-fakeout-hands-252-verified/comparison.json` and `final-howl-336-fresh-verified/comparison.json`.

Vital Throw (233) initializes the orbit on its first callback, applies the side sign before fixed-point rounding, and releases opcode 1 at native tick 95. A final fresh export of its two contexts reduced mean RMS from 25.79 to 2.12. The changed task occurs only in script 233. The final aggregate substitutes this targeted report into the preceding full Release comparison. It covers all 467 moves, 934 contexts and 78,541 frames without gaps, at mean stage RMS 7.422 versus 10.742 at the start of the pass. The highest remaining context-averaged move is Double-Edge (38) at 25.62, followed by Psychic (94) at 24.83 and Skull Bash (130) at 24.26. The largest measured increase is move 255 at +1.23 RMS. See `all-complete-ranking.json` and `all-complete-rank-deltas.json`.

The related Release test run passed 125 tests. The final Vital Throw-only implementation change was then checked by 14 targeted tests, both fresh native contexts, and the comparator self-test. The full comparison used the pinned OrbStack corpus and the matched Assist RNG capture. The separate full fresh recapture was still running at the handoff, with 708 contexts captured and 699 exact raw hashes. The audit distinguishes logical-frame matches from RNG-dependent cases.

## Double-Edge, Psychic and Skull Bash follow-up

Double-Edge (38) waits one more VM pass for each of two native task 60 callbacks to retire. The stage return and script end now align with the original, with the end at tick 75. Mean stage RMS fell from 25.62 to 5.32 across 152 post-fix samples. The five other task 60 consumers were unchanged or improved in the frame comparison.

Psychic (94) displays the first HBlank table a tick later and applies each value to the next scanline. This reduced mean stage RMS from 24.83 to 14.57. The native task 11 clone and its accompanying shake now start on the first later callback. The resulting RMS is 8.32 over 150 samples.

Skull Bash (130) sets the pivot in the constructor and begins applying rotation on the next callback. The VM observes native task 4 retirement on the next pass. The second repeat now starts at tick 40 and the script ends at tick 76, matching both original contexts. Mean stage RMS fell from 24.26 to 13.53 over 154 post-fix samples. The six comparisons for other users of the native rotation, raster and shake paths showed no increase in mean RMS.

Each priority move was compared on both sides to a fresh seeded OrbStack capture. The final reports are `next-doubleedge-38-verified`, `next-psychic-copy-94-verified` and `next-skullbash-130-verified` in the QA output. They cover 456 samples with no missing frames or opcode mismatches.

The full OrbStack recapture completed all 934 default-variant contexts across 467 moves. All four capture processes exited successfully and wrote 271,806 screenshots. The audit records 922 raw matches and seven further matches after selecting the last display image per logical tick. The remaining five contexts use separate RNG state in Assist, Ingrain or Dark Void. The four final manifests and `final-recapture-audit.json` are in `build/hgss-frame-reference/`.

## Fresh OrbStack corpus comparison and ranked fixes

A fresh arm64 Release export covered all 467 default-variant moves, both sides, in 78,555 samples. All 934 new OrbStack cases completed and the frame comparison had no gaps or script-opcode mismatches. The raw capture measured mean stage RMS 7.306. Assist measured 47.15 against the raw corpus because its paws use a separate RNG. A new OrbStack capture with matching Assist LCG seed 0 measured 1.72. The matched-seed ranking retained the other 932 fresh corpus cases and measured mean RMS 7.246. The reports and rankings are `latest-round-comparison-*/`, `latest-round-raw-ranking.json`, and `latest-round-seeded-ranking.json`.

| Move | Source behavior restored | Mean stage RMS before and after |
| --- | --- | ---: |
| Splash (150) | Task 19 begins updating on its first later callback. The actor uses the original integer quad, and the VM sees the task retire before ending at tick 71. | 23.85 → 4.99 |
| Leaf Storm (437) | The first palette-transition scroll step is visible with the swap. Task 68 holds the preceding register value when the helper yields zero. | 23.68 → 6.19 |
| Growth (74) | Task 13 uses the original integer palette coefficients and FX12 scale increments. The previous pose survives each setup callback and the script ends at tick 34. | 23.64 → 1.98 |
| Strength (70) | Task 5 starts geometry and palette updates one tick later. Both waits observe retirement and the script ends at tick 125. The actor uses the integer Pokepic quad. | 23.44 → 4.00 |
| Waterfall (127) | Shared palette scroll correction. | 22.83 → 5.13 |
| Seismic Toss (69) | Shared palette scroll correction plus velocity writes visible on the matching display tick. The intermediate scroll-only change increased RMS to 28.16 before the velocity write correction. | 22.13 → 6.30 |

Each correction was compared against both sides of the new OrbStack corpus before proceeding. Related Move 353 improved from 17.04 to 2.40, and Submission was unchanged in the Strength check.

Odor Sleuth (316) now routes the managed shake through clone rendering. Each native callback can submit its own pose for the same packed slot, including the two concurrent callbacks in this move. The first callback initializes the motion. RMS fell from 21.53 to 11.91. Frenzy Plant (338) improved from 20.70 to 11.10 through the shared palette scroll correction. Both were verified on both sides against the fresh OrbStack corpus.

The final arm64 Release export was compared again across all 467 moves and 934 contexts, with 78,563 samples and no missing frames or script-opcode mismatches. Mean stage RMS fell from 7.246 to 6.518 with the matched Assist seed (raw corpus: 7.306 to 6.578). No move's mean RMS increased. The largest residuals were Aqua Jet (19.84), Minimize (19.56), Drill Peck (19.01), and Tickle (18.71). The final ranking and deltas are in `latest-postfix-ranking.json` and `latest-postfix-deltas.json`. All 89 focused Xcode tests passed.

## Aqua Jet, Minimize, Drill Peck, and Tickle follow-up

The follow-up reuses the same completed OrbStack native frames and fixed display offset as the previous ranking. Aqua Jet (453) now places its nine moving-water emitters at the constructor's three positions along the path. The bounded write counter keeps each burst at its initial position. Its RMS fell from 19.84 to 10.99 over 112 samples on both sides.

Minimize (107) now displays its copied sprites at the original body center with the original scale-dependent foot correction. The double-size OBJ renderer samples the copies, and the hide, shrink and restore phases use the native callback timing. RMS fell from 19.56 to 6.76 over 144 samples on both sides.

Drill Peck (65) starts retreat and rotation on the first native callback. Its Pokepic transform uses the original fixed-point sine and cosine, the raw-picture pivot, and screen pixel-origin sampling. The timing-only pass measured 15.49. With the transform correction, RMS fell from 19.01 to 10.56 over 154 samples on both sides.

Tickle (321) begins each wobble after the constructor, with its native one-tick callback delay. RMS fell from 18.71 to 12.26 over 106 samples on both sides. The other three users of the wobble task (204, 213 and 445) also improved when compared to the same original corpus. All four priority-move reports had no missing samples or opcode differences.

The final arm64 Release comparison covered all 467 moves, 934 default-variant contexts and 78,563 samples. No frame gaps or script-opcode mismatches were found. With Assist seed matching held constant, mean RMS fell from 6.518 to 6.431. Seven moves improved and the others had unchanged mean RMS. The final reports are `priority-four-final-comparison-*/comparison.json`, `priority-four-final-ranking.json`, and `priority-four-final-deltas.json`. All 39 focused Xcode tests passed.

## Spit Up, Torment, Flame Wheel, and Quick Attack follow-up

This pass follows the requested move names. Flame Wheel is move 172. The previous ranking's third entry, move 155, is Bonemerang.

| Move | Source correction | RMS before and after | Samples |
| --- | --- | ---: | ---: |
| Spit Up (255) | The native scale begins on the callback and the actor uses the integer Pokepic quad. | 18.11 → 9.92 | 158 |
| Torment (259) | The Pokepic stretch begins after the sprite callback initializes the thought cloud. The actor uses the integer quad. The later native tint correction also improves the target palette. | 18.01 → 7.67 | 252 |
| Flame Wheel (172) | The first native palette callback initializes the fade at zero. The next callback advances the color. | 5.60 → 5.30 | 184 |
| Quick Attack (98) | The actor orbit begins on the first callback, OBJ copies appear at display ages 3 and 6, and their native blend coefficients are clamped to 16/5. | 17.50 → 8.72 | 88 |

Each change was checked on both sides against the completed OrbStack frames before moving to the next. The three other native orbit users (27, 97 and 332) improved as well.

The final arm64 Release comparison covered 467 moves, 934 default-variant contexts and 78,563 samples without frame gaps or script-opcode mismatches. Mean RMS fell from 6.431 to 6.229 using the same matched Assist seed. Of the 467 moves, 149 improved and six increased. The largest increase was Stockpile (254), from 3.810 to 4.296. The other increases were 342 (+0.220), 209 (+0.155), 195 (+0.153), 50 (+0.140) and 305 (+0.132). The final reports are `ranked-next-final-ranking.json`, `ranked-next-final-deltas.json`, and `ranked-next-final-delta-summary.json`. All 83 focused Xcode tests passed.

## Bonemerang, Double Team, Extreme Speed, and Howl follow-up

| Move | Source correction | RMS before and after | Samples |
| --- | --- | ---: | ---: |
| Bonemerang (155) | Publish recoil on the next tick and only draw the bone during its original outbound and return paths. | 17.66 → 5.83 | 92 |
| Double Team (104) | Anchor the four copies to the native body center and use signed FX12 travel and integer OBJ sampling. | 17.43 → 7.38 | 206 |
| Extreme Speed (245) | Toggle the existing picture visibility and retain the visible state after blink cleanup. | 17.28 → 8.72 | 346 |
| Howl (336) | Read the same-role entry of the native emitter axis table for self-targeting callbacks. The self-target OrbStack RAM probe confirmed the zero axis and matching particle positions, velocities and RNG state. | 16.69 → 8.61 | 98 |

Each change was verified separately against both actor sides in the completed OrbStack corpus. Shared visibility callers 104 and 467 retained their scores. Shared particle callers 176 and 379 improved and stayed unchanged respectively.

The six prior regressions retained identical command frames and sample counts. For 254, 342, 209, 195 and 305, task 34's delayed return ramp leaves excess tint. Stockpile (254) differs at every other sample from tick 41 through 71 on both sides. Disable (50) shows the increase in the target region at ticks 44 through 51, where the returning tint and native 35/63 copies overlap. That comparison isolates the affected region and the palette timing change, but does not establish how much of the remaining discrepancy comes from copy compositing.

The final Release comparison covered 467 moves, 934 default-variant contexts and 78,563 samples with no frame gaps or opcode mismatches. Mean RMS fell from 6.229 to 6.132 against the same native references, including matched Assist. Five moves improved and none increased from the previous build. The six earlier regressions were investigated separately and their palette path was not modified in this pass. All 64 focused Xcode tests passed. The final ranking and deltas are in `quartet-final-ranking.json` and `quartet-final-delta-summary.json`.

## Thunder, Brave Bird, Meditate, Baton Pass, and Facade follow-up

| Move | Source correction | RMS before and after | Samples after |
| --- | --- | ---: | ---: |
| Thunder (87) | Let the active background palette cycle replace the flash bank before and after the active fade. | 16.05 → 4.57 | 168 |
| Brave Bird (413) | Publish the projectile and impact group one tick later, as observed in native particle and picture state. The script command timestamps are preserved. | 15.70 → 8.71 | 230 |
| Meditate (96) | Use the three native FX12 scale ramps, first-callback setup and integer picture quad. | 15.65 → 6.04 | 116 |
| Baton Pass (226) | Advance the opening ball animation twice per callback, keep the closing sequence at normal speed and pull the picture into the ball. | 15.64 → 3.05 | 216 |
| Facade (263) | Snapshot the previous picture Y for each affine task and preserve the old callback's write when its final scale overlaps the next constructor. | 15.58 → 6.00 | 146 |

The moves were compared in this order against both actor sides in the completed OrbStack corpus. Baton Pass's shorter source clock removed 58 rendered samples from the two timelines.

The task 34 reverse ramp now starts from the original callback after the peak, leaving the forward and VM clocks unchanged. The two-tick fade users previously identified as regressions all beat their pre-regression RMS again. Disable uses the one-tick fade, which already matched native after its copy disappeared. Its managed affine copy now stops drawing when task 35 retires, with Extrasensory (326) unchanged in the shared-path check.

| Prior regression | RMS before and after this pass |
| --- | ---: |
| Stockpile (254) | 4.30 → 3.61 |
| Poison Tail (342) | 6.07 → 5.81 |
| Spark (209) | 10.07 → 9.88 |
| Perish Song (195) | 9.31 → 9.14 |
| Disable (50) | 6.46 → 4.48 |
| Poison Fang (305) | 8.55 → 8.38 |

The final arm64 Release comparison covered 467 moves, 934 default-variant contexts and 78,505 samples. There were no frame gaps or script-opcode mismatches. Mean RMS was 6.132 before and 6.007 after. All eleven requested moves improved and no move regressed. The six earlier regressions also finished below their pre-regression scores. All 87 focused Xcode tests passed. Final artifacts are `topfive-final-ranking.json` and `topfive-final-delta-summary.json`.

## Scary Face, Flail, Psywave, Struggle, and Force Palm follow-up

| Move | Source correction | Mean RMS before and after | Samples |
| --- | --- | ---: | ---: |
| Scary Face (184) | Advance the face NANR twice per main tick and delay the actor stretch until its first callback. | 15.54 → 7.58 | 142 |
| Flail (175) | Use the native fixed-point rotation and pixel-origin sample, and defer the target shake until its initialized callback. | 15.37 → 8.03 | 124 |
| Psywave (149) | Add the task 65 world-space sine displacement with integer 360/count increments, including after linear travel finishes. OrbStack emitter RAM confirms the phase. | 15.25 → 4.54 | 166 |
| Struggle (165) | Use the same native rotation raster as Flail. Native RAM confirmed that the existing rotation angle sequence already matched. | 15.05 → 9.15 | 78 |
| Force Palm (395) | Snap the hand quad to the original scanline's horizontal endpoints and sample at pixel origins. The native particle positions already matched. | 14.98 → 4.66 | 118 |

The five changes were compared on both sides against the completed OrbStack corpus. Reports are `nextfive-face2-184-verified`, `nextfive-flail2-175-verified`, `nextfive-psywave2-149-verified`, `nextfive-psywave2-165-verified`, and `nextfive-palm2-395-verified`.

The final arm64 Release comparison covered 467 moves, 934 default-variant contexts, and 78,505 frames. No frames were missing and no script opcodes differed. Mean RMS fell from 6.007 to 5.909. Nine moves improved and none increased. All 68 focused Xcode tests passed. The final ranking and change report are `nextfive-final-ranking.json` and `nextfive-final-delta-summary.json`.

## Magic Coat, Wring Out, Constrict, Skull Bash, and Return follow-up

| Move | Source correction | Mean RMS before and after | Samples |
| --- | --- | ---: | ---: |
| Magic Coat (277) | Use native scanline endpoints for the mirror texture. | 14.75 → 5.37 | 136 |
| Wring Out (378) | Preserve the preceding affine callback's write and sample rotating hands along their scanlines. | 14.27 → 13.16 | 156 |
| Constrict (132) | Use signed inverse OBJ scale and lower OAM slot priority for the coils. Delay the target shake by one tick. | 13.75 → 2.44 | 120 |
| Skull Bash (130) | Keep the native rotation angles and use the native Pokepic rotation raster for the charging actor. | 13.53 → 8.68 | 154 |

The targeted reports are `currentfive-coat-277-verified`, `currentfive-grip3-378-verified`, `currentfive-constrict2-132-verified`, and `currentfive-skull-130-verified`. Both actor sides were compared against the OrbStack original.

Return (216) leaves the first callback for setup before publishing each vertical movement leg. Both sides measured 13.50 → 2.40 RMS across 126 frames in `currentfive-return-216-verified`.

The final Release comparison covered 467 moves, 934 default-variant contexts and 78,505 frames. No frame gaps or script-opcode mismatches were found. Mean RMS fell from 5.909 to 5.846. Five moves improved and none increased. All 70 focused Xcode tests passed. Final artifacts are `currentfive-final-ranking.json` and `currentfive-final-delta-summary.json`.

## Commit handoff validation on November 10

The focused local run covered 85 tests across affine tracks, sprite tracks, original playback, particle compositing, sprite-plane compositing, and renderer canaries. The 84 non-canary tests passed. `HGSSNativeRendererCanaryTests` reported 60 HUD comparison issues, reproduced unchanged on the preceding `371e183` commit in a detached worktree. This local canary failure is not counted as passing evidence for the follow-up corrections.

## Canary order dependence and window background follow-up

`HGSSNativeRendererCanaryTests` failed alone with 60 HUD issues and passed inside the full suite. An idle frame rendered before the first move frame of a process differs by one channel step from the same idle frame rendered afterwards, at fewer than 30 sampled HUD pixels. The later idle frame matches the move frames exactly. The canary now accepts one channel step in its HUD comparison. The SwiftUI state behind that step was not identified; `NSApplication` creation and font registration were ruled out.

The same investigation found that iris and OBJ-window frames passed the unclipped background through the OBJ RGB5 blend path, darkening it by about 1.6% (239 → 235). The clipped background is now copied without requantization. Seven scripts reach that path: 106, 231, 232, 252, 276, 293 and 334.

Those seven moves were exported before and after the change from Debug builds and compared on both sides against the November 9 `renderer-v0-aligned` capture at display offset +1. This capture predates the seeded corpus used in the sections above, so the absolute values are not comparable with them.

| Move | Samples | Mean stage RMS before and after |
| --- | ---: | ---: |
| 106 | 84 | 11.634 → 11.362 |
| 231 | 148 | 15.642 → 15.461 |
| 232 | 162 | 17.496 → 17.300 |
| 252 | 126 | 15.050 → 14.999 |
| 276 | 224 | 22.680 → 22.679 |
| 293 | 312 | 10.596 → 10.248 |
| 334 | 124 | 10.802 → 10.538 |

No samples were missing and no script opcodes differed. Of the 1,180 samples, 519 improved and 107 increased, the largest increase being 0.088 RMS. Reports are in `build/hgss-frame-reference/window-overlay-ab/`. The other 460 moves do not execute the changed code and were not re-exported.

The canary passed alone, and the full PetPresentation run passed 466 tests in 98 suites.

## Rebuilt seeded corpus and full comparison on November 10

The earlier seeded captures and ranking files were no longer on the working machine. The fixture ROM was rebuilt in the `pokeailday-hgss-reference-fast` container from pret/pokeheartgold `e1d5a460` with the committed `scripts/hgss-reference-battle.inc.c`. Its SHA-1 is `44c65e6b65e619c1c0ee653c3125236bb6bcfcc9`, equal to the recorded sound-group fixture. The rebuilt ELF places `gSPLRandomState` at `0x021d4738` and `gHGSSReferenceControl` at `0x0210ec80`. The core SHA-256 still begins `2bdaaab1`.

All 467 default-variant moves were captured on both sides with SPL seed 1, `--tail-frames 120 --max-frames 2400` and the JIT CPU. All 934 cases started and completed. Assist was captured separately with its LCG at `0x021d1928` seeded to 0.

The arm64 Release export of the current tree rendered 78,505 frames across 934 contexts. Comparison at display offset +1 found no missing frames and no script-opcode mismatches. Mean stage RMS is 5.911 against the SPL-seeded corpus and 5.841 with the matched Assist capture, compared with 5.846 recorded for the preceding build. Assist measured 1.722, Wring Out 13.16, Skull Bash 8.68 and Return 2.40, equal to their recorded values.

The largest context-averaged residuals are Bite (44) at 13.23, Wring Out (378) at 13.16, Swagger (207) at 13.14, Acupressure (367) at 13.02 and Acid Armor (151) at 13.02. Thirty-five moves remain above 10 RMS and 36 are below 3.

Captures are in `build/hgss-frame-reference/captures/seeded-20261110-*`, the app export in `release-app-20261110`, and the reports in `seeded-20261110-comparison-*` and `seeded-20261110-ranking.json`.

## Scanline rasterizer port and display-frame timing follow-up

All work in this section was measured against the seeded November 10 corpus with the same Release export and display offset +1. Each checkpoint re-exported and compared all 467 moves on both sides. No checkpoint had missing frames or script-opcode mismatches.

| Checkpoint | Change | Sample mean RMS | Moves above 10 | Moves below 3 |
| --- | --- | ---: | ---: | ---: |
| `seeded-20261110` | Baseline of the previous section | 5.841 | 35 | 36 |
| `scan1` | Particle polygons use a scanline rasterizer | 3.572 | 20 | 302 |
| `port3` | Every polygon uses the scanline path; unscaled Pokepic quads are drawn at integer positions | 3.216 | 16 | 353 |
| `c1` | Display-frame timing of OBJ-window, fade and clone tasks | 3.135 | 14 | 356 |
| `c2` | Display-frame timing of shake, squash, Teleport, Roar and native task 32 | 3.038 | 9 | 360 |
| `c3` | Task 34 cycle length, shadow flag, task 8 trail start | 2.988 | 9 | 365 |

Against the baseline, 439 moves improved by more than 0.05 RMS and none increased by more than 0.05. The comparison floor of the RGB565 capture is about 2 RMS.

The rasterizer change removed the triangle sampler and its per-polygon switches from `HGSSParticleCompositor`. `PokepicManager_DrawAll` in the pret source draws an integer quad of width `(80 * affineWidth) >> 8` centred on the picture, so `HGSSBattleScene` now draws unrotated, uncropped pictures at integer positions.

The timing changes share one observation from the captures: a Pokepic attribute write and most clone poses reach the display one frame after the task callback that makes them, the constructor callback shows nothing, and a BG scroll write reaches the display one frame before the Pokepic quads of the same callback.

| Area | Change | Moves and mean stage RMS before → after |
| --- | --- | --- |
| OBJ-window tracks | First callback shows nothing; duration 37 → 38 | 232: 11.55 → 2.53, 231: 7.27 → 3.29, 106: 2.93 → 2.08, 334: 2.58 → 2.01 |
| Native task 16 and 23 | Fade and hide ages follow the next display frame; task 23 lasts 85 callbacks | 148: 6.27 → 2.02, 185: 8.49 → 2.65 |
| Managed tasks 17 and 23 | Clone is hidden on the constructor callback; task 23 x uses the fixed-point rounding of the source | 101: 12.92 → 9.26, 271: 6.41 → 3.32 |
| Clone draw order | Additional shake draws are submitted in reverse order behind the last pose | 316: 11.91 → 1.62 |
| Native task 28 | Magnitude BG offset leads the picture offset by one frame | 222: 11.85 → 1.83 |
| Native task 18 | Night Shade target shake holds a ±2 px side offset between and after the ±8 px steps | 101 (included above) |
| Sprite task 3, native 15, 61 | Squash, Teleport and Roar poses follow the next display frame | 57: 11.80 → 3.91, 330: 10.85 → 3.67, 100: 6.75 → 2.22, 46: 9.92 → 3.09, 18: 4.86 → 1.84 |
| Native task 32 | The `HGSSMoveDestinyBondTracks` copies follow the next display frame; the target copy starts 64 px above and descends 8 px per frame | 262: 10.23 → 3.95 |
| Native task 34 | One cycle is `peak * delay * 2 + 4` callbacks | 209: 9.30 → 1.86 |
| Native task 8 | The second trail copy starts on callback 5 instead of 6 | 98: 7.16 → 2.21, 27: 6.63 → 2.27 |
| Native task 37 and 49 | Extrasensory warp starts on the frame after its callback (56 callbacks); task 49 lasts 33 | 326 remains at 11.59 |

Bit `0x80` of the move attribute byte that already supplies the HUD flag hides both Pokepic shadows. The 53 moves with that bit are the moves whose reference captures show no shadow. The foe shadow lies inside the masked HUD rectangle, so this change does not move the stage RMS; a box difference over the shadow area of one affected frame fell from 79 to 2.

Between `c2` and `c3` two moves increased, both by 0.02 RMS: 254 (2.58 → 2.60) and 342 (2.39 → 2.41). Their cause was not investigated.

### Residuals above 10 RMS after `c3`

| Move | Mean stage RMS | Status |
| --- | ---: | --- |
| Role Play (272) | 12.28 | Native task 70 timing and opacity are not matched. |
| Acid Armor (151) | 12.02 | Not investigated in this pass. |
| Extrasensory (326) | 11.59 | A steady difference of about 21 RMS remains in the warped rows. |
| Outrage (200) | 11.14 | Actor copies should be drawn behind the 3D particles. |
| Frenzy Plant (338) | 11.02 | The background return transition appears one frame later than in the capture; the cause is unresolved. |
| Substitute (164), Grudge (288), Aqua Jet (453), Megahorn (224) | 10.21–10.57 | Not investigated in this pass. |

Scaled OBJ copies such as the 1.4× Night Shade clone (101, 9.26) still differ. Drawing the clone as one double-size affine OBJ raised the residual from 13 to 20 and was reverted; the original probably transforms each OAM cell separately.

Exports and reports are `app-c1`…`app-c3`, `cmp-c*-*` and `c*-ranking.json` under `build/hgss-frame-reference/`.

The Debug PetPresentation run of the final tree passed 468 tests in 98 suites. Its first run after the timing changes reported 36 issues in 17 tests whose expectations encoded the previous callback ages, durations, copy direction and draw order; those expectations were moved to the measured behaviour. New tests cover the shadow flag and the task 8 trail start.

## Clone draw gate, per-cell OBJ affine and display-frame timing follow-up

Runs `c4`…`c6` compare all 467 moves (934 cases, 78,525 samples, no gaps or opcode mismatches) after each group of changes. Mean stage RMS went 2.876 (`c4`) → 2.784 (`c5`) → 2.665 (`c6`). Between `c5` and `c6`, 240 moves improved and 6 increased, the largest by 0.06 (400: 2.49 → 2.55). Three moves remain above 10 RMS.

| Area | Evidence | Result |
| --- | --- | --- |
| Pokémon-copy OBJ draw gate | In singles the copy sprite manager is only pushed to OAM by native tasks whose callbacks draw it: 7, 8, 11, 17, 21–23, 26, 32, 35, 38, 39, 55, 58, 59, 69, 70, 75, 78, 80–83, and 36 with selector bit `0x200`. The copy is not drawn on other ticks. | 200: 11.14 → 3.03 |
| Scaled copy OBJ | The 80x80 copy cell (`a/0/0/8` member 77) is six OBJs; each is transformed about its own centre, which is offset from the cell centre by `floor(offset * scale)`. | 101: 9.26 → 2.84, 93: 8.13 → 2.19, 94: 8.12 → 2.57, 97: 5.91 → 2.78, 248: 4.80 → 1.92 |
| Native tasks 11, 26, 35 | The copy stays visible through task 11's distortion and task 35's affine event after its first callback; task 26 fades the copy out. | 325: 7.82 → 4.47, 50: 3.35 → 2.38, 171: 5.88 → 3.97 |
| Native tasks 43, 59 | The 3D Pokepic shows each callback's pose one frame later than the OBJ plane. | included in 252 and 107 below |
| Ghost copies | Task 7 uses tone 196 for the first two copies on both sides; task 22 draws its earliest copy in front. | 104: 7.38 → 5.35, 107: 6.36 → 5.13 |
| Script waits | Opcode 1 waits one more callback for native tasks 53 and 68 and sprite tasks 7 and 24 to retire. | 457: 7.07 → 2.96, 255: 8.08 → 2.31, 460: 5.89 → 3.52, 338: 4.78 → 3.35 |
| Role Play, Acid Armor, Extrasensory | Task 70 lasts 38 callbacks; the Acid Armor and Extrasensory row tables follow the captured scanline mapping. | 272, 151 and 326 are no longer above 10 |
| Substitute doll | The doll uses its own picture offsets (back 16, front 24) and a small ground shadow. | 164 is no longer above 10 |
| Fake Out hands (sprite task 18) | Both alpha ramps lead the callback count by two frames. | 252: 8.03 → 2.23 |
| Foe shadow | The battle controller clears the shadow's Y-follow and affine requests after the picture enters (`Pokepic_SetAttr` 0x2c and 0x2d = 0), so the shadow stays 64x16 on the ground and only tracks X. | visible in 252 frames 31–36 |
| Viewport clipping | Polygons are clipped to the 256x192 viewport before the scanline walk, with texture coordinates interpolated once in single precision. | 63: 3.08 → 2.75, 153: 3.53 → 3.28, 126: 2.92 → 2.78 |
| Lock-On (sprite task 9) | Measured per-frame white blend: background 0, 0, 10, 16, 16, 6 and battlers 0, 14, 15, 16, 2, 1 sixteenths from callback 52; the blink starts at callback 63; the locked sequence advances two animation ticks per frame. | 199: 9.32 → 1.83 |
| Scary Face (sprite task 7) | The fade-out starts one frame earlier, and the script waits one more callback for the sprite to retire. | 184: 7.51 → 5.47 |
| Icicle Spear (sprite task 17) | The OBJ pose leads the callback count by one frame. | 333: 8.27 → 5.77 |

The Lock-On, Scary Face and Icicle Spear rows were measured per move after `c6` and are not part of a full run.

### Residuals after `c6`

| Move | Mean stage RMS | Status |
| --- | ---: | --- |
| Grudge (288) | 10.55 | Not resolved. |
| Aqua Jet (453) | 10.36 | Not resolved. |
| Megahorn (224) | 10.20 | Not resolved. |
| Move 223 | 8.94 | Not investigated. |
| Move 413 | 8.03 | The emitter wait ends one tick earlier than in the capture. |
| Icicle Spear (333) | 5.77 | The second and third icicles follow a different path between launch and hit. |

When a scaled foe Pokepic extends above the screen (Fake Out frames 31–36), one texel row in three differs in the top 20 rows. The clipped vertex's texture coordinate would have to reproduce the reference core's single-precision clip arithmetic exactly; this was not attempted.

Exports and reports are `app-c4`…`app-c6`, `cmp-c*-*` and `c*-ranking.json` under `build/hgss-frame-reference/`.

The Debug PetPresentation run of the final tree passed 469 tests in 98 suites. The run before the expectations were updated reported 14 issues in 8 tests that encoded the previous durations, callback ages, copy order and fade direction; they now assert the measured behaviour. A new test covers the copy draw gate.

## Shadow fade, brightness task, OBJ affine raster and wait retirement follow-up

Runs `c7`, `c8` and `c9` use the same 467-move seeded corpus. Mean stage RMS over all samples: `c6` 2.665 → `c7` 2.605 → `c8` 2.589 → `c9` 2.450 (mean of per-move means: `c8` 2.492 → `c9` 2.364). `c9` has one move above 10 (453).

| Area | Finding | Result (mean stage RMS) |
| --- | --- | --- |
| Grudge (sprite task 15) | The orbit X is mirrored by side and floored after mirroring; Y is not mirrored; the cell animation advances two ticks per frame. | 288: 10.55 → 2.90 |
| Pokepic shadow | The Pokepic palette fade also blends the shadow palette (`pokepic.c` 1254–1256). | visible in 199 |
| Opcode 85 brightness | The task advances two steps on every frame including the one it is created on, shows the peak, then reverses (count 6: 5, 10, 16, 11, 6, 0). While it runs BG0 is not a blend target, so translucent 3D pixels are opaque. | 231: 3.23 → 2.36, 199: → 1.83 |
| Background filler tiles | Tilemap entries outside palette bank 9 are filler and appear black in the captures; both exporters and the compositor now treat them so. | 224: 10.20 → 3.36 |
| Overlapping shakes (task 36) | A shake reads the picture position as its base when created. If an earlier shake that ends no later is displaced on the previous frame, that displacement stays in the base. | 223: 8.94 → 2.16 (85 unchanged at 2.29) |
| Clone alpha (task 38) | The task steps on its creation frame, the display shows that from the next frame, and the task retires one callback later. This replaces the per-move emitter offset for 413. | 413: 8.03 → 2.96 |
| Script waits | Opcode 1 also waits one more callback for native tasks 14, 20 and 31 and sprite tasks 1, 12 and 19; task 78 with a count lasts count + 1. | 425: 5.89 → 1.92, 96: 4.88 → 2.95, 180: 5.81 → 4.84, 269: 3.18 → 1.98 |
| Rotated and scaled OBJ | Sprite tasks 4, 10 and 26 are rastered like the hardware: floored OBJ centre, 8.8 inverse matrix from the FX sine table, integer sampling. Tasks 1 and 11 use the existing double-size path. Task 4 writes no rotation before its first swing. | 118: 5.96 → 1.85, 266: 6.51 → 1.83, 81: 5.35 → 3.59 |
| Follow Me (sprite task 26) | The leftward pass is drawn behind the picture. | included in 266 |
| Anger mark and speech bubbles | Sprite task 10 uses the 8.8 scale table 256, 281, 307, 332, 358, 358, 332, 307 with no start delay; sprite task 12 draws lower indices on top. | 259: 7.32 → 2.94, 207: 4.87 → 3.32 |
| Bonemerang (sprite task 6) | The bone cell animation advances two frames per tick. | 155: 5.78 → 1.92 |
| Double Team and Minimize | Task 7: on the player's side the darker pair is the fast one, the 7/7 fade starts on the last tick of the ninth sweep and holds the sweep's end position; tones are computed from the raw RGB555 values. Task 22: scale steps are rounded and the foot correction uses the doubled distance. | 104: 5.35 → 2.74, 107: 5.13 → 2.34 |
| Mean Look (sprite task 11) | The white flash is one frame later; the alpha pulse runs one callback ahead of the scale pulse; the post-intro ramp is one step earlier. | 212: 5.20 → 2.36 |
| Foresight (sprite task 8) | The last leg moves (−40, −40); the sprite fade starts one frame earlier and the target's white blend one frame later. | 193: 4.19 → 1.81 |
| Tail Glow copies (task 59) | The OBJ copies show each callback's position one frame late, like the picture. | 325: 4.47 → 3.13 |
| Mosaic (task 69) | The rising task's cleanup frame is captured without the copy. | 144: 4.15 → 3.11 |
| Background scroll and alpha | An opcode 17 velocity already moves the step displayed one tick earlier; kind 0 alpha transitions show each coefficient one frame earlier. | 69: 4.69 → 3.40, 433: 4.69 → 3.39 |
| Extreme Speed (task 51) | The first move shows one frame after creation. | 245: 6.75 → 6.09 |
| Icicle Spear (sprite task 17) | The final callback does not draw; a newer icicle is drawn once more at its previous pose while an older one is running. | 333: 5.77 → 5.10 |
| 3D over 2D blend | BG0 blends with weight (alpha + 1) / 32, measured exactly on six channels of move 466. | 466: 5.51 → 4.30 |

The blend weight changes every move with translucent particles. Between `c8` and `c9`, 143 moves improved by more than 0.03 and 67 regressed by more than 0.03; the largest regression is 318 (2.66 → 3.36), where the app was already brighter than the capture on accumulated bright particles. The 5-bit truncation of the hardware blend is not reproduced by the Core Graphics composite.

### Residuals after `c9`

| Move | Mean stage RMS | Status |
| --- | ---: | --- |
| 453, 283, 114, 138, part of 245 | 10.43, 7.18, 3.64, 4.29, 6.09 | Particle positions depend on the random stream and differ from the capture. Not resolved. |
| 293 | 6.30 | The capture includes the HUD; the remaining difference is at the translucent attacker's feet. Not investigated further. |
| 184, 321, 356, foe side of 96 and 207 | 5.47, 5.09, 3.71 | Texel-row sampling of scaled or rotated Pokepic polygons, the same class as the viewport-clip rows above. Not resolved. |
| 333 | 5.10 | The repeated icicle's rotation and draw order are estimated. |
| 180 | 4.84 | Ticks 59–100 not investigated. |

Diagnosis for the moves from 259 down to 144 in the `c7` ranking was done by five parallel read-only agents on the fixed `c7` data; every proposed change was then applied and A/B-compared one at a time on the single build tree.

Exports and reports are `app-c7`…`app-c9`, `cmp-c*-*` and `c*-ranking.json` under `build/hgss-frame-reference/`.

The Debug PetPresentation run of the final tree passed 469 tests in 98 suites. The run before the expectations were updated reported 26 issues in 6 suites that encoded the previous ticks, positions, copy speeds, tone images and the alpha / 31 weight; they now assert the measured values.

## Display levels, integer blends, fixed-point particle vertices and timing follow-up

Runs `c10`–`c14` use the same 467-move seeded corpus. Mean of per-move mean stage RMS: `c9` 2.364 → `c10` 1.337 → `c11` 1.139 → `c12` 0.904 → `c13` 0.432 → `c14` 0.104 (mean over all samples: 1.437 → 1.186 → 0.922 → 0.442 → 0.106). No run regressed a move by more than 0.03 against the run before it. In `c14` 315 moves are below 0.05, 438 below 0.5, 463 below 1.0, and the largest is 144 at 1.90. This section supersedes "Residuals after `c9`".

| Area | Finding | Result (mean stage RMS, `c10` → `c14`) |
| --- | --- | --- |
| Display levels | The capture shows five-bit colour as R/B `floor(c × 255 / 31)` and G `floor(((g << 1) \| (g >> 4)) × 255 / 63)`. The 3D plane, sprite plane, move background compositor, base backdrop texture and the palette tint, tone and grayscale outputs now emit these levels; blends truncate at five bits. | idle frames 0.57 → 0.00; 1: 0.68 → 0.00, 396: 2.67 → 0.00 |
| 3D over 2D | A translucent BG0 pixel is resolved against the 2D screen beneath it as `(source6 × (alpha + 1) + target5 × 2 × (31 − alpha)) >> 6` instead of a Core Graphics composite. BG0 does not blend over the Surf wave (BG2) or over OBJ copies drawn beneath it. | 466: 3.40 → 0.00, 257: 3.23 → 0.00, 318: 3.04 → 0.00, 325: 2.14 → 0.00 |
| Master brightness and palette fades | Brightness is `c + ((31 − c) × b >> 4)` on the five-bit plane; base palette fades use `base + ((end − base) × c >> 4)`; the backdrop colour revealed by a background shake takes the bank 0 fade. Kind 0 background alpha blends truncate. | 433: 2.84 → 0.00, 224: 2.67 → 0.01, 414: 2.57 → 0.02 |
| Particle vertices | Projection uses the SDK fixed-point matrices, a float32 six-plane clip and a truncated 1/16-pixel viewport transform; polygon draw types use element-wise truncated matrix products and 1/64 vertex quantisation. | 246: 1.97 → 0.47, 329: 2.28 → 0.00, 80: 1.86 → 0.13 |
| Polygon IDs | The counter is a six-bit field, so after the first lap it cycles through all 64 values rather than 6…63. | 345: 2.56 → 0.40 |
| Particle managers and task emitters | Managers update and draw in load order. Tasks 65 and 66 write emitter x and y only and keep z; the arc offset's last value keeps accumulating after arrival; an emitter deleted by a task callback is not drawn on that frame; task 65 pre-steps shorten the emitter life; the magnet callback subtracts the origin's x and y only. | 285: 3.24 → 0.00, 384: 3.18 → 0.00, 463: 3.19 → 0.12 |
| Pokepic polygons | Front pictures start at atlas V = 80; rotated pictures (task 4 selectors 0 and 2, task 25) use the FX sine table path; foot anchoring uses the exact fixed-point scale. | 321: 4.36 → 0.00, 213: 3.43 → 0.27 |
| OBJ affine raster | Sprite task 7 faces are several 64×64 OBJ with their own floored centres and owned rows; clone copies with a pivot use the double-size path; sprite tasks 1 and 20 draw lower OAM indices on top. | 184: 4.59 → 0.97, 262: 2.55 → 0.02, 81: 3.05 → 0.16 |
| Overlapping tasks | A later task 36 shake overrides an earlier one and uses the displacement at its creation as base; of overlapping task 68 shakes only the most recent write shows; a scrolling background axis ignores the task 68 offset. | 69: 2.57 → 0.07, 317: 1.56 → 0.29 |
| One-tick timing | Dig sinks one tick later (91); sprite task 3 appears and fades one step earlier and lasts one tick longer (271, 415); Mimic starts one tick later and scales both axes (102); Baton Pass ball (226), sprite end frames for tasks 1, 13, 19, 22, 25 (306, 232, 337, 265), task 8 last tick (27, 97, 98, 332), task 49 and task 23 blend alpha leads (57, 330, 185), sprite task 15 fade (288), Frenzy Plant first vine (338), Acid Armor creation frame (151), Destiny Bond fade (262), player-side Dark Void sink (464), scroll hold before an opcode 56 load (413, 461). | 271: 2.20 → 0.00, 102: 2.00 → 0.00, 226: 1.81 → 0.00, 306: 1.70 → 0.00, 338: 2.78 → 0.09, 91: 2.55 → 0.11 |
| Captured random seed | The player's Dark Void and Ingrain roots draw from the game LCG; the capture's state at that point is `0x02B32A14` (low 24 bits fixed by the boot path). | 464: 3.42 → 0.58 |

### Residuals after `c14`

| Move | Mean stage RMS | Status |
| --- | ---: | --- |
| 144 | 1.90 | DeSmuME's OBJ mosaic approximation keeps latched colours from previous blocks and frames (`_MosaicSpriteLinePixel`). This is an emulator artefact and is not reproduced. |
| Moves with A3I5 particle textures (417 0.67, 349 0.62, 246 0.47 and others) | ≤ 0.7 | The reference core expands three-bit alpha with the table 0, 4, 8, 13, 17, 22, 26, 31; the app keeps the hardware formula `(a << 2) + (a >> 1)`. A scratch build with the core's table matched these moves at 0.00. Not applied because it follows the emulator, not the hardware. |
| 151 | 1.30 | Particle state matches the trace on every frame; where the large bubble overlaps others the capture is denser. Cause not established. |
| 275 | 1.17 | Player-side lower-left area on ticks 43–57, 71–76, 91–96, 111–115. Not diagnosed. |
| 132, 184, 57, 134, 107, 166, 270 tick 37, 245 tick 39 | ≤ 1.1 | Single-frame or short differences with no established cause. |
| 338 and 413 tick 23 | — | The capture repeats the previous picture on the first display frame of that tick; the second display frame matches the app at 0.0. This is the comparator's frame choice. |
| 274 | excluded | The Assist body calls another move; the separate `assist` comparison is authoritative. |

Diagnosis for rounds two to five was done by parallel read-only agents on fixed run data (`c9`, `c10`, `c12`, `c13`); every proposed patch was then applied to the single build tree and A/B-compared before the next full run. One proposal was reversed after the A/B (the Dig step was one tick late, not early), and one (skipping polygon IDs for dying particles) was replaced by the six-bit wrap once a reference particle trace contradicted it.

`HGSSBattleBackdrop.platformsImage` has no caller in Sources and was left at its exported levels.

Exports and reports are `app-c10`…`app-c14`, `cmp-c*-*` and `c*-ranking.json` under `build/hgss-frame-reference/`.

## Pokepic clipping, affine inverse scale, BG2 picture mask and blend timing follow-up

Run `c15` uses the same corpus. Mean of per-move mean stage RMS: `c14` 0.104 → `c15` 0.079 (mean over all samples 0.106 → 0.079); 32 moves improved by more than 0.03 and none regressed. 336 moves are below 0.05, 448 below 0.5 and 466 below 1.0. The residual table below supersedes "Residuals after `c14`".

| Area | Finding | Result (mean stage RMS, `c14` → `c15`) |
| --- | --- | --- |
| Pokepic leaving the viewport | Such polygons are clipped in clip space with the software-sprite ortho matrix and float32, not in 2D screen space. | 464: 0.58 → 0.00, 65: 0.46 → 0.00, 165: 0.48 → 0.06, 313: 0.24 → 0.03 |
| Scale steps | Task 22 copies use the truncated accumulated 8.8 scale and the untruncated value for the foot correction; task 15 reads the interpolator's fx accumulator. | 107: 0.85 → 0.00, 245 tick 39: 10.2 → 0.8 |
| Double-size affine OBJ | The inverse scale is the rounded 20.12 reciprocal reduced to 8.8, not a truncated division. | 132: 1.06 → 0.00 |
| BG2 picture (native task 12) | BG0 does not blend over the Acid Armor picture on BG2; the scanline distortion ends one tick later. | 151: 1.30 → 0.00 |
| Ingrain roots | Of each overlapping pair the y + 0 roots are on top on the player's side and the y + 4 roots on the foe's side. Fitted to both captures; no decomp basis was checked. | 275: 1.17 → 0.09 |
| Background tint and BG0 brightness | The background tint is the truncating five-bit palette fade on the rastered plane, not an opacity overlay; BG0 brightness is applied inside the 3D resolve. | 148: 0.44 → 0.00, 212: 0.38 → 0.00, 199: 0.09 → 0.00 |
| Blend and fade timing | Task 17 and task 26 alpha one tick earlier (101, 171); task 23 draws its creation frame and its second coefficient is an independent ramp (185); palette task 63 with interval 0 starts one callback later (92); sprite task 11 fade-out (212), sprite task 1 fade (81), sprite task 20 hand fades and animation (270), sprite task 10 second mark's first scale (207, 259), sprite task 6 arc from the FX sine table (155), task 35 copy not drawn on its cleanup callback (50). | 101: 0.57 → 0.00, 185: 0.52 → 0.01, 171: 0.41 → 0.00, 92: 0.81 → 0.00, 270: 0.65 → 0.13 |

### Residuals after `c15`

| Move | Mean stage RMS | Status |
| --- | ---: | --- |
| 144 | 1.90 | DeSmuME's OBJ mosaic approximation; an emulator artefact, not reproduced. |
| Moves with A3I5 particle textures (51 0.74, 417 0.67, 349 0.62, 44 0.59, 157 0.57 and others) | ≤ 0.75 | Only the reference core's three-bit alpha table differs. A scratch build with that table measured 0.047 for the mean of per-move means, with 51 and 44 at 0.00. The app keeps the hardware formula. |
| 57, 330 | 0.93, 0.56 | Edge pixels of the water column OBJ on ticks 10–26. The affine parameters of task 49 were not confirmed in the decomp. |
| 184, 137 | 0.91, 0.72 | Single frames of sprite task 7 (184 ticks 28, 36, 42 and the fade). Cause not established. |
| 134 | 0.91 | Sprite task 2: the spoon's flash cell differs on ticks 54–66 and the end fade is one tick late. Not verified. |
| 166 | 0.71 | Tick 4 shows a transitional frame in the capture; ticks 20–152 differ by 2–4 every fourth tick. Cause not established. |
| 343, 100, 269, 270 tick 37 | ≤ 0.56 | Edge pixels of rotated or scaled pictures and single-tick differences without an established cause. |
| 338 and 413 tick 23 | — | Comparator frame choice (the capture repeats a picture on the first display frame of that tick). |
| 274 | excluded | The Assist body calls another move; the separate `assist` comparison is authoritative. |

Exports and reports are `app-c15`, `cmp-c15-*` and `c15-ranking.json` under `build/hgss-frame-reference/`.

## Matching the reference core: A3I5 alpha, OBJ mosaic, torn frames and end-of-script registers

Runs `c16`–`c20` use the same corpus. Mean of per-move mean stage RMS: `c15` 0.079 → `c16` 0.021 → `c17` 0.005 → `c18` < 0.001 → `c20` 0.000. In `c20` every one of the 467 moves has a mean stage RMS of exactly 0 on both sides (78,543 samples, no gaps, no opcode mismatches). No run regressed a move. This section supersedes "Residuals after `c15`".

The comparison target is the capture. Where the capture shows DeSmuME behaviour rather than documented hardware behaviour, the app now follows the capture; those rows are marked *emulator*.

| Area | Finding | Moves |
| --- | --- | --- |
| A3I5 alpha (*emulator*) | Three-bit texel alpha expands through the core's table 0, 4, 8, 13, 17, 22, 26, 31. | All moves with A3I5 particle textures (`c15` → `c16`: 0.079 → 0.021 overall) |
| OBJ mosaic (*emulator*) | The OBJ mosaic keeps a latched colour per screen column across blocks and lines (`_mosaicColors.obj`); a descending clone starts its latch on line 28. | 144 |
| Torn frame (*emulator*) | On move 338 tick 23 the capture shows rows 98 and below from the new state; the app reproduces that one frame. | 338 |
| Double-size affine OBJ | Flipped objects step with an arithmetic shift of the negated 20.12 value (`(-x) >> 4`). | — |
| Water column (task 49) | Three 64×64 double-size OBJ at x 0, 63, 126 in OAM order; each samples its own column 0 from a side-by-side object sheet (`*-objects.png`, written by `scripts/export-hgss-sprite-effects.py`) because the composited cell loses the overlapped column. The foot correction uses the fx accumulator; the first frame is 12/256 high with alpha 1/30. | 57, 330 |
| Pokepic depth and clipping | All Pokepics clip with the software-sprite ortho matrix (m11 −43691); depth is `u32floor((clipZ + w) / 2w × 4194303) << 2` in float, as the core computes it. | 425 |
| 3D polygon IDs | An opaque fragment keeps the last translucent polygon ID, so a later translucent fragment with the same ID is still rejected. | 217, 344 |
| Particle emitter axes | Emitter axes are cross products rounded per multiply; the tilt axis and hemisphere test follow `orthogonalAxes`. | — |
| Background map and backdrop | BG3 is a 512×256 map that wraps; the backdrop colour uses the five-bit display levels. | 180 |
| Grudge flames (sprite task 15) | The side sign scales the angular speed and the y amplitude, so the foe's flames orbit backwards from the same phases (`ov07_0222FBEC`, `ov07_0222FC44`). | 288 |
| End of script | The core clears BLDCNT on the tick the script ends, so an alpha-3 particle left in the last SPL buffer is drawn opaque; an end opcode 4 emitter wait has no extra tick. | 292, 34, 36 |
| Clone removal | Opcodes 59 and 60 remove the clone on the same tick; a task 75 copy is still drawn on its last counter callback. | 425, 461 |
| One-tick timing | Ingrain fade (EVA 13 on the first step, EVA 0 / EVB 15 on the last drawn frame), Nightmare strip from age 1, Hyper Voice window and actor hiding, Spite scanline shift from age 1, Kinesis transition, Helping Hand, Night Shade clone, task 23 creation frame. | 275, 171, 304, 180, 134, 270, 101, 185 |

### Residuals after `c20`

None. Move 274 stays excluded: the Assist body calls another move, and the separate `assist` comparison is authoritative.

Diagnosis used parallel agents on fixed run data, with the instrumented reference core (register, OAM, polygon and fragment dumps) in the local container. Every patch was applied to the single build tree with a before/after diff check and then measured by a full run.

Exports `app-c1`…`app-c15` and their `cmp-*` directories were deleted to free disk space. `app-c16`…`app-c20`, `cmp-c16-*`…`cmp-c20-*` and `c*-ranking.json` remain under `build/hgss-frame-reference/`.

## 2026-11-18 branch and battle verification

The existing reports for `app-full-20261118/manifest.json` share its SHA-256 `13891980902b42ff3f284591e6d5842c0baf009ed2c6756b82fd8c7ac7261644`. The aggregate uses the separately seeded Assist report in place of its two unaligned cases in the numbered shard. Every measured sample had stage RMS zero and all reference cases completed.

| Scope | Cases | Samples | Report |
| --- | ---: | ---: | --- |
| Default branch for 467 moves, both sides | 934 | 78,543 | `cmp-full-seeded-20261110-*` |
| Second branch for 22 moves, both sides | 44 | 3,210 | `cmp-full-variant1-seeded-20261118` |

The earlier second-branch report `cmp-v1-20261118` showed nonzero samples for Dig (91), Bide (117), Skull Bash (130), Present (217) and Snatch (289). Those cases have stage RMS zero in the later report. The evidence is for the fixed fixture, seeds, display offset and stage mask recorded in the reports. HUD and dialogue, additional species or seeds, and physical DS output remain outside this measurement.

The app runtime regression now selects Solar Beam through `TokenUsageStore`, checks its charge receipt and one PP consumption, reopens the saved battle, and checks the release receipt, HP change, KO, experience, result and final save. The same test checks that an intermediate gym KO does not exit the battle. `PetDomain` passed 381 tests, including charge and recharge, miss and immunity, interrupted multi-hit sequences, Substitute and switching. These tests check app behavior through the domain and runtime. Native-window timing and the original battle outcome comparison have separate evidence.

`GameSyncClientTests` passed 54 tests. The first `PetPresentation` run passed the 467-move render smoke test and reported four stale expectations in the Dig, Snatch and stat-stage tests. The working tree then contained corrections to those expectations. A rerun of all remaining 518 presentation tests passed against that tree. Selected HUD outputs were also inspected for long Korean and English nicknames.

### Additional species, seeds and hardware coverage

The app-side regression runs Diglett/Onix, Gastly/Gyarados and Jigglypuff/Machamp, with each side acting, for Rock Slide, Flamethrower and Fly's second branch. Each case uses SPL seeds 1, 42 and UInt32.max, for 54 combinations. It checks script completion, loaded species geometry, finite animation offsets and projected coordinates, different Rock Slide motion for different seeds, and identical motion when returning to seed 1. The same seed reaches both the particle wait calculation and the playback timeline and is included in the cache key. App callers use the existing default of 1.

The four targeted presentation suites passed all 35 tests. The first matrix run failed an assumption that the pool would never fill. The diagnostic rerun recorded the existing 200-particle limit in all 18 Rock Slide cases, including seed 1, and in none of the Flamethrower or Fly cases. Playback completed in every case. The regression records saturation, and the limit remains a hardware comparison point.

| Area | Evidence still needed |
| --- | --- |
| Additional species and seeds | The new regression checks app playback. A matched reference for those combinations is still needed to quantify pixel or timing differences. |
| DS hardware | No connected capture device or provenance-verified hardware capture was found. The existing reference is DeSmuME. Its alpha expansion, mosaic and partially updated frame are separate hardware checks. |
| Full battle screen | The prior mask omits HUD and dialogue. Offscreen app tests cover selected HUD, dialogue and battle transitions. A matched full-screen recording is needed to compare timing and visibility during a complete turn. |
| Battle and variation coverage | Three selected moves and six species do not exhaust species, forms, appearances or seed combinations. Combat RNG and the separate Assist RNG were outside the new SPL seed matrix. |

For the hardware comparison, retain the source recording, DS model, game region, move, battlers and acting side. A camera recording can establish visible sequence and timing at its capture resolution. Exact pixel and color checks need a direct capture and matching inputs, including RNG where controllable.
