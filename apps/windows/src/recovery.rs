//! macOS field item use: `GamePokemon.localRecoveryReason`, `TrainerGame.applyRecoveryItem` and
//! `TrainerGame.fieldUseMessage` (HGSS `PartyMenu_GetItemUseMessage`).

use crate::items::{Inventory, ItemData};
use crate::l10n::Language;
use crate::pokemon::PartyPokemon;

/// `InventoryItem.revivalHP(maximumHP:)`.
fn revival_hp(item: &str, max_hp: u32) -> Option<u32> {
    match item {
        "revive" => Some((max_hp / 2).max(1)),
        "revivalHerb" => Some(max_hp.max(1)),
        _ => None,
    }
}

/// `InventoryItem.cures(_:)`, statuses as macOS `BattleStatus` raw values.
fn cures(item: &str, status: &str) -> bool {
    match item {
        "antidote" => status == "poison",
        "burnHeal" => status == "burn",
        "iceHeal" => status == "freeze",
        "awakening" => status == "sleep",
        "paralyzeHeal" => status == "paralysis",
        "fullHeal" | "fullRestore" => true,
        _ => false,
    }
}

/// `InventoryItem.effortStat`: the stat a vitamin raises (HP, Atk, Def, SpA, SpD, Spe).
pub fn effort_stat(item: &str) -> Option<usize> {
    ["hpUp", "protein", "iron", "calcium", "zinc", "carbos"]
        .iter()
        .position(|&v| v == item)
}

/// `GamePokemon.vitaminEffort` (`TryModEV`): 10 more up to 100 in its stat, the total at most 510.
pub fn vitamin_effort(current: Option<[i64; 6]>, stat: usize) -> Option<[i64; 6]> {
    let mut evs = current.unwrap_or([0; 6]);
    let others = evs.iter().sum::<i64>() - evs[stat];
    if evs[stat] >= 100 || evs[stat] + others >= 510 {
        return None;
    }
    evs[stat] = (510 - others).min(100.min(evs[stat] + 10));
    Some(evs)
}

/// `GameMove.ppUps`, read back from the maximum as the trade codec does; None without the move's base PP.
fn pp_ups(id: u16, max_pp: u8) -> Option<(u8, u8)> {
    let base = crate::pokemon::Catalog::load().move_by_id(id)?.pp;
    let step = (base / 5).max(1);
    Some((base, (max_pp.saturating_sub(base) / step).min(3)))
}

/// Whether the field bag can use `item` on `pokemon` (and the move at `slot` for PP items).
pub fn can_use(item: &ItemData, pokemon: &PartyPokemon, max_hp: u32, slot: Option<usize>) -> bool {
    if let Some(stat) = effort_stat(&item.id) {
        return vitamin_effort(pokemon.effort_values, stat).is_some();
    }
    if item.id == "ppUp" {
        return slot
            .and_then(|s| pokemon.moves.get(s))
            .and_then(|m| pp_ups(m.id, m.max_pp))
            .is_some_and(|(_, ups)| ups < 3);
    }
    if revival_hp(&item.id, max_hp).is_some() {
        return pokemon.hp == 0;
    }
    if item.category == "pp" {
        return slot
            .and_then(|s| pokemon.moves.get(s))
            .is_some_and(|m| m.pp < m.max_pp);
    }
    if pokemon.hp == 0 {
        return false;
    }
    if item.id == "fullRestore" {
        return pokemon.hp < max_hp || pokemon.status.is_some();
    }
    if item.healing.is_some() {
        return pokemon.hp < max_hp;
    }
    pokemon
        .status
        .as_deref()
        .is_some_and(|s| cures(&item.id, s))
}

/// Uses one `item` on `pokemon` and returns the result line, or None (nothing changes) when it has no effect.
pub fn apply(
    item: &ItemData,
    pokemon: &mut PartyPokemon,
    name: &str,
    max_hp: u32,
    slot: Option<usize>,
    inventory: &mut Inventory,
    language: Language,
) -> Option<String> {
    if !can_use(item, pokemon, max_hp, slot) || !inventory.consume(&item.id, 1) {
        return None;
    }
    if let Some(stat) = effort_stat(&item.id) {
        // The caller moves HP with the new maximum (`refreshLocalStats`).
        pokemon.effort_values = vitamin_effort(pokemon.effort_values, stat);
        let names = ["HP", "공격", "방어", "특수공격", "특수방어", "스피드"];
        let stat = if stat == 0 {
            "HP".to_owned()
        } else {
            language.s(names[stat])
        };
        return Some(language.t(
            "{pokemon}의 {stat} 기초 포인트가 올랐다!",
            &[("pokemon", name), ("stat", &stat)],
        ));
    }
    if item.id == "ppUp"
        && let Some(m) = slot.and_then(|s| pokemon.moves.get_mut(s))
        && let Some((base, ups)) = pp_ups(m.id, m.max_pp)
    {
        // `GameMove.applyPPUp`: the new maximum, and the PP rises by what it gained.
        let max = base + (base / 5) * (ups + 1);
        m.pp = m.pp.saturating_add(max.saturating_sub(m.max_pp));
        m.max_pp = max;
        let move_name = crate::pokemon::Catalog::load()
            .move_by_id(m.id)
            .map(|d| match language {
                Language::Korean => d.display_name.clone(),
                Language::English => d.english.clone(),
            })
            .unwrap_or_default();
        return Some(language.t("{move}의 최대 PP가 늘어났다.", &[("move", &move_name)]));
    }
    let (before_hp, before_status) = (pokemon.hp, pokemon.status.take());
    if let Some(hp) = revival_hp(&item.id, max_hp) {
        pokemon.hp = hp;
        return Some(language.t("{pokemon|은/는} 기력을 회복했다.", &[("pokemon", name)]));
    }
    if let (Some(amount), Some(m)) = (item.pp, slot.and_then(|s| pokemon.moves.get_mut(s))) {
        pokemon.status = before_status;
        m.pp = (u32::from(m.pp) + amount).min(u32::from(m.max_pp)) as u8;
        return Some(language.s("PP가 회복되었다."));
    }
    if let Some(amount) = item.healing {
        // Full Restore also cures a status at full HP.
        if item.id != "fullRestore" {
            pokemon.status = before_status.clone();
        }
        pokemon.hp = (pokemon.hp + amount).min(max_hp);
        let healed = (pokemon.hp - before_hp).to_string();
        if pokemon.hp == before_hp {
            return Some(language.t("{pokemon|은/는} 건강해졌다.", &[("pokemon", name)]));
        }
        return Some(language.t(
            "{pokemon}의 HP가 {amount} 회복되었다.",
            &[("pokemon", name), ("amount", &healed)],
        ));
    }
    let line = match (item.id != "fullHeal")
        .then_some(before_status.as_deref())
        .flatten()
    {
        Some("poison") => "{pokemon}의 독은 깨끗이 사라졌다.",
        Some("paralysis") => "{pokemon}의 마비가 풀렸다.",
        Some("burn") => "{pokemon}의 화상이 나았다.",
        Some("freeze") => "{pokemon}의 얼음이 녹았다.",
        Some("sleep") => "{pokemon|은/는} 눈을 떴다.",
        _ => "{pokemon|은/는} 건강해졌다.",
    };
    Some(language.t(line, &[("pokemon", name)]))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::items::catalog;
    use crate::pokemon::MoveSlot;

    fn pokemon(hp: u32, status: Option<&str>) -> PartyPokemon {
        PartyPokemon {
            id: String::new(),
            ivs: [0; 6],
            nature: "hardy".into(),
            ability_slot: 0,
            hp,
            moves: vec![MoveSlot {
                id: 10,
                pp: 30,
                max_pp: 35,
            }],
            processed_moves: Vec::new(),
            pending_moves: Vec::new(),
            nickname: None,
            held_item: None,
            status: status.map(Into::into),
            ..PartyPokemon::default()
        }
    }

    /// `vitaminEffort` and `applyPPUp` as macOS: 10 up to 100, 510 in all; PP Up three times at most.
    #[test]
    fn vitamins_and_pp_up_follow_macos() {
        assert_eq!(vitamin_effort(None, 1), Some([0, 10, 0, 0, 0, 0]));
        assert_eq!(
            vitamin_effort(Some([0, 95, 0, 0, 0, 0]), 1).map(|e| e[1]),
            Some(100)
        );
        assert_eq!(vitamin_effort(Some([0, 100, 0, 0, 0, 0]), 1), None);
        assert_eq!(
            vitamin_effort(Some([255, 0, 250, 0, 0, 0]), 1).map(|e| e[1]),
            Some(5)
        );
        assert_eq!(vitamin_effort(Some([255, 0, 255, 0, 0, 0]), 1), None);
        let items = catalog();
        let item = |id: &str| items.iter().find(|i| i.id == id).unwrap();
        let mut bag = Inventory::default();
        bag.add("ppUp", 4);
        bag.add("protein", 1);
        let ko = Language::Korean;
        // Move 10 (Scratch) has 35 base PP: 42, 49, 56, then no more.
        let mut p = pokemon(20, None);
        p.moves[0].max_pp = 35;
        for max in [42, 49, 56] {
            assert!(apply(item("ppUp"), &mut p, "파이리", 20, Some(0), &mut bag, ko).is_some());
            assert_eq!(p.moves[0].max_pp, max);
        }
        assert_eq!(p.moves[0].pp, 51);
        assert!(apply(item("ppUp"), &mut p, "파이리", 20, Some(0), &mut bag, ko).is_none());
        assert_eq!(
            apply(item("protein"), &mut p, "파이리", 20, None, &mut bag, ko).as_deref(),
            Some("파이리의 공격 기초 포인트가 올랐다!")
        );
        assert_eq!(p.effort_values, Some([0, 10, 0, 0, 0, 0]));
    }

    /// The lines macOS printed for the same uses (`WindowsReferenceExport.w3`, 2026-12-13).
    #[test]
    fn field_uses_match_macos() {
        let items = catalog();
        let item = |id: &str| items.iter().find(|i| i.id == id).unwrap();
        let mut bag = Inventory::default();
        let ko = Language::Korean;
        let mut p = pokemon(9, None);
        assert_eq!(
            apply(item("potion"), &mut p, "파이리", 20, None, &mut bag, ko).as_deref(),
            Some("파이리의 HP가 11 회복되었다.")
        );
        assert_eq!((p.hp, bag.quantity("potion")), (20, 1));
        assert_eq!(
            apply(item("potion"), &mut p, "파이리", 20, None, &mut bag, ko),
            None,
            "full HP"
        );
        assert!(
            !can_use(item("ether"), &p, 20, None),
            "an Ether needs a move"
        );
        assert_eq!(
            apply(item("ether"), &mut p, "파이리", 20, Some(0), &mut bag, ko).as_deref(),
            Some("PP가 회복되었다.")
        );
        assert_eq!(p.moves[0].pp, 35);
        let mut fainted = pokemon(0, Some("burn"));
        bag.add("revive", 1);
        bag.add("burnHeal", 1);
        assert!(!can_use(item("burnHeal"), &fainted, 20, None), "fainted");
        assert_eq!(
            apply(
                item("revive"),
                &mut fainted,
                "파이리",
                20,
                None,
                &mut bag,
                ko
            )
            .as_deref(),
            Some("파이리는 기력을 회복했다.")
        );
        assert_eq!((fainted.hp, fainted.status.as_deref()), (10, None));
        let mut burnt = pokemon(20, Some("burn"));
        assert_eq!(
            apply(
                item("burnHeal"),
                &mut burnt,
                "파이리",
                20,
                None,
                &mut bag,
                ko
            )
            .as_deref(),
            Some("파이리의 화상이 나았다.")
        );
    }
}
