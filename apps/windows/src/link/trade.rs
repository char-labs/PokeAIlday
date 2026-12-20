//! macOS `TradeSession`: both sides run the same steps, and the trade is settled once each has confirmed the pair
//! on screen. No I/O: each step returns the line to send. Lines that do not fit the current step are ignored.

use super::message::{RequestFailure, TradeMessage, Trainer};
use super::pokemon::GamePokemon;

/// macOS `TradeRejection`, for the endings that carry one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Rejection {
    NoTrainerCard,
    BattleInProgress,
    NicknamePending,
    EvolutionPending,
    SaveFailed,
    PendingTrade,
    NotInParty,
    LastHealthy,
    IllegalPokemon,
    AlreadyOwned,
    /// The other side could not save the trade, so this side took it back.
    PeerFailed,
    /// This side's Pokémon breaks the game's rules (an edited save), so it is not offered.
    TamperedPokemon,
    /// The other side refused this side's offer because it breaks the game's rules.
    OfferRefused,
    /// The other app predates the Volt Tackle Pikachu or the Johto species and their moves, and would refuse this
    /// Pokémon as edited.
    PeerNeedsUpdate,
}

impl Rejection {
    /// `TradeRejection.message`, the Korean key for `l10n`.
    pub fn message(self) -> &'static str {
        match self {
            Rejection::NoTrainerCard => "트레이너 카드를 먼저 만들어 주세요.",
            Rejection::BattleInProgress => "배틀 중이에요.\n배틀을 마친 뒤 교환해 주세요.",
            Rejection::EvolutionPending => "진화할 포켓몬이 있어요.\n진화 화면을 먼저 마쳐 주세요.",
            Rejection::NicknamePending => "잡은 포켓몬에게\n별명을 줄지 먼저 골라 주세요.",
            Rejection::SaveFailed => "교환을 저장하지 못했어요.\n다시 시도해 주세요.",
            Rejection::PendingTrade => "새 교환 전에 지난 상대와 교환 화면에서 다시 만나 주세요.",
            Rejection::NotInParty => "포켓몬을 선택해 주세요.",
            Rejection::LastHealthy => "싸울 수 있는 포켓몬이 없어져요!",
            Rejection::IllegalPokemon => "이 포켓몬은 받을 수 없어요.",
            Rejection::AlreadyOwned => "이미 가지고 있는 포켓몬이에요.",
            Rejection::PeerFailed => "상대가 교환을 마치지 못해 원래대로 되돌렸어요.",
            Rejection::TamperedPokemon => "조작된 포켓몬은\n교환할 수 없어요.",
            Rejection::OfferRefused => {
                "보낸 포켓몬이 규칙에 맞지 않아요.\n조작된 포켓몬은 교환할 수 없어요."
            }
            Rejection::PeerNeedsUpdate => "상대가 앱을 업데이트하면\n이 포켓몬을 받을 수 있어요.",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ending {
    /// The asked app did not put the request to its player (macOS 0.4.x `unavailable`).
    Unavailable(RequestFailure),
    Declined,
    Cancelled,
    PeerCancelled,
    Disconnected,
    TimedOut,
    Failed(Rejection),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    /// I asked and wait for the answer.
    Requesting,
    /// They asked; I answer.
    Incoming,
    Choosing,
    /// Both confirmed: apply and play the trade.
    Settled,
    Ended(Ending),
}

#[derive(Clone, Debug, PartialEq)]
pub struct Session {
    pub id: String,
    pub peer: Trainer,
    pub phase: Phase,
    pub my_offer: Option<GamePokemon>,
    pub their_offer: Option<GamePokemon>,
    my_revision: Option<String>,
    their_revision: Option<String>,
    my_focus: Option<i64>,
    their_focus: Option<i64>,
    pub supports_focus_preview: bool,
    pub peer_accepts_volt_tackle: bool,
    pub peer_accepts_johto: bool,
    pub i_confirmed: bool,
    pub they_confirmed: bool,
    /// The other side saved the swap (or went silent after both confirmed, which counts as saved).
    pub they_committed: bool,
    /// `they_committed` was assumed after silence, not heard.
    pub commit_unheard: bool,
}

impl Session {
    fn new(peer: Trainer, id: String, phase: Phase) -> Self {
        Session {
            id,
            peer,
            phase,
            my_offer: None,
            their_offer: None,
            my_revision: None,
            their_revision: None,
            my_focus: None,
            their_focus: None,
            supports_focus_preview: false,
            peer_accepts_volt_tackle: false,
            peer_accepts_johto: false,
            i_confirmed: false,
            they_confirmed: false,
            they_committed: false,
            commit_unheard: false,
        }
    }

    pub fn requesting(peer: Trainer, id: String) -> Self {
        Self::new(peer, id, Phase::Requesting)
    }

    pub fn incoming(
        peer: Trainer,
        id: String,
        previews_focus: bool,
        accepts_volt_tackle: bool,
        accepts_johto: bool,
    ) -> Self {
        Session {
            supports_focus_preview: previews_focus,
            peer_accepts_volt_tackle: accepts_volt_tackle,
            peer_accepts_johto: accepts_johto,
            ..Self::new(peer, id, Phase::Incoming)
        }
    }

    /// After confirming, wait for the other trainer to change their offer or cancel the session to change ours.
    pub fn can_offer(&self) -> bool {
        self.phase == Phase::Choosing && !self.i_confirmed
    }

    pub fn can_confirm(&self) -> bool {
        self.can_offer() && self.my_offer.is_some() && self.their_offer.is_some()
    }

    /// The dex number the other side is pointing at.
    pub fn their_focus_preview(&self) -> Option<i64> {
        self.their_focus.filter(|_| self.phase == Phase::Choosing)
    }

    pub fn is_over(&self) -> bool {
        matches!(self.phase, Phase::Ended(_) | Phase::Settled)
    }

    /// A `cancel` after both confirmed: the other side did not save, so a swap already saved here is undone.
    pub fn peer_backed_out(&self) -> bool {
        self.phase == Phase::Ended(Ending::Failed(Rejection::PeerFailed))
    }

    pub fn accept(&mut self, me: &Trainer) -> Option<TradeMessage> {
        (self.phase == Phase::Incoming).then(|| {
            self.phase = Phase::Choosing;
            TradeMessage::Accept {
                trainer: me.clone(),
                previews_focus: Some(true),
                accepts_volt_tackle: Some(true),
                accepts_johto: Some(true),
            }
        })
    }

    pub fn decline(&mut self) -> Option<TradeMessage> {
        (self.phase == Phase::Incoming).then(|| {
            self.phase = Phase::Ended(Ending::Declined);
            TradeMessage::Decline {}
        })
    }

    pub fn offer(&mut self, pokemon: GamePokemon, revision: String) -> Option<TradeMessage> {
        if !self.can_offer() {
            return None;
        }
        self.my_offer = Some(pokemon.clone());
        self.my_revision = Some(revision.clone());
        self.they_confirmed = false;
        Some(TradeMessage::Offer {
            pokemon: Box::new(pokemon),
            revision,
        })
    }

    pub fn preview_focus(&mut self, dex: Option<i64>) -> Option<TradeMessage> {
        if !self.supports_focus_preview || !self.can_offer() || self.my_focus == dex {
            return None;
        }
        self.my_focus = dex;
        Some(TradeMessage::Focus { dex_number: dex })
    }

    pub fn confirm(&mut self) -> Option<TradeMessage> {
        if !self.can_confirm() {
            return None;
        }
        let (mine, theirs) = (self.my_revision.clone()?, self.their_revision.clone()?);
        self.i_confirmed = true;
        self.my_focus = None;
        self.settle_if_both_confirmed();
        Some(TradeMessage::ConfirmOffers { mine, theirs })
    }

    pub fn cancel(&mut self) -> Option<TradeMessage> {
        if self.is_over() {
            return None;
        }
        self.phase = Phase::Ended(Ending::Cancelled);
        Some(TradeMessage::Cancel {})
    }

    /// Also ends a settled session whose trade could not be saved.
    pub fn fail(&mut self, rejection: Rejection) {
        self.phase = Phase::Ended(Ending::Failed(rejection));
    }

    pub fn disconnect(&mut self) {
        if !self.is_over() {
            self.phase = Phase::Ended(Ending::Disconnected);
        } else {
            self.assume_committed();
        }
    }

    /// No answer to the request in time.
    pub fn time_out(&mut self) {
        if self.phase == Phase::Requesting {
            self.phase = Phase::Ended(Ending::TimedOut);
        }
    }

    /// Both confirmed but the other side's result never came: the trade stands.
    pub fn assume_committed(&mut self) {
        if self.phase == Phase::Settled && !self.they_committed {
            self.they_committed = true;
            self.commit_unheard = true;
        }
    }

    /// Applies the other side's line. `known_dex` says whether a previewed dex number is a species of this app.
    pub fn receive(&mut self, message: TradeMessage, known_dex: impl Fn(i64) -> bool) {
        use TradeMessage as M;
        match (message, self.phase) {
            (
                M::Accept {
                    trainer,
                    previews_focus,
                    accepts_volt_tackle,
                    accepts_johto,
                },
                Phase::Requesting,
            ) if trainer.id == self.peer.id => {
                self.supports_focus_preview = previews_focus == Some(true);
                self.peer_accepts_volt_tackle = accepts_volt_tackle == Some(true);
                self.peer_accepts_johto = accepts_johto == Some(true);
                self.phase = Phase::Choosing;
            }
            (M::Unavailable { reason }, Phase::Requesting) => {
                self.phase = Phase::Ended(Ending::Unavailable(reason));
            }
            (M::Decline {}, Phase::Requesting) => self.phase = Phase::Ended(Ending::Declined),
            (M::Focus { dex_number }, Phase::Choosing)
                if self.supports_focus_preview && !self.they_confirmed =>
            {
                match dex_number {
                    Some(dex) if !known_dex(dex) => {}
                    other => self.their_focus = other,
                }
            }
            (M::Offer { pokemon, revision }, Phase::Choosing) => {
                self.their_offer = Some(*pokemon);
                self.their_revision = Some(revision);
                self.i_confirmed = false;
                self.they_confirmed = false;
            }
            // Their "mine" is my "theirs".
            (
                M::ConfirmOffers {
                    mine: theirs,
                    theirs: mine,
                },
                Phase::Choosing,
            ) if Some(&mine) == self.my_revision.as_ref()
                && Some(&theirs) == self.their_revision.as_ref() =>
            {
                self.they_confirmed = true;
                self.their_focus = None;
                self.settle_if_both_confirmed();
            }
            (M::Committed {}, Phase::Settled) => self.they_committed = true,
            (M::Cancel {}, Phase::Settled) if !self.they_committed => {
                self.phase = Phase::Ended(Ending::Failed(Rejection::PeerFailed));
            }
            (M::Cancel {}, _) if !self.is_over() => {
                self.phase = Phase::Ended(Ending::PeerCancelled)
            }
            (M::OfferRefused {}, Phase::Choosing) => {
                self.phase = Phase::Ended(Ending::Failed(Rejection::OfferRefused))
            }
            _ => {}
        }
    }

    fn settle_if_both_confirmed(&mut self) {
        if self.i_confirmed && self.they_confirmed {
            self.phase = Phase::Settled;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn card(name: &str, n: u32) -> Trainer {
        Trainer {
            id: format!("00000000-0000-4000-8000-{n:012}"),
            name: name.into(),
            appearance: "male".into(),
        }
    }

    fn samples() -> Vec<GamePokemon> {
        let path = format!(
            "{}/data/fixtures/game-pokemon.json",
            env!("CARGO_MANIFEST_DIR")
        );
        serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json")
    }

    fn any(_: i64) -> bool {
        true
    }

    fn pair() -> (Session, Session) {
        let (gold, lyra) = (card("Gold", 1), card("Lyra", 2));
        let mut asker = Session::requesting(lyra.clone(), "S".into());
        let mut answerer = Session::incoming(gold, "S".into(), false, false, false);
        asker.receive(answerer.accept(&lyra).expect("accepts"), any);
        (asker, answerer)
    }

    /// `bothSidesMustConfirmTheSamePairAndAChangedOfferClearsTheConfirmations`.
    #[test]
    fn both_sides_confirm_the_same_pair_and_a_changed_offer_clears_them() {
        let p = samples();
        let (mut asker, mut answerer) = pair();
        assert!(asker.phase == Phase::Choosing && answerer.phase == Phase::Choosing);
        answerer.receive(asker.offer(p[0].clone(), "a1".into()).expect("offer"), any);
        assert!(!asker.can_confirm());
        asker.receive(
            answerer.offer(p[1].clone(), "b1".into()).expect("offer"),
            any,
        );
        answerer.receive(asker.confirm().expect("confirm"), any);
        assert!(answerer.they_confirmed && answerer.phase == Phase::Choosing);
        asker.receive(
            answerer.offer(p[2].clone(), "b2".into()).expect("offer"),
            any,
        );
        assert!(!answerer.they_confirmed && !asker.i_confirmed);
        answerer.receive(asker.confirm().expect("confirm"), any);
        asker.receive(answerer.confirm().expect("confirm"), any);
        assert!(asker.phase == Phase::Settled && answerer.phase == Phase::Settled);
        assert!(asker.their_offer == answerer.my_offer && asker.my_offer == answerer.their_offer);
        assert!(asker.cancel().is_none());
    }

    /// `declineCancelAndDisconnectEndTheSessionWithoutSettling`.
    #[test]
    fn decline_cancel_and_disconnect_end_without_settling() {
        let (gold, lyra) = (card("Gold", 1), card("Lyra", 2));
        let mut asker = Session::requesting(lyra.clone(), "S".into());
        let mut answerer = Session::incoming(gold.clone(), "S".into(), false, false, false);
        asker.receive(answerer.decline().expect("declines"), any);
        assert!(
            asker.phase == Phase::Ended(Ending::Declined)
                && answerer.phase == Phase::Ended(Ending::Declined)
        );
        let (mut asker, mut answerer) = pair();
        answerer.receive(asker.cancel().expect("cancels"), any);
        assert_eq!(answerer.phase, Phase::Ended(Ending::PeerCancelled));
        let mut asker = Session::requesting(lyra.clone(), "S".into());
        asker.disconnect();
        assert_eq!(asker.phase, Phase::Ended(Ending::Disconnected));
        // A stranger's accept does not open a session requested from someone else.
        let mut asker = Session::requesting(lyra, "S".into());
        asker.receive(
            TradeMessage::Accept {
                trainer: gold,
                previews_focus: None,
                accepts_volt_tackle: None,
                accepts_johto: None,
            },
            any,
        );
        assert_eq!(asker.phase, Phase::Requesting);
    }

    /// `delayedConfirmationCannotApproveAnOfferThatWasReplacedAndSelectedAgain`.
    #[test]
    fn a_delayed_confirmation_cannot_approve_a_replaced_offer() {
        let p = samples();
        let (mut asker, mut answerer) = pair();
        answerer.receive(asker.offer(p[0].clone(), "a1".into()).expect("offer"), any);
        asker.receive(
            answerer.offer(p[1].clone(), "b1".into()).expect("offer"),
            any,
        );
        let delayed = answerer.confirm().expect("confirm");
        assert!(answerer.offer(p[3].clone(), "b2".into()).is_none());
        answerer.receive(asker.offer(p[2].clone(), "a2".into()).expect("offer"), any);
        answerer.receive(asker.offer(p[0].clone(), "a3".into()).expect("offer"), any);
        answerer.receive(asker.confirm().expect("confirm"), any);
        asker.receive(delayed, any);
        assert!(asker.phase == Phase::Choosing && !asker.they_confirmed);
        assert!(answerer.phase == Phase::Choosing && !answerer.i_confirmed);
        asker.receive(answerer.confirm().expect("confirm"), any);
        assert!(asker.phase == Phase::Settled && answerer.phase == Phase::Settled);
    }

    /// `afterBothConfirmedACancelMeansTheOtherSideDidNotSave`.
    #[test]
    fn after_both_confirmed_a_cancel_means_the_other_side_did_not_save() {
        let p = samples();
        let gold = card("Gold", 1);
        let mut session = Session::requesting(gold.clone(), "S".into());
        session.receive(
            TradeMessage::Accept {
                trainer: gold.clone(),
                previews_focus: None,
                accepts_volt_tackle: None,
                accepts_johto: None,
            },
            any,
        );
        session.offer(p[3].clone(), "mine".into()).expect("offer");
        session.receive(
            TradeMessage::Offer {
                pokemon: Box::new(p[0].clone()),
                revision: "theirs".into(),
            },
            any,
        );
        session.receive(
            TradeMessage::ConfirmOffers {
                mine: "theirs".into(),
                theirs: "mine".into(),
            },
            any,
        );
        session.confirm().expect("confirm");
        assert!(session.phase == Phase::Settled && !session.they_committed);
        let (mut saved, mut failed, mut silent) =
            (session.clone(), session.clone(), session.clone());
        saved.receive(TradeMessage::Committed {}, any);
        saved.receive(TradeMessage::Cancel {}, any);
        assert!(saved.phase == Phase::Settled && saved.they_committed);
        failed.receive(TradeMessage::Cancel {}, any);
        assert!(failed.peer_backed_out());
        silent.disconnect();
        assert!(silent.phase == Phase::Settled && silent.they_committed && silent.commit_unheard);
        let mut waiting = Session::requesting(gold, "S".into());
        waiting.time_out();
        assert_eq!(waiting.phase, Phase::Ended(Ending::TimedOut));
    }

    /// `aVoltTacklePokemonIsOfferedOnlyToAnAppThatSaysItAcceptsIt` and the focus preview handshake: an old peer
    /// says neither; this app always says both.
    #[test]
    fn the_handshake_says_what_each_side_reads() {
        let gold = card("Gold", 1);
        let mut to_old = Session::requesting(gold.clone(), "S".into());
        to_old.receive(
            TradeMessage::Accept {
                trainer: gold.clone(),
                previews_focus: Some(true),
                accepts_volt_tackle: None,
                accepts_johto: None,
            },
            any,
        );
        assert!(
            to_old.phase == Phase::Choosing
                && !to_old.peer_accepts_volt_tackle
                && to_old.supports_focus_preview
        );
        assert!(
            !Session::incoming(gold.clone(), "S".into(), false, false, false)
                .peer_accepts_volt_tackle
        );
        let mut incoming = Session::incoming(gold.clone(), "S".into(), true, true, true);
        assert_eq!(
            incoming.accept(&gold),
            Some(TradeMessage::Accept {
                trainer: gold.clone(),
                previews_focus: Some(true),
                accepts_volt_tackle: Some(true),
                accepts_johto: Some(true)
            })
        );
        // A preview of a species this app does not know is ignored; nil clears it.
        incoming.receive(
            TradeMessage::Focus {
                dex_number: Some(7),
            },
            any,
        );
        assert_eq!(incoming.their_focus_preview(), Some(7));
        incoming.receive(
            TradeMessage::Focus {
                dex_number: Some(999),
            },
            |d| d <= 151,
        );
        assert_eq!(incoming.their_focus_preview(), Some(7));
        incoming.receive(TradeMessage::Focus { dex_number: None }, any);
        assert_eq!(incoming.their_focus_preview(), None);
        assert_eq!(
            incoming.preview_focus(Some(25)),
            Some(TradeMessage::Focus {
                dex_number: Some(25)
            })
        );
        assert_eq!(incoming.preview_focus(Some(25)), None);
    }
}
