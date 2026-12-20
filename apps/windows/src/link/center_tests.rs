//! macOS `TradeCenterTests` on two centers wired to each other in memory, as `PairedTradeLink` does.

use std::net::SocketAddr;

use super::*;
use crate::link::pokemon::from_game;
use crate::save::Trainer as Card;

struct Player {
    save: GameSave,
    center: Center,
    addr: SocketAddr,
    started: Option<Trainer>,
    connected: bool,
    /// Lines this side loses on the way out, as a network would.
    drops: Box<dyn Fn(&TradeMessage) -> bool>,
    wait: Option<Duration>,
    notices: Vec<String>,
    invitations: Invitations,
    other_busy: bool,
    /// The lobby looks for trainers (`Effect::Browse`).
    browsing: bool,
}

struct World {
    players: [Player; 2],
    catalog: Catalog,
    data: Data,
    now: i64,
}

const GOLD: usize = 0;
const LYRA: usize = 1;

fn samples() -> Vec<GamePokemon> {
    let path = format!(
        "{}/data/fixtures/game-pokemon.json",
        env!("CARGO_MANIFEST_DIR")
    );
    serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json")
}

fn player(name: &str, n: u32, starter: &GamePokemon) -> Player {
    let mut save = GameSave {
        trainer: Some(Card {
            name: name.into(),
            appearance: "male".into(),
            id: format!("00000000-0000-4000-8000-{n:012}"),
        }),
        ..GameSave::default()
    };
    let mut member = from_game(starter).expect("converts");
    save.pet = member.growth.take();
    save.party = vec![member];
    Player {
        save,
        center: Center::new(u64::from(n) * 1000),
        addr: SocketAddr::from(([10, 0, 0, n as u8], 9000)),
        started: None,
        connected: false,
        drops: Box::new(|_| false),
        wait: None,
        notices: Vec::new(),
        invitations: Invitations::default(),
        other_busy: false,
        browsing: false,
    }
}

impl World {
    /// Gold has Bulbasaur and Lyra Gyarados; both screens are open.
    fn pair() -> World {
        let s = samples();
        let mut w = World {
            players: [player("Gold", 1, &s[0]), player("Lyra", 2, &s[2])],
            catalog: Catalog::load(),
            data: Data::load(),
            now: 0,
        };
        w.open(GOLD);
        w.open(LYRA);
        w
    }

    fn run(&mut self, who: usize, step: impl FnOnce(&mut Center, &mut Cx)) {
        let p = &mut self.players[who];
        let mut cx = Cx {
            save: &mut p.save,
            catalog: &self.catalog,
            data: &self.data,
            language: Language::Korean,
            now: self.now,
            other_busy: p.other_busy,
            invitations: &mut p.invitations,
        };
        step(&mut p.center, &mut cx);
        self.pump();
    }

    fn open(&mut self, who: usize) {
        self.run(who, |c, cx| c.open(cx));
    }

    fn card(&self, who: usize) -> Trainer {
        let t = self.players[who].save.trainer.as_ref().expect("card");
        serde_json::from_value(
            serde_json::json!({"id": t.id, "name": t.name, "appearance": t.appearance}),
        )
        .expect("card")
    }

    fn lead(&self, who: usize) -> String {
        self.players[who].save.party[0].id.clone()
    }

    fn species(&self, who: usize) -> Vec<String> {
        let save = &self.players[who].save;
        (0..save.party.len())
            .filter_map(|i| rules::member(save, i)?.growth.map(|g| g.species))
            .collect()
    }

    fn session(&self, who: usize) -> Option<&Session> {
        self.players[who].center.session.as_ref()
    }

    fn phase(&self, who: usize) -> Option<Phase> {
        self.session(who).map(|s| s.phase)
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
                    version: None,
                })
                .into_iter()
                .collect();
            self.run_quiet(who, |c, cx| c.peers_changed(cx, peers));
        }
    }

    fn run_quiet(&mut self, who: usize, step: impl FnOnce(&mut Center, &mut Cx)) {
        let p = &mut self.players[who];
        let mut cx = Cx {
            save: &mut p.save,
            catalog: &self.catalog,
            data: &self.data,
            language: Language::Korean,
            now: self.now,
            other_busy: p.other_busy,
            invitations: &mut p.invitations,
        };
        step(&mut p.center, &mut cx);
    }

    /// Carries out every effect until both sides are quiet.
    fn pump(&mut self) {
        loop {
            let Some(who) = [GOLD, LYRA]
                .into_iter()
                .find(|&w| !self.players[w].center.effects.is_empty())
            else {
                return;
            };
            for effect in self.players[who].center.take_effects() {
                self.carry(who, effect);
            }
        }
    }

    fn carry(&mut self, who: usize, effect: Effect) {
        let other = 1 - who;
        match effect {
            Effect::Start(me) => {
                self.players[who].started = Some(me);
                self.announce();
            }
            Effect::Stop => {
                self.carry(who, Effect::Disconnect);
                self.players[who].started = None;
                self.announce();
            }
            Effect::Connect(_) => {
                self.players[who].connected = true;
                self.players[other].connected = true;
            }
            Effect::Disconnect => {
                if self.players[who].connected {
                    self.players[who].connected = false;
                    if self.players[other].connected {
                        self.players[other].connected = false;
                        self.run_quiet(other, |c, cx| c.disconnected(cx));
                    }
                }
            }
            Effect::Send(message) => {
                if self.players[who].connected && !(self.players[who].drops)(&message) {
                    self.run_quiet(other, |c, cx| c.receive(cx, message));
                }
            }
            // The line goes out, then the connection is let go: the other side sees it end.
            Effect::SendFinal(message) => {
                self.carry(who, Effect::Send(message));
                self.carry(who, Effect::Disconnect);
            }
            Effect::Browse(on) => self.players[who].browsing = on,
            Effect::Wait(wait) => self.players[who].wait = wait,
            Effect::Attention(_, text) => self.players[who].notices.push(text),
            Effect::Save => {}
        }
    }

    /// The wait the side is on ran out.
    fn fire(&mut self, who: usize) {
        assert!(self.players[who].wait.take().is_some(), "no wait to fire");
        self.run(who, |c, cx| c.fire(cx));
    }

    fn request(&mut self, who: usize) {
        let card = self.card(1 - who);
        self.run(who, |c, cx| c.request(cx, &card));
    }

    fn offer(&mut self, who: usize) -> Option<Rejection> {
        let id = self.lead(who);
        let mut result = None;
        self.run(who, |c, cx| result = c.offer(cx, &id));
        result
    }

    fn confirmed_pair(before_last_confirm: impl FnOnce(&mut World)) -> World {
        let mut w = World::pair();
        w.request(GOLD);
        w.run(LYRA, |c, cx| c.accept(cx));
        assert_eq!((w.offer(GOLD), w.offer(LYRA)), (None, None));
        w.run(GOLD, |c, cx| c.confirm(cx));
        before_last_confirm(&mut w);
        w.run(LYRA, |c, cx| c.confirm(cx));
        w
    }
}

/// `twoTrainersFindEachOtherAndSwap…`.
#[test]
fn two_trainers_find_each_other_and_swap() {
    let mut w = World::pair();
    assert_eq!(
        w.players[GOLD].center.rows(&w.players[GOLD].save),
        [(w.card(LYRA), false)]
    );
    let (bulbasaur, gyarados) = (w.lead(GOLD), w.lead(LYRA));
    w.request(GOLD);
    assert_eq!(
        (w.phase(GOLD), w.phase(LYRA)),
        (Some(Phase::Requesting), Some(Phase::Incoming))
    );
    assert_eq!(w.session(LYRA).map(|s| s.peer.name.as_str()), Some("Gold"));
    w.run(LYRA, |c, cx| c.accept(cx));
    assert_eq!((w.offer(GOLD), w.offer(LYRA)), (None, None));
    w.run(GOLD, |c, cx| c.confirm(cx));
    assert_eq!(w.species(GOLD), ["Bulbasaur"]);
    w.run(LYRA, |c, cx| c.confirm(cx));
    assert_eq!(
        (w.species(GOLD), w.species(LYRA)),
        (vec!["Gyarados".to_string()], vec!["Bulbasaur".to_string()])
    );
    let done = w.players[GOLD].center.completed.clone().expect("completed");
    assert_eq!((done.given.id, done.received.id), (bulbasaur, gyarados));
    assert_eq!(
        w.players[LYRA]
            .center
            .completed
            .as_ref()
            .map(|c| c.peer.name.as_str()),
        Some("Gold")
    );
    assert!(
        w.players[GOLD].save.unsettled_trade.is_none()
            && w.players[LYRA].save.unsettled_trade.is_none()
    );
    w.run(GOLD, |c, _| c.finish_trade());
    w.run(LYRA, |c, _| c.finish_trade());
    assert!(w.session(GOLD).is_none() && w.players[LYRA].center.completed.is_none());
}

/// `aBattlingTrainerCannotStartOrReceiveATrade`.
#[test]
fn a_battling_trainer_cannot_start_or_receive_a_trade() {
    let mut w = World::pair();
    // Any `tradeBlock` (here a nickname still to choose) stops both directions, as a battle does.
    w.players[GOLD].save.encounter.nickname_offer = Some("X".into());
    w.request(GOLD);
    assert!(w.session(GOLD).is_none() && w.session(LYRA).is_none());
    w.request(LYRA);
    assert_eq!(
        (w.phase(GOLD), w.phase(LYRA)),
        (
            None,
            Some(Phase::Ended(Ending::Unavailable(RequestFailure::Busy)))
        )
    );
}

/// `discoverySkipsMyIDButKeepsAnotherTrainerWithMyName`.
#[test]
fn discovery_skips_my_id_but_keeps_a_namesake() {
    let mut w = World::pair();
    let me = w.card(GOLD);
    let namesake = Trainer {
        id: "00000000-0000-4000-8000-000000000099".into(),
        ..me.clone()
    };
    let peers = [&me, &namesake].map(|t| Peer {
        trainer: t.clone(),
        addr: SocketAddr::from(([10, 0, 0, 9], 1)),
        version: None,
    });
    w.run(GOLD, |c, cx| c.peers_changed(cx, peers.to_vec()));
    assert_eq!(
        w.players[GOLD].center.rows(&w.players[GOLD].save),
        [(namesake, false)]
    );
    w.run(GOLD, |c, cx| c.request(cx, &me));
    assert!(w.session(GOLD).is_none());
    w.run(GOLD, |c, cx| {
        c.receive(
            cx,
            TradeMessage::Request {
                trainer: me.clone(),
                session: "S".into(),
                previews_focus: None,
                accepts_volt_tackle: None,
                accepts_johto: None,
                detailed_replies: None,
            },
        )
    });
    assert!(w.session(GOLD).is_none());
    w.run(GOLD, |c, _| c.close());
    w.run(GOLD, |c, cx| c.peers_changed(cx, peers.to_vec()));
    assert!(w.players[GOLD].center.nearby.is_empty());
}

/// `cursorPreviewsAreTemporaryAndSeparateFromOffersAndConfirmation`.
#[test]
fn cursor_previews_are_temporary_and_separate_from_offers() {
    let mut w = World::pair();
    let (bulbasaur, gyarados) = (w.lead(GOLD), w.lead(LYRA));
    let before = (w.players[GOLD].save.clone(), w.players[LYRA].save.clone());
    w.request(GOLD);
    w.run(GOLD, |c, cx| c.preview_focus(cx, Some(&bulbasaur)));
    assert_eq!(w.session(LYRA).and_then(Session::their_focus_preview), None);
    w.run(LYRA, |c, cx| c.accept(cx));
    w.run(LYRA, |c, _| c.set_hidden(true));
    w.run(GOLD, |c, cx| c.preview_focus(cx, Some(&bulbasaur)));
    assert_eq!(
        w.session(LYRA).and_then(Session::their_focus_preview),
        Some(1)
    );
    assert!(
        w.session(LYRA).is_some_and(|s| s.their_offer.is_none())
            && w.players[LYRA].notices.is_empty()
    );
    w.run(GOLD, |c, cx| c.preview_focus(cx, None));
    assert_eq!(w.session(LYRA).and_then(Session::their_focus_preview), None);
    w.run(LYRA, |c, _| c.set_hidden(false));
    w.run(LYRA, |c, cx| c.preview_focus(cx, Some(&gyarados)));
    assert_eq!(
        w.session(GOLD).and_then(Session::their_focus_preview),
        Some(130)
    );
    w.run(LYRA, |c, _| c.set_hidden(true));
    assert_eq!(w.session(GOLD).and_then(Session::their_focus_preview), None);
    w.run(LYRA, |c, cx| c.preview_focus(cx, Some(&gyarados)));
    assert_eq!(w.session(GOLD).and_then(Session::their_focus_preview), None);
    w.run(LYRA, |c, _| c.set_hidden(false));
    assert_eq!((w.offer(GOLD), w.offer(LYRA)), (None, None));
    w.run(GOLD, |c, cx| c.preview_focus(cx, Some(&bulbasaur)));
    w.run(GOLD, |c, cx| c.confirm(cx));
    assert!(
        w.session(LYRA)
            .is_some_and(|s| s.their_focus_preview().is_none() && s.they_confirmed)
    );
    assert_eq!(
        (&w.players[GOLD].save, &w.players[LYRA].save),
        (&before.0, &before.1)
    );
    w.run(LYRA, |c, _| c.cancel());
    assert_eq!(w.phase(GOLD), Some(Phase::Ended(Ending::PeerCancelled)));
}

/// `decliningOrCancellingChangesNothing`.
#[test]
fn declining_or_cancelling_changes_nothing() {
    let mut w = World::pair();
    let before = (w.players[GOLD].save.clone(), w.players[LYRA].save.clone());
    w.request(GOLD);
    w.run(LYRA, |c, _| c.decline());
    assert_eq!(w.phase(GOLD), Some(Phase::Ended(Ending::Declined)));
    w.run(GOLD, |c, _| c.dismiss_ending());
    w.run(LYRA, |c, _| c.dismiss_ending());
    assert!(w.session(GOLD).is_none() && w.session(LYRA).is_none());
    w.request(GOLD);
    w.run(LYRA, |c, cx| c.accept(cx));
    assert_eq!(w.offer(GOLD), None);
    w.run(LYRA, |c, _| c.cancel());
    assert_eq!(w.phase(GOLD), Some(Phase::Ended(Ending::PeerCancelled)));
    assert_eq!(
        (&w.players[GOLD].save, &w.players[LYRA].save),
        (&before.0, &before.1)
    );
}

/// `anIllegalOfferEndsTheSession` and `aTrainerWhoOffersAnIllegalPokemonIsBlockedUntilThePlayerLiftsIt`.
#[test]
fn an_illegal_offer_ends_the_session_and_blocks_the_sender_until_lifted() {
    let mut w = World::pair();
    let (gold_card, lyra_card) = (w.card(GOLD), w.card(LYRA));
    w.request(GOLD);
    w.run(LYRA, |c, cx| c.accept(cx));
    let mut forged = samples()[4].clone();
    forged.hp += 500;
    w.run(LYRA, |c, _| {
        c.send(TradeMessage::Offer {
            pokemon: Box::new(forged),
            revision: "R".into(),
        })
    });
    assert_eq!(
        w.phase(GOLD),
        Some(Phase::Ended(Ending::Failed(Rejection::IllegalPokemon)))
    );
    assert_eq!(
        w.phase(LYRA),
        Some(Phase::Ended(Ending::Failed(Rejection::OfferRefused)))
    );
    assert_eq!(w.species(GOLD), ["Bulbasaur"]);
    assert_eq!(
        w.players[GOLD].save.blocked_traders,
        std::slice::from_ref(&lyra_card.id)
    );
    assert_eq!(
        w.players[GOLD].center.rows(&w.players[GOLD].save),
        [(lyra_card.clone(), true)]
    );
    w.run(GOLD, |c, _| c.dismiss_ending());
    w.run(LYRA, |c, _| c.dismiss_ending());

    w.request(GOLD);
    assert!(w.session(GOLD).is_none());
    w.request(LYRA);
    assert_eq!(
        (w.phase(GOLD), w.phase(LYRA)),
        (
            None,
            Some(Phase::Ended(Ending::Unavailable(
                RequestFailure::Unavailable
            )))
        )
    );
    w.run(LYRA, |c, _| c.dismiss_ending());
    assert!(w.players[LYRA].save.blocked_traders.is_empty());

    let mut lifted = false;
    w.run(GOLD, |c, cx| {
        lifted = c.set_blocked(cx, &lyra_card.id, false)
    });
    assert!(lifted && w.players[GOLD].save.blocked_traders.is_empty());
    w.run(LYRA, |c, cx| c.request(cx, &gold_card));
    assert_eq!(w.phase(GOLD), Some(Phase::Incoming));
}

/// `anEditedPokemonCannotBeOfferedAndTheOwnerIsToldWhy` (without the picture).
#[test]
fn an_edited_pokemon_cannot_be_offered() {
    let mut w = World::pair();
    w.request(GOLD);
    w.run(LYRA, |c, cx| c.accept(cx));
    w.players[LYRA].save.party[0].hp = 999;
    assert_eq!(w.offer(LYRA), Some(Rejection::TamperedPokemon));
    assert!(
        w.session(GOLD).is_some_and(|s| s.their_offer.is_none())
            && w.players[GOLD].save.blocked_traders.is_empty()
    );
    assert_eq!(w.phase(LYRA), Some(Phase::Choosing));
}

/// `aLostSavedLineDoesNotHoldTheTrade`.
#[test]
fn a_lost_saved_line_does_not_hold_the_trade() {
    let mut w = World::confirmed_pair(|w| {
        w.players[GOLD].drops = Box::new(|m| *m == TradeMessage::Committed {})
    });
    assert!(w.players[GOLD].center.completed.is_some());
    assert!(w.players[LYRA].center.completed.is_none() && w.players[LYRA].center.is_saving());
    assert_eq!(w.species(LYRA), ["Bulbasaur"]);
    assert_eq!(w.players[LYRA].wait, Some(COMMIT));
    w.fire(LYRA);
    assert!(w.players[LYRA].center.completed.is_some() && w.species(LYRA) == ["Bulbasaur"]);
}

/// `aConnectionLostAfterBothConfirmedLeavesTheTradeInPlace`.
#[test]
fn a_connection_lost_after_both_confirmed_leaves_the_trade() {
    let mut w = World::confirmed_pair(|w| {
        w.players[GOLD].drops = Box::new(|m| *m == TradeMessage::Committed {})
    });
    assert!(w.players[LYRA].center.is_saving());
    w.carry(GOLD, Effect::Disconnect);
    w.pump();
    assert!(w.players[LYRA].center.completed.is_some() && w.species(GOLD) == ["Gyarados"]);
}

/// `aCancelThatCrossesTheLastConfirmationUndoesTheSwap`.
#[test]
fn a_cancel_that_crosses_the_last_confirmation_undoes_the_swap() {
    let mut w = World::pair();
    w.request(GOLD);
    w.run(LYRA, |c, cx| c.accept(cx));
    assert_eq!((w.offer(GOLD), w.offer(LYRA)), (None, None));
    w.run(GOLD, |c, cx| c.confirm(cx));
    w.players[LYRA].drops = Box::new(|m| {
        matches!(
            m,
            TradeMessage::ConfirmOffers { .. } | TradeMessage::Committed {}
        )
    });
    w.run(LYRA, |c, cx| c.confirm(cx));
    w.players[LYRA].drops = Box::new(|_| false);
    assert!(w.species(LYRA) == ["Bulbasaur"] && w.players[LYRA].center.is_saving());
    w.run(GOLD, |c, _| c.cancel());
    assert_eq!(
        w.phase(LYRA),
        Some(Phase::Ended(Ending::Failed(Rejection::PeerFailed)))
    );
    assert_eq!(
        (w.species(LYRA), w.species(GOLD)),
        (vec!["Gyarados".to_string()], vec!["Bulbasaur".to_string()])
    );
}

/// `aTradeSavedOnOneSideOnlyIsTakenBackWhenTheTwoMeetAgain`: Gold never heard Lyra's confirmation, so only Lyra
/// saved; meeting again takes her half back.
#[test]
fn a_trade_saved_on_one_side_only_is_taken_back_when_the_two_meet_again() {
    let mut w = World::confirmed_pair(|w| w.players[LYRA].drops = Box::new(|_| true));
    w.fire(LYRA);
    assert!(w.players[LYRA].center.completed.is_some() && w.species(LYRA) == ["Bulbasaur"]);
    assert_eq!(w.species(GOLD), ["Bulbasaur"]);
    assert!(
        w.players[LYRA].save.unsettled_trade.is_some()
            && w.players[GOLD].save.unsettled_trade.is_none()
    );
    w.run(LYRA, |c, _| c.finish_trade());
    w.run(GOLD, |c, _| c.close());
    w.run(LYRA, |c, _| c.close());
    w.players[LYRA].drops = Box::new(|_| false);
    w.open(GOLD);
    w.open(LYRA);
    assert!(w.species(LYRA) == ["Gyarados"] && w.players[LYRA].save.unsettled_trade.is_none());
    assert!(w.players[LYRA].center.notice.is_some() && w.species(GOLD) == ["Bulbasaur"]);
    assert!(w.session(LYRA).is_none() && w.session(GOLD).is_none());
}

/// `aTradeBothSavedIsOnlyMarkedSettledWhenTheTwoMeetAgain`.
#[test]
fn a_trade_both_saved_is_only_marked_settled_when_they_meet_again() {
    let mut w = World::confirmed_pair(|w| {
        w.players[GOLD].drops = Box::new(|m| *m == TradeMessage::Committed {})
    });
    w.fire(LYRA);
    assert!(
        w.players[LYRA].save.unsettled_trade.is_some()
            && w.players[GOLD].save.unsettled_trade.is_none()
    );
    w.run(GOLD, |c, _| c.finish_trade());
    w.run(LYRA, |c, _| c.finish_trade());
    w.run(GOLD, |c, _| c.close());
    w.run(LYRA, |c, _| c.close());
    w.players[GOLD].drops = Box::new(|_| false);
    w.open(GOLD);
    w.open(LYRA);
    assert!(
        w.players[LYRA].save.unsettled_trade.is_none() && w.players[LYRA].center.notice.is_none()
    );
    assert_eq!(
        (w.species(LYRA), w.species(GOLD)),
        (vec!["Bulbasaur".to_string()], vec!["Gyarados".to_string()])
    );
}

/// `aHiddenPanelKeepsTheTradeAndReportsWhatTheOtherTrainerDoes`.
#[test]
fn a_hidden_panel_keeps_the_trade_and_reports_the_other_trainer() {
    let mut w = World::pair();
    w.run(LYRA, |c, _| c.set_hidden(true));
    w.request(GOLD);
    assert!(w.players[LYRA].center.is_open && w.phase(LYRA) == Some(Phase::Incoming));
    assert!(w.players[LYRA].center.needs_screen() && w.players[LYRA].notices.len() == 1);
    w.open(LYRA);
    assert!(!w.players[LYRA].center.is_hidden);
    w.run(LYRA, |c, cx| c.accept(cx));
    w.run(GOLD, |c, _| c.set_hidden(true));
    assert_eq!(w.offer(LYRA), None);
    assert!(
        w.session(GOLD).is_some_and(|s| s.their_offer.is_some())
            && w.players[GOLD].notices.len() == 1
    );
    w.run(GOLD, |c, _| c.set_hidden(false));
    assert_eq!(w.offer(GOLD), None);
    w.run(GOLD, |c, cx| c.confirm(cx));
    w.run(GOLD, |c, _| c.set_hidden(true));
    w.run(LYRA, |c, cx| c.confirm(cx));
    assert!(w.players[GOLD].center.completed.is_some());
    assert_eq!(
        (w.players[GOLD].notices.len(), w.players[LYRA].notices.len()),
        (2, 1)
    );
}

/// `anUnansweredRequestIsWithdrawnAndAnIdleHiddenScreenStops`.
#[test]
fn an_unanswered_request_is_withdrawn_and_an_idle_hidden_screen_stops() {
    let mut w = World::pair();
    w.request(GOLD);
    assert_eq!(w.players[GOLD].wait, Some(ANSWER));
    w.fire(GOLD);
    assert_eq!(
        (w.phase(GOLD), w.phase(LYRA)),
        (
            Some(Phase::Ended(Ending::TimedOut)),
            Some(Phase::Ended(Ending::PeerCancelled))
        )
    );
    w.run(GOLD, |c, _| c.dismiss_ending());
    w.run(LYRA, |c, _| c.dismiss_ending());
    w.run(LYRA, |c, _| c.set_hidden(true));
    assert_eq!(w.players[LYRA].wait, Some(HIDDEN_IDLE));
    w.fire(LYRA);
    assert!(!w.players[LYRA].center.is_open && w.players[GOLD].center.nearby.is_empty());
}

/// `aHiddenDisconnectNotifiesAndStopsAdvertisingAfterTheIdleWait`.
#[test]
fn a_hidden_disconnect_notifies_and_stops_after_the_idle_wait() {
    let mut w = World::pair();
    w.request(GOLD);
    w.run(LYRA, |c, cx| c.accept(cx));
    w.run(LYRA, |c, _| c.set_hidden(true));
    w.carry(GOLD, Effect::Disconnect);
    w.pump();
    assert_eq!(w.phase(LYRA), Some(Phase::Ended(Ending::Disconnected)));
    assert_eq!(w.players[LYRA].notices.len(), 1);
    w.fire(LYRA);
    assert!(!w.players[LYRA].center.is_open && w.players[GOLD].center.nearby.is_empty());
}

/// `aPendingRecoveryPreventsStartingOrReceivingNewTrades`.
#[test]
fn a_pending_recovery_prevents_new_trades() {
    let mut w = World::pair();
    let lead = w.lead(GOLD);
    let (catalog, data) = (Catalog::load(), Data::load());
    rules::trade(
        &mut w.players[GOLD].save,
        &lead,
        &samples()[5],
        Some(("OLD", "PEER")),
        &catalog,
        &data,
    )
    .expect("trades");
    w.request(GOLD);
    assert!(w.session(GOLD).is_none() && w.session(LYRA).is_none());
    w.request(LYRA);
    assert_eq!(
        (w.phase(GOLD), w.phase(LYRA)),
        (
            None,
            Some(Phase::Ended(Ending::Unavailable(RequestFailure::Busy)))
        )
    );
    w.run(LYRA, |c, _| c.dismiss_ending());
    rules::settle(&mut w.players[GOLD].save, "OLD");
    w.request(GOLD);
    assert_eq!(w.phase(LYRA), Some(Phase::Incoming));
}

/// `closingTheScreenEndsTheOtherSidesSession` and `withoutATrainerCardTheScreenStaysClosed`.
#[test]
fn closing_ends_the_other_side_and_no_card_stays_closed() {
    let mut w = World::pair();
    w.request(GOLD);
    w.run(LYRA, |c, cx| c.accept(cx));
    w.run(GOLD, |c, _| c.close());
    assert!(!w.players[GOLD].center.is_open && w.session(GOLD).is_none());
    assert_eq!(w.phase(LYRA), Some(Phase::Ended(Ending::PeerCancelled)));
    assert!(w.players[LYRA].center.nearby.is_empty());

    w.players[GOLD].save.trainer = None;
    w.open(GOLD);
    assert!(!w.players[GOLD].center.is_open && w.players[GOLD].started.is_none());
}

/// `invitationCooldownAppliesAcrossPeersAndExpires`.
#[test]
fn invitation_cooldown_applies_across_peers_and_expires() {
    let mut limit = Invitations::default();
    assert!(limit.admit("A", 100));
    assert!(!limit.admit("B", 104));
    assert!(limit.admit("B", 105));
    assert!(!limit.admit("A", 129));
    assert!(limit.admit("A", 130));
}

/// `backgroundTradeOpensForDecisionAndRejectsRepeat`: a listening app hears a request outside the lobby once,
/// a repeat inside 30 s is told to retry later, and a declined request leaves nothing behind.
#[test]
fn a_background_request_opens_for_a_decision_and_a_repeat_waits() {
    let mut w = World::pair();
    w.run(LYRA, |c, _| c.close());
    w.run(LYRA, |c, cx| c.listen(cx));
    assert!(!w.players[LYRA].center.is_open && !w.players[LYRA].browsing);
    assert!(w.players[LYRA].started.is_some());
    w.request(GOLD);
    assert_eq!(w.phase(LYRA), Some(Phase::Incoming));
    assert_eq!(w.players[LYRA].notices, ["Gold가 교환을 신청했어요."]);
    assert_eq!(w.players[LYRA].wait, Some(ANSWER));
    w.open(LYRA);
    assert!(w.players[LYRA].center.is_open && w.players[LYRA].browsing);
    assert_eq!(w.phase(LYRA), Some(Phase::Incoming));
    w.run(LYRA, |c, _| c.decline());
    assert!(w.session(LYRA).is_none());
    assert_eq!(w.phase(GOLD), Some(Phase::Ended(Ending::Declined)));
    w.run(LYRA, |c, _| c.close());
    assert!(w.players[LYRA].started.is_some() && !w.players[LYRA].browsing);
    w.run(GOLD, |c, _| c.dismiss_ending());
    w.now += 10;
    w.request(GOLD);
    assert_eq!(
        w.phase(GOLD),
        Some(Phase::Ended(Ending::Unavailable(
            RequestFailure::RetryLater
        )))
    );
    assert!(w.session(LYRA).is_none() && w.players[LYRA].notices.len() == 1);
    w.run(GOLD, |c, _| c.dismiss_ending());
    w.now += 30;
    w.request(GOLD);
    assert_eq!(w.phase(LYRA), Some(Phase::Incoming));
    assert_eq!(w.players[LYRA].notices.len(), 2);
    assert!(w.players[LYRA].save.blocked_traders.is_empty());
}

/// `unansweredBackgroundTradeExpiresEvenIfSenderStaysSilent`, and what happens to a request afterwards is not
/// announced.
#[test]
fn an_unanswered_background_request_lapses() {
    let mut w = World::pair();
    w.run(LYRA, |c, _| c.close());
    w.run(LYRA, |c, cx| c.listen(cx));
    w.request(GOLD);
    w.players[GOLD].drops = Box::new(|_| true);
    w.fire(LYRA);
    assert!(w.session(LYRA).is_none());
    assert_eq!(
        w.players[LYRA].center.notice.as_deref(),
        Some("신청 시간이 지났어요.")
    );
    assert_eq!(w.phase(GOLD), Some(Phase::Ended(Ending::PeerCancelled)));
    assert_eq!(w.players[LYRA].notices.len(), 1);
}

/// `manualBlockSurvivesReloadAndCanBeRemovedOffline` and `manualBlockNeverEvictsAnExistingCard`.
#[test]
fn a_manual_block_refuses_the_request_keeps_the_name_and_lifts_offline() {
    let mut w = World::pair();
    let gold = w.card(GOLD);
    w.request(GOLD);
    let mut done = false;
    w.run(LYRA, |c, cx| done = c.set_blocked(cx, &gold.id, true));
    assert!(done && w.session(LYRA).is_none());
    assert_eq!(
        w.phase(GOLD),
        Some(Phase::Ended(Ending::Unavailable(
            RequestFailure::Unavailable
        )))
    );
    let save = &w.players[LYRA].save;
    assert_eq!(
        save.blocked_trainer_names.get(&gold.id).map(String::as_str),
        Some("Gold")
    );
    // Gone from the list, the card is still named and can be lifted.
    w.run(GOLD, |c, _| c.close());
    assert!(w.players[LYRA].center.nearby.is_empty());
    w.run(LYRA, |c, cx| done = c.set_blocked(cx, &gold.id, false));
    let save = &w.players[LYRA].save;
    assert!(done && save.blocked_traders.is_empty() && save.blocked_trainer_names.is_empty());
    // A full list never drops a card to make room.
    for i in 0..rules::BLOCKED_LIMIT {
        rules::block_trader(&mut w.players[LYRA].save, &format!("P{i}"), None);
    }
    w.run(LYRA, |c, cx| done = c.set_blocked(cx, &gold.id, true));
    assert!(!done && w.players[LYRA].save.blocked_traders[0] == "P0");
}

/// `pendingTradeAndBattleExcludeEachOtherForBothDirections` (the battle side as `other_busy`), and a locked PC.
#[test]
fn a_busy_other_service_refuses_both_directions() {
    let mut w = World::pair();
    w.players[GOLD].other_busy = true;
    w.request(GOLD);
    assert!(w.session(GOLD).is_none() && w.session(LYRA).is_none());
    assert_eq!(
        w.players[GOLD].center.notice.as_deref(),
        Some("진행 중인 통신을 먼저 마쳐 주세요.")
    );
    w.request(LYRA);
    assert_eq!(
        w.phase(LYRA),
        Some(Phase::Ended(Ending::Unavailable(RequestFailure::Busy)))
    );
    w.run(LYRA, |c, _| c.dismiss_ending());
    w.players[GOLD].other_busy = false;
    w.request(LYRA);
    assert_eq!(w.phase(GOLD), Some(Phase::Incoming));
    // A second request on the live line does not replace the session.
    let lyra = w.card(LYRA);
    w.run(GOLD, |c, cx| {
        c.receive(
            cx,
            TradeMessage::Request {
                trainer: lyra,
                session: "OTHER".into(),
                previews_focus: None,
                accepts_volt_tackle: None,
                accepts_johto: None,
                detailed_replies: Some(true),
            },
        )
    });
    assert_eq!(w.session(GOLD).map(|s| s.phase), Some(Phase::Incoming));
    assert_ne!(w.session(GOLD).map(|s| s.id.as_str()), Some("OTHER"));
}

/// A request that disappears from the list is not sent to whoever is there now.
#[test]
fn a_trainer_who_left_the_list_cannot_be_asked() {
    let mut w = World::pair();
    let lyra = w.card(LYRA);
    w.run(GOLD, |c, cx| c.peers_changed(cx, Vec::new()));
    w.run(GOLD, |c, cx| c.request(cx, &lyra));
    assert!(w.session(GOLD).is_none());
    assert_eq!(
        w.players[GOLD].center.notice.as_deref(),
        Some("상대가 목록에서 사라졌어요.")
    );
}

/// `NearbyPreferences`: with trade requests off or the card hidden a request ends as unavailable for the asker,
/// and turning them off while one waits for an answer ends it the same way (`refreshAdvertising`).
#[test]
fn nearby_settings_refuse_trade_requests() {
    let mut w = World::pair();
    let unavailable = Some(Phase::Ended(Ending::Unavailable(
        RequestFailure::Unavailable,
    )));
    for (hidden, off) in [(false, true), (true, false)] {
        let display = &mut w.players[GOLD].save.display;
        (display.nearby_hidden, display.trade_requests_off) = (hidden, off);
        w.request(LYRA);
        assert!(w.session(GOLD).is_none(), "hidden {hidden}");
        assert_eq!(w.phase(LYRA), unavailable, "hidden {hidden}");
        w.run(LYRA, |c, _| c.dismiss_ending());
    }
    w.players[GOLD].save.display.nearby_hidden = false;
    w.request(LYRA);
    assert_eq!(w.phase(GOLD), Some(Phase::Incoming));
    w.players[GOLD].save.display.trade_requests_off = true;
    w.run(GOLD, |c, cx| c.refresh(cx));
    assert!(w.session(GOLD).is_none());
    assert_eq!(w.phase(LYRA), unavailable);
}
