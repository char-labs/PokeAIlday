> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS capture playback and outcome repair

Status: Verified 2026-11-08 within the documented evidence limits; approved by the user's request.

## Observed gaps

Local capture commits a result but emits no capture animation receipt and uses one generic failure message. Four separate FNV hashes of adjacent suffixes produce correlated UInt16 rolls:10,000 deterministic seeds at threshold52428 yielded78.13% capture instead of the calculated40.96%. Preserve earlier uncommitted revival/status work.

## Accepted scope

- Keep original Gen4 integer arithmetic and three supported ball multipliers10/15/20; use four sequential mixed PRNG samples with deterministic replay. This intentionally changes future seeded outcomes to correct their distribution; saves and previous catches are preserved.
- One immutable receipt owns ball identity, shake count and success. Render throw→open/absorb→close/fall/bounce→0–3 shakes→escape or click. Success uses three visible shakes, not four. Never reroll from presentation. No audio assets.
- A failed attempt consumes one ball and one opponent action; success never lets the opponent attack. Guard gym, fainted targets, forced replacement and duplicate input. Atomic save failure publishes no receipt/consumption.
- Outcome wording follows msg0197 IDs863–866 for shake counts0–3, success867, use857. Korean verbatim wording requires original Korean video evidence; otherwise label semantic translation honestly.
- During playback block confirmation; automatically reveal the outcome when motion ends. Confirm failure to continue foe action/residual/menu. Success keeps the caught foe hidden and announces first-species registration, then resolves current party capacity policy. The party indicator keeps its pre-capture count until the result page. Party-full release is a product limitation, not HGSS PC storage parity.
- Preserve pixel appearance/ball variants and native keyboard operation; Reduce Motion keeps an abbreviated readable capture state sequence.

## Evidence and verification

Source pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd: battle_command.c CalculateBallShakes/GetPokemonTask, sub0011, msg0197. Compare public Korean HGSS gameplay via Playwright, record timestamps and screenshots. Domain tests cover arithmetic, unbiased distribution, all outcomes and turn/stock behavior; presentation tests cover phases, role visibility, ball variants and reduced motion; runtime tests cover queue/save/duplicate behavior. Build and verify isolated native success/failure paths before handoff.


## Original Korean video evidence

- https://www.youtube.com/watch?v=jodG8tqIZHM :448s open ball,450s zero-shake escape wording,500s locked ball,502s registration.
- https://www.youtube.com/watch?v=kuKpWdGFa6g :228–230s use/one-check escape,252s zero-check escape,314s success. Frame callbacks at229.85s confirm transition to opponent action after the one-line escape message.
- Confirmed Korean use,0/1 escape, success and registration wording.2/3 escape strings remain translations of source IDs865/866, not certified Korean-ROM transcription. Overlay07 travel/affine routines are reconstructed, so full frame parity is not asserted.


Verification: [implementation checklist](../plans/2026-11-08-hgss-capture-playback.md), [QA evidence](../../qa/2026-11-08-hgss-capture-playback.md). Current knowledge updated in docs/domain/local-single-player.md.
