# HGSS capture repair verification

## Original evidence

Pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd: battle_command.c CalculateBallShakes/GetPokemonTask, sub0011, msg0197 IDs857/863–867; overlay07 resource table ov07_022375BC, NARC8. Export script and HGSSCaptureBalls.json retain source/resource/image hashes for all30 cells. Original spin/open cell timing is preserved; travel/affine movement is reconstructed, not a complete overlay07 port.

Playwright inspected Korean gameplay in headed Chromium, saved video frames via actual seeked/video-frame callbacks:
- https://www.youtube.com/watch?v=jodG8tqIZHM :448s ball open,450s zero-check escape,500s lock,502s registration.
- https://www.youtube.com/watch?v=kuKpWdGFa6g :228–230s use/one-check escape,252s zero-check escape,314s success. Actual success wording uses the caught verb rather than the app's previous generic catch wording. The one-check failure is a short single-line page; frames229.85s onward already show the opponent action.
- Source screenshots and local Vision OCR: output/playwright/hgss-capture-*, hgss-lugia-*, *dialogue-ocr.txt, *detail-ocr.txt, *copy-ocr.txt. OCR matches were visually inspected. These are research artifacts, not app resources.
- Korean use,0/1 escape, success and registration wording were visually checked.2/3 escape strings remain semantic translations of source message IDs865/866; Korean verbatim parity remains unverified. Full animation-frame parity, nickname entry and PC-transfer UI are not claimed.

## Probability and mechanics

Legacy independent suffix hashes were highly correlated: at threshold52428,10,000 seeds produced78.13% success versus40.9575% calculated. One hashed seed followed by sequential SplitMix64 UInt16 outputs now produces41.28% over20,000 seeds (counts3983/3167/2499/2095/8256 for0/1/2/3/4 successful checks). The tolerance regression uses the same four-comparison probability, while original integer arithmetic/ball and status modifiers remain unchanged. This is a product PRNG, not the HGSS PRNG. Existing saves/catches are preserved; future seeded outcomes intentionally change.

## Native app verification

Separate com.pokeailday.macos.captureqa bundle/save; production save was not replaced. Build artifacts and screenshots: build/ux-review/capture/.

- Native Poké Ball three-check failure: open/absorb, fall/shakes, escape and named outcome, then one Splash and next command screen. Stock5→4, foe Splash40→39, party remains1. native-failure-motion-*.png, native-failure-opponent.png, native-failure-next-menu.png, native-failure-result.json.
- Native Ultra Ball guaranteed success: real original ball frames, three physical shakes, click, success, registration; stock5→4, party1→2, no battle remains, caught Splash stays40. native-ultra-success-*.png, native-ultra-registration.png, native-ultra-success-result.json.
- Native Great Ball final-build success: Left switches medicine→balls, Enter uses selected Great Ball, second Enter during playback is ignored. Initial party indicator stays1 until success, then2; one ball consumed, no foe action. native-great-input-locked.png, native-great-success-motion-*.png, native-great-success-result.json.
- Friendly selected screenshots: native-ball-open.png, native-failure-result.png, native-success-result.png. Final Release app/domain binary hashes and30 bundled sprite images matched the installed app; deep signature verification passed. No audio files were added.

## Automated checks

- make macos-test passed all seven schemes: runtime18, window2, Domain252, token15, Presentation406 (including934 original move/actor render receipts), updates8, notifications5; /tmp/capture-full-final.log.
- Final copy/party-indicator refinements: Domain253, runtime18 and capture Presentation3 passed; /tmp/capture-domain-complete.log, /tmp/capture-runtime-complete.log, /tmp/capture-presentation-complete.log. Cases cover all0–4 outcomes, guaranteed catch, repeated input, save failure, forced replacement/gym guards, ball cells/rendering and reduced motion.
- Final Release build: /tmp/capture-release-complete.log. Impeccable detector returned no findings. Whitespace and changed-document links checked at handoff.
- An earlier runtime test caught duplicate failure outcome emission; the opponent-turn preamble no longer repeats the already-emitted result. An initial test fixture used a boolean for pendingPlayerSwitch, and the first presentation fixture omitted CaptureBalls resources; both fixtures were corrected. Failed attempts are not counted as successful verification.
