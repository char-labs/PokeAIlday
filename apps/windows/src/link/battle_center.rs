//! macOS `LinkBattleCenter`: who is around and on which app version, the request and answer, the session, the saved
//! result, and settling a result only one side saved. No I/O: each step leaves `Effect`s the app carries out.
//!
//! The battle belongs to the battle screens, not to the panel: hiding the panel keeps the link and the session
//! (`set_hidden`). Leaving them ends the session; a listening app (macOS 0.4.2) keeps taking requests.

use std::collections::HashSet;
use std::net::SocketAddr;
use std::time::Duration;

use super::battle::{self as rules, Ending, Phase, Session};
use super::center::{ANSWER, HIDDEN_IDLE, Invitations, Status, change_block};
use super::mdns::Peer;
use super::message::{BattleMessage, Decline, Rule, Size, Trainer};
use super::pokemon::GamePokemon;
use crate::battle::Step;
use crate::battle::data::Data;
use crate::battle::encounter::id_from_seed;
use crate::battle::link::Action;
use crate::l10n::Language;
use crate::save::GameSave;

/// A question about an unconfirmed result, before giving up on the answer.
pub const RECONCILE_ANSWER: Duration = Duration::from_secs(10);
/// How long the trainer with the larger ID lets the other ask first about the same battle.
pub const RECONCILE_WAIT: Duration = Duration::from_secs(2);

/// The two waits, apart so hiding or showing the panel cannot drop the question's.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Slot {
    Main,
    Question,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Effect {
    /// Take connections and advertise as this card (with the app version).
    Start(Trainer),
    Stop,
    /// Look for trainers (an open, shown lobby) or stop looking.
    Browse(bool),
    Connect(SocketAddr),
    Disconnect,
    Send(BattleMessage),
    /// `sendFinal`: the line goes out and the connection is let go.
    SendFinal(BattleMessage),
    Wait(Slot, Option<Duration>),
    /// A toast while the panel is hidden.
    Attention(Trainer, String),
    /// The save changed: write it now.
    Save,
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum Main {
    Answer,
    Idle,
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum Question {
    /// Let the other trainer ask first, then ask about this battle.
    Wait,
    /// The answer to the question about this battle.
    Answer(String),
}

/// What a step needs from the app.
pub struct Cx<'a> {
    pub save: &'a mut GameSave,
    pub data: &'a Data,
    pub language: Language,
    pub now: i64,
    /// This app's battle version, compared with the other side's advertised one.
    pub version: &'a str,
    /// The other nearby service has a session, or this PC is locked (`otherBusy`).
    pub other_busy: bool,
    pub invitations: &'a mut Invitations,
}

impl Cx<'_> {
    fn me(&self) -> Option<Trainer> {
        let t = self.save.trainer.as_ref()?;
        serde_json::from_value(
            serde_json::json!({"id": t.id, "name": t.name, "appearance": t.appearance}),
        )
        .ok()
    }
}

fn battle_cx(d: &Data, lang: Language) -> crate::battle::Cx<'_> {
    crate::battle::Cx {
        d,
        lang,
        link: true,
        mirrored: false,
        foe: None,
    }
}

#[derive(Default)]
pub struct Center {
    pub is_open: bool,
    pub is_hidden: bool,
    pub status: Option<Status>,
    /// Everyone advertising nearby, including trainers this player has blocked.
    pub nearby: Vec<Peer>,
    pub session: Option<Session>,
    /// The result just saved is this save's first nearby battle record.
    pub saved_first_record: bool,
    /// BP the saved result paid here.
    pub saved_battle_points: i64,
    /// Shown once on the list.
    pub notice: Option<String>,
    /// Steps not yet taken by the battle screen: the opening, then each resolution.
    steps: Vec<Step>,
    main: Option<Main>,
    question: Option<Question>,
    asking: Option<String>,
    asked: HashSet<String>,
    waited: HashSet<String>,
    saved_here: Option<String>,
    confirmed: Option<String>,
    /// The app keeps the listener beyond the lobby (macOS `admit != nil`).
    listening: bool,
    seed: u64,
    effects: Vec<Effect>,
}

impl Center {
    pub fn new(seed: u64) -> Self {
        Center {
            seed,
            ..Default::default()
        }
    }

    pub fn take_effects(&mut self) -> Vec<Effect> {
        std::mem::take(&mut self.effects)
    }

    /// The battle screen takes the steps it has not played yet.
    pub fn take_steps(&mut self) -> Vec<Step> {
        std::mem::take(&mut self.steps)
    }

    fn draw(&mut self) -> u64 {
        self.seed = self.seed.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.seed;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn send(&mut self, lines: Vec<BattleMessage>) {
        self.effects.extend(lines.into_iter().map(Effect::Send));
    }

    fn set_main(&mut self, wait: Option<Main>) {
        let d = wait.as_ref().map(|w| match w {
            Main::Answer => ANSWER,
            Main::Idle => HIDDEN_IDLE,
        });
        self.main = wait;
        self.effects.push(Effect::Wait(Slot::Main, d));
    }

    fn set_question(&mut self, wait: Option<Question>) {
        let d = wait.as_ref().map(|w| match w {
            Question::Wait => RECONCILE_WAIT,
            Question::Answer(_) => RECONCILE_ANSWER,
        });
        self.question = wait;
        self.effects.push(Effect::Wait(Slot::Question, d));
    }

    /// Whether `peer` runs this same app version and build.
    pub fn version_matches(&self, peer: &Peer, cx: &Cx) -> bool {
        peer.version.as_deref() == Some(cx.version)
    }

    /// Nearby trainers who are not blocked.
    pub fn peers(&self, save: &GameSave) -> Vec<Peer> {
        self.nearby
            .iter()
            .filter(|p| !super::rules::is_blocked(save, &p.trainer.id))
            .cloned()
            .collect()
    }

    /// A session or a result waits on the battle screens.
    pub fn needs_screen(&self) -> bool {
        self.session.is_some()
    }

    fn has_live_session(&self) -> bool {
        !matches!(
            self.session.as_ref().map(|s| s.phase),
            None | Some(Phase::Ended(_)) | Some(Phase::Finished(Some(_)))
        )
    }

    /// `blocksNewRequest`: any session but a declined request.
    pub fn blocks_new_request(&self) -> bool {
        !matches!(
            self.session.as_ref().map(|s| s.phase),
            None | Some(Phase::Ended(Ending::Declined))
        )
    }

    /// `listenForInvitations`: keep the card advertised and take requests outside the lobby.
    pub fn listen(&mut self, cx: &mut Cx) {
        let (reopen, hidden) = (self.is_open, self.is_hidden);
        self.listening = false;
        self.close(cx);
        self.listening = true;
        let Some(me) = cx.me() else { return };
        self.is_hidden = hidden || !reopen;
        self.is_open = reopen;
        self.effects.push(Effect::Browse(!self.is_hidden));
        self.start(me);
    }

    /// Opens the lobby: looks for trainers. Does nothing without a Trainer Card.
    pub fn open(&mut self, cx: &mut Cx) {
        let Some(me) = cx.me() else { return };
        if self.is_open {
            return self.set_hidden(cx, false);
        }
        self.is_open = true;
        self.is_hidden = false;
        if !self.listening {
            self.start(me);
        }
        self.effects.push(Effect::Browse(true));
    }

    fn start(&mut self, me: Trainer) {
        self.status = Some(Status::Searching);
        self.effects.push(Effect::Start(me));
    }

    /// `setBlocked`, as on the trade list: the same block list, and a blocked incoming request is refused.
    pub fn set_blocked(&mut self, cx: &mut Cx, id: &str, blocked: bool) -> bool {
        let incoming = self
            .session
            .as_ref()
            .filter(|s| s.phase == Phase::Incoming && s.peer.id.eq_ignore_ascii_case(id));
        if self.session.is_some() && incoming.is_none() {
            return false;
        }
        let name = incoming.map(|s| s.peer.name.clone()).or_else(|| {
            self.nearby
                .iter()
                .find(|p| p.trainer.id.eq_ignore_ascii_case(id))
                .map(|p| p.trainer.name.clone())
        });
        if !change_block(cx.save, id, name.as_deref(), blocked) {
            return false;
        }
        self.effects.push(Effect::Save);
        if blocked {
            self.answer(cx, false);
        }
        true
    }

    /// The network could not advertise or browse.
    pub fn unavailable(&mut self) {
        self.status = Some(Status::Unavailable);
    }

    /// The player left the battle screens. Leaving a running battle forfeits it; an earlier step is cancelled.
    pub fn close(&mut self, cx: &mut Cx) {
        if self
            .session
            .as_ref()
            .is_some_and(|s| s.phase == Phase::Battling)
        {
            self.forfeit(cx);
        }
        self.set_main(None);
        self.set_question(None);
        if let Some(lines) = self.session.as_mut().map(Session::cancel) {
            self.send(lines);
        }
        if self.listening {
            self.effects.push(Effect::Disconnect);
            self.effects.push(Effect::Browse(false));
        } else {
            self.effects.push(Effect::Stop);
        }
        let (seed, effects, listening) =
            (self.seed, std::mem::take(&mut self.effects), self.listening);
        *self = Center {
            seed,
            effects,
            listening,
            is_hidden: listening,
            status: if listening { self.status } else { None },
            ..Default::default()
        };
    }

    /// Hidden, the battle goes on; without a session the lobby closes after `HIDDEN_IDLE`.
    pub fn set_hidden(&mut self, cx: &mut Cx, hidden: bool) {
        if !self.is_open || self.is_hidden == hidden {
            return;
        }
        self.is_hidden = hidden;
        if self.listening {
            self.effects.push(Effect::Browse(!hidden));
            if hidden {
                self.nearby.clear();
            }
        }
        if !self.has_live_session() {
            self.set_main(hidden.then_some(Main::Idle));
        }
        if !hidden {
            self.ask_about_unconfirmed(cx);
        }
    }

    pub fn peers_changed(&mut self, cx: &mut Cx, nearby: Vec<Peer>) {
        if !self.is_open || self.is_hidden {
            return;
        }
        let me = cx.me().map(|m| m.id);
        self.nearby = nearby
            .into_iter()
            .filter(|p| Some(&p.trainer.id) != me.as_ref())
            .collect();
        self.nearby.sort_by(|a, b| {
            (&a.trainer.name, &a.trainer.id).cmp(&(&b.trainer.name, &b.trainer.id))
        });
        self.ask_about_unconfirmed(cx);
    }

    pub fn request(&mut self, cx: &mut Cx, peer: &Trainer, rule: Rule, size: Size) {
        let Some(me) = cx.me() else { return };
        if cx.other_busy {
            self.notice = Some(cx.language.s("진행 중인 통신을 먼저 마쳐 주세요."));
            return;
        }
        let Some(found) = self
            .nearby
            .iter()
            .find(|p| p.trainer.id == peer.id && !super::rules::is_blocked(cx.save, &p.trainer.id))
            .cloned()
        else {
            self.notice = Some(cx.language.s("상대가 목록에서 사라졌어요."));
            return;
        };
        if !self.is_open
            || self.session.is_some()
            || rules::blocker(cx.save).is_some()
            || super::rules::is_blocked(cx.save, &peer.id)
            || !self.version_matches(&found, cx)
            || !size.allows_party(cx.save.party.len())
            || peer.id == me.id
        {
            return;
        }
        // Drop whatever connection is held: the request must go to this peer.
        self.asking = None;
        self.effects.push(Effect::Disconnect);
        self.notice = None;
        let seed = self.draw();
        let half = self.draw();
        let session = Session::requesting(
            peer.clone(),
            me,
            rule,
            size,
            cx.version,
            id_from_seed(seed),
            half,
        );
        let line = session.request_message();
        self.session = Some(session);
        self.effects.push(Effect::Connect(found.addr));
        self.send(line.into_iter().collect());
        self.set_main(Some(Main::Answer));
    }

    /// `refreshAdvertising`'s request half: a request still unanswered ends as unavailable once the card is
    /// hidden or battle requests are turned off.
    pub fn refresh(&mut self, cx: &mut Cx) {
        if !cx.save.display.takes_battle_requests() {
            self.answer(cx, false);
        }
    }

    /// Answers an incoming request. A save that cannot battle now, or a party too small, says no for the player.
    pub fn answer(&mut self, cx: &mut Cx, accept: bool) {
        let Some(current) = self.session.as_ref().filter(|s| s.phase == Phase::Incoming) else {
            return;
        };
        let before = self.snapshot();
        let (peer, size) = (current.peer.clone(), current.size);
        self.set_main(None);
        let reason = if super::rules::is_blocked(cx.save, &peer.id)
            || !cx.save.display.takes_battle_requests()
        {
            Some(Decline::Unavailable)
        } else if !accept {
            Some(Decline::Refused)
        } else if rules::blocker(cx.save).is_some() {
            Some(Decline::Busy)
        } else if !size.allows_party(cx.save.party.len()) {
            Some(Decline::NotEnoughPokemon)
        } else {
            None
        };
        if let Some(reason) = reason {
            // Saying no goes straight back to the list; the line closes once the answer is out.
            self.session = None;
            self.effects
                .push(Effect::SendFinal(BattleMessage::Decline { reason }));
            if reason == Decline::NotEnoughPokemon {
                self.notice = Some(Self::cannot_take(&peer, size, cx.language));
            }
            if self.is_hidden {
                self.idle();
            }
            return;
        }
        if let Some(me) = cx.me() {
            let half = self.draw();
            let lines = self
                .session
                .as_mut()
                .map(|s| s.accept(me, half))
                .unwrap_or_default();
            self.send(lines);
        }
        self.settle(cx, before);
    }

    fn cannot_take(peer: &Trainer, size: Size, l: Language) -> String {
        format!(
            "{}\n{}",
            l.t("{name}의 신청을 받을 수 없었어요.", &[("name", &peer.name)]),
            rules::party_needed(size, l)
        )
    }

    /// The chosen entries, in order (the entry screen calls this).
    pub fn enter(&mut self, cx: &mut Cx, entries: Vec<GamePokemon>) {
        let bcx = battle_cx(cx.data, cx.language);
        self.step(cx, |s| s.enter(&bcx, entries));
    }

    pub fn choose(&mut self, cx: &mut Cx, action: Action) {
        let bcx = battle_cx(cx.data, cx.language);
        self.step(cx, |s| s.choose(&bcx, action));
    }

    pub fn forfeit(&mut self, cx: &mut Cx) {
        self.step(cx, Session::forfeit);
    }

    /// Withdraws a request or leaves before the battle starts.
    pub fn cancel(&mut self, cx: &mut Cx) {
        self.set_main(None);
        self.step(cx, Session::cancel);
    }

    /// Back to the list after an ended session or a shown result.
    pub fn dismiss_ending(&mut self, cx: &mut Cx) {
        if !matches!(
            self.session.as_ref().map(|s| s.phase),
            Some(Phase::Ended(_) | Phase::Finished(Some(_)))
        ) {
            return;
        }
        self.effects.push(Effect::Disconnect);
        self.session = None;
        self.steps.clear();
        self.saved_first_record = false;
        self.saved_battle_points = 0;
        if self.is_hidden {
            self.idle();
        }
        self.ask_about_unconfirmed(cx);
    }

    /// `setIdleTimer`: only an open lobby closes by itself.
    fn idle(&mut self) {
        if self.is_open {
            self.set_main(Some(Main::Idle));
        }
    }

    /// A wait ended.
    pub fn fire(&mut self, cx: &mut Cx, slot: Slot) {
        match slot {
            Slot::Main => match self.main.take() {
                Some(Main::Answer) => match self.session.as_ref().map(|s| s.phase) {
                    Some(Phase::Requesting) => {
                        let before = self.snapshot();
                        if let Some(s) = self.session.as_mut() {
                            s.time_out();
                        }
                        self.effects
                            .push(Effect::SendFinal(BattleMessage::Cancel {}));
                        self.settle(cx, before);
                    }
                    // A request nobody answered lapses (listening only).
                    Some(Phase::Incoming) => {
                        self.session = None;
                        self.effects
                            .push(Effect::SendFinal(BattleMessage::Cancel {}));
                        self.notice = Some(cx.language.s("신청 시간이 지났어요."));
                        if self.is_hidden {
                            self.idle();
                        }
                    }
                    _ => {}
                },
                Some(Main::Idle) => self.close(cx),
                None => {}
            },
            Slot::Question => match self.question.take() {
                Some(Question::Wait) => self.ask_about_unconfirmed(cx),
                Some(Question::Answer(id)) if self.asking.as_deref() == Some(id.as_str()) => {
                    self.asking = None;
                    self.effects.push(Effect::Disconnect);
                    self.ask_about_unconfirmed(cx);
                }
                _ => {}
            },
        }
    }

    // MARK: Messages

    fn step(&mut self, cx: &mut Cx, change: impl FnOnce(&mut Session) -> Vec<BattleMessage>) {
        let before = self.snapshot();
        let Some(session) = self.session.as_mut() else {
            return;
        };
        let lines = change(session);
        self.send(lines);
        self.settle(cx, before);
    }

    pub fn receive(&mut self, cx: &mut Cx, message: BattleMessage) {
        match &message {
            BattleMessage::BattleOutcome {
                battle,
                recorded: None,
            } => {
                // Asked from the list, outside any session: answer from the save and let them hang up.
                if let Some(answer) = rules::answer(&message, cx.save) {
                    self.send(vec![answer]);
                }
                // They only ask about a battle they saved; if it waits here too, both sides have it.
                if cx
                    .save
                    .unconfirmed_link_battles
                    .iter()
                    .any(|e| e.id.eq_ignore_ascii_case(battle))
                {
                    rules::confirm(cx.save, battle);
                    self.effects.push(Effect::Save);
                }
            }
            BattleMessage::BattleOutcome {
                battle,
                recorded: Some(recorded),
            } => {
                // Only the asked trainer's answer: the question went out on a connection opened to them alone.
                if self.asking.as_deref() != Some(battle.as_str()) {
                    return;
                }
                self.asking = None;
                self.set_question(None);
                self.effects.push(Effect::Disconnect);
                if *recorded {
                    rules::confirm(cx.save, battle);
                } else if cx
                    .save
                    .unconfirmed_link_battles
                    .iter()
                    .any(|e| e.id.eq_ignore_ascii_case(battle))
                {
                    rules::retract(cx.save, battle);
                    self.notice = Some(
                        cx.language
                            .s("지난 대전이 상대에게 기록되지 않아 전적에서 뺐어요."),
                    );
                }
                self.effects.push(Effect::Save);
                self.ask_about_unconfirmed(cx);
            }
            BattleMessage::Request { trainer, .. } => {
                let decline = |center: &mut Center, reason| {
                    center
                        .effects
                        .push(Effect::SendFinal(BattleMessage::Decline { reason }))
                };
                // A second request on a live line cannot replace its session.
                if self.blocks_new_request() {
                    if matches!(
                        self.session.as_ref().map(|s| s.phase),
                        Some(Phase::Ended(_) | Phase::Finished(Some(_)))
                    ) {
                        decline(self, Decline::Busy);
                    }
                    return;
                }
                self.session = None;
                if super::rules::is_blocked(cx.save, &trainer.id)
                    || !cx.save.display.takes_battle_requests()
                {
                    return decline(self, Decline::Unavailable);
                }
                let mine = cx
                    .save
                    .trainer
                    .as_ref()
                    .is_some_and(|t| t.id.eq_ignore_ascii_case(&trainer.id));
                let incoming = (!cx.other_busy && !mine)
                    .then(|| Session::incoming(&message, cx.version))
                    .flatten();
                let Some(mut incoming) = incoming else {
                    return decline(self, Decline::Busy);
                };
                self.asking = None;
                self.set_main(None);
                if rules::blocker(cx.save).is_some() {
                    return decline(self, Decline::Busy);
                }
                // Another version: accepting only tells the asking app so; both end without asking the player.
                if !incoming.peer_version_matches()
                    && let Some(me) = cx.me()
                {
                    let half = self.draw();
                    if let Some(line) = incoming.accept(me, half).into_iter().next() {
                        self.effects.push(Effect::SendFinal(line));
                    }
                    return;
                }
                if !incoming.size.allows_party(cx.save.party.len()) {
                    decline(self, Decline::NotEnoughPokemon);
                    let notice = Self::cannot_take(trainer, incoming.size, cx.language);
                    if self.is_hidden && !self.listening {
                        self.effects
                            .push(Effect::Attention(trainer.clone(), notice.clone()));
                    }
                    self.notice = Some(notice);
                    return;
                }
                if self.listening && !cx.invitations.admit(&trainer.id, cx.now) {
                    return decline(self, Decline::RetryLater);
                }
                let before = self.snapshot();
                self.notice = None;
                self.session = Some(incoming);
                // Outside the lobby nobody may be looking: the request lapses after the answer wait.
                if self.listening {
                    self.set_main(Some(Main::Answer));
                }
                self.settle(cx, before);
            }
            _ => {
                let bcx = battle_cx(cx.data, cx.language);
                self.step(cx, |s| s.receive(&bcx, message));
            }
        }
    }

    pub fn disconnected(&mut self, cx: &mut Cx) {
        self.asking = None;
        self.step(cx, |s| {
            s.disconnected();
            Vec::new()
        });
    }

    fn snapshot(&self) -> Option<Before> {
        self.session.as_ref().map(|s| Before {
            phase: s.phase,
            resolutions: s.resolutions,
            started: s.engine.is_some(),
            step: s.engine.as_ref().map_or(0, |e| e.step),
            turn: s.engine.as_ref().map_or(0, |e| e.turn),
            awaiting: s.engine.as_ref().map(|e| e.awaiting()).unwrap_or_default(),
        })
    }

    /// After any change to the session: stop the answer wait, hand new steps to the screen, save the result,
    /// confirm it once both sides saved, block a trainer whose party was refused, and tell a hidden panel.
    fn settle(&mut self, cx: &mut Cx, before: Option<Before>) {
        let Some(phase) = self.session.as_ref().map(|s| s.phase) else {
            return;
        };
        let before_phase = before.as_ref().map(|b| b.phase);
        if Some(phase) != before_phase && !matches!(phase, Phase::Requesting | Phase::Incoming) {
            self.set_main(None);
        }
        let Some(current) = self.session.as_ref() else {
            return;
        };
        if current.engine.is_some() && !before.as_ref().is_some_and(|b| b.started) {
            self.steps = current
                .engine
                .as_ref()
                .map(|e| e.start_steps.clone())
                .unwrap_or_default();
        } else if before
            .as_ref()
            .is_some_and(|b| b.resolutions != current.resolutions)
        {
            self.steps.extend(current.last_steps.iter().cloned());
        }
        let peer = current.peer.clone();
        if let Some((id, peer, outcome, points)) = current.result_to_save() {
            let recorded_before = Self::record_count(cx.save);
            let points_before = cx.save.battle_points;
            if rules::record(cx.save, &id, &peer, outcome, cx.now, points) {
                self.effects.push(Effect::Save);
                self.saved_here = Some(id);
                self.saved_first_record = recorded_before == 0 && Self::record_count(cx.save) > 0;
                self.saved_battle_points =
                    i64::from(cx.save.battle_points) - i64::from(points_before);
            }
            let lines = self
                .session
                .as_mut()
                .map(|s| s.saved(true))
                .unwrap_or_default();
            self.send(lines);
        }
        let current = self
            .session
            .as_ref()
            .map(|s| (s.peer_recorded.clone(), s.phase));
        if let Some((Some(id), _)) = &current
            && self.saved_here.as_ref() == Some(id)
            && self.confirmed.as_ref() != Some(id)
        {
            rules::confirm(cx.save, id);
            self.confirmed = Some(id.clone());
            self.effects.push(Effect::Save);
        }
        if phase == Phase::Ended(Ending::RefusedParty) && before_phase != Some(phase) {
            super::rules::block_trader(cx.save, &peer.id, Some(&peer.name));
            self.effects.push(Effect::Save);
        }
        // A request always announces itself to a listening app; what happens to it afterwards does not.
        if (self.is_hidden || (self.listening && phase == Phase::Incoming))
            && (before_phase != Some(Phase::Incoming) || !self.listening)
            && Some(phase) != before_phase
            && let Some(text) = self.attention(cx, before_phase)
        {
            self.effects.push(Effect::Attention(peer.clone(), text));
        }
        if self.is_hidden {
            if let Some(text) = self.turn_attention(cx, before.as_ref()) {
                self.effects.push(Effect::Attention(peer, text));
            }
            // With nothing left to play, a hidden panel stops announcing in time.
            if !self.has_live_session() && Some(phase) != before_phase {
                if matches!(phase, Phase::Ended(_)) && before_phase == Some(Phase::Incoming) {
                    self.dismiss_ending(cx);
                } else {
                    self.idle();
                }
            }
        }
    }

    fn attention(&self, cx: &Cx, before: Option<Phase>) -> Option<String> {
        let s = self.session.as_ref()?;
        let l = cx.language;
        let v = [("name", s.peer.name.as_str())];
        Some(match s.phase {
            Phase::Incoming => l.t("{name|이/가} 대전을 신청했어요.", &v),
            Phase::ChoosingEntries if before == Some(Phase::Requesting) => {
                l.t("{name|이/가} 대전을 수락했어요.", &v)
            }
            Phase::Finished(Some(outcome)) => {
                let me = cx.save.trainer.as_ref().map_or("", |t| t.name.as_str());
                rules::result_text(outcome, &s.peer.name, me, l)
            }
            Phase::Ended(Ending::Disconnected) if s.engine.is_some() => {
                l.s("연결이 끊어져 대전을 기록하지 않았어요.")
            }
            Phase::Ended(ending) => rules::ending_text(ending, s, l),
            _ => return None,
        })
    }

    /// The battle waits on this side's choice again: it started, the other trainer chose, or a turn resolved.
    fn turn_attention(&self, cx: &Cx, before: Option<&Before>) -> Option<String> {
        let s = self.session.as_ref()?;
        let engine = s.engine.as_ref()?;
        if s.phase != Phase::Battling || !engine.awaiting().contains(&s.side) {
            return None;
        }
        if let Some(b) = before
            && b.phase == Phase::Battling
            && b.awaiting == engine.awaiting()
            && b.turn == engine.turn
            && b.step == engine.step
        {
            return None;
        }
        Some(cx.language.t(
            "{name|과/와}의 대전에서 행동을 고를 차례예요.",
            &[("name", &s.peer.name)],
        ))
    }

    fn record_count(save: &GameSave) -> u32 {
        let (w, l, d) = rules::totals(save);
        w + l + d
    }

    /// A result saved here whose other half is unknown, and that trainer is on the list again: ask them.
    /// Only while the battle screen is on screen, and never about the battle in progress.
    fn ask_about_unconfirmed(&mut self, cx: &mut Cx) {
        if !self.is_open || self.is_hidden || self.session.is_some() || self.asking.is_some() {
            return;
        }
        let Some(me) = cx.me() else { return };
        let Some((entry, peer)) = cx.save.unconfirmed_link_battles.iter().find_map(|e| {
            if self.asked.contains(&e.id) {
                return None;
            }
            let peer = self
                .nearby
                .iter()
                .find(|p| p.trainer.id.eq_ignore_ascii_case(&e.peer))?;
            Some((e.id.clone(), peer.clone()))
        }) else {
            return;
        };
        // Both apps may hold the same battle: the smaller trainer ID asks first, the other waits a moment.
        if peer.trainer.id < me.id && !self.waited.contains(&entry) {
            self.waited.insert(entry);
            self.set_question(Some(Question::Wait));
            return;
        }
        self.asking = Some(entry.clone());
        self.asked.insert(entry.clone());
        self.effects.push(Effect::Disconnect);
        self.effects.push(Effect::Connect(peer.addr));
        self.send(vec![BattleMessage::BattleOutcome {
            battle: entry.clone(),
            recorded: None,
        }]);
        self.set_question(Some(Question::Answer(entry)));
    }
}

struct Before {
    phase: Phase,
    resolutions: u64,
    started: bool,
    step: u64,
    turn: u64,
    awaiting: Vec<crate::battle::link::Side>,
}

#[cfg(test)]
#[path = "battle_center_tests.rs"]
mod tests;
