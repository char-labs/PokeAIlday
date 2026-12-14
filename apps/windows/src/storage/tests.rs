//! `PokemonStorageTests`.

use super::*;
use crate::battle::data::Data;

fn data() -> &'static Data {
    static DATA: std::sync::OnceLock<Data> = std::sync::OnceLock::new();
    DATA.get_or_init(Data::load)
}

fn pet(id: usize) -> Fighter {
    Fighter::new(
        data(),
        "Bulbasaur",
        5,
        format!("00000000-0000-0000-0000-{id:012}"),
    )
}

/// A trainer whose party is `count` starters with distinct ids, the `fainted` ones at 0 HP.
fn game(count: usize, fainted: &[usize]) -> Trainer {
    let party = (0..count)
        .map(|i| {
            let mut p = pet(i);
            if fainted.contains(&i) {
                p.hp = 0;
            }
            p
        })
        .collect();
    Trainer::new(party)
}

const START: i64 = 1_800_000_000;
const DAY: i64 = 86_400;

#[test]
fn deposit_and_withdraw_move_between_party_and_box_and_keep_the_active_in_the_party() {
    let mut g = game(3, &[]);
    let lead = g.party[0].id.clone();
    assert_eq!(g.deposit(0, 2, START), None);
    assert_eq!(g.party.len(), 2);
    assert_eq!(
        g.storage.boxes[2].slots[0].as_ref().map(|f| &f.id),
        Some(&lead)
    );
    assert_eq!(g.active, g.party[0].id);
    assert_eq!(g.withdraw(2, 0, START), None);
    assert_eq!(g.party.last().map(|f| &f.id), Some(&lead));
    assert_eq!(g.storage.boxes[2].count(), 0);
}

#[test]
fn a_legacy_box_without_a_rest_date_shows_and_returns_a_healed_pokemon() {
    let mut g = game(2, &[1]);
    g.party[1].status = Some(crate::battle::fighter::Status::Paralysis);
    g.party[1].moves[0].pp = 0;
    let boxed = g.party.pop();
    g.storage.boxes[0].slots[0] = boxed;
    let preview = g.pokemon_at(Location::Box(0, 0), START).expect("boxed");
    assert!(preview.hp == preview.max_hp() && preview.status.is_none());
    assert!(preview.moves.iter().all(|m| m.pp == m.max_pp));
    assert_eq!(g.storage.boxes[0].slots[0].as_ref().map(|f| f.hp), Some(0));
    assert_eq!(g.withdraw(0, 0, START), None);
    assert_eq!(g.party.last(), Some(&preview));
}

#[test]
fn box_rest_survives_save_and_box_movement_and_completes_at_24_hours() {
    let ready = START + DAY;
    let mut g = game(2, &[1]);
    g.party[1].moves[0].pp = 0;
    let injured = g.party[1].clone();
    assert_eq!(g.deposit(1, 0, START), None);
    assert_eq!(
        g.move_pokemon(Location::Box(0, 0), Location::Box(1, 7), START + 3600),
        None
    );
    let json = serde_json::to_string(&g.storage).expect("encode");
    g.storage = serde_json::from_str(&json).expect("decode");
    assert_eq!(g.pokemon_at(Location::Box(1, 7), ready - 1), Some(injured));
    let preview = g.pokemon_at(Location::Box(1, 7), ready).expect("boxed");
    assert!(preview.hp == preview.max_hp() && preview.moves.iter().all(|m| m.pp == m.max_pp));
    assert_eq!(g.withdraw(1, 7, ready), None);
    assert_eq!(g.party.last(), Some(&preview));
}

#[test]
fn taking_it_out_early_and_depositing_again_restarts_the_wait() {
    let hour_later = START + 3600;
    let mut g = game(2, &[]);
    g.party[1].status = Some(crate::battle::fighter::Status::Paralysis);
    let injured = g.party[1].clone();
    assert_eq!(g.deposit(1, 0, START), None);
    assert_eq!(g.withdraw(0, 0, hour_later), None);
    assert_eq!(g.party.last(), Some(&injured));
    assert_eq!(g.deposit(1, 0, hour_later), None);
    assert_eq!(
        g.pokemon_at(Location::Box(0, 0), START + DAY),
        Some(injured)
    );
    let later = g.pokemon_at(Location::Box(0, 0), START + DAY + 3600);
    assert!(later.is_some_and(|f| f.status.is_none()));
}

#[test]
fn a_rested_capture_can_replace_the_last_healthy_party_member() {
    for party_first in [true, false] {
        let ready = START + DAY;
        let mut g = game(1, &[]);
        g.party[0].moves[0].pp = 1;
        let outgoing = g.party[0].clone();
        let mut caught = Fighter::new(data(), "Pidgey", 5, "caught".into());
        caught.hp = 0;
        assert!(g.store_captured(caught.clone(), START).is_some());
        let (b, p) = (Location::Box(0, 0), Location::Party(0));
        let (source, target) = if party_first { (p, b) } else { (b, p) };
        assert_eq!(
            g.move_pokemon(source, target, ready - 1),
            Some(Rejection::LastHealthy)
        );
        assert_eq!(g.move_pokemon(source, target, ready), None);
        assert_eq!(g.party[0].hp, caught.max_hp());
        assert_eq!(g.party[0].id, caught.id);
        assert_eq!(g.pokemon_at(b, ready), Some(outgoing));
    }
}

#[test]
fn the_party_keeps_one_healthy_pokemon() {
    let mut single = game(1, &[]);
    assert_eq!(single.deposit(0, 0, START), Some(Rejection::LastHealthy));
    assert_eq!(
        single.release(Location::Party(0)),
        Some(Rejection::LastHealthy)
    );
    let mut mixed = game(2, &[1]);
    assert_eq!(mixed.deposit(0, 0, START), Some(Rejection::LastHealthy));
    assert_eq!(mixed.deposit(1, 0, START), None); // HGSS: a fainted Pokémon may always leave.
    let mut swap = game(2, &[1]);
    assert_eq!(swap.deposit(1, 0, START), None);
    let _ = swap.withdraw(0, 0, START);
    assert_eq!(
        swap.move_pokemon(Location::Party(1), Location::Box(0, 0), START),
        None
    );
    assert_eq!(
        swap.move_pokemon(Location::Box(0, 0), Location::Party(0), START),
        Some(Rejection::LastHealthy)
    );
}

#[test]
fn move_swaps_occupied_slots_across_boxes_and_the_party() {
    let mut g = game(4, &[]);
    let (a, b) = (g.party[2].id.clone(), g.party[3].id.clone());
    let id = |g: &Trainer, bx: usize, s: usize| {
        g.storage.boxes[bx].slots[s].as_ref().map(|f| f.id.clone())
    };
    let _ = g.deposit(3, 0, START);
    let _ = g.deposit(2, 5, START);
    assert_eq!(
        g.move_pokemon(Location::Box(0, 0), Location::Box(5, 0), START),
        None
    );
    assert_eq!(
        (id(&g, 0, 0), id(&g, 5, 0)),
        (Some(a.clone()), Some(b.clone()))
    );
    assert_eq!(
        g.move_pokemon(Location::Box(5, 0), Location::Box(17, 29), START),
        None
    );
    assert_eq!((id(&g, 5, 0), id(&g, 17, 29)), (None, Some(b.clone())));
    let party_first = g.party[1].id.clone();
    assert_eq!(
        g.move_pokemon(Location::Party(1), Location::Box(17, 29), START),
        None
    );
    assert_eq!(
        (g.party[1].id.clone(), id(&g, 17, 29)),
        (b, Some(party_first))
    );
    let end = Location::Party(g.party.len());
    assert_eq!(g.move_pokemon(Location::Box(0, 0), end, START), None);
    assert_eq!(g.party.last().map(|f| f.id.clone()), Some(a));
    assert_eq!(
        g.move_pokemon(Location::Box(3, 3), Location::Party(0), START),
        Some(Rejection::Empty)
    );
    assert_eq!(
        g.move_pokemon(Location::Box(18, 0), Location::Party(0), START),
        Some(Rejection::Invalid)
    );
}

#[test]
fn release_removes_from_box_or_party_and_reassigns_the_active() {
    let mut g = game(2, &[]);
    let lead = g.party[0].id.clone();
    assert_eq!(g.release(Location::Party(0)), None);
    assert!(!g.party.iter().any(|f| f.id == lead));
    assert_eq!(g.active, g.party[0].id);
    let mut boxed = game(3, &[]);
    let _ = boxed.deposit(2, 1, START);
    assert_eq!(boxed.release(Location::Box(1, 0)), None);
    assert_eq!(boxed.storage.all().count(), 0);
    let mut holder = game(2, &[]);
    holder.party[1].held_item = Some("exp-share".into());
    assert_eq!(
        holder.release(Location::Party(1)),
        Some(Rejection::HoldsExpShare)
    );
}

#[test]
fn full_party_captures_fill_from_box_one_and_reuse_earlier_gaps() {
    let ko = Language::Korean;
    let mut g = game(6, &[]);
    g.select_box(4);
    let mut next = 100;
    let mut fresh = || {
        next += 1;
        pet(next)
    };
    let first = fresh();
    let (to, previous) = g.store_captured(first.clone(), START).expect("room");
    assert_eq!((to, g.storage.current_box), (0, 0));
    assert_eq!(
        g.storage.boxes[0].slots[0].as_ref().map(|f| &f.id),
        Some(&first.id)
    );
    let line = g.transfer_message("이상해씨", to, previous, ko);
    assert!(line.contains("박스 1") && !line.contains("가득"), "{line}");
    for slot in 1..SLOTS_PER_BOX {
        let caught = fresh();
        assert_eq!(
            g.store_captured(caught.clone(), START).map(|t| t.0),
            Some(0)
        );
        assert_eq!(
            g.storage.boxes[0].slots[slot].as_ref().map(|f| &f.id),
            Some(&caught.id)
        );
    }
    let (to, previous) = g.store_captured(fresh(), START).expect("room");
    assert_eq!((to, g.storage.current_box), (1, 1));
    // The box open before was Box 1 (0); the scan passed it full.
    let line = g.transfer_message("이상해씨", to, 0, ko);
    assert!(
        line.contains("박스 1") && line.contains("박스 2") && line.contains("가득"),
        "{line}"
    );
    let _ = previous;
    assert_eq!(g.release(Location::Box(0, 8)), None);
    let refill = fresh();
    assert_eq!(
        g.store_captured(refill.clone(), START).map(|t| t.0),
        Some(0)
    );
    assert_eq!(
        g.storage.boxes[0].slots[8].as_ref().map(|f| &f.id),
        Some(&refill.id)
    );
    while g.store_captured(fresh(), START).is_some() {}
    assert!(g.storage.is_full() && !g.can_store_capture());
}

#[test]
fn boxes_take_an_eight_character_name_and_one_of_sixteen_wallpapers() {
    let ko = Language::Korean;
    let mut g = game(1, &[]);
    assert_eq!(
        (g.storage.wallpaper(17), g.storage.name(2, ko)),
        (1, "박스 3".to_owned())
    );
    assert_eq!(g.rename_box(2, "  전설의포켓몬보관함  ", ko), None);
    assert_eq!(g.storage.name(2, ko), "전설의포켓몬보관");
    assert_eq!(g.rename_box(2, "   ", ko), None);
    assert_eq!(g.storage.boxes[2].name, None);
    assert_eq!(g.set_wallpaper(2, 12), None);
    assert_eq!(g.storage.wallpaper(2), 12);
    assert_eq!(g.set_wallpaper(2, 2), None);
    assert_eq!(g.storage.boxes[2].wallpaper, None);
    assert_eq!(g.set_wallpaper(2, 16), Some(Rejection::Invalid));
    assert_eq!(g.rename_box(18, "x", ko), Some(Rejection::Invalid));
}

/// Saves from before the PC: the full-party captures move into Box 1 and stay there after a round trip.
#[test]
fn old_boxed_captures_move_into_box_one() {
    let mut save = crate::save::GameSave::default();
    save.encounter.boxed = vec![pet(7), pet(8)];
    let t = crate::adventure::trainer(&save, data());
    assert_eq!(t.storage.boxes[0].count(), 2);
    crate::adventure::store(&t, &mut save);
    assert!(save.encounter.boxed.is_empty());
    assert_eq!(save.encounter.storage.boxes[0].count(), 2);
}

/// A member waiting to evolve keeps the wait after a trip through a box (the save member and the boxed fighter).
#[test]
fn a_pending_evolution_survives_the_box() {
    let member = crate::pokemon::PartyPokemon {
        id: "evolving".into(),
        pending_evolution: Some("Ivysaur".into()),
        evolution_stopped_at: Some(16),
        ..crate::pokemon::PartyPokemon::default()
    };
    let pet = crate::growth::Pet::starter("Bulbasaur");
    let f = Fighter::from_party(data(), &member, &pet);
    assert_eq!(f.pending_evolution.as_deref(), Some("Ivysaur"));
    assert_eq!(f.evolution_stopped_at, Some(16));
    let mut save = crate::save::GameSave::default();
    let mut t = crate::adventure::trainer(&save, data());
    t.party.push(f);
    crate::adventure::store(&t, &mut save);
    let back = save
        .party
        .iter()
        .find(|m| m.id == "evolving")
        .expect("member");
    assert_eq!(back.pending_evolution.as_deref(), Some("Ivysaur"));
}
