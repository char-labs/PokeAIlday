# Party summary and targeted medicine

## Reference and intent

Extend the existing 512×384 popover (2× Nintendo DS screen dimensions) with
the HGSS party-to-summary and bag-to-target interaction. Preserve six compact
party slots, green HP bars with yellow/red low-HP states, explicit status text,
and the existing pixel panels. Show condition, six server stats/IVs, and four
move PP rows on separate summary tabs. Do not invent missing legacy IVs.

Primary reference: Nintendo's HeartGold instruction booklet, menu/party and
items sections: https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_HeartGold
The summary shortcut for recovery tools is a product convenience, not a claim
that the original HGSS had the later-generation Restore menu command.

## Medicine flow

- Choose a recovery item in the bag or battle bag, then select an owned party
  member. HP and status appear beside each target.
- GET /v1/game/item-options?item=ID returns server-derived canUse/reason for
  each target and, for PP items, each move. No prompt/log content is sent.
- Disabled targets remain visible with a reason. Full HP, fainting, no matching
  status, full PP, exhausted PP Up count and no stock never consume items.
- PP recovery and PP Up offer explicit move selection. PP Up is disabled in battle.
- POST /v1/game/commands useItem includes pokemonId and optional moveSlot.
  Server ownership, stock, target condition, battle constraints and the expected
  save version are rechecked in the transaction using the same policy as preview.
- A successful medicine action in battle spends an opponent turn even when
  used on a bench member; the opponent attacks the active member.
- Loading and connection/auth failure disable usage and provide retry. The
  response updates HP/status/PP, stock and the next set of eligible targets.
- Keep all flows inside the popover; allow internal scrolling at fixed size.

## Acceptance

Party summary is reachable for any member without changing the representative
pet. Medicine may target a non-active owned member. Preview and command agree,
invalid targets never consume stock, fainted members cannot be revived by the
currently supported non-revival medicines, PP selection affects only the chosen
move, and cross-account IDs are rejected.
