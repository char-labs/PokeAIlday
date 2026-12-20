//! macOS `LinkBattleCenterTests` on two centers wired to each other in memory.

use super::*;
use crate::battle::link::Side;
use crate::link::battle::Outcome;
use crate::link::pokemon::from_game;
use crate::save::Trainer as Card;

struct Player {
    save: GameSave,
    center: Center,
    addr: SocketAddr,
    started: Option<Trainer>,
    version: String,
    connected: bool,
    attention: Vec<String>,
    invitations: Invitations,
    other_busy: bool,
}

struct World {
    players: [Player; 2],
    data: Data,
    raw: [Vec<GamePokemon>; 2],
}

const GOLD: usize = 0;
const LYRA: usize = 1;

fn fixture() -> serde_json::Value {
    let path = format!(
        "{}/data/fixtures/link-battles.json",
        env!("CARGO_MANIFEST_DIR")
    );
    let cases: serde_json::Value =
        serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json");
    cases[0].clone()
}

fn player(name: &str, n: u32, party: &[GamePokemon]) -> Player {
    let mut save = GameSave {
        trainer: Some(Card {
            name: name.into(),
            appearance: "male".into(),
            id: format!("00000000-0000-4000-8000-{n:012}"),
        }),
        ..GameSave::default()
    };
    save.party = party.iter().filter_map(from_game).collect();
    save.pet = save.party[0].growth.take();
    Player {
        save,
        center: Center::new(u64::from(n) * 1000),
        addr: SocketAddr::from(([10, 0, 0, n as u8], 9000)),
        started: None,
        version: "0.3.11 (48)".into(),
        connected: false,
        attention: Vec::new(),
        invitations: Invitations::default(),
        other_busy: false,
    }
}

impl World {
    fn pair() -> World {
        let case = fixture();
        let raw = |k: &str| -> Vec<GamePokemon> {
            serde_json::from_value(case[k].clone()).expect("party")
        };
        let (gold, lyra) = (raw("requesterRaw"), raw("accepterRaw"));
        let mut w = World {
            players: [player("Gold", 1, &gold), player("Lyra", 2, &lyra)],
            data: Data::load(),
            raw: [gold, lyra],
        };
        w.run(GOLD, |c, cx| c.open(cx));
        w.run(LYRA, |c, cx| c.open(cx));
        w.announce();
        w
    }

    fn run(&mut self, who: usize, step: impl FnOnce(&mut Center, &mut Cx)) {
        let p = &mut self.players[who];
        let mut cx = Cx {
            save: &mut p.save,
            data: &self.data,
            language: Language::Korean,
            now: 100,
            version: &p.version,
            other_busy: p.other_busy,
            invitations: &mut p.invitations,
        };
        step(&mut p.center, &mut cx);
        self.pump();
    }

    fn pump(&mut self) {
        loop {
            let mut moved = false;
            for who in [GOLD, LYRA] {
                for effect in self.players[who].center.take_effects() {
                    moved = true;
                    match effect {
                        Effect::Start(t) => self.players[who].started = Some(t),
                        Effect::Stop => self.players[who].started = None,
                        Effect::Connect(_) => {
                            self.players[who].connected = true;
                            self.players[1 - who].connected = true;
                        }
                        Effect::Disconnect => {}
                        Effect::Send(line) | Effect::SendFinal(line) => {
                            let other = &mut self.players[1 - who];
                            let mut cx = Cx {
                                save: &mut other.save,
                                data: &self.data,
                                language: Language::Korean,
                                now: 100,
                                version: &other.version,
                                other_busy: other.other_busy,
                                invitations: &mut other.invitations,
                            };
                            other.center.receive(&mut cx, line);
                        }
                        Effect::Attention(_, text) => self.players[who].attention.push(text),
                        Effect::Wait(..) | Effect::Save | Effect::Browse(_) => {}
                    }
                }
            }
            if !moved {
                break;
            }
        }
    }

    fn announce(&mut self) {
        for who in [GOLD, LYRA] {
            let other = &self.players[1 - who];
            let peers: Vec<Peer> = other
                .started
                .clone()
                .map(|trainer| Peer {
                    trainer,
                    addr: other.addr,
                    version: Some(other.version.clone()),
                })
                .into_iter()
                .collect();
            self.run(who, |c, cx| c.peers_changed(cx, peers));
        }
    }

    fn card(&self, who: usize) -> Trainer {
        self.players[GOLD].center.nearby.first().map_or_else(
            || panic!("nobody nearby"),
            |_| {
                let t = self.players[who].save.trainer.as_ref().expect("card");
                serde_json::from_value(
                    serde_json::json!({"id": t.id, "name": t.name, "appearance": t.appearance}),
                )
                .expect("card")
            },
        )
    }

    fn phase(&self, who: usize) -> Option<Phase> {
        self.players[who].center.session.as_ref().map(|s| s.phase)
    }

    /// Gold asks Lyra for a single 3vs3 battle and Lyra accepts; both enter their parties.
    fn start(&mut self) {
        let lyra = self.card(LYRA);
        self.run(GOLD, |c, cx| {
            c.request(cx, &lyra, Rule::Single, Size::Three)
        });
        assert_eq!(self.phase(LYRA), Some(Phase::Incoming));
        self.run(LYRA, |c, cx| c.answer(cx, true));
        assert_eq!(self.phase(GOLD), Some(Phase::ChoosingEntries));
        for who in [GOLD, LYRA] {
            let entries = self.raw[who].clone();
            self.run(who, |c, cx| c.enter(cx, entries));
        }
        assert_eq!(self.phase(GOLD), Some(Phase::Battling));
        assert_eq!(self.phase(LYRA), Some(Phase::Battling));
    }

    /// Each side picks its first valid choice until the battle is decided.
    fn play_out(&mut self) {
        for _ in 0..400 {
            let mut chose = false;
            for who in [GOLD, LYRA] {
                let Some(s) = self.players[who].center.session.as_ref() else {
                    continue;
                };
                let Some(engine) = s.engine.as_ref() else {
                    continue;
                };
                if s.phase != Phase::Battling || !engine.awaiting().contains(&s.side) {
                    continue;
                }
                let shown = engine.viewer_game();
                let mut options: Vec<Action> = shown
                    .party
                    .iter()
                    .filter(|p| p.hp > 0 && p.id != shown.active)
                    .map(|p| Action::Replacement { _0: p.id.clone() })
                    .collect();
                options.extend((0..4).map(|slot| Action::Move { slot }));
                for action in options {
                    let before = self.players[who]
                        .center
                        .session
                        .as_ref()
                        .map(|s| s.engine.as_ref().map(|e| (e.turn, e.step, e.awaiting())));
                    self.run(who, |c, cx| c.choose(cx, action));
                    let after = self.players[who]
                        .center
                        .session
                        .as_ref()
                        .map(|s| s.engine.as_ref().map(|e| (e.turn, e.step, e.awaiting())));
                    if before != after {
                        chose = true;
                        break;
                    }
                }
            }
            if !chose {
                break;
            }
        }
    }
}

/// The whole flow on both apps: request, entries, battle, the saved result on both sides and its confirmation.
#[test]
fn a_battle_is_recorded_and_confirmed_on_both_sides() {
    let mut w = World::pair();
    w.start();
    // No entry ability here: the opening has no steps.
    let _ = w.players[GOLD].center.take_steps();
    w.play_out();
    let (Some(Phase::Finished(Some(gold))), Some(Phase::Finished(Some(lyra)))) =
        (w.phase(GOLD), w.phase(LYRA))
    else {
        panic!("{:?} {:?}", w.phase(GOLD), w.phase(LYRA));
    };
    assert_eq!(lyra, gold.flipped());
    for who in [GOLD, LYRA] {
        let save = &w.players[who].save;
        assert_eq!(
            rules::totals(save).0 + rules::totals(save).1 + rules::totals(save).2,
            1
        );
        // Each side heard that the other saved too.
        assert!(save.unconfirmed_link_battles.is_empty(), "{who}");
        assert!(w.players[who].center.saved_first_record);
    }
    let winner = if gold == Outcome::Win { GOLD } else { LYRA };
    if gold != Outcome::Draw {
        assert!((3..=9).contains(&w.players[winner].center.saved_battle_points));
        assert_eq!(
            i64::from(w.players[winner].save.battle_points),
            w.players[winner].center.saved_battle_points
        );
    }
    w.run(GOLD, |c, cx| c.dismiss_ending(cx));
    assert!(w.players[GOLD].center.session.is_none());
}

/// Leaving the screens during the battle forfeits it: the other side wins at once.
#[test]
fn leaving_a_running_battle_forfeits() {
    let mut w = World::pair();
    w.start();
    w.run(GOLD, |c, cx| c.close(cx));
    assert_eq!(w.phase(LYRA), Some(Phase::Finished(Some(Outcome::Win))));
    // The forfeiting side records its loss, as on macOS.
    assert_eq!(rules::totals(&w.players[GOLD].save), (0, 1, 0));
    assert_eq!(rules::totals(&w.players[LYRA].save), (1, 0, 0));
}

/// A trainer on another build is listed but cannot be asked.
#[test]
fn another_version_cannot_be_asked() {
    let mut w = World::pair();
    w.players[LYRA].version = "0.3.10 (47)".into();
    w.run(LYRA, |c, cx| c.close(cx));
    w.run(LYRA, |c, cx| c.open(cx));
    w.announce();
    let lyra = w.card(LYRA);
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    assert_eq!(w.phase(GOLD), None);
}

/// A hidden panel hears the request and each turn that waits on the player.
#[test]
fn a_hidden_panel_is_told_what_happened() {
    let mut w = World::pair();
    w.run(LYRA, |c, cx| c.set_hidden(cx, true));
    let lyra = w.card(LYRA);
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    assert_eq!(w.players[LYRA].attention, ["Gold가 대전을 신청했어요."]);
    w.run(LYRA, |c, cx| c.answer(cx, true));
    for who in [GOLD, LYRA] {
        let entries = w.raw[who].clone();
        w.run(who, |c, cx| c.enter(cx, entries));
    }
    assert!(
        w.players[LYRA]
            .attention
            .iter()
            .any(|t| t.contains("행동을 고를 차례예요")),
        "{:?}",
        w.players[LYRA].attention
    );
    assert_eq!(
        w.players[LYRA].center.session.as_ref().map(|s| s.side),
        Some(Side::Accepter)
    );
}

/// A result only this side saved is taken back when the other trainer says it never saved it.
#[test]
fn an_unconfirmed_result_is_taken_back() {
    let mut w = World::pair();
    let lyra = w.card(LYRA);
    rules::record(
        &mut w.players[GOLD].save,
        "00000000-0000-4000-8000-000000000999",
        &lyra,
        Outcome::Win,
        5,
        6,
    );
    assert_eq!(w.players[GOLD].save.battle_points, 6);
    w.run(GOLD, |c, cx| c.close(cx));
    w.run(GOLD, |c, cx| c.open(cx));
    w.announce();
    // Gold has the smaller ID and asks at once; Lyra never recorded it.
    assert_eq!(w.players[GOLD].save.battle_points, 0);
    assert_eq!(rules::totals(&w.players[GOLD].save), (0, 0, 0));
    assert!(w.players[GOLD].center.notice.is_some());
}

/// macOS 0.4.2: a listening app hears a battle request outside the lobby, it lapses unanswered, a repeat inside
/// 30 s is told to retry later, and a trainer blocked from the list is told requests are unavailable.
#[test]
fn a_background_request_lapses_repeats_wait_and_blocks_are_unavailable() {
    let mut w = World::pair();
    let (gold, lyra) = (w.card(GOLD), w.card(LYRA));
    w.run(LYRA, |c, cx| c.close(cx));
    w.run(LYRA, |c, cx| c.listen(cx));
    assert!(!w.players[LYRA].center.is_open && w.players[LYRA].started.is_some());
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    assert_eq!(w.phase(LYRA), Some(Phase::Incoming));
    assert_eq!(w.players[LYRA].attention, ["Gold가 대전을 신청했어요."]);
    w.run(LYRA, |c, cx| c.fire(cx, Slot::Main));
    assert!(w.phase(LYRA).is_none());
    assert_eq!(
        w.players[LYRA].center.notice.as_deref(),
        Some("신청 시간이 지났어요.")
    );
    assert!(matches!(w.phase(GOLD), Some(Phase::Ended(_))));
    let reason = |w: &World| {
        w.players[GOLD]
            .center
            .session
            .as_ref()
            .and_then(|s| s.decline_reason)
    };
    w.run(GOLD, |c, cx| c.dismiss_ending(cx));
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    assert_eq!(reason(&w), Some(Decline::RetryLater));
    assert_eq!(w.players[LYRA].attention.len(), 1);
    w.run(GOLD, |c, cx| c.dismiss_ending(cx));
    let mut done = false;
    w.run(LYRA, |c, cx| done = c.set_blocked(cx, &gold.id, true));
    assert!(done);
    w.players[LYRA].invitations = Invitations::default();
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    assert_eq!(reason(&w), Some(Decline::Unavailable));
    assert!(w.phase(LYRA).is_none());
}

/// Blocking an incoming request refuses it as unavailable; a busy trade side refuses new requests.
#[test]
fn blocking_or_a_busy_trade_refuses_a_request() {
    let mut w = World::pair();
    let (gold, lyra) = (w.card(GOLD), w.card(LYRA));
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    let mut done = false;
    w.run(LYRA, |c, cx| done = c.set_blocked(cx, &gold.id, true));
    assert!(done && w.phase(LYRA).is_none());
    let decline = w.players[GOLD]
        .center
        .session
        .as_ref()
        .and_then(|s| s.decline_reason);
    assert_eq!(decline, Some(Decline::Unavailable));
    assert_eq!(
        w.players[LYRA]
            .save
            .blocked_trainer_names
            .get(&gold.id)
            .map(String::as_str),
        Some("Gold")
    );
    w.run(LYRA, |c, cx| done = c.set_blocked(cx, &gold.id, false));
    w.run(GOLD, |c, cx| c.dismiss_ending(cx));
    w.players[LYRA].other_busy = true;
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    let decline = w.players[GOLD]
        .center
        .session
        .as_ref()
        .and_then(|s| s.decline_reason);
    assert_eq!(decline, Some(Decline::Busy));
}

/// `NearbyPreferences`: with battle requests off or the card hidden a request is declined as unavailable, and
/// turning them off while one waits for an answer ends it the same way (`refreshAdvertising`).
#[test]
fn nearby_settings_decline_battle_requests() {
    let mut w = World::pair();
    let lyra = w.card(LYRA);
    let decline = |w: &World| {
        w.players[GOLD]
            .center
            .session
            .as_ref()
            .and_then(|s| s.decline_reason)
    };
    for (hidden, off) in [(false, true), (true, false)] {
        let display = &mut w.players[LYRA].save.display;
        (display.nearby_hidden, display.battle_requests_off) = (hidden, off);
        w.run(GOLD, |c, cx| {
            c.request(cx, &lyra, Rule::Single, Size::Three)
        });
        assert!(w.phase(LYRA).is_none(), "hidden {hidden}");
        assert_eq!(decline(&w), Some(Decline::Unavailable), "hidden {hidden}");
        w.run(GOLD, |c, cx| c.dismiss_ending(cx));
    }
    w.players[LYRA].save.display.nearby_hidden = false;
    w.run(GOLD, |c, cx| {
        c.request(cx, &lyra, Rule::Single, Size::Three)
    });
    assert_eq!(w.phase(LYRA), Some(Phase::Incoming));
    w.players[LYRA].save.display.battle_requests_off = true;
    w.run(LYRA, |c, cx| c.refresh(cx));
    assert!(w.phase(LYRA).is_none());
    assert_eq!(decline(&w), Some(Decline::Unavailable));
}
