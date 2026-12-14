//! macOS `TradeCenter`: who is around, the session with one of them, and the settled swap, for the trade screen.
//! No I/O: each step leaves `Effect`s that the app carries out on its workers (send, connect, a wait, a toast).
//!
//! The trade belongs to the trade screen, not to the panel: hiding the panel keeps the link and the session
//! (`set_hidden`), and only leaving the screen ends them (`close`).

use std::net::SocketAddr;
use std::time::Duration;

use super::mdns::Peer;
use super::message::{TradeMessage, Trainer};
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
/// Advertising with the panel hidden and no session.
pub const HIDDEN_IDLE: Duration = Duration::from_secs(600);

#[derive(Clone, Debug, PartialEq)]
pub enum Effect {
    /// Advertise as this card and look for trainers.
    Start(Trainer),
    Stop,
    Connect(SocketAddr),
    Disconnect,
    Send(TradeMessage),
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

    /// Starts advertising and looking for trainers. Does nothing without a Trainer Card.
    pub fn open(&mut self, cx: &mut Cx) {
        self.set_hidden(false);
        let Some(me) = cx.me() else { return };
        if self.is_open {
            return;
        }
        self.status = Some(Status::Searching);
        self.is_open = true;
        self.effects.push(Effect::Start(me));
    }

    /// The network could not advertise or browse.
    pub fn unavailable(&mut self) {
        self.status = Some(Status::Unavailable);
    }

    /// The player left the trade screen: an unfinished session is cancelled. A swap already saved stays.
    pub fn close(&mut self) {
        self.set_wait(None);
        if let Some(message) = self.session.as_mut().and_then(Session::cancel) {
            self.send(message);
        }
        self.effects.push(Effect::Stop);
        let (seed, effects) = (self.seed, std::mem::take(&mut self.effects));
        *self = Center {
            seed,
            effects,
            ..Default::default()
        };
    }

    /// Hidden, the trade goes on; without a session it stops by itself after `HIDDEN_IDLE`.
    pub fn set_hidden(&mut self, hidden: bool) {
        if !self.is_open || self.is_hidden == hidden {
            return;
        }
        self.is_hidden = hidden;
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
        if !self.is_open {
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

    pub fn unblock(&mut self, cx: &mut Cx, peer: &Trainer) {
        rules::unblock_trader(cx.save, &peer.id);
        self.effects.push(Effect::Save);
        self.notice = Some(
            cx.language
                .t("{name}의 차단을 풀었어요.", &[("name", &peer.name)]),
        );
    }

    pub fn request(&mut self, cx: &mut Cx, peer: &Trainer) {
        let Some(me) = cx.me() else { return };
        let Some(addr) = self
            .nearby
            .iter()
            .find(|p| p.trainer.id == peer.id)
            .map(|p| p.addr)
        else {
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
        if self.asking.take().is_some() {
            self.effects.push(Effect::Disconnect);
        }
        self.notice = None;
        let id = self.fresh_id();
        self.session = Some(Session::requesting(peer.clone(), id.clone()));
        self.effects.push(Effect::Connect(addr));
        self.send(TradeMessage::Request {
            trainer: me,
            session: id,
            previews_focus: Some(true),
            accepts_volt_tackle: Some(true),
        });
        self.set_wait(Some(Wait::Answer));
    }

    pub fn accept(&mut self, cx: &mut Cx) {
        if rules::block(cx.save).is_some() {
            return self.decline();
        }
        let Some(me) = cx.me() else { return };
        if let Some(message) = self.session.as_mut().and_then(|s| s.accept(&me)) {
            self.set_wait(None);
            self.send(message);
        }
    }

    pub fn decline(&mut self) {
        if let Some(message) = self.session.as_mut().and_then(Session::decline) {
            self.set_wait(None);
            self.send(message);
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
        let accepts = session.peer_accepts_volt_tackle;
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
            self.set_wait(Some(Wait::Idle));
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
            } => {
                // One trade at a time; a request during one, or from a blocked trainer, is answered for the player.
                let mine = cx
                    .save
                    .trainer
                    .as_ref()
                    .is_some_and(|t| t.id.eq_ignore_ascii_case(&trainer.id));
                if self.session.is_some()
                    || self.completed.is_some()
                    || rules::block(cx.save).is_some()
                    || cx.save.unsettled_trade.is_some()
                    || mine
                    || rules::is_blocked(cx.save, &trainer.id)
                {
                    return self.send(TradeMessage::Decline {});
                }
                self.asking = None;
                self.set_wait(None);
                self.session = Some(Session::incoming(
                    trainer,
                    session,
                    previews_focus == Some(true),
                    accepts_volt_tackle == Some(true),
                ));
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
                            rules::block_trader(cx.save, &session.peer.id);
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
        if self.is_hidden
            && self.session != before
            && self.completed.is_none()
            && let Some(session) = self.session.clone()
            && let Some(text) = attention(cx.language, &session, before.as_ref())
        {
            self.effects
                .push(Effect::Attention(session.peer.clone(), text));
        }
        // A request withdrawn while nobody was looking goes back to the list by itself.
        if self.is_hidden && matches!(phase, Some(Phase::Ended(_))) {
            if before.as_ref().map(|s| s.phase) == Some(Phase::Incoming) {
                self.dismiss_ending();
            } else if phase != before.as_ref().map(|s| s.phase) {
                self.set_wait(Some(Wait::Idle));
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
            if let Some(text) = attention(cx.language, &session, before.as_ref()) {
                self.effects
                    .push(Effect::Attention(session.peer.clone(), text));
            }
            self.set_wait(Some(Wait::Idle));
        }
    }

    /// The one wait ran out.
    pub fn fire(&mut self, cx: &mut Cx) {
        match self.wait.take() {
            // Only the asking side keeps time; the asked side hears the withdrawal as a cancel.
            Some(Wait::Answer) => {
                if let Some(s) = self
                    .session
                    .as_mut()
                    .filter(|s| s.phase == Phase::Requesting)
                {
                    s.time_out();
                    self.send(TradeMessage::Cancel {});
                    if self.is_hidden {
                        self.set_wait(Some(Wait::Idle));
                    }
                }
            }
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

/// `HGSSTradeScreen.text(for:peer:)`.
pub fn ending_text(language: Language, ending: Ending, peer: &Trainer) -> String {
    let name = [("name", peer.name.as_str())];
    match ending {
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
#[path = "center_tests.rs"]
mod tests;
