# Local revival medicines

Status: Approved by the user's item-addition request.

Add 기력의조각 (`revive`) and 부활초 (`revivalHerb`) to the existing medicine pocket and local Friendly Shop, both available at Lv.5 with no badge requirement. Use pinned HGSS item-icon NCGR/NCLR assets, not generic drawings. Original item-data prices are1500 and2800. Revive restores floor(maxHP/2), at least1HP; Revival Herb restores maxHP. Only HP0 owned targets qualify. Clear stale fainted status, preserve PP, consume one item only after validating target/stock. Reusing on a living Pokémon has no effect and spends neither stock nor battle turn.

Use the current party target selection/HP animation. In an ongoing battle with a living active Pokémon, reviving a fainted bench member consumes the normal opponent action. Forced replacement must be resolved first. Preview and command must agree. Preserve old saves with zero initial stock; do not grant free items or change real user state for QA.

The local game has no friendship model. The original herb friendship penalty is explicitly outside this item-addition scope; do not claim full friendship fidelity or invent visible unsupported copy.

Source: pinned pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, `files/itemtool/itemdata/item_data.csv`, `src/item.c` icon mapping (Revive40/42, Revival Herb56/57), `src/use_item_on_mon.c` half-HP rounding.

Verify purchase/stock/persistence, odd and1HP rounding, target eligibility, failed-use atomicity, battle turn accounting and party HP animation with original icons. The user's separate `!` question is diagnosed only: pending learning remains deferred during battle; indicator behavior is unchanged in this item work.

Verified 2026-11-08:240 Domain tests,15 app-runtime tests (including persisted purchase/use of both items),29 targeted Presentation tests and Release build passed. All934 move-render receipts passed in the broader run. The first broad run failed only the legacy30x30-all-items assertion; the updated visual audit accepts the two original32x32 icons and passed on rerun. The broad Make invocation itself is recorded as failed, not relabeled successful. Native isolated QA (`com.pokeailday.macos.revivalqa`) bought both items (10000→8500→5700), revived Pikachu0→43/87 and Ivysaur0→70/70 with intermediate HP animation screenshots, and persisted zero remaining revival stock. The canonical profile's shop was inspected without purchasing. Canonical app installed/relaunched with original save preserved. Evidence: `build/ux-review/revival-items/`.
