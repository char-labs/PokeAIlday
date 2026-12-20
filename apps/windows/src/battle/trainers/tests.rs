//! macOS `LocalTrainerBattleTests` (spec 2026-12-04-local-trainer-battles).

use super::*;
use crate::battle::Data;
use crate::battle::game::{ENCOUNTER_CREDITS, experience_share};

fn cx(data: &Data) -> Cx<'_> {
    Cx {
        d: data,
        lang: Language::Korean,
        link: false,
        mirrored: false,
        foe: None,
    }
}

fn game(cx: &Cx, levels: &[i64]) -> Trainer {
    let mut random = Random(3);
    let party = levels
        .iter()
        .enumerate()
        .map(|(i, &level)| {
            let mut pet = Fighter::new(
                cx.d,
                "Wartortle",
                level,
                format!("00000000-0000-0000-0000-00000000000{i}"),
            );
            pet.refresh_stats(cx.d, &mut random, None, None);
            pet.moves = crate::battle::gym::level_up_moves(cx, &pet);
            pet
        })
        .collect();
    Trainer::new(party)
}

/// The fourth gauge encounter, after three wild ones that were run from.
fn trainer_encounter(cx: &Cx, t: &mut Trainer) {
    let mut now = 1_000_000;
    for index in 0..4u64 {
        t.encounter_xp = ENCOUNTER_CREDITS;
        assert!(t.create_encounter(cx, now, 11 + index));
        assert_eq!(t.pending_trainer.is_some(), index == 3, "encounter {index}");
        if index < 3 {
            t.run_away(cx, now);
            now += 200;
        }
    }
}

#[test]
fn classes_use_the_original_prize_factors_lose_lines_and_kanto_parties() {
    let factors: HashMap<&str, i64> = TrainerClass::all()
        .iter()
        .filter(|c| !c.johto)
        .map(|c| (c.id.as_str(), c.prize_factor))
        .collect();
    let expected: HashMap<&str, i64> = [
        ("youngster", 4),
        ("lass", 4),
        ("camper", 4),
        ("picnicker", 4),
        ("bug-catcher", 4),
        ("hiker", 8),
        ("fisherman", 8),
        ("black-belt", 6),
        ("psychic", 8),
        ("firebreather", 8),
        ("biker", 4),
        ("bird-keeper", 8),
        ("ace-trainer-m", 15),
        ("ace-trainer-f", 15),
    ]
    .into();
    assert_eq!(factors, expected);
    let legendary = [144, 145, 146, 150, 151, 243, 244, 245, 249, 250, 251];
    for class in TrainerClass::all() {
        assert!(!class.parties.is_empty());
        assert!(
            class
                .parties
                .iter()
                .flatten()
                .all(|d| (1..=251).contains(d) && !legendary.contains(d))
        );
        assert_ne!(
            class.name(Language::English),
            class.name(Language::Korean),
            "{}",
            class.id
        );
        assert_eq!(class.lose_pages(Language::English), class.lose_pages);
    }
    // CalcPrizeMoney doubled: Lv.20 Youngster ¥640 and Bird Keeper ¥1,280.
    assert_eq!(
        TrainerClass::with_gym_id("trainer-youngster").map(|c| c.prize(20)),
        Some(640)
    );
    assert_eq!(
        TrainerClass::with_gym_id("trainer-bird-keeper").map(|c| c.prize(20)),
        Some(1_280)
    );
}

/// macOS `johtoAddsSecondGenerationPartiesAndFiveClasses` and `johtoLeadsBackThroughFriendshipAndHeldItemEvolutions`.
#[test]
fn johto_adds_five_classes_and_leads_back_through_friendship_and_held_items() {
    let added: HashMap<&str, (u32, i64)> = TrainerClass::all()
        .iter()
        .filter(|c| c.johto)
        .map(|c| (c.id.as_str(), (c.trainer_class, c.prize_factor)))
        .collect();
    let expected: HashMap<&str, (u32, i64)> = [
        ("swimmer-m", (42, 4)),
        ("swimmer-f", (43, 4)),
        ("juggler", (31, 8)),
        ("scientist", (113, 8)),
        ("boarder", (115, 8)),
    ]
    .into();
    assert_eq!(added, expected);
    assert_eq!(TrainerClass::all().len(), 19);
    assert!(TrainerClass::all().iter().all(|c| c.art_id().is_some()));
    let lass: std::collections::HashSet<u32> = TrainerClass::all()
        .iter()
        .find(|c| c.id == "lass")
        .map(|c| c.parties.iter().flatten().copied().collect())
        .unwrap_or_default();
    assert_eq!(lass.len(), 25);
    let data = Data::load();
    let cx = cx(&data);
    assert_eq!(TrainerClass::stage(&cx, 208, 20), Some(95));
    assert_eq!(TrainerClass::stage(&cx, 169, 30), Some(42));
    assert_eq!(TrainerClass::stage(&cx, 25, 14), Some(172));
}

#[test]
fn species_follow_the_level_backward_and_through_level_evolutions() {
    let data = Data::load();
    let cx = cx(&data);
    assert_eq!(TrainerClass::stage(&cx, 76, 10), Some(74)); // Golem → Graveler → Geodude
    assert_eq!(TrainerClass::stage(&cx, 19, 40), Some(20)); // Rattata → Raticate
    assert_eq!(TrainerClass::stage(&cx, 16, 40), Some(18)); // Pidgey → Pidgeotto → Pidgeot
    assert_eq!(TrainerClass::stage(&cx, 45, 60), Some(45)); // Vileplume: no level evolution
    assert_eq!(TrainerClass::stage(&cx, 75, 60), Some(75)); // Graveler: trade evolutions are not followed
}

#[test]
fn parties_fit_the_players_party_size_and_level() {
    let data = Data::load();
    let cx = cx(&data);
    for class in TrainerClass::all() {
        for levels in [&[5][..], &[30, 30], &[30, 31, 29, 30, 30, 30]] {
            let t = game(&cx, levels);
            let center = t.level_center();
            for seed in 0..30 {
                let party = t.trainer_party(&cx, class, &mut Random(seed));
                assert!(
                    levels == [5] || !party.is_empty(),
                    "{} at {levels:?}",
                    class.id
                );
                assert!(party.len() <= MAXIMUM_PARTY_SIZE.min(levels.len()));
                for pet in &party {
                    let dex = data.dex(&pet.species).expect("Kanto species");
                    assert!(
                        (2.max(center - 4)..=2.max(center)).contains(&pet.level),
                        "{} Lv.{}",
                        pet.species,
                        pet.level
                    );
                    assert!(pet.level >= TrainerClass::minimum_level(&cx, dex));
                    assert!(!pet.moves.is_empty());
                }
            }
        }
    }
}

/// User request 2026-12-04: at most five, and four or five only rarely.
#[test]
fn four_or_five_pokemon_are_rare() {
    let data = Data::load();
    let cx = cx(&data);
    let full = game(&cx, &[30; 6]);
    let sizes = |id: &str| {
        let class = TrainerClass::all()
            .iter()
            .find(|c| c.id == id)
            .expect("class");
        let mut counts: HashMap<usize, usize> = HashMap::new();
        for seed in 0..2000 {
            *counts
                .entry(full.trainer_party(&cx, class, &mut Random(seed)).len())
                .or_default() += 1;
        }
        counts
    };
    let fisherman = sizes("fisherman");
    assert_eq!(fisherman.get(&6), None);
    assert!(
        (150..=250).contains(fisherman.get(&4).unwrap_or(&0)),
        "{fisherman:?}"
    );
    assert!(
        (60..=140).contains(fisherman.get(&5).unwrap_or(&0)),
        "{fisherman:?}"
    );
    assert!(sizes("lass").keys().all(|&n| n <= 3));
    let pair = game(&cx, &[30, 30]);
    let fisher = TrainerClass::all()
        .iter()
        .find(|c| c.id == "fisherman")
        .expect("class");
    for seed in 0..200 {
        assert!(pair.trainer_party(&cx, fisher, &mut Random(seed)).len() <= 2);
    }
}

#[test]
fn a_starter_level_party_still_meets_the_early_classes() {
    let data = Data::load();
    let cx = cx(&data);
    let t = game(&cx, &[5]);
    let fielded: Vec<&str> = TrainerClass::all()
        .iter()
        .filter(|c| !t.trainer_party(&cx, c, &mut Random(1)).is_empty())
        .map(|c| c.id.as_str())
        .collect();
    assert!(
        fielded.contains(&"youngster") && fielded.contains(&"bug-catcher"),
        "{fielded:?}"
    );
}

#[test]
fn every_fourth_encounter_is_a_trainer_who_waits_and_cannot_be_run_from() {
    let data = Data::load();
    let cx = cx(&data);
    let mut t = game(&cx, &[20, 20]);
    trainer_encounter(&cx, &mut t);
    let pending = t.pending_trainer.clone().expect("trainer");
    let first = t.pending.clone().expect("first Pokémon");
    let class = pending.class().expect("class");
    assert_eq!(t.wild_since_trainer, 0);

    t.run_away(&cx, 0);
    assert_eq!(t.pending_trainer.as_ref(), Some(&pending));
    assert_eq!(
        t.message,
        "안 돼! 승부 도중에 상대에게 등을 보일 수는 없어!"
    );

    let resumed: Trainer =
        serde_json::from_str(&serde_json::to_string(&t).expect("encodes")).expect("decodes");
    assert_eq!(resumed.pending_trainer.as_ref(), Some(&pending));

    t.start_battle(&cx, 5, &mut |_| {});
    let battle = t.battle.as_ref().expect("battle");
    let gym = battle.gym.as_ref().expect("trainer challenge");
    assert!(t.pending.is_none() && t.pending_trainer.is_none());
    assert_eq!(gym.id(), class.gym_id());
    assert_eq!(gym.badge, None);
    assert_eq!(battle.wild.id, first.id);
    assert_eq!(
        gym.remaining.iter().map(|p| &p.id).collect::<Vec<_>>(),
        pending.remaining.iter().map(|p| &p.id).collect::<Vec<_>>()
    );
    assert_eq!(gym.count, 1 + pending.remaining.len());
}

#[test]
fn trainers_block_running_and_balls_and_pay_the_prize_without_healing() {
    let data = Data::load();
    let cx = cx(&data);
    let mut t = game(&cx, &[20, 20]);
    trainer_encounter(&cx, &mut t);
    let class = t
        .pending_trainer
        .as_ref()
        .and_then(PendingTrainer::class)
        .expect("class");
    let mut lead = Fighter::new(cx.d, "Mewtwo", 99, t.party[0].id.clone());
    lead.refresh_stats(cx.d, &mut Random(1), None, None);
    lead.moves = cx.d.callable(245).cloned().into_iter().collect();
    t.party[0] = lead;
    t.party[1].hp = 1;
    t.start_battle(&cx, 5, &mut |_| {});
    if let Some(b) = t.battle.as_mut() {
        b.wild.moves.retain(|m| m.power > 0);
        if let Some(g) = b.gym.as_mut() {
            for p in &mut g.remaining {
                p.moves.retain(|m| m.power > 0);
            }
        }
    }
    let before = t.battle.clone().expect("battle");
    t.run_away(&cx, 0);
    assert_eq!(t.battle.as_ref(), Some(&before));
    assert_eq!(
        t.message,
        "안 돼! 승부 도중에 상대에게 등을 보일 수는 없어!"
    );

    t.inventory.add("pokeBall", 5);
    let balls = t.inventory.quantity("pokeBall");
    let mut pages = Vec::new();
    t.capture(&cx, "pokeBall", 0, &mut |s| pages.push(s.message));
    assert_eq!(t.inventory.quantity("pokeBall"), balls);
    assert!(
        pages.iter().any(|p| p == "트레이너가 볼을 튕겨내 버렸다!"),
        "{pages:?}"
    );

    let mut last_level = before.wild.level;
    if let Some(b) = t.battle.as_mut() {
        b.wild.hp = 1;
        if let Some(g) = b.gym.as_mut() {
            for p in &mut g.remaining {
                p.hp = 1;
            }
            last_level = g.remaining.last().map_or(b.wild.level, |p| p.level);
        }
    }
    let money = t.money;
    let mut steps = Vec::new();
    for turn in 0..=before.gym.as_ref().map_or(0, |g| g.remaining.len()) {
        t.strike(&cx, 0, turn as i64, &mut |s| steps.push(s));
    }
    assert!(t.battle.is_none());
    // Gauge trainers give the wild 1.25×, not HGSS's trainer 1.5×.
    let first = steps
        .iter()
        .find_map(|s| s.experience.as_ref())
        .expect("experience");
    let dex = data.dex(&before.wild.species).expect("dex");
    assert_eq!(
        first.raw,
        experience_share(&cx, dex, before.wild.level, 1, None, false, false)
    );
    assert_ne!(
        first.raw,
        experience_share(&cx, dex, before.wild.level, 1, None, false, true)
    );
    assert_eq!(t.money, money + class.prize(last_level));
    assert_eq!(t.party[1].hp, 1);
    let entering = steps
        .iter()
        .find(|s| s.trainer_appearance == Some(crate::battle::TrainerAppearance::Entering));
    assert_eq!(
        entering.map(|s| &s.message),
        class.lose_pages(Language::Korean).first()
    );
    assert_eq!(
        steps.last().map(|s| s.message.clone()),
        Some(format!(
            "상금으로 {}원을 손에 넣었다!",
            class.prize(last_level)
        ))
    );
}

#[test]
fn losing_to_a_trainer_costs_money_and_heals_like_a_gym_battle() {
    let data = Data::load();
    let cx = cx(&data);
    let mut t = game(&cx, &[20, 20]);
    trainer_encounter(&cx, &mut t);
    t.start_battle(&cx, 5, &mut |_| {});
    let loss = t.forfeit_loss().expect("trainer battle");
    assert!(loss > 0);
    let money = t.money;
    for p in &mut t.party {
        p.hp = 0;
    }
    let mut lines = Vec::new();
    t.finish_turn(&cx, 0, &mut |s| lines.push(s.message));
    assert!(t.battle.is_none(), "{lines:?}");
    assert_eq!(t.money, money - loss);
    let paid = format!("상금으로 {loss}원을 건네주었다!");
    let order: Vec<Option<usize>> = [
        "더 이상 싸울 수 있는 포켓몬이 없다!",
        paid.as_str(),
        "눈앞이 깜깜해졌다!",
    ]
    .iter()
    .map(|l| lines.iter().position(|x| x == l))
    .collect();
    assert!(
        order.iter().all(Option::is_some) && order.is_sorted(),
        "{lines:?}"
    );
    assert!(t.party.iter().all(|p| p.hp == p.max_hp()));
}
