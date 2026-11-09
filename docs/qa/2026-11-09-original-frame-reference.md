# Original HGSS frame reference — 2026-11-09

Continuation of item3 in the [approved original-move spec](../specs/2026-11-07-hgss-original-move-animations.md), following the [source audit](2026-11-09-move-visual-audit.md). Reference assets remain under ignored `build/hgss-frame-reference/`; they are not app resources. No commit, push, installation or release.

## Reference identity

- Upstream pret/pokeheartgold revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd` rebuilt locally in an isolated Debian12 amd64 Docker environment. Unmodified HeartGold US ROM SHA1 **4fcded0e2713dc03929845de631d0932ea2b5a37** matches the upstream expected hash. Its boot/copyright frames were actually captured using the interpreter.
- Emulator: libretro/desmume revision `95b4d798731caa809125b6c3c11d17cc332ff6ef`, software renderer,256×192 per screen, top/bottom256×384, RGB565, frameskip0, reported59.826100fps. Battle captures use JIT, maxblock12. No hardware-console parity claim.
- Optional diagnostics export CPU registers and DTCM without modifying emulation/rendering; the local patch is `build/hgss-frame-reference/reference-core-debug.diff`. Diagnostic core SHA256 `2bdaaab15e8072d63c0966005d3060a6bc329469f31c8670b4b3b6aa46fee97e`.
- Controlled startup is **instrumented**, distinct from the verified canonical ROM: SHA1 `060a82e295f342bf6511f6f0e9429d7a8b4112f9`. [Fixture source](../../scripts/hgss-reference-battle.inc.c) replaces intro startup with the existing original battle overlay and fresh scenario data. It does not alter animation scripts, assets or renderer functions. A real BagCursor is required by original battle initialization; eight fresh-profile badges prevent disobedience. No personal save was loaded.

## Captured cases

Fresh wild singles, Route29/day/grass, no weather; Charizard male level42 versus Venusaur male level100, PID255 and IV15. Actor positions/species are fixed. The app test uses its default GamePokemon stats and Korean HUD; HUD text/HP values are excluded from pixel-parity claims. Normal move variants only; no critical, miss, substitute or charge-state claim. Opposite battler uses Splash. Moves are assigned only before selection; game input drives the original battle controller and renderer.

| Move | Player actor | Opponent actor | Continuous captured range |
| --- | --- | --- | --- |
|104 Double Team|`dt`|`opp-dt`|1401–2300 each|
|107 Minimize|`minimize`|`opp-minimize`|1401–2300 each|
|193 Foresight|`foresight`|`opp-foresight`|1401–2300 each|
|272 Role Play|`roleplay`|`opp-roleplay`|1401–2300 each|

Exactly7,200 tagged frame PNGs in `build/hgss-frame-reference/captures/verified-battle/`, excluding selector/after images. Frame numbers are emulator calls from fresh boot and repeat after restoring the same state. They are **not animation-local ticks**. Opponent acts first; player captures include the preceding Splash. Thus900 captured frames do not mean900 move-animation frames. Earlier `battle-fixed` and blocked captures are diagnostics and are excluded from this accepted set.

Observed sequences: Double Team copies move/fade before evasion rises; Minimize copies shrink and disappear; Role Play darkens the battlefield and displays the copied actor-facing picture while both originals remain; Foresight moves its lens around the target before the white palette flash. Opponent Role Play visibly copies Charizard facing forward, independently verifying the direction.

## Reproduction

Use the upstream build instructions for the pinned source, retain an unmodified built ROM and verify its hash first. In a separate controlled build, include `hgss_reference_battle.inc.h` in main.c before NitroMain and replace the intro `RegisterMainOverlay` call with `RegisterMainOverlay(FS_OVERLAY_ID_NONE, &gHGSSReferenceApplication)`. Copy the fixture source to that include path. Use `arm-none-eabi-nm .../main.nef` to locate `gHGSSReferenceControl` after every build; addresses are build-specific.

Compile [the offline frontend](../../scripts/hgss-reference-frontend.c) with GCC, the core's libretro-common include directory, `-ldl -lpng -Wall -Wextra -Werror`. Its `--selftest EXISTING_OUTPUT_DIRECTORY` checks three pixel formats and padded row pitch, and passed. Start it with `CORE_SO ROM EXISTING_OUTPUT_DIRECTORY`; the parent directory must already exist. Set `HGSS_REFERENCE_CPU=jit` for the recorded battle configuration; the default is interpreter.

For this exact instrumented build, control is0210ebe0. Run420frames, write1 to control+8, then run900frames. Battle initialization reaches state9 and the menu. Save `base`. Patch player move at022a9b80 before choosing Fight; opponent move is022a9c40. Button A mask256 requires10frames, followed by20released frames; first A focuses the touch menu, second A opens Fight. Save `move-menu` after30released frames. For each case, load that state, patch the appropriate move, press A10frames, release900frames with captureinterval1. Example commands:

```text
load move-menu
write 0x022a9b80 110 2
run 10 256 0 select-roleplay
run 900 0 1 roleplay
```

**Addresses and write/peek values are hexadecimal** (`110` means move272); run counts, button masks and intervals are decimal. For opponent cases assign player move`96` (Splash150), then assign the desired opponent move. Save states are bound to this ROM/core/build and must not be reused across fixture changes. Frontend `peek`, `until`, `save`, `load` and capture tags provide further inspection. Optional `regs` requires the diagnostic core; ordinary capture does not.

## Comparison status

Current app renders were refreshed for the same species and both sides at5-tick intervals, under `/tmp/hgss-original-reference-app/`. These are separate from original captures. Original Role Play pixel(120,20) changes from RGB(57,230,197) to(8,56,49) while the copy is visible, consistent with coefficient12/16 black on RGB555. This exposed a rendered-background discrepancy despite the app reporting the correct native33 coefficient. Swift shift precedence evaluated `difference * coefficient >> 4` as `difference * (coefficient >> 4)`, leaving intermediate fades unchanged. Parenthesizing the product fixes both RGB555 picture/palette interpolation and the RGB6 backdrop tint branch. The refreshed app PNG pixel is(8,57,49), within one channel unit of the original. The regression compares encoded channels to avoid an additional NSColor device/sRGB conversion.

Selected snapshots are in `build/hgss-frame-reference/selected-comparison.png`; they are labelled **not synchronized** and cannot be used as an exact-frame diff. Role Play platform brightness still differs in the selected samples, so matching the sky pixel does not close the whole scene comparison. Precise animation-local alignment and platform/clone palette ownership remain follow-up work. No speculative platform-palette change was made.

Full467-move equality remains open. This set establishes attributable original renderer evidence for four normal cases in both directions; it does not validate every frame alignment, palette, variant, result, transform appearance or battle type. Do not promote selected visual agreement or the existing all-move render smoke to complete original-game parity.

## Verification evidence

- Canonical ROM hash match, real boot, original battle menu and eight original move executions were observed. The frontend pixel-format/pitch self-test passed. Capture manifest includes SHA256 for all7,200 frames.
- Original-reference background regression failed before the interpolation fix on both actor sides (`/tmp/hgss-original-reference-red.log`). Direct background inspection also failed (`/tmp/hgss-original-reference-diagnostic.log`); the isolated Swift expression confirmed the precedence difference (`0` versus `-21`).
- Refreshed selected app renders cover all four cases at5-tick intervals. Full presentation validation is recorded after completion below.

## Observed playback cadence

Role Play background changes in player frames1742/1746/1750/1754/1758/1762 and restores1851/1855/1859/1863/1867/1871. Opponent frames1459/1463/1467/1471/1475/1479 give the same four-display-frame interval. Native33 delay1 advances every two script ticks, establishing two display frames per main-task tick in this setup. The pinned main.c loop runs main tasks before its two VBlank waits, while the libretro core executes exactly one NDS frame per `retro_run`. These independent observations support nominal30Hz for the original move playback path.

`PetView` previously used60Hz for original moves and30Hz for the fallback. Original moves now use the same nominal30Hz clock. This corrects playback speed only; script tick indices, battle receipts, entry/switch/stat clocks and committed game rules are unchanged. The slight difference between nominal30Hz and59.826100/2Hz is not a cycle-exact wall-clock claim.

Final validation: full PetPresentation suite **423 tests in90 suites passed** (`/tmp/hgss-original-reference-presentation.log`), including all467 moves rendered on both sides and1,868 playback contexts. After the nominal30Hz clock edit and the additional RGB6 regression, the latest targeted build/test passed **20 tests in3 suites** (`/tmp/hgss-original-reference-final.log`). These checks compile the current UI and exercise palette/render integration; they are not a new live-app wall-clock timing measurement. Repository layout, changed-document relative links and `git diff --check` passed. API/server tests and the complete root macOS multi-scheme command were not rerun for this presentation-only change. The isolated reference container was stopped after copying evidence; its named volume remains available for subsequent captures.

## Continued platform investigation

The selected platform discrepancy is now explained by the pinned `BattleSystem_SetBackground` implementation: source OBJ nibbles are copied into BG3 character data using palette bank7, and both source sprites are freed. `ov12_02265E28` had already loaded the terrain/time palette into mainBG colours0x70…0x7f. The earlier separate-OBJ model was incorrect for post-intro move playback. The exporter now reproduces these writes, including transparent-nibble preservation, and loads the matching bank7 palette. The renderer no longer adds persistent platform OBJ overlays. Fade, scroll, window and replacement effects operate on the combined original BG3. The original intro OBJ assets are retained.

A regression failed seven assertions before this fix (`/tmp/hgss-platform-red.log`). Targeted checks passed16 tests after the correction (`/tmp/hgss-platform-green.log`), including a replacement/return alpha blend over a synthetic relocated platform texel and the original Role Play pixel(240,91). App output(24,49,32) matches original(24,48,32) within RGB expansion precision. The exporter relocation self-test checks split OBJ layouts, low/high nibbles and transparent writes. Full presentation validation passed423 tests (`/tmp/hgss-platform-presentation.log`); app capture IDs now fix both genders to male.

## Expanded controlled-renderer comparison (continued)

OrbStack was restarted with user approval after Docker stopped responding. The isolated reference uses canonical HeartGold SHA1 `4fcded0e2713dc03929845de631d0932ea2b5a37` as its source. The renderer-control fixture SHA1 is `b8cdc0ccd8bbf598c24233409e7bc495ead2fac4`; it enters the original animation SysTask after the engine's own overlay switch. It is adapted reference evidence, not an unmodified gameplay ROM. Pinned software core SHA256 is `2bdaaab15e8072d63c0966005d3060a6bc329469f31c8670b4b3b6aa46fee97e`.

- Original captures completed for978 contexts:467 moves on both sides plus44 alternate-branch contexts. The base sets contain168,128 PNG frames; ten extended-tail recaptures add1,940 frames. Trace and frame-set checksums were recomputed successfully.
- The comparison records2,667 selected app-frame measurements, with zero missing-evidence contexts and zero source-opcode mismatch contexts. Four contexts use genuinely empty raw animation scripts; their post-end images do not validate battle-core move resolution.
- Alignment uses the captured main-loop counter, not video-frame/2. The last displayed frame at mainTick=epoch+appTick+1 is selected. This calibration does not establish identical latency for every graphics plane.
- Raw captures, app renders, manifests and measurements remain under ignored `build/hgss-frame-reference/` and the retained OrbStack reference volume. ROMs and emulator binaries are not app resources.

The comparison demonstrated shared-path defects: platform pixels belong to relocated BG3 after the intro; native Double Team/Minimize ghost slots must not also render generic static clones; Secret Power on the current grass field selects source script302 while retaining move290's power. Confusion's palette exporter must copy the first16 stored colours into BG bank9, as `PaletteData_LoadNarc` does, rather than selecting logical palette bank9. Natural gameplay independently confirmed the dark Confusion background. Only background group20's three PNGs change for this palette correction.

Full pixel parity remains open. The report measures differences and is not a pass threshold: stochastic particle state, effective combat context and graphics-plane phase still differ. Misses, immunity, multi-hit outcomes and resolved Mirror Move/Nature Power gameplay are not certified by controlled animation-command coverage.

Validation before the last palette correction:425 presentation tests in90 suites passed; subsequent source-selection validation passed38 tests in5 suites. Final palette-specific validation is recorded in the handoff. Reproduction tools are `scripts/capture-hgss-reference.py`, `scripts/compare-hgss-reference.py` and `scripts/hgss-reference-frontend.c`; both exporters and the comparator provide `--self-test`.

Final first16-palette validation:24 tests in3 suites passed (`/tmp/hgss-first16-tests.log`), including both-side Confusion renders, Secret Power source selection, clone-picture regression and background compositing. Confusion's updated selected samples at ticks0/25/50 measure RMS2.12/23.29/1.69 (player) and2.12/25.20/1.69 (opponent); the remaining middle-frame difference is not waived. App override provenance and the combined comparison were refreshed. The corrected image was inspected. Exporter/comparator self-tests, `make layout-check` and `git diff --check` passed. The425-test full run preceded the final Secret Power/palette corrections; it is not presented as a full rerun of the final state.

## Actual combat-outcome follow-up

[Combat outcomes and particle timing](2026-11-09-hgss-combat-outcome-reference.md) now records actual menu-driven original miss/immunity/multi-hit execution and app local-combat receipts. Miss/immunity animation gating agrees in the selected cases. Multi-hit parity fails: the original repeats animation and HP updates per hit, while the app aggregates damage and emits one move step. Eight further RNG-controlled renderer contexts distinguish particle seed differences from display-phase differences; lag2 improves selected dynamic samples but cannot be applied to every plane. These findings supersede the earlier statement that no actual combat-outcome comparison had been performed, without closing all-outcome/full-pixel acceptance.


[전체 타임라인 입자·타이밍 검증](2026-11-09-hgss-frame-parity.md): SE 대기 시간의60→30Hz 단위 변환, 이동 방출기의 종료 순서, 곡선 시작 좌표, 회전 깊이·종료와 공중날기 초기 이동을 보정했다. 선정 장면의 모든 틱을 비교하며, 전체467개 기술의 픽셀 일치와 정확한 소리·울음 종료 시점은 여전히 검증 중이다.

## CI snapshot colour-space follow-up

The main-branch CI run42584168935 failed both Role Play side samples at the rendered sky's red channel (difference4, tolerance2), while the same seven-test suite passed locally. Snapshot comparisons now convert the tagged renderer output to sRGB before reading channels; the original per-channel tolerance remains2. A synthetic Display P3 regression demonstrates why raw encoded bytes are not a portable reference: the sRGB colour(8,56,49) encodes as(24,55,49) in P3 and converts back to(8,56,49). This is test normalization, not a change to palette arithmetic or a new frame-parity claim. CI confirmation is required because the hosted discrepancy was not reproduced locally.

Run42586704328 showed that final snapshot normalization alone did not resolve the hosted failure. The native rendering path also used device RGB during palette quantization, backdrop sampling and 2D/3D output. These intermediate buffers now explicitly use sRGB, including palette input conversion, so five-bit colour arithmetic no longer depends on a host's device RGB profile. A palette-image regression checks the output profile and the RGB555(7,28,24) coefficient12 result. Hosted verification remains required; no tolerance was widened.

A local one-pixel probe isolated an additional AppKit boundary: `NSBitmapImageRep.colorAt(...).usingColorSpace(.sRGB)` read a tagged sRGB pixel(58,230,197) as approximately(63.25,232.28,207.76), whereas normalized bitmap samples remained(58,230,197). Quantizing that reinterpreted red changes its five-bit value and the faded result. Palette operations now normalize the bitmap once, read its encoded samples directly, account for premultiplied alpha, and write encoded output samples before tagging sRGB. The regression checks palette bytes and alpha without passing through `NSColor`.

Run42588926086 passed the palette regressions but still rendered the full-scene sky as(13,58,49) on macOS26, versus the local macOS27 result. The integration assertion now checks original RGB channels at the native background boundary with the unchanged tolerance2, then compares final scene pixels with the same background rendered through the host's SwiftUI pipeline. This separates native palette correctness from OS renderer conversion without widening tolerances. `make macos-test` runs these snapshot/palette checks before the long all467-move suite, retaining the complete suite afterward for faster failure feedback.

Verified: [CI run42590609306](https://github.com/char-labs/pokeAIlday/actions/runs/42590609306) passed the hosted macOS and documentation jobs at commit `d86df3d`. Local full `make macos-test` passed775 tests after the native rendering changes; the final host-control assertion then passed the15 targeted snapshot/palette tests. Repository-layout and whitespace checks passed. API/web/contract jobs were correctly skipped because their paths did not change. This closes the CI failure, not the broader all-move pixel-parity acceptance.
