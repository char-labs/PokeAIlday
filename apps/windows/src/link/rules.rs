//! macOS `TrainerGame` trade rules (TradeExchange.swift) on this app's save: what blocks a trade, which Pokémon may
//! be given and received, the swap itself, and the record kept until the other side is known to have saved too.

use serde::{Deserialize, Serialize};

use super::legality::{readable_by_kanto_apps, verified};
use super::pokemon::{GamePokemon, from_game, to_game};
use super::trade::Rejection;
use crate::battle::data::Data;
use crate::battle::fighter::Fighter;
use crate::pokemon::{Catalog, PartyPokemon};
use crate::save::GameSave;

pub const HISTORY_LIMIT: usize = 16;
pub const BLOCKED_LIMIT: usize = 64;
const MAXIMUM_PARTY: usize = 6;
const EXP_SHARE: &str = "exp-share";
/// `KantoSpecies.tradeEvolutions`: Kadabra, Machoke, Graveler and Haunter.
const TRADE_EVOLUTIONS: [(u32, u32); 4] = [(64, 65), (67, 68), (75, 76), (93, 94)];

/// `TradeRecord`: the Pokémon given, exactly as it left, until the other side's result is known.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TradeRecord {
    /// The session's ID, the same on both apps.
    pub id: String,
    /// The other trainer's ID.
    pub peer: String,
    pub given: PartyPokemon,
    pub received_id: String,
}

/// A party member with its growth (the lead's is the save's `pet`).
pub fn member(save: &GameSave, index: usize) -> Option<PartyPokemon> {
    let mut m = save.party.get(index)?.clone();
    if index == 0 {
        m.growth = save.pet.clone();
    }
    m.growth.is_some().then_some(m)
}

/// Puts a member with its growth into `index`, the lead's growth back into `pet`.
fn set_member(save: &mut GameSave, index: usize, mut m: PartyPokemon) {
    if index == 0 {
        save.pet = m.growth.take();
    }
    if index < save.party.len() {
        save.party[index] = m;
    } else {
        save.party.push(m);
    }
}

fn index_of(save: &GameSave, id: &str) -> Option<usize> {
    save.party
        .iter()
        .position(|m| m.id.eq_ignore_ascii_case(id))
}

fn species_of(save: &GameSave, index: usize) -> Option<String> {
    member(save, index)
        .and_then(|m| m.growth)
        .map(|g| g.species)
}

/// `tradeBlock`: the first outstanding task, the one the trade dialogue shows.
pub fn block(save: &GameSave) -> Option<Rejection> {
    if save.trainer.is_none() {
        Some(Rejection::NoTrainerCard)
    } else if save.encounter.battle.is_some() {
        Some(Rejection::BattleInProgress)
    } else if save.encounter.nickname_offer.is_some() {
        Some(Rejection::NicknamePending)
    } else if save.party.iter().any(|m| m.pending_evolution.is_some()) {
        Some(Rejection::EvolutionPending)
    } else {
        None
    }
}

/// `pokemonForTrade`: the Pokémon as it leaves the save. The Exp. Share stays in the bag.
pub fn for_trade(save: &GameSave, id: &str, catalog: &Catalog, data: &Data) -> Option<GamePokemon> {
    let mut g = to_game(&member(save, index_of(save, id)?)?, catalog, data)?;
    if g.held_item.as_deref() == Some(EXP_SHARE) {
        g.held_item = None;
    }
    Some(g)
}

/// `holdsUniqueSpecies`: a legendary already in the party, a box or an unsettled trade.
fn holds_unique(save: &GameSave, name: &str, excluding: Option<&str>, data: &Data) -> bool {
    let unique = data.dex(name).is_some_and(|dex| data.is_unique(dex));
    unique
        && ((0..save.party.len()).any(|i| {
            species_of(save, i).as_deref() == Some(name)
                && excluding.is_none_or(|x| !save.party[i].id.eq_ignore_ascii_case(x))
        }) || save.encounter.storage.all().any(|f| f.species == name)
            || save
                .unsettled_trade
                .as_ref()
                .and_then(|t| t.given.growth.as_ref())
                .is_some_and(|g| g.species == name))
}

/// `tradeRejection(receiving:giving:)`: the other app is a trust boundary.
pub fn rejection_receiving(
    save: &GameSave,
    received: &GamePokemon,
    giving: Option<&str>,
    catalog: &Catalog,
    data: &Data,
) -> Option<Rejection> {
    if verified(received, catalog, data).is_none() {
        return Some(Rejection::IllegalPokemon);
    }
    let name = &received.progression.profile.species_name;
    // Offers can cross before the player chooses: a same-species swap may still be legal.
    let outgoing = giving.map(str::to_string).or_else(|| {
        (0..save.party.len())
            .find(|&i| species_of(save, i).as_ref() == Some(name))
            .map(|i| save.party[i].id.clone())
    });
    if holds_unique(save, name, outgoing.as_deref(), data) {
        return Some(Rejection::AlreadyOwned);
    }
    let owned = save
        .party
        .iter()
        .any(|m| m.id.eq_ignore_ascii_case(&received.id))
        || save
            .encounter
            .storage
            .all()
            .any(|f| f.id.eq_ignore_ascii_case(&received.id));
    owned.then_some(Rejection::AlreadyOwned)
}

/// `tradeRejection(giving:receiving:peerAcceptsVoltTackle:peerAcceptsJohto:)`; `peer_accepts` is (Volt Tackle, Johto).
pub fn rejection_giving(
    save: &GameSave,
    id: &str,
    received: Option<&GamePokemon>,
    (peer_accepts_volt_tackle, peer_accepts_johto): (bool, bool),
    catalog: &Catalog,
    data: &Data,
) -> Option<Rejection> {
    if let Some(block) = block(save) {
        return Some(block);
    }
    if save.unsettled_trade.is_some() {
        return Some(Rejection::PendingTrade);
    }
    let Some(index) = index_of(save, id) else {
        return Some(Rejection::NotInParty);
    };
    let Some(mine) = member(save, index).and_then(|m| to_game(&m, catalog, data)) else {
        return Some(Rejection::NotInParty);
    };
    // The same check the other side runs: an edited Pokémon is stopped here, before it is offered.
    if verified(&mine, catalog, data).is_none() {
        return Some(Rejection::TamperedPokemon);
    }
    // An older app would refuse it as edited and block this trainer, so it is not offered there.
    if !peer_accepts_volt_tackle && mine.moves.iter().any(|m| m.move_id == Some(344))
        || !peer_accepts_johto && !readable_by_kanto_apps(&mine, catalog, data)
    {
        return Some(Rejection::PeerNeedsUpdate);
    }
    let healthy_after = save
        .party
        .iter()
        .enumerate()
        .any(|(i, m)| i != index && m.hp > 0)
        || received.is_none_or(|r| r.hp > 0);
    if !healthy_after {
        return Some(Rejection::LastHealthy);
    }
    received.and_then(|r| rejection_receiving(save, r, Some(id), catalog, data))
}

/// `trade(giving:receiving:record:)`: gives one party Pokémon and puts the received one, as this app rebuilt it,
/// in its slot. Kadabra, Machoke, Graveler and Haunter arrive waiting to evolve. With `record` (session, peer), the
/// save remembers the trade until the other side is known to have saved it too.
pub fn trade(
    save: &mut GameSave,
    giving: &str,
    received: &GamePokemon,
    record: Option<(&str, &str)>,
    catalog: &Catalog,
    data: &Data,
) -> Result<(), Rejection> {
    if let Some(r) = rejection_giving(save, giving, Some(received), (true, true), catalog, data) {
        return Err(r);
    }
    let index = index_of(save, giving).ok_or(Rejection::NotInParty)?;
    let mut arrived = verified(received, catalog, data)
        .as_ref()
        .and_then(from_game)
        .ok_or(Rejection::IllegalPokemon)?;
    let mut given = member(save, index).ok_or(Rejection::NotInParty)?;
    if given.held_item.as_deref() == Some(EXP_SHARE) {
        save.inventory.add("expShare", 1);
        given.held_item = None;
    }
    // `arriveByTrade`: the other save's evolution is dropped; this app's trade evolution waits instead.
    let dex = catalog
        .species(&received.progression.profile.species_name)
        .map(|s| s.dex);
    // Onix, Scyther, Seadra, Slowpoke, Poliwhirl and Porygon evolve only while holding their item.
    let held = arrived.held_item.clone();
    arrived.pending_evolution = TRADE_EVOLUTIONS
        .iter()
        .find(|e| Some(e.0) == dex)
        .map(|e| e.1)
        .or_else(|| {
            crate::pokemon::HELD_ITEM_TRADE_EVOLUTIONS
                .iter()
                .find(|e| Some(e.0) == dex && held.as_deref() == Some(e.1))
                .map(|e| e.2)
        })
        .and_then(|target| catalog.species.iter().find(|s| s.dex == target))
        .map(|s| s.name.clone());
    arrived.evolution_stopped_at = None;
    arrived.friendship = dex.map(crate::pokemon::base_friendship);
    if save
        .encounter
        .active
        .as_deref()
        .is_some_and(|a| a.eq_ignore_ascii_case(giving))
    {
        save.encounter.active = None;
    }
    if arrived
        .growth
        .as_ref()
        .is_some_and(|g| g.species == "Unown")
    {
        let form = arrived.unown_form.clone().unwrap_or_else(|| "a".into());
        if !save.encounter.unown_forms.contains(&form) {
            save.encounter.unown_forms.push(form);
        }
    }
    set_member(save, index, arrived);
    if let Some(dex) = dex
        && !save.encounter.caught.contains(&dex)
    {
        save.encounter.caught.push(dex);
    }
    if let Some((id, peer)) = record {
        save.unsettled_trade = Some(TradeRecord {
            id: id.into(),
            peer: peer.into(),
            given,
            received_id: received.id.clone(),
        });
        save.recent_trade_ids.push(id.into());
        let extra = save.recent_trade_ids.len().saturating_sub(HISTORY_LIMIT);
        save.recent_trade_ids.drain(..extra);
    }
    Ok(())
}

/// The other side saved the trade too: nothing is left to check.
pub fn settle(save: &mut GameSave, id: &str) {
    if save.unsettled_trade.as_ref().is_some_and(|t| t.id == id) {
        save.unsettled_trade = None;
    }
}

/// `undoTrade`: the other side never saved the trade. What was received goes, wherever it is now, and what was
/// given comes back as it left: its old party slot, else the party's end, else the first free box slot. False,
/// changing nothing, when there is no such trade or no room.
pub fn undo(save: &mut GameSave, id: &str, now: i64, data: &Data) -> bool {
    let Some(record) = save.unsettled_trade.clone().filter(|t| t.id == id) else {
        return false;
    };
    if save.encounter.battle.is_some() {
        return false;
    }
    let mut next = save.clone();
    let slot = index_of(&next, &record.received_id);
    next.encounter.storage.remove(&record.received_id);
    let owned = index_of(&next, &record.given.id).is_some()
        || next
            .encounter
            .storage
            .all()
            .any(|f| f.id.eq_ignore_ascii_case(&record.given.id));
    if let Some(slot) = slot {
        set_member(&mut next, slot, record.given.clone());
    } else if owned {
    } else if next.party.len() < MAXIMUM_PARTY - usize::from(next.encounter.egg.is_some()) {
        let end = next.party.len();
        set_member(&mut next, end, record.given.clone());
    } else if let Some((b, s)) = next
        .encounter
        .storage
        .first_empty_slot(next.encounter.storage.current_box)
        && let Some(growth) = record.given.growth.as_ref()
    {
        let fighter = Fighter::from_party(data, &record.given, growth);
        next.encounter.storage.place(fighter, b, s, now);
    } else {
        return false;
    }
    next.unsettled_trade = None;
    next.recent_trade_ids.retain(|t| t != id);
    *save = next;
    true
}

pub fn is_blocked(save: &GameSave, trainer: &str) -> bool {
    save.blocked_traders
        .iter()
        .any(|t| t.eq_ignore_ascii_case(trainer))
}

/// Stops trading with a trainer; the list keeps the most recent 64 and never the player.
/// `blockTrader(_:name:)`: `name` is kept (normalised) so the block list can show a trainer who is not around.
pub fn block_trader(save: &mut GameSave, trainer: &str, name: Option<&str>) {
    let me = save
        .trainer
        .as_ref()
        .is_some_and(|t| t.id.eq_ignore_ascii_case(trainer));
    if is_blocked(save, trainer) || me {
        return;
    }
    save.blocked_traders.push(trainer.into());
    let extra = save.blocked_traders.len().saturating_sub(BLOCKED_LIMIT);
    save.blocked_traders.drain(..extra);
    let kept = &save.blocked_traders;
    save.blocked_trainer_names
        .retain(|id, _| kept.iter().any(|t| t.eq_ignore_ascii_case(id)));
    if let Some(name) = name.and_then(super::message::normalized_name) {
        save.blocked_trainer_names.insert(trainer.into(), name);
    }
}

pub fn unblock_trader(save: &mut GameSave, trainer: &str) {
    save.blocked_traders
        .retain(|t| !t.eq_ignore_ascii_case(trainer));
    save.blocked_trainer_names
        .retain(|id, _| !id.eq_ignore_ascii_case(trainer));
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::save::Trainer;

    fn samples() -> Vec<GamePokemon> {
        let path = format!(
            "{}/data/fixtures/game-pokemon.json",
            env!("CARGO_MANIFEST_DIR")
        );
        serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json")
    }

    /// A save with a Trainer Card and these fixture Pokémon (Bulbasaur, Pikachu, Gyarados, Kadabra, Mewtwo, Ditto).
    fn save(members: &[usize]) -> GameSave {
        let s = samples();
        let mut save = GameSave {
            trainer: Some(Trainer {
                name: "Gold".into(),
                appearance: "male".into(),
                id: "T-GOLD".into(),
            }),
            ..GameSave::default()
        };
        for (i, &m) in members.iter().enumerate() {
            set_member(&mut save, i, from_game(&s[m]).expect("converts"));
        }
        save
    }

    fn fresh(index: usize, id: &str) -> GamePokemon {
        GamePokemon {
            id: id.into(),
            ..samples()[index].clone()
        }
    }

    fn data() -> (Catalog, Data) {
        (Catalog::load(), Data::load())
    }

    /// `tradeSwapsTheSlotRegistersTheSpeciesAndKeepsEverythingElse`, with the lead's growth kept in `pet`.
    #[test]
    fn a_trade_swaps_the_slot_registers_the_species_and_keeps_the_rest() {
        let (c, d) = data();
        let mut s = save(&[0, 2]);
        let before = s.clone();
        let lead = s.party[0].id.clone();
        trade(&mut s, &lead, &fresh(1, "NEW-PIKACHU"), None, &c, &d).expect("trades");
        assert_eq!(s.party[0].id, "NEW-PIKACHU");
        assert_eq!(s.pet.as_ref().map(|p| p.species.as_str()), Some("Pikachu"));
        assert!(
            s.party[0].growth.is_none(),
            "the lead's growth lives in pet"
        );
        assert_eq!(s.party[1], before.party[1]);
        assert!(s.encounter.caught.contains(&25));
        assert_eq!((s.money, &s.inventory), (before.money, &before.inventory));
    }

    /// `tradeEvolutionSpeciesArriveWaitingToEvolveAndOthersDoNot` and `anEvolutionQueuedByTheOtherSaveIsDropped`.
    #[test]
    fn trade_evolutions_wait_and_the_other_save_s_evolution_is_dropped() {
        let (c, d) = data();
        let mut s = save(&[0, 2]);
        let giving = s.party[1].id.clone();
        trade(&mut s, &giving, &fresh(3, "NEW-KADABRA"), None, &c, &d).expect("trades");
        assert_eq!(s.party[1].pending_evolution.as_deref(), Some("Alakazam"));
        let mut s = save(&[0, 2]);
        let mut queued = fresh(1, "NEW-PIKACHU");
        queued.progression.pending_evolution = Some(super::super::pokemon::PendingEvolution {
            source_species_name: "Pikachu".into(),
            target_species_name: "Raichu".into(),
            level: 22,
        });
        let giving = s.party[1].id.clone();
        trade(&mut s, &giving, &queued, None, &c, &d).expect("trades");
        assert_eq!(s.party[1].pending_evolution, None);
    }

    /// `tradeIsRefusedWithoutACardWhileBusyOrWhenNoFighterWouldRemain`.
    #[test]
    fn a_trade_is_refused_without_a_card_while_busy_or_with_no_fighter_left() {
        let (c, d) = data();
        let mut s = save(&[0]);
        let lead = s.party[0].id.clone();
        let mut fainted = fresh(1, "FAINTED");
        fainted.hp = 0;
        assert_eq!(
            rejection_giving(&s, &lead, Some(&fainted), (true, true), &c, &d),
            Some(Rejection::LastHealthy)
        );
        assert_eq!(
            rejection_giving(&s, &lead, Some(&fresh(1, "OK")), (true, true), &c, &d),
            None
        );
        assert_eq!(
            rejection_giving(&s, "NOBODY", None, (true, true), &c, &d),
            Some(Rejection::NotInParty)
        );
        s.encounter.nickname_offer = Some(lead.clone());
        assert_eq!(block(&s), Some(Rejection::NicknamePending));
        s.party[0].pending_evolution = Some("Ivysaur".into());
        s.encounter.nickname_offer = None;
        assert_eq!(block(&s), Some(Rejection::EvolutionPending));
        s.trainer = None;
        assert_eq!(block(&s), Some(Rejection::NoTrainerCard));
    }

    /// `receivedPokemonMustBeLegalAndNotAlreadyOwned`, with the legendary rule.
    #[test]
    fn a_received_pokemon_must_be_legal_and_not_already_owned() {
        let (c, d) = data();
        let s = save(&[0, 4]);
        let mut forged = fresh(1, "FORGED");
        forged.hp = 999;
        assert_eq!(
            rejection_receiving(&s, &forged, None, &c, &d),
            Some(Rejection::IllegalPokemon)
        );
        let same = samples()[0].clone();
        assert_eq!(
            rejection_receiving(&s, &same, None, &c, &d),
            Some(Rejection::AlreadyOwned)
        );
        // A second Mewtwo is refused, unless it replaces the Mewtwo being given.
        let other = fresh(4, "OTHER-MEWTWO");
        let mine = s.party[1].id.clone();
        assert_eq!(
            rejection_receiving(&s, &other, Some(&s.party[0].id), &c, &d),
            Some(Rejection::AlreadyOwned)
        );
        assert_eq!(rejection_receiving(&s, &other, Some(&mine), &c, &d), None);
    }

    /// `aRecordedTradeIsSettledOrTakenBackExactly` and `anotherTradeCannotOverwriteARecoveryRecord`.
    #[test]
    fn a_recorded_trade_is_settled_or_taken_back_exactly() {
        let (c, d) = data();
        let mut s = save(&[0, 2]);
        let before = s.clone();
        let lead = s.party[0].id.clone();
        trade(
            &mut s,
            &lead,
            &fresh(1, "NEW-PIKACHU"),
            Some(("S1", "PEER")),
            &c,
            &d,
        )
        .expect("trades");
        assert_eq!(s.recent_trade_ids, ["S1"]);
        assert_eq!(
            trade(
                &mut s,
                "NEW-PIKACHU",
                &fresh(5, "NEW-DITTO"),
                Some(("S2", "PEER")),
                &c,
                &d
            ),
            Err(Rejection::PendingTrade)
        );
        let mut settled = s.clone();
        settle(&mut settled, "S1");
        assert!(settled.unsettled_trade.is_none() && settled.party[0].id == "NEW-PIKACHU");
        assert!(!undo(&mut s, "WRONG", 0, &d));
        assert!(undo(&mut s, "S1", 0, &d));
        assert_eq!(s.party, before.party);
        assert_eq!(s.pet, before.pet);
        assert!(s.unsettled_trade.is_none() && s.recent_trade_ids.is_empty());
    }

    /// `aTradeUndoIntoAFullPartyStartsBoxRestForTheReturnedPokemon`: the given Pokémon goes to a box when the
    /// received one already left the party and the party is full.
    #[test]
    fn an_undo_into_a_full_party_puts_the_given_pokemon_in_a_box() {
        let (c, d) = data();
        let mut s = save(&[0, 2, 3, 5]);
        let giving = s.party[1].id.clone();
        trade(
            &mut s,
            &giving,
            &fresh(1, "NEW-PIKACHU"),
            Some(("S1", "PEER")),
            &c,
            &d,
        )
        .expect("trades");
        // The received Pokémon went to a box; two more joined the party.
        let pikachu = member(&s, 1).expect("member");
        s.party.remove(1);
        let fighter = Fighter::from_party(&d, &pikachu, pikachu.growth.as_ref().expect("growth"));
        s.encounter.storage.place(fighter, 0, 0, 0);
        for id in ["X1", "X2", "X3"] {
            let mut m = from_game(&fresh(5, id)).expect("converts");
            m.id = id.into();
            s.party.push(m);
        }
        assert_eq!(s.party.len(), 6);
        assert!(undo(&mut s, "S1", 100, &d));
        assert!(!s.encounter.storage.all().any(|f| f.id == "NEW-PIKACHU"));
        assert!(s.encounter.storage.all().any(|f| f.id == giving));
    }

    /// `theBlockListIsSavedCappedAndNeverHoldsThePlayer`.
    #[test]
    fn the_block_list_is_capped_and_never_holds_the_player() {
        let mut s = save(&[0]);
        block_trader(&mut s, "T-GOLD", Some("Gold"));
        assert!(!is_blocked(&s, "T-GOLD") && s.blocked_trainer_names.is_empty());
        for i in 0..70 {
            block_trader(&mut s, &format!("P{i}"), Some(&format!("  Name{i} ")));
        }
        assert_eq!(s.blocked_traders.len(), BLOCKED_LIMIT);
        assert!(!is_blocked(&s, "P0") && is_blocked(&s, "P69"));
        // macOS fcd3adb2: names go with their blocks, trimmed, and leave with them.
        assert_eq!(s.blocked_trainer_names.len(), BLOCKED_LIMIT);
        assert_eq!(
            s.blocked_trainer_names.get("P69").map(String::as_str),
            Some("Name69")
        );
        assert!(!s.blocked_trainer_names.contains_key("P0"));
        unblock_trader(&mut s, "P69");
        assert!(!is_blocked(&s, "P69") && !s.blocked_trainer_names.contains_key("P69"));
        let back: GameSave =
            serde_json::from_str(&serde_json::to_string(&s).expect("writes")).expect("reads");
        assert_eq!(back.blocked_traders, s.blocked_traders);
        assert_eq!(back.blocked_trainer_names, s.blocked_trainer_names);
    }

    /// A Pokémon that gained effort values on Windows (battles) keeps the stats macOS gives it: the save's stats
    /// include them as `localStats` does, so the party, the battle and the other app agree on its maximum HP.
    #[test]
    fn effort_values_count_in_the_save_s_stats_as_on_macos() {
        let (c, d) = data();
        let mut m = from_game(&samples()[2]).expect("converts");
        m.effort_values = Some([40, 85, 0, 0, 12, 100]);
        let growth = m.growth.clone().expect("growth");
        let ours = m.stats(&c, &growth.species, growth.level).expect("stats");
        m.hp = ours[0];
        let game = verified(&to_game(&m, &c, &d).expect("converts"), &c, &d).expect("legal");
        let macos = game.server_stats.expect("stats").values;
        assert_eq!(ours.map(i64::from).to_vec(), macos);
    }

    /// Every reason a trade cannot happen reads in English too.
    #[test]
    fn every_rejection_has_english() {
        use crate::l10n::Language;
        for r in [
            Rejection::NoTrainerCard,
            Rejection::BattleInProgress,
            Rejection::NicknamePending,
            Rejection::EvolutionPending,
            Rejection::SaveFailed,
            Rejection::PendingTrade,
            Rejection::NotInParty,
            Rejection::LastHealthy,
            Rejection::IllegalPokemon,
            Rejection::AlreadyOwned,
            Rejection::PeerFailed,
            Rejection::TamperedPokemon,
            Rejection::OfferRefused,
            Rejection::PeerNeedsUpdate,
        ] {
            assert_ne!(Language::English.s(r.message()), r.message(), "{r:?}");
        }
    }
}
