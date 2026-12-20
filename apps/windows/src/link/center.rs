//! macOS `TradeCenter`: who is around, the session with one of them, and the settled swap, for the trade screen.
//! No I/O: each step leaves `Effect`s that the app carries out on its workers (send, connect, a wait, a toast).
//!
//! The trade belongs to the trade screen, not to the panel: hiding the panel keeps the link and the session
//! (`set_hidden`). Leaving the screen ends the session; once the app `listen`s (macOS 0.4.2), the card stays
//! advertised and requests are taken outside the lobby too, while only an open lobby looks for trainers.

use std::net::SocketAddr;
use std::time::Duration;

use super::mdns::Peer;
use super::message::{RequestFailure, TradeMessage, Trainer};
use super::pokemon::GamePokemon;
use super::rules;
use super::trade::{Ending, Phase, Rejection, Session};
use crate::battle::data::Data;
use crate::battle::encounter::id_from_seed;
use crate::l10n::Language;
use crate::pokemon::Catalog;
use crate::save::GameSave;

/// An unanswered request, on both sides.
pub const ANSWER: Duration = Duration::from_secs(60);
/// The other side's "saved" line after both confirmed.
pub const COMMIT: Duration = Duration::from_secs(5);
/// How long a hidden lobby with no session stays open.
pub const HIDDEN_IDLE: Duration = Duration::from_secs(600);
/// `NearbyInvitationLimit`: one request every 5 s from anyone, one every 30 s from the same trainer.
pub const INVITATION_GAP: i64 = 5;
pub const INVITATION_REPEAT: i64 = 30;

/// `NearbyInvitationLimit`, shared by trade and battle; pruned when asked, so it needs no timer.
/// ponytail: wall-clock seconds; a clock set back only lets a request through early.
#[derive(Default)]
pub struct Invitations {
    latest: Option<i64>,
    recent: Vec<(String, i64)>,
}

impl Invitations {
    pub fn admit(&mut self, peer: &str, now: i64) -> bool {
        if self
            .latest
            .is_some_and(|l| (0..INVITATION_GAP).contains(&(now - l)))
        {
            return false;
        }
        self.recent
            .retain(|(_, at)| (0..INVITATION_REPEAT).contains(&(now - at)));
        if self
            .recent
            .iter()
            .any(|(p, _)| p.eq_ignore_ascii_case(peer))
        {
            return false;
        }
        self.recent.push((peer.to_owned(), now));
        self.latest = Some(now);
        true
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Effect {
    /// Take connections and advertise as this card.
    Start(Trainer),
    /// Stop advertising and close everything.
    Stop,
    /// Look for trainers (an open, shown lobby) or stop looking.
    Browse(bool),
    Connect(SocketAddr),
    Disconnect,
    Send(TradeMessage),
    /// `sendFinal`: the line goes out and the connection is let go.
    SendFinal(TradeMessage),
    /// The one wait the trade has now (`fire` when it ends), or none.
    Wait(Option<Duration>),
    /// A toast while the panel is hidden.
    Attention(Trainer, String),
    /// The save changed: write it now.
    Save,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    Searching,
    Unavailable,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Completed {
    pub peer: Trainer,
    pub given: GamePokemon,
    pub received: GamePokemon,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Wait {
    Answer,
    Commit,
    Idle,
}

/// What a step needs from the app.
pub struct Cx<'a> {
    pub save: &'a mut GameSave,
    pub catalog: &'a Catalog,
    pub data: &'a Data,
    pub language: Language,
    pub now: i64,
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

#[derive(Default)]
pub struct Center {
    pub is_open: bool,
    pub is_hidden: bool,
    pub status: Option<Status>,
    /// Everyone advertising nearby, including trainers this player has blocked.
    pub nearby: Vec<Peer>,
    pub session: Option<Session>,
    /// Set once both sides saved the swap; the screen plays the trade and then calls `finish_trade`.
    pub completed: Option<Completed>,
    /// Shown on the list after an earlier trade was taken back or a block was lifted.
    pub notice: Option<String>,
    saved: Option<Completed>,
    wait: Option<Wait>,
    /// The trade being asked about over a connection opened only for that.
    asking: Option<String>,
    /// The app keeps the listener beyond the lobby (macOS `admit != nil`).
    listening: bool,
    /// The asker of the incoming request reads `unavailable` replies.
    detailed_replies: bool,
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

    /// The steps' effects, in order, for the app to carry out.
    pub fn take_effects(&mut self) -> Vec<Effect> {
        std::mem::take(&mut self.effects)
    }

    fn fresh_id(&mut self) -> String {
        self.seed = self.seed.wrapping_add(0x9E37_79B9_7F4A_7C15);
        id_from_seed(self.seed)
    }

    fn send(&mut self, message: TradeMessage) {
        self.effects.push(Effect::Send(message));
    }

    /// A session or a finished trade waits on the trade screen.
    pub fn needs_screen(&self) -> bool {
        self.session.is_some() || self.completed.is_some()
    }

    pub fn is_saving(&self) -> bool {
        self.saved.is_some()
    }

    /// Nearby trainers a trade can be asked of, then the ones this player blocked.
    pub fn rows(&self, save: &GameSave) -> Vec<(Trainer, bool)> {
        let (blocked, open): (Vec<&Peer>, Vec<&Peer>) = self
            .nearby
            .iter()
            .partition(|p| rules::is_blocked(save, &p.trainer.id));
        open.iter()
            .map(|p| (p.trainer.clone(), false))
            .chain(blocked.iter().map(|p| (p.trainer.clone(), true)))
            .collect()
    }

    /// `blocksNewRequest`: a session (other than a declined or refused request) or a finished trade is on.
    pub fn blocks_new_request(&self) -> bool {
        match self.session.as_ref().map(|s| s.phase) {
            None | Some(Phase::Ended(Ending::Declined | Ending::Unavailable(_))) => {
                self.completed.is_some()
            }
            _ => true,
        }
    }

    /// `listenForInvitations`: keep the card advertised and take requests outside the lobby. Called again when the
    /// Trainer Card changes.
    pub fn listen(&mut self, cx: &mut Cx) {
        let (reopen, hidden) = (self.is_open, self.is_hidden);
        self.listening = false;
        self.close();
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
            return self.set_hidden(false);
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

    /// The network could not advertise or browse.
    pub fn unavailable(&mut self) {
        self.status = Some(Status::Unavailable);
    }

    /// The player left the trade screen: an unfinished session is cancelled. A swap already saved stays. A
    /// listening app keeps taking requests.
    pub fn close(&mut self) {
        self.set_wait(None);
        if let Some(message) = self.session.as_mut().and_then(Session::cancel) {
            self.send(message);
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

    /// Hidden, the trade goes on; without a session the lobby closes by itself after `HIDDEN_IDLE`.
    pub fn set_hidden(&mut self, hidden: bool) {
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
        if hidden && let Some(message) = self.session.as_mut().and_then(|s| s.preview_focus(None)) {
            self.send(message);
        }
        if matches!(
            self.session.as_ref().map(|s| s.phase),
            None | Some(Phase::Ended(_))
        ) {
            self.set_wait(hidden.then_some(Wait::Idle));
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
        self.ask_about_unsettled_trade(cx);
    }

    /// `setBlocked`: blocks or unblocks a trainer for trade and battle, from the block list or an incoming request
    /// (which it then refuses). False when it cannot change now or the list is full.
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
            self.finish_request(TradeMessage::Unavailable {
                reason: RequestFailure::Unavailable,
            });
        }
        true
    }

    pub fn request(&mut self, cx: &mut Cx, peer: &Trainer) {
        let Some(me) = cx.me() else { return };
        if cx.other_busy {
            self.notice = Some(cx.language.s("진행 중인 통신을 먼저 마쳐 주세요."));
            return;
        }
        let Some(addr) = self
            .nearby
            .iter()
            .find(|p| p.trainer.id == peer.id && !rules::is_blocked(cx.save, &p.trainer.id))
            .map(|p| p.addr)
        else {
            self.notice = Some(cx.language.s("상대가 목록에서 사라졌어요."));
            return;
        };
        if !self.is_open
            || self.session.is_some()
            || self.completed.is_some()
            || rules::block(cx.save).is_some()
            || cx.save.unsettled_trade.is_some()
            || rules::is_blocked(cx.save, &peer.id)
            || peer.id == me.id
        {
            return;
        }
        self.asking = None;
        self.effects.push(Effect::Disconnect);
        self.notice = None;
        let id = self.fresh_id();
        self.session = Some(Session::requesting(peer.clone(), id.clone()));
        self.effects.push(Effect::Connect(addr));
        self.send(TradeMessage::Request {
            trainer: me,
            session: id,
            previews_focus: Some(true),
            accepts_volt_tackle: Some(true),
            accepts_johto: Some(true),
            detailed_replies: Some(true),
        });
        self.set_wait(Some(Wait::Answer));
    }

    /// `refreshAdvertising`'s request half: a request still unanswered ends once the card is hidden or trade
    /// requests are turned off (the advert itself follows the save in the app's `Presence`).
    pub fn refresh(&mut self, cx: &mut Cx) {
        if !cx.save.display.takes_trade_requests() {
            self.finish_request(TradeMessage::Unavailable {
                reason: RequestFailure::Unavailable,
            });
        }
    }

    pub fn accept(&mut self, cx: &mut Cx) {
        let blocked = self
            .session
            .as_ref()
            .is_some_and(|s| rules::is_blocked(cx.save, &s.peer.id));
        if blocked || rules::block(cx.save).is_some() {
            return self.finish_request(TradeMessage::Unavailable {
                reason: RequestFailure::Unavailable,
            });
        }
        let Some(me) = cx.me() else { return };
        if let Some(message) = self.session.as_mut().and_then(|s| s.accept(&me)) {
            self.set_wait(None);
            self.send(message);
        }
    }

    /// Saying no goes straight back to the list; the line closes once the answer is out.
    pub fn decline(&mut self) {
        self.finish_request(TradeMessage::Decline {});
    }

    fn finish_request(&mut self, reply: TradeMessage) {
        if self.session.as_ref().map(|s| s.phase) != Some(Phase::Incoming) {
            return;
        }
        self.set_wait(None);
        self.session = None;
        let reply = if self.detailed_replies {
            reply
        } else {
            TradeMessage::Decline {}
        };
        self.effects.push(Effect::SendFinal(reply));
        if self.is_hidden {
            self.idle();
        }
    }

    /// `setIdleTimer`: only an open lobby closes by itself.
    fn idle(&mut self) {
        if self.is_open {
            self.set_wait(Some(Wait::Idle));
        }
    }

    /// Previews only party species. A hidden panel clears its preview while the trade continues.
    pub fn preview_focus(&mut self, cx: &mut Cx, id: Option<&str>) {
        let dex = id
            .filter(|_| !self.is_hidden && rules::block(cx.save).is_none())
            .and_then(|id| cx.save.party.iter().position(|m| m.id == id))
            .and_then(|i| rules::member(cx.save, i))
            .and_then(|m| m.growth)
            .and_then(|g| cx.catalog.species(&g.species).map(|s| i64::from(s.dex)));
        if let Some(message) = self.session.as_mut().and_then(|s| s.preview_focus(dex)) {
            self.send(message);
        }
    }

    /// Puts a party Pokémon up for trade; returns why it cannot be offered.
    pub fn offer(&mut self, cx: &mut Cx, id: &str) -> Option<Rejection> {
        let session = self.session.as_ref()?;
        let accepts = (session.peer_accepts_volt_tackle, session.peer_accepts_johto);
        if let Some(r) = rules::rejection_giving(
            cx.save,
            id,
            session.their_offer.as_ref(),
            accepts,
            cx.catalog,
            cx.data,
        ) {
            return Some(r);
        }
        let revision = self.fresh_id();
        let pokemon = rules::for_trade(cx.save, id, cx.catalog, cx.data);
        let Some(message) = pokemon.and_then(|p| self.session.as_mut()?.offer(p, revision)) else {
            return Some(Rejection::NotInParty);
        };
        self.send(message);
        None
    }

    pub fn confirm(&mut self, cx: &mut Cx) {
        if let Some(message) = self.session.as_mut().and_then(Session::confirm) {
            self.send(message);
            self.settle_if_both_confirmed(cx);
        }
    }

    pub fn cancel(&mut self) {
        if let Some(message) = self.session.as_mut().and_then(Session::cancel) {
            self.set_wait(None);
            self.send(message);
        }
    }

    /// Back to the list after a declined, cancelled or failed session.
    pub fn dismiss_ending(&mut self) {
        if !matches!(
            self.session.as_ref().map(|s| s.phase),
            Some(Phase::Ended(_))
        ) {
            return;
        }
        self.effects.push(Effect::Disconnect);
        self.session = None;
        if self.is_hidden {
            self.idle();
        }
    }

    pub fn finish_trade(&mut self) {
        self.effects.push(Effect::Disconnect);
        self.completed = None;
        self.session = None;
    }

    pub fn receive(&mut self, cx: &mut Cx, message: TradeMessage) {
        let before = self.session.clone();
        match message {
            // Asked from the list, outside any session: answer from the save and let them hang up.
            TradeMessage::Unsettled { session } => {
                let saved = cx.save.recent_trade_ids.contains(&session);
                return self.send(TradeMessage::Outcome { session, saved });
            }
            TradeMessage::Outcome { session, saved } => {
                if self.asking.as_ref() != Some(&session) {
                    return;
                }
                self.asking = None;
                self.effects.push(Effect::Disconnect);
                if saved {
                    rules::settle(cx.save, &session);
                } else if rules::undo(cx.save, &session, cx.now, cx.data)
                    && cx.save.unsettled_trade.is_none()
                {
                    self.notice = Some(
                        cx.language
                            .s("지난 교환이 상대에게 저장되지 않아 원래대로 되돌렸어요."),
                    );
                }
                self.effects.push(Effect::Save);
                return;
            }
            TradeMessage::Request {
                trainer,
                session,
                previews_focus,
                accepts_volt_tackle,
                accepts_johto,
                detailed_replies,
            } => {
                // Answered for the player, and the line closes: an older asker only reads `decline`.
                let reject = |center: &mut Center, reason| {
                    center
                        .effects
                        .push(Effect::SendFinal(if detailed_replies == Some(true) {
                            TradeMessage::Unavailable { reason }
                        } else {
                            TradeMessage::Decline {}
                        }));
                };
                // A second request on a live line cannot replace its session.
                if self.blocks_new_request() {
                    if self.completed.is_some()
                        || matches!(
                            self.session.as_ref().map(|s| s.phase),
                            Some(Phase::Ended(_))
                        )
                    {
                        reject(self, RequestFailure::Busy);
                    }
                    return;
                }
                self.session = None;
                let mine = cx
                    .save
                    .trainer
                    .as_ref()
                    .is_some_and(|t| t.id.eq_ignore_ascii_case(&trainer.id));
                if mine
                    || rules::is_blocked(cx.save, &trainer.id)
                    || !cx.save.display.takes_trade_requests()
                {
                    return reject(self, RequestFailure::Unavailable);
                }
                if cx.other_busy
                    || rules::block(cx.save).is_some()
                    || cx.save.unsettled_trade.is_some()
                {
                    return reject(self, RequestFailure::Busy);
                }
                if self.listening && !cx.invitations.admit(&trainer.id, cx.now) {
                    return reject(self, RequestFailure::RetryLater);
                }
                self.asking = None;
                self.set_wait(None);
                self.notice = None;
                self.detailed_replies = detailed_replies == Some(true);
                self.session = Some(Session::incoming(
                    trainer,
                    session,
                    previews_focus == Some(true),
                    accepts_volt_tackle == Some(true),
                    accepts_johto == Some(true),
                ));
                // Outside the lobby nobody may be looking: the request lapses after the answer wait.
                if self.listening {
                    self.set_wait(Some(Wait::Answer));
                }
            }
            TradeMessage::Focus { .. } => {
                let catalog = cx.catalog;
                if let Some(s) = self.session.as_mut() {
                    s.receive(message, |dex| {
                        catalog.species.iter().any(|sp| i64::from(sp.dex) == dex)
                    });
                }
                return;
            }
            TradeMessage::Offer { ref pokemon, .. } => {
                let Some(session) = self.session.as_ref().filter(|s| s.phase == Phase::Choosing)
                else {
                    return;
                };
                let giving = session.my_offer.as_ref().map(|p| p.id.clone());
                match rules::rejection_receiving(
                    cx.save,
                    pokemon,
                    giving.as_deref(),
                    cx.catalog,
                    cx.data,
                ) {
                    Some(rejection) => {
                        // A Pokémon that breaks the rules ends the trade and blocks the trainer who offered it.
                        if rejection == Rejection::IllegalPokemon {
                            rules::block_trader(
                                cx.save,
                                &session.peer.id,
                                Some(&session.peer.name),
                            );
                            self.effects.push(Effect::Save);
                        }
                        if let Some(s) = self.session.as_mut() {
                            s.fail(rejection);
                        }
                        self.send(if rejection == Rejection::IllegalPokemon {
                            TradeMessage::OfferRefused {}
                        } else {
                            TradeMessage::Cancel {}
                        });
                    }
                    None => self.receive_in_session(message),
                }
            }
            other => self.receive_in_session(other),
        }
        let phase = self.session.as_ref().map(|s| s.phase);
        if phase != before.as_ref().map(|s| s.phase)
            && phase != Some(Phase::Requesting)
            && phase != Some(Phase::Incoming)
        {
            self.set_wait(None);
        }
        self.settle_if_both_confirmed(cx);
        let was_incoming = before.as_ref().map(|s| s.phase) == Some(Phase::Incoming);
        // A request always announces itself to a listening app; what happens to it afterwards does not.
        if self.session != before
            && self.completed.is_none()
            && (self.is_hidden || (self.listening && phase == Some(Phase::Incoming)))
            && (!was_incoming || !self.listening)
            && let Some(session) = self.session.clone()
            && let Some(text) = attention(cx.language, &session, before.as_ref())
        {
            self.effects
                .push(Effect::Attention(session.peer.clone(), text));
        }
        // A request withdrawn while nobody was looking goes back to the list by itself.
        if self.is_hidden && matches!(phase, Some(Phase::Ended(_))) {
            if was_incoming {
                self.dismiss_ending();
            } else if phase != before.as_ref().map(|s| s.phase) {
                self.idle();
            }
        }
    }

    fn receive_in_session(&mut self, message: TradeMessage) {
        if let Some(s) = self.session.as_mut() {
            s.receive(message, |_| true);
        }
    }

    pub fn disconnected(&mut self, cx: &mut Cx) {
        self.asking = None;
        let before = self.session.clone();
        if let Some(s) = self.session.as_mut() {
            s.disconnect();
        }
        self.settle_if_both_confirmed(cx);
        let Some(session) = self.session.clone() else {
            return;
        };
        if !matches!(session.phase, Phase::Ended(_))
            || Some(session.phase) == before.as_ref().map(|s| s.phase)
        {
            return;
        }
        self.set_wait(None);
        if self.is_hidden {
            let was_incoming = before.as_ref().map(|s| s.phase) == Some(Phase::Incoming);
            if self.listening && was_incoming {
                return self.dismiss_ending();
            }
            if let Some(text) = attention(cx.language, &session, before.as_ref()) {
                self.effects
                    .push(Effect::Attention(session.peer.clone(), text));
            }
            self.idle();
        }
    }

    /// The one wait ran out.
    pub fn fire(&mut self, cx: &mut Cx) {
        match self.wait.take() {
            // Only the asking side keeps time; the asked side hears the withdrawal as a cancel.
            Some(Wait::Answer) => match self.session.as_ref().map(|s| s.phase) {
                Some(Phase::Requesting) => {
                    if let Some(s) = self.session.as_mut() {
                        s.time_out();
                    }
                    self.effects
                        .push(Effect::SendFinal(TradeMessage::Cancel {}));
                    if self.is_hidden {
                        self.idle();
                    }
                }
                // A request nobody answered lapses (listening only).
                Some(Phase::Incoming) => {
                    self.session = None;
                    self.effects
                        .push(Effect::SendFinal(TradeMessage::Cancel {}));
                    self.notice = Some(cx.language.s("신청 시간이 지났어요."));
                    if self.is_hidden {
                        self.idle();
                    }
                }
                _ => {}
            },
            // A lost answer must not hold the trade that is already saved here.
            Some(Wait::Commit) => {
                if let Some(s) = self.session.as_mut() {
                    s.assume_committed();
                }
                self.settle_if_both_confirmed(cx);
            }
            Some(Wait::Idle) => self.close(),
            None => {}
        }
    }

    fn set_wait(&mut self, wait: Option<Wait>) {
        self.wait = wait;
        self.effects.push(Effect::Wait(wait.map(|w| match w {
            Wait::Answer => ANSWER,
            Wait::Commit => COMMIT,
            Wait::Idle => HIDDEN_IDLE,
        })));
    }

    /// Both confirmed: save here, tell the other side, and play the trade once they saved too.
    /// If they could not, the swap saved here is taken back.
    fn settle_if_both_confirmed(&mut self, cx: &mut Cx) {
        let Some(current) = self.session.clone() else {
            return;
        };
        if current.peer_backed_out() && self.saved.is_some() {
            self.saved = None;
            self.set_wait(None);
            // If this cannot be undone now, the record stays and the trade is taken back when the two meet again.
            rules::undo(cx.save, &current.id, cx.now, cx.data);
            self.effects.push(Effect::Save);
            return;
        }
        let (Phase::Settled, None, Some(given), Some(received)) = (
            current.phase,
            &self.completed,
            &current.my_offer,
            &current.their_offer,
        ) else {
            return;
        };
        if self.saved.is_none() {
            let record = (current.id.as_str(), current.peer.id.as_str());
            if let Err(rejection) = rules::trade(
                cx.save,
                &given.id,
                received,
                Some(record),
                cx.catalog,
                cx.data,
            ) {
                if let Some(s) = self.session.as_mut() {
                    s.fail(rejection);
                }
                return self.send(TradeMessage::Cancel {});
            }
            self.effects.push(Effect::Save);
            self.saved = Some(Completed {
                peer: current.peer.clone(),
                given: given.clone(),
                received: received.clone(),
            });
            self.send(TradeMessage::Committed {});
            self.set_wait(Some(Wait::Commit));
        }
        let Some(session) = self.session.as_ref().filter(|s| s.they_committed) else {
            return;
        };
        let heard = !session.commit_unheard;
        self.set_wait(None);
        let saved = self.saved.take();
        // Heard from the other side: nothing is left to check. Unheard, the record waits for the next meeting.
        if heard {
            rules::settle(cx.save, &current.id);
            self.effects.push(Effect::Save);
        }
        if self.is_hidden
            && let Some(saved) = &saved
        {
            let text = cx.language.s("교환이 끝났어요! 펫을 눌러 확인해 보세요.");
            self.effects
                .push(Effect::Attention(saved.peer.clone(), text));
        }
        self.completed = saved;
    }

    /// A trade saved here whose other half is unknown, and that trainer is on the list again: ask them.
    fn ask_about_unsettled_trade(&mut self, cx: &mut Cx) {
        let Some(record) = cx.save.unsettled_trade.as_ref() else {
            return;
        };
        if !self.is_open
            || self.session.is_some()
            || self.completed.is_some()
            || self.asking.is_some()
        {
            return;
        }
        let Some(addr) = self
            .nearby
            .iter()
            .find(|p| p.trainer.id.eq_ignore_ascii_case(&record.peer))
            .map(|p| p.addr)
        else {
            return;
        };
        let id = record.id.clone();
        self.asking = Some(id.clone());
        self.effects.push(Effect::Connect(addr));
        self.send(TradeMessage::Unsettled { session: id });
    }
}

/// `TradeCenter.attention`: the toast for what the other trainer just did.
pub fn attention(
    language: Language,
    session: &Session,
    before: Option<&Session>,
) -> Option<String> {
    let name = [("name", session.peer.name.as_str())];
    let was = before.map(|b| b.phase);
    Some(match session.phase {
        Phase::Incoming => language.t("{name|이/가} 교환을 신청했어요.", &name),
        Phase::Choosing if was == Some(Phase::Requesting) => {
            language.t("{name|이/가} 교환을 수락했어요.", &name)
        }
        Phase::Choosing if session.they_confirmed && !before.is_some_and(|b| b.they_confirmed) => {
            language.t("{name|이/가} 교환을 확인했어요.", &name)
        }
        Phase::Choosing if session.their_offer != before.and_then(|b| b.their_offer.clone()) => {
            language.t("{name|이/가} 보낼 포켓몬을 골랐어요.", &name)
        }
        Phase::Ended(ending) if was != Some(session.phase) => {
            ending_text(language, ending, &session.peer)
        }
        _ => return None,
    })
}

/// A nearby notice (macOS `GameNotificationRoute` for `trade`/`linkBattle`): the session it names, and whether it
/// was a request (`nearbyRequestPrefix`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Route {
    pub battle: bool,
    pub session: String,
    pub invitation: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Click {
    /// Open the panel on that session's screen.
    Open,
    /// A request already answered or gone: "이미 처리했거나 시간이 지난 신청이에요."
    Late,
    /// An update about a session that is over: just the pet.
    Stale,
}

impl Route {
    /// `openGameNotification` and `PetView`'s route check: `now` is the service's session (ID, still a request).
    pub fn click(&self, now: Option<(&str, bool)>) -> Click {
        match now {
            Some((id, incoming)) if id == self.session && (incoming || !self.invitation) => {
                Click::Open
            }
            _ if self.invitation => Click::Late,
            _ => Click::Stale,
        }
    }

    /// `endInvitation`: the request `ended` (answered, lapsed or withdrawn) retires this notice.
    pub fn retired_by(&self, battle: bool, ended: &str) -> bool {
        self.invitation && self.battle == battle && self.session == ended
    }
}

/// `NearbyTrainerBlocks.update`: one block list for trade and battle; never this player, never past the limit.
/// True when the list now says what was asked.
pub fn change_block(save: &mut GameSave, id: &str, name: Option<&str>, blocked: bool) -> bool {
    let me = save
        .trainer
        .as_ref()
        .is_some_and(|t| t.id.eq_ignore_ascii_case(id));
    if me
        || blocked
            && !rules::is_blocked(save, id)
            && save.blocked_traders.len() >= rules::BLOCKED_LIMIT
    {
        return false;
    }
    if blocked {
        rules::block_trader(save, id, name);
    } else {
        rules::unblock_trader(save, id);
    }
    rules::is_blocked(save, id) == blocked
}

/// `HGSSTradeScreen.text(for:peer:)`.
pub fn ending_text(language: Language, ending: Ending, peer: &Trainer) -> String {
    let name = [("name", peer.name.as_str())];
    match ending {
        Ending::Unavailable(RequestFailure::Busy) => language.s("상대가 지금 통신할 수 없어요."),
        Ending::Unavailable(RequestFailure::Unavailable) => language.s("지금은 신청할 수 없어요."),
        Ending::Unavailable(RequestFailure::RetryLater) => {
            language.s("잠시 후 다시 신청해 주세요.")
        }
        Ending::Declined => language.t("{name|이/가} 교환을 거절했어요.", &name),
        Ending::Cancelled => language.s("교환을 그만두었어요."),
        Ending::PeerCancelled => language.t("{name|이/가} 교환을 그만두었어요.", &name),
        Ending::Disconnected => language.s("연결이 끊어졌어요.\n아무것도 바뀌지 않았어요."),
        Ending::TimedOut => language.s("답이 없어서 신청을 거두었어요."),
        // Their Pokémon broke the rules: the trade ended and this trainer is now blocked.
        Ending::Failed(Rejection::IllegalPokemon) => language.t(
            "{name}의 포켓몬이 규칙에 맞지 않아요.\n교환을 끝내고 이 트레이너를 차단했어요.",
            &name,
        ),
        Ending::Failed(rejection) => language.s(rejection.message()),
    }
}

#[cfg(test)]
mod route_tests {
    use super::*;

    /// `nearbyNotificationOpensTheRequestedSession` and
    /// `resolvedRequestRetiresOnlyItsBannerAndKeepsLateClickIdentifiable`.
    #[test]
    fn a_request_notice_opens_its_session_and_a_late_click_is_known() {
        let request = Route {
            battle: false,
            session: "S".into(),
            invitation: true,
        };
        assert_eq!(request.click(Some(("S", true))), Click::Open);
        assert_eq!(request.click(Some(("S", false))), Click::Late);
        assert_eq!(request.click(Some(("T", true))), Click::Late);
        assert_eq!(request.click(None), Click::Late);
        let update = Route {
            invitation: false,
            ..request.clone()
        };
        assert_eq!(update.click(Some(("S", false))), Click::Open);
        assert_eq!(update.click(None), Click::Stale);
        assert!(request.retired_by(false, "S"));
        assert!(!request.retired_by(true, "S") && !request.retired_by(false, "T"));
        assert!(!update.retired_by(false, "S"));
    }
}

#[cfg(test)]
#[path = "center_tests.rs"]
mod tests;
