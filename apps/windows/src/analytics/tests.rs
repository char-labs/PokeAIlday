use super::token_growth::Credit;
use super::transition::{Cause, Snapshot, desktop_contribution, events};
use super::*;
use crate::adventure::{Command, command, create_encounter};
use crate::battle::data::Data;
use crate::battle::game::ENCOUNTER_CREDITS;
use crate::growth::Pet;
use crate::pokemon::PartyPokemon;
use crate::save::GameSave;

fn context() -> Context {
    Context {
        token: "t".into(),
        device_id: "D".into(),
        distinct_id: None,
        environment: "production",
        qa: false,
        os_version: "10.0.22631".into(),
        app_version: "0.1.0".into(),
        profile_origin: Some("newAdventure".into()),
        pet: None,
        github: "none",
    }
}

/// `everyEventCarriesTheCurrentPetSettings`: defaults, then 175%, unpinned, mini and no name; growth summaries
/// send them empty, the profile keeps the last ones, and `pet_menu_used` names only its item and place.
#[test]
fn every_event_carries_the_current_pet_settings() {
    use crate::save::Display;
    let mut cx = context();
    let defaults = PetSettings::of(&Display::default());
    assert_eq!(
        defaults,
        PetSettings {
            scale_percent: 75,
            pinned: true,
            mini: false,
            shows_name: true,
            shows_experience: true,
        }
    );
    let changed = Display {
        scale_quarters: 7,
        pinned: false,
        mini: true,
        shows_name: false,
        ..Display::default()
    };
    cx.pet = Some(PetSettings::of(&changed));
    cx.github = "paused";
    let used = Event::new(
        "pet_menu_used",
        vec![("item", "mini".into()), ("from", "menuBar".into())],
    );
    let p = cx.track(&used, false)["properties"].clone();
    assert_eq!(p["item"], "미니 펫");
    assert_eq!(p["from"], "메뉴 막대");
    assert_eq!(p["petScalePercent"], 175);
    assert_eq!(
        (
            &p["petPinned"],
            &p["petMini"],
            &p["petShowsName"],
            &p["petShowsExperience"]
        ),
        (&json!(false), &json!(true), &json!(false), &json!(true))
    );
    assert_eq!(p["githubPetStatus"], "자동 반영 꺼짐");
    assert_eq!(p["eventSchemaVersion"], EVENT_SCHEMA_VERSION);
    let growth = cx.track(&Event::new("token_growth_daily", vec![]), false);
    for key in PetSettings::KEYS {
        assert!(growth["properties"][key].is_null(), "{key}");
    }
    let set = cx.set_pet(&PetSettings::of(&changed));
    assert_eq!(set["$set"]["petScalePercent"], 175);
    assert_eq!(set["$set"].as_object().map(|o| o.len()), Some(6));
    assert_eq!(set["$set"]["githubPetStatus"], "자동 반영 꺼짐");
    assert!(growth["properties"]["githubPetStatus"].is_null());
}

fn names(events: &[Event]) -> Vec<&str> {
    events.iter().map(|e| e.name).collect()
}

const LEAD: &str = "00000000-0000-0000-0000-0000000000FF";

fn charmander() -> GameSave {
    let data = Data::load();
    let lead = PartyPokemon::new(&data.catalog, "Charmander", 5, LEAD.into(), 8).unwrap();
    let mut save = GameSave {
        pet: Some(Pet::starter("Charmander")),
        party: vec![lead],
        ..GameSave::default()
    };
    save.analytics.starter = Some(LEAD.into());
    save
}

#[test]
fn a_payload_says_windows_and_sends_korean_values() {
    let event = Event::new(
        "battle_resolved",
        vec![("outcome", "won".into()), ("levelsGained", 2i64.into())],
    );
    let body = context().track(&event, false);
    let p = &body["properties"];
    assert_eq!(body["event"], "battle_resolved");
    assert_eq!(p["$os"], "Windows");
    assert_eq!(p["mp_lib"], "pokeailday-windows");
    assert_eq!(p["outcome"], "승리");
    assert_eq!(p["levelsGained"], 2);
    assert_eq!(p["environment"], "운영");
    assert_eq!(p["traffic_type"], "production");
    assert_eq!(p["profileOrigin"], "새 모험");
    assert_eq!(p["eventSchemaVersion"], EVENT_SCHEMA_VERSION);
    assert_eq!(p["$insert_id"], event.id.as_str());
    assert_eq!(p["time"], event.time_ms);
    assert_eq!(p["distinct_id"], "$device:D");
    assert!(p.get("clockAnomaly").is_none());
    let mut identified = context();
    identified.distinct_id = Some("P".into());
    identified.qa = true;
    let p = identified.track(&event, true)["properties"].clone();
    assert_eq!(p["distinct_id"], "P");
    assert_eq!(p["traffic_type"], "qa");
    assert_eq!(p["clockAnomaly"], true);
}

#[test]
fn values_follow_the_macos_labels() {
    assert_eq!(korean("result", "writeFailed"), "쓰기 실패");
    assert_eq!(korean("result", "recoveredFromBackup"), "백업에서 복구");
    assert_eq!(korean("reason", "rejected"), "명령 거부");
    assert_eq!(korean("command", "writeFailed"), "writeFailed");
    assert_eq!(korean("badge", "earth"), "8 그린배지(비주기)");
    assert_eq!(korean("speciesId", "4"), "4");
}

#[test]
fn the_queue_is_bounded_drops_old_events_and_batches_one_endpoint() {
    let mut q = Queue::default();
    let item = |endpoint, time_ms| Queued {
        endpoint,
        time_ms,
        body: json!({}),
    };
    for i in 0..MAX_QUEUED + 5 {
        q.push(item(Endpoint::Track, i as i64));
    }
    assert_eq!(q.items.len(), MAX_QUEUED);
    assert_eq!(q.items[0].time_ms, 5);
    assert!(q.prune(MAX_AGE_MS + 10));
    assert_eq!(q.items[0].time_ms, 11);
    let mut q = Queue::default();
    q.push(item(Endpoint::Engage, 0));
    q.push(item(Endpoint::Track, 0));
    let (endpoint, body, count) = q.batch().unwrap();
    assert_eq!((endpoint, count), (Endpoint::Engage, 1));
    assert_eq!(body.as_array().unwrap().len(), 1);
    q.delivered(count);
    assert_eq!(q.batch().unwrap().0, Endpoint::Track);
    let text = serde_json::to_string(&q).unwrap();
    assert_eq!(serde_json::from_str::<Queue>(&text).unwrap(), q);
}

#[test]
fn a_clock_set_back_more_than_five_minutes_is_flagged() {
    let mut last = None;
    assert!(!clock_anomaly(&mut last, 1_000_000));
    assert!(!clock_anomaly(&mut last, 1_000_000 - 299_000));
    assert!(clock_anomaly(&mut last, 1_000_000 - 301_000));
    assert_eq!(last, Some(1_000_000));
}

#[test]
fn launches_report_the_first_open_and_a_newer_version_once() {
    let mut device = Device::default();
    assert_eq!(
        names(&launch_events(&mut device, "0.1.0")),
        ["$ae_first_open"]
    );
    assert!(launch_events(&mut device, "0.1.0").is_empty());
    let updated = launch_events(&mut device, "0.2.0");
    assert_eq!(names(&updated), ["$ae_updated", "app_update_completed"]);
    assert_eq!(
        updated[1].property("fromVersion"),
        Some(&Value::from("0.1.0"))
    );
    assert!(launch_events(&mut device, "0.1.5").is_empty());
}

#[test]
fn milestones_are_kept_once_and_bounded() {
    let mut state = State::default();
    assert!(state.assign_profile(false, None));
    assert!(!state.assign_profile(false, None));
    assert_eq!(state.profile.as_ref().unwrap().origin, "newAdventure");
    assert!(state.milestone_id(FIRST_UI_KEY).is_some());
    let id = state.register("level:a:6", None).unwrap();
    assert_eq!(state.register("level:a:6", None), None);
    assert_eq!(state.consume("level:a:6"), Some(id));
    assert_eq!(state.consume("level:a:6"), None);
    for i in 0..MAX_MILESTONES + 3 {
        state.register(&format!("k{i}"), None);
    }
    assert_eq!(state.milestones.len(), MAX_MILESTONES);
    let mut old = State::default();
    old.assign_profile(true, Some("lead"));
    assert_eq!(old.profile.unwrap().origin, "existingSave");
    assert_eq!(old.starter.as_deref(), Some("lead"));
}

#[test]
fn a_save_without_analytics_still_reads_and_writes_none() {
    let save = GameSave::default();
    let text = serde_json::to_string(&save).unwrap();
    assert!(!text.contains("analytics"));
    let back: GameSave = serde_json::from_str(&text).unwrap();
    assert_eq!(back, save);
}

#[test]
fn the_starter_and_token_levels_make_growth_events() {
    let empty = GameSave::default();
    let mut save = charmander();
    save.analytics.starter = None;
    let picked = events(&Snapshot::of(&empty), &mut save, Cause::default(), 0);
    assert_eq!(names(&picked), ["starter_selected"]);
    assert_eq!(picked[0].property("speciesId"), Some(&Value::Int(4)));
    assert_eq!(save.analytics.starter.as_deref(), Some(LEAD));

    let before = Snapshot::of(&save);
    let pet = save.pet.as_mut().unwrap();
    pet.level = 7;
    pet.experience = 700;
    let grown = events(&before, &mut save, Cause::default(), 0);
    assert_eq!(
        names(&grown),
        [
            "growth_applied",
            "milestone_created",
            "milestone_created",
            "starter_level_up"
        ]
    );
    assert_eq!(grown[0].property("source"), Some(&Value::from("activity")));
    assert_eq!(grown[0].property("levelsGained"), Some(&Value::Int(2)));
    assert_eq!(
        grown[3].property("growthSource"),
        Some(&Value::from("token"))
    );
    assert!(
        save.analytics
            .milestone_id(&format!("level:{LEAD}:7"))
            .is_some()
    );
}

#[test]
fn kanto_badge_and_rematch_are_separate() {
    let mut save = charmander();
    let initial = Snapshot::of(&save);
    assert!(crate::adventure::start_gym(
        &mut save,
        crate::battle::gym::GymBadge::Boulder
    ));
    let started = events(&initial, &mut save, Cause::default(), 1000);
    assert_eq!(started[0].property("kantoRematch"), Some(&false.into()));
    assert_eq!(started[0].property("alreadyCaught"), None);
    assert_eq!(started[0].property("kantoBadgeCount"), Some(&0_u32.into()));
    let gym = save
        .encounter
        .battle
        .as_mut()
        .unwrap()
        .gym
        .as_mut()
        .unwrap();
    gym.rematch = true;
    let before = Snapshot::of(&save);
    save.encounter.battle = None;
    let ended = events(&before, &mut save, Cause::default(), 1001);
    assert_eq!(ended[0].property("kantoRematch"), Some(&true.into()));
}

#[test]
fn an_encounter_battle_and_capture_are_linked() {
    let mut save = charmander();
    save.encounter.xp = ENCOUNTER_CREDITS;
    save.encounter.desktop_units = Some(0);
    let ko = crate::l10n::Language::Korean;
    let before = Snapshot::of(&save);
    assert!(create_encounter(&mut save, ko, 1_000, 7));
    let made = events(&before, &mut save, Cause::default(), 1_000);
    assert_eq!(names(&made)[0], "encounter_available");
    let encounter = made[0].property("encounterId").cloned().unwrap();
    assert_eq!(
        made[0].property("desktopContribution"),
        Some(&Value::from("token_only"))
    );

    let before = Snapshot::of(&save);
    command(&mut save, ko, 1_001, 3, &Command::Start);
    let started = events(
        &before,
        &mut save,
        Cause {
            command: Some("startBattle"),
            lost: false,
        },
        1_001,
    );
    assert_eq!(names(&started), ["battle_started", "meaningful_action"]);
    assert_eq!(started[0].property("encounterId"), Some(&encounter));
    assert_eq!(
        started[0].property("battleKind"),
        Some(&Value::from("wild"))
    );
    let key = format!(
        "encounter:{}",
        match &encounter {
            Value::Str(s) => s.as_str(),
            _ => "",
        }
    );
    assert!(
        save.analytics.milestone_id(&key).is_none(),
        "a passed encounter drops its marker"
    );

    assert_eq!(started[0].property("kantoRematch"), None);
    let mut missed = save.clone();
    missed.inventory.add("pokeBall", 1);
    let before = Snapshot::of(&missed);
    let cause = Cause {
        command: Some("capture"),
        lost: false,
    };
    let rejected = events(&before, &mut missed, cause, 1_002);
    assert_eq!(rejected.last().unwrap().property("captureSucceeded"), None);
    assert!(missed.inventory.consume("pokeBall", 1));
    let failed = events(&before, &mut missed, cause, 1_003);
    assert_eq!(
        failed.last().unwrap().property("captureSucceeded"),
        Some(&false.into())
    );

    let mut caught = save.clone();
    caught.inventory.add("masterBall", 1);
    let before = Snapshot::of(&caught);
    command(
        &mut caught,
        ko,
        1_002,
        4,
        &Command::Capture("masterBall".into()),
    );
    let capture = events(
        &before,
        &mut caught,
        Cause {
            command: Some("capture"),
            lost: false,
        },
        1_002,
    );
    let action = capture
        .iter()
        .find(|e| e.name == "meaningful_action")
        .unwrap();
    assert_eq!(action.property("captureSucceeded"), Some(&true.into()));
    let id = Value::from(started[0].id.clone());
    assert_eq!(started[0].property("battleAttemptId"), Some(&id));
    assert_eq!(action.property("battleAttemptId"), Some(&id));
    let end = capture
        .iter()
        .find(|e| e.name == "battle_resolved")
        .unwrap();
    assert_eq!(end.property("battleAttemptId"), Some(&id));
    assert_eq!(end.property("alreadyCaught"), Some(&false.into()));
    assert_eq!(caught.analytics.milestone_id("battleAttempt"), None);

    let before = Snapshot::of(&save);
    command(&mut save, ko, 1_002, 4, &Command::Run);
    let ran = events(
        &before,
        &mut save,
        Cause {
            command: Some("runAway"),
            lost: false,
        },
        1_002,
    );
    if save.encounter.battle.is_none() {
        assert_eq!(names(&ran)[0], "battle_resolved");
        assert_eq!(ran[0].property("outcome"), Some(&Value::from("fled")));
    }
}

#[test]
fn badges_are_reported_once_with_backfill_at_launch() {
    let mut state = State::default();
    let launch = transition::badge_events(&mut state, 2, None);
    assert_eq!(names(&launch), ["gym_badge_earned", "gym_badge_earned"]);
    assert_eq!(launch[0].property("backfilled"), Some(&Value::Bool(true)));
    let won = transition::badge_events(&mut state, 3, Some(2));
    assert_eq!(won.len(), 1);
    assert_eq!(won[0].property("badge"), Some(&Value::from("thunder")));
    assert_eq!(won[0].property("backfilled"), Some(&Value::Bool(false)));
    assert!(transition::badge_events(&mut state, 3, Some(3)).is_empty());
}

/// d8b27504: `boss_cleared` once per boss, a backfill at launch for clears already saved, a new win not; the
/// Johto bosses are not reported, as on macOS.
#[test]
fn boss_clears_are_reported_once_with_backfill_at_launch() {
    let mut save = GameSave::default();
    save.encounter.defeated_special_trainers = vec!["green".into(), "will".into()];
    let bosses = transition::cleared_bosses(&save);
    assert_eq!(bosses, ["green"]);
    let launch = transition::boss_events(&mut save.analytics, &bosses, None);
    assert_eq!(names(&launch), ["boss_cleared"]);
    assert_eq!(launch[0].property("boss"), Some(&Value::from("green")));
    assert_eq!(launch[0].property("backfilled"), Some(&Value::Bool(true)));
    assert!(transition::boss_events(&mut save.analytics, &bosses, None).is_empty());
    // Winning against Red, seen by the change's snapshots.
    let before = Snapshot::of(&save);
    save.encounter.defeated_special_trainers.push("red".into());
    let won = events(&before, &mut save, Cause::default(), 1_000);
    let cleared: Vec<_> = won.iter().filter(|e| e.name == "boss_cleared").collect();
    assert_eq!(cleared.len(), 1);
    assert_eq!(cleared[0].property("boss"), Some(&Value::from("red")));
    assert_eq!(cleared[0].property("backfilled"), Some(&Value::Bool(false)));
    let before = Snapshot::of(&save);
    let again = events(&before, &mut save, Cause::default(), 1_001);
    assert!(again.iter().all(|e| e.name != "boss_cleared"));
    assert_eq!(save.analytics.reported_bosses, ["green", "red"]);
}

#[test]
fn desktop_share_buckets_match_macos() {
    assert_eq!(desktop_contribution((100, Some(0))), "token_only");
    assert_eq!(desktop_contribution((100, Some(100))), "desktop_only");
    assert_eq!(desktop_contribution((100, Some(24))), "mostly_token");
    assert_eq!(desktop_contribution((100, Some(76))), "mostly_desktop");
    assert_eq!(desktop_contribution((100, Some(50))), "mixed");
    assert_eq!(desktop_contribution((100, None)), "unknown");
    let mut e = crate::adventure::Encounter::default();
    e.credit_tokens(100, (1, 1));
    e.credit_desktop(10, (1, 1));
    assert!(
        e.desktop_units
            .is_some_and(|d| d > 0 && d < e.gauge_units())
    );
}

#[test]
fn token_growth_closes_by_kst_day_and_by_window() {
    let mut state = State::default();
    // 2026-12-14 23:00 KST.
    let night = 1_797_256_800;
    let credit = |tokens| Credit {
        pokemon: "a",
        species: 4,
        level: 5,
        tokens,
        xp: 3,
        unlocked: None,
    };
    state.record_token_growth(&credit(30_000), night);
    state.record_token_growth(&credit(15_000), night + 600);
    assert!(state.take_completed_growth(night + 1_000).is_empty());
    let closed = state.take_completed_growth(night + 3_700);
    assert_eq!(
        names(&closed),
        ["token_growth_daily", "token_growth_window"]
    );
    assert_eq!(
        closed[0].property("growthDay"),
        Some(&Value::from("2026-12-14"))
    );
    assert_eq!(
        closed[0].property("tokenUsageBucket"),
        Some(&Value::from("40000_to_99999"))
    );
    assert_eq!(closed[0].property("xpGained"), Some(&Value::Int(6)));
    assert_eq!(closed[0].time_ms, (night + 3_600 - 1) * 1000);
    assert_eq!(
        closed[1].property("durationBucket"),
        Some(&Value::from("5m_to_15m"))
    );
    assert!(state.take_completed_growth(night + 3_800).is_empty());
}

#[test]
fn an_unlocked_evolution_links_to_its_window_when_accepted() {
    let mut state = State::default();
    state.record_token_growth(
        &Credit {
            pokemon: "a",
            species: 4,
            level: 15,
            tokens: 50_000,
            xp: 80,
            unlocked: Some(5),
        },
        1_000,
    );
    let done = state.finish_growth_evolution("a", 4, 5, 1_200);
    assert_eq!(
        names(&done),
        ["token_growth_window", "token_growth_evolution"]
    );
    assert_eq!(
        done[0].property("unlockedEvolution"),
        Some(&Value::Bool(true))
    );
    assert_eq!(
        done[1].property("growthWindowId"),
        done[0].property("growthWindowId")
    );
    assert!(state.finish_growth_evolution("a", 4, 5, 1_300).is_empty());
}

#[test]
fn first_displays_count_once_and_growth_only_when_it_moved() {
    use super::display::{Display, Surface, Tracker};
    let mut save = charmander();
    save.analytics.assign_profile(false, None);
    let mut tracker = Tracker::new(&save);
    assert!(save.analytics.first_ui_pending());
    let opened = tracker.resolve(Display::Panel(Surface::Status, true), &mut save);
    assert!(!save.analytics.first_ui_pending());
    assert_eq!(names(&opened), ["app_first_ui_opened", "meaningful_action"]);
    let again = tracker.resolve(Display::Panel(Surface::Bag, true), &mut save);
    assert!(
        again.is_empty(),
        "the first UI counts once, the bag is no panel action"
    );

    let before = Snapshot::of(&save);
    save.pet.as_mut().unwrap().level = 6;
    save.pet.as_mut().unwrap().experience = 600;
    events(&before, &mut save, Cause::default(), 0);
    let party = Display::Pokemon(vec![LEAD.into()], Surface::Party);
    let shown = tracker.resolve(party.clone(), &mut save);
    assert_eq!(names(&shown), ["growth_feedback_shown", "milestone_shown"]);
    assert_eq!(shown[1].property("surface"), Some(&Value::from("party")));
    assert!(tracker.resolve(party, &mut save).is_empty());

    tracker.expect_battle_result(vec![("outcome", "won".into())]);
    assert_eq!(
        names(&tracker.resolve(Display::BattleResult, &mut save)),
        ["battle_result_shown"]
    );
    assert!(tracker.resolve(Display::BattleResult, &mut save).is_empty());
}

#[test]
fn a_level_up_page_names_the_member_it_is_about() {
    let ko = crate::l10n::Language::Korean;
    // The first wild Pokémon (by encounter seed) the lead beats; one point short of level 6, the win levels it up.
    let level_ups = (1..40u64).find_map(|seed| {
        let mut save = charmander();
        save.pet.as_mut().unwrap().experience = 599;
        save.encounter.xp = ENCOUNTER_CREDITS;
        create_encounter(&mut save, ko, 1_000, seed);
        command(&mut save, ko, 1_001, 3, &Command::Start);
        let mut pages = Vec::new();
        for turn in 0..30 {
            if save.encounter.battle.is_none() {
                break;
            }
            let outcome = command(
                &mut save,
                ko,
                1_002 + turn,
                seed + turn as u64,
                &Command::Fight(0),
            );
            pages.extend(outcome.pages.into_iter().filter(|p| p.level_up.is_some()));
        }
        (!pages.is_empty()).then_some(pages)
    });
    let level_ups = level_ups.expect("some wild Pokémon is beaten");
    assert!(
        level_ups
            .iter()
            .all(|p| p.level_up_of.as_deref() == Some(LEAD))
    );
}

#[test]
fn diagnostic_requires_the_same_process_and_carries_only_version_and_exception() {
    let stamp = ProcessStamp {
        pid: 17,
        created: 123456,
        insert_id: new_uuid(),
    };
    assert!(stamp.diagnostic(18, 123456, 5, "1.0.0").is_none());
    assert!(stamp.diagnostic(17, 123457, 5, "1.0.0").is_none());
    assert!(stamp.diagnostic(17, 123456, 0, "1.0.0").is_none());
    let e = stamp.diagnostic(17, 123456, 0xc0000005, "1.0.0").unwrap();
    assert_eq!(e.id, stamp.insert_id);
    assert_eq!(e.name, "app_crashed");
    assert_eq!(
        e.properties,
        vec![
            ("crashVersion", "1.0.0".into()),
            ("exceptionCode", 3221225477i64.into())
        ]
    );
}

#[test]
fn crash_marker_survives_delivery_and_a_stale_device_file() {
    let mut queue: Queue = serde_json::from_str(r#"{"items":[]}"#).unwrap();
    let mut crash = Event::new("app_crashed", vec![]);
    assert!(queue.push_crash(&crash, &context()));
    // Retry the original payload if the first file replacement failed.
    let stored = serde_json::to_vec(&queue).unwrap();
    let mut restored: Queue = serde_json::from_slice(&stored).unwrap();
    crash.time_ms += 86_400_000;
    assert!(!restored.push_crash(&crash, &context()));
    assert_eq!(restored.items.len(), 1);
    restored.delivered(1);
    let mut empty: Queue = serde_json::from_slice(&serde_json::to_vec(&restored).unwrap()).unwrap();
    assert!(!empty.push_crash(&crash, &context()));
    assert!(empty.items.is_empty());
    assert!(empty.push_crash(&Event::new("app_crashed", vec![]), &context()));
}

#[test]
fn production_rotation_preserves_save_and_prior_payloads_across_restore() {
    let mut save = charmander();
    save.analytics.assign_profile(true, Some(LEAD));
    let backup = serde_json::to_vec(&save).unwrap();
    let mut device: Device = serde_json::from_str(r#"{"id":"D","last_event_ms":42,"last_version":"1.0.0","process":{"pid":10,"created":21,"insert_id":"old"}}"#).unwrap();
    let old = device.clone();
    let mut cx = context();
    let event = Event::new("app_quit", vec![]);
    let mut queue = Queue::default();
    queue.push(Queued {
        endpoint: Endpoint::Track,
        time_ms: event.time_ms,
        body: cx.track(&event, false),
    });
    device.prepare(&mut cx);
    let first = cx.device_id.clone();
    assert_ne!(first, old.id);
    device.identify(&mut cx, save.analytics.profile.as_ref().unwrap());
    assert_eq!(device.id, first);
    assert_eq!(device.last_event_ms, old.last_event_ms);
    assert_eq!(device.last_version, old.last_version);
    assert_eq!(device.process, old.process);

    let restored: GameSave = serde_json::from_slice(&backup).unwrap();
    let profile = restored.analytics.profile.as_ref().unwrap();
    let mut device: Device = serde_json::from_slice(&serde_json::to_vec(&device).unwrap()).unwrap();
    let mut cx = context();
    device.prepare(&mut cx);
    device.identify(&mut cx, profile);
    assert_eq!(cx.device_id, first);
    let other = Profile {
        id: new_uuid(),
        origin: "newAdventure".into(),
    };
    device.identify(&mut cx, &other);
    let second = cx.device_id.clone();
    assert_ne!(second, first);
    device.identify(&mut cx, &other);
    assert_eq!(cx.device_id, second);
    device.identify(&mut cx, profile);
    assert_ne!(cx.device_id, second);
    assert_ne!(cx.device_id, first);
    let payload = cx.track(&event, false);
    assert_eq!(payload["properties"]["distinct_id"], profile.id);
    assert_eq!(payload["properties"]["$device_id"], device.id);
    assert_eq!(queue.items[0].body["properties"]["$device_id"], old.id);
    assert_eq!(serde_json::to_vec(&restored).unwrap(), backup);
}

#[test]
fn new_install_binds_once_and_nonproduction_cannot_consume_rotation() {
    let profile = Profile {
        id: new_uuid(),
        origin: "newAdventure".into(),
    };
    let mut device = Device::default();
    let mut cx = context();
    device.prepare(&mut cx);
    let fresh = cx.device_id.clone();
    assert!(!fresh.is_empty());
    device.identify(&mut cx, &profile);
    device.prepare(&mut cx);
    assert_eq!(device.id, fresh);
    for qa in [false, true] {
        let mut device = Device {
            id: "legacy".into(),
            ..Default::default()
        };
        let old = device.clone();
        let mut cx = context();
        cx.qa = qa;
        if qa {
            cx.distinct_id = Some("qa".into());
        } else {
            cx.environment = "development";
        }
        device.prepare(&mut cx);
        device.identify(&mut cx, &profile);
        assert_eq!(device, old);
        if qa {
            assert_eq!(cx.distinct_id.as_deref(), Some("qa"));
        }
        device.prepare(&mut context());
        assert_ne!(device.id, old.id);
    }
}

#[test]
fn timeout_requires_continuous_animation_and_reports_once_per_step() {
    use std::time::{Duration, Instant};
    let start = Instant::now();
    let at = |s| start + Duration::from_secs(s);
    let mut watch = battle_timeout::Watch::default();
    for s in 0..30 {
        assert!(watch.observe(start, Some("entrance"), at(s)).is_none());
    }
    let event = watch.observe(start, Some("entrance"), at(30)).unwrap();
    assert_eq!(event.name, "battle_blocked");
    let payload = context().track(&event, false);
    let props = &payload["properties"];
    assert_eq!(props["reason"], "시간 초과");
    assert_eq!(props["battlePhase"], "배틀 등장");
    assert_eq!(props["panelVisibility"], "보임");
    for s in 31..65 {
        assert!(watch.observe(start, Some("entrance"), at(s)).is_none());
    }
    for s in 65..93 {
        assert!(watch.observe(start, Some("move"), at(s)).is_none());
    }
    assert!(watch.observe(start, None, at(93)).is_none());
    for s in 94..120 {
        assert!(watch.observe(start, Some("move"), at(s)).is_none());
    }
    for s in 150..175 {
        assert!(watch.observe(start, Some("move"), at(s)).is_none());
    }
    for s in 175..205 {
        assert!(watch.observe(at(175), Some("move"), at(s)).is_none());
    }
    assert!(watch.observe(at(175), Some("move"), at(205)).is_some());
}

#[test]
fn timeout_phase_ignores_plain_text_and_uses_the_playing_feedback() {
    use crate::ui::feedback::{Feedback, Kind};
    let mut save = charmander();
    save.encounter.xp = ENCOUNTER_CREDITS;
    let ko = crate::l10n::Language::Korean;
    create_encounter(&mut save, ko, 1_000, 7);
    command(&mut save, ko, 1_001, 3, &Command::Start);
    let result = command(&mut save, ko, 1_002, 7, &Command::Fight(0));
    let first = result.pages.first().unwrap();
    let mut page =
        crate::adventure::Page::new("text", first.player.clone(), first.opponent.clone());
    assert_eq!(battle_timeout::phase(&page), None);
    page.experience = Some((1, 2));
    assert_eq!(battle_timeout::phase(&page), Some("experience"));
    page.feedback = Some(Feedback {
        kind: Kind::Faint(false),
        animation: None,
        frames: None,
    });
    assert_eq!(battle_timeout::phase(&page), Some("faint"));
}
