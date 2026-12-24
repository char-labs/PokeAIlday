//! macOS `LinkBattleSession` (spec 2026-11-28-local-network-battle): request, hidden entries, party exchange,
//! lockstep turns checked by digest, and the result to save. No save change and no I/O: every method returns the
//! lines to send. A line that does not fit the current step is ignored.

use std::collections::BTreeMap;

use super::legality;
use super::message::{Action, BattleMessage, Decline, Rule, Size, Trainer};
use super::pokemon::GamePokemon;
use crate::battle::link::{Context, Engine, Side, pokemon_from};
use crate::battle::{Cx, Data, Fighter, Step};
use crate::l10n::Language;
use crate::pokemon::Random;
use crate::save::GameSave;

impl Size {
    /// How many Pokémon a player may enter from the party.
    pub fn allows_entry(self, count: usize) -> bool {
        match self {
            Size::Three => count == 3,
            Size::Six => count == 6,
            Size::Free => (1..=6).contains(&count),
        }
    }

    /// Whether a party of `count` can take part under this size at all.
    pub fn allows_party(self, count: usize) -> bool {
        match self {
            Size::Three => count >= 3,
            Size::Six => count == 6,
            Size::Free => count >= 1,
        }
    }
}

fn wire<T: serde::Serialize>(value: &T) -> String {
    serde_json::to_value(value)
        .ok()
        .and_then(|v| v.as_str().map(str::to_owned))
        .unwrap_or_default()
}

/// The battle version both apps advertise and compare: the macOS build whose engine `link-battles.json` was made
/// from (`CFBundleShortVersionString (CFBundleVersion)`). Regenerate the fixture and change this together; a Mac on
/// another build is listed as "버전 다름", and a desync voids the battle anyway.
pub const VERSION: &str = "0.4.6 (66)";

/// `LinkBattleParty.flatLevel` (battle_setup.c): only Pokémon above it are lowered.
const FLAT_LEVEL: i64 = 50;
const BATTLE_ONLY: [&str; 6] = [
    "battleSubstitute",
    "battleVanished",
    "battleTypes",
    "battleSpeciesName",
    "battleGender",
    "temporaryBattleForm",
];

/// `LinkBattleParty.prepared`: healed battle copies, or None when any Pokémon breaks the game's rules or the party
/// is empty. Verification runs at the real level first; flat lowers the level afterwards and keeps the moves.
pub fn prepared(party: &[GamePokemon], rule: Rule, data: &Data) -> Option<Vec<Fighter>> {
    if party.is_empty() {
        return None;
    }
    party
        .iter()
        .map(|original| {
            let mut pet = original.clone();
            for key in BATTLE_ONLY {
                pet.other.remove(key);
            }
            let checked = legality::verified(&pet, &data.catalog, data)?;
            let mut f = pokemon_from(data, &serde_json::to_value(&checked).ok()?)?;
            if rule == Rule::Flat && f.level > FLAT_LEVEL {
                let moves = f.moves.clone();
                f.level = FLAT_LEVEL;
                f.experience = FLAT_LEVEL * 100;
                f.experience_carry = None;
                f.progression_rest = None;
                f.refresh_stats(data, &mut Random(0), None, None);
                f.moves = moves;
            }
            f.status = None;
            f.hp = f.max_hp();
            for m in &mut f.moves {
                m.pp = m.max_pp;
            }
            Some(f)
        })
        .collect()
}

/// `LinkBattleOutcome`, for this player.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Outcome {
    Win,
    Loss,
    Draw,
}

impl Outcome {
    pub fn flipped(self) -> Outcome {
        match self {
            Outcome::Win => Outcome::Loss,
            Outcome::Loss => Outcome::Win,
            Outcome::Draw => Outcome::Draw,
        }
    }

    pub fn of(engine: &Engine) -> Option<Outcome> {
        match engine.outcome()? {
            "win" => Some(Outcome::Win),
            "loss" => Some(Outcome::Loss),
            _ => Some(Outcome::Draw),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ending {
    Declined,
    Cancelled,
    PeerCancelled,
    Disconnected,
    TimedOut,
    VersionMismatch,
    Desynced,
    RefusedParty,
    /// The other app ended the running battle with `cancel`: void, like a desync.
    PeerVoided,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Requesting,
    Incoming,
    ChoosingEntries,
    ExchangingParties,
    Battling,
    /// None: the last turn is resolved here but the other side's digest has not matched yet.
    Finished(Option<Outcome>),
    Ended(Ending),
}

#[derive(Clone, Debug)]
pub struct Session {
    pub id: String,
    pub peer: Trainer,
    pub rule: Rule,
    pub size: Size,
    pub side: Side,
    pub phase: Phase,
    pub decline_reason: Option<Decline>,
    pub is_ready: bool,
    pub engine: Option<Engine>,
    /// The steps of the latest resolution, replaced on each one.
    pub last_steps: Vec<Step>,
    /// Set when the other side says it saved this battle.
    pub peer_recorded: Option<String>,
    /// Counts resolutions, so the center sees new `last_steps`.
    pub resolutions: u64,
    me: Option<Trainer>,
    app_version: String,
    peer_version: String,
    seed_half: u64,
    peer_seed_half: u64,
    peer_ready: bool,
    entries: Option<Vec<GamePokemon>>,
    my_digests: BTreeMap<u64, String>,
    peer_digests: BTreeMap<u64, String>,
    result_handled: bool,
}

impl Session {
    pub fn requesting(
        peer: Trainer,
        me: Trainer,
        rule: Rule,
        size: Size,
        app_version: &str,
        id: String,
        seed_half: u64,
    ) -> Session {
        Session {
            id,
            peer,
            rule,
            size,
            side: Side::Requester,
            phase: Phase::Requesting,
            decline_reason: None,
            is_ready: false,
            engine: None,
            last_steps: Vec::new(),
            peer_recorded: None,
            resolutions: 0,
            me: Some(me),
            app_version: app_version.to_owned(),
            peer_version: app_version.to_owned(),
            seed_half,
            peer_seed_half: 0,
            peer_ready: false,
            entries: None,
            my_digests: BTreeMap::new(),
            peer_digests: BTreeMap::new(),
            result_handled: false,
        }
    }

    /// None unless `message` is a request.
    pub fn incoming(message: &BattleMessage, app_version: &str) -> Option<Session> {
        let BattleMessage::Request {
            trainer,
            battle_id,
            rule,
            size,
            app_version: peer_version,
            seed_half,
        } = message
        else {
            return None;
        };
        let mut s = Session::requesting(
            trainer.clone(),
            trainer.clone(),
            *rule,
            *size,
            app_version,
            battle_id.clone(),
            0,
        );
        s.me = None;
        s.peer_version = peer_version.clone();
        s.peer_seed_half = *seed_half;
        s.side = Side::Accepter;
        s.phase = Phase::Incoming;
        Some(s)
    }

    pub fn request_message(&self) -> Option<BattleMessage> {
        let me = self.me.clone().filter(|_| self.side == Side::Requester)?;
        Some(BattleMessage::Request {
            trainer: me,
            battle_id: self.id.clone(),
            rule: self.rule,
            size: self.size,
            app_version: self.app_version.clone(),
            seed_half: self.seed_half,
        })
    }

    /// False when the asking app is another version: accepting then only tells it so, and both end.
    pub fn peer_version_matches(&self) -> bool {
        self.peer_version == self.app_version
    }

    pub fn accept(&mut self, me: Trainer, seed_half: u64) -> Vec<BattleMessage> {
        if self.phase != Phase::Incoming {
            return Vec::new();
        }
        self.me = Some(me.clone());
        self.seed_half = seed_half;
        self.phase = if self.peer_version_matches() {
            Phase::ChoosingEntries
        } else {
            Phase::Ended(Ending::VersionMismatch)
        };
        vec![BattleMessage::Accept {
            trainer: me,
            app_version: self.app_version.clone(),
            seed_half,
        }]
    }

    pub fn decline(&mut self, reason: Decline) -> Vec<BattleMessage> {
        if self.phase != Phase::Incoming {
            return Vec::new();
        }
        self.phase = Phase::Ended(Ending::Declined);
        vec![BattleMessage::Decline { reason }]
    }

    /// Leaves before the battle starts; nothing is recorded. During the battle, leaving is `forfeit`.
    pub fn cancel(&mut self) -> Vec<BattleMessage> {
        if !self.is_before_battle() {
            return Vec::new();
        }
        self.phase = Phase::Ended(Ending::Cancelled);
        vec![BattleMessage::Cancel {}]
    }

    pub fn time_out(&mut self) {
        if self.phase == Phase::Requesting {
            self.phase = Phase::Ended(Ending::TimedOut);
        }
    }

    /// A battle without a settled result is void; a settled one stands.
    pub fn disconnected(&mut self) {
        if !matches!(self.phase, Phase::Finished(Some(_)) | Phase::Ended(_)) {
            self.phase = Phase::Ended(Ending::Disconnected);
        }
    }

    /// Entries breaking the size rule (or the game's rules) send nothing.
    pub fn enter(&mut self, cx: &Cx, entries: Vec<GamePokemon>) -> Vec<BattleMessage> {
        if self.phase != Phase::ChoosingEntries
            || self.is_ready
            || !self.size.allows_entry(entries.len())
            || prepared(&entries, self.rule, cx.d).is_none()
        {
            return Vec::new();
        }
        self.entries = Some(entries);
        self.is_ready = true;
        let mut lines = vec![BattleMessage::Ready {}];
        lines.extend(self.send_party_if_both_ready());
        lines
    }

    pub fn choose(&mut self, cx: &Cx, action: Action) -> Vec<BattleMessage> {
        let side = self.side;
        let Some(engine) = self.engine.as_mut() else {
            return Vec::new();
        };
        if self.phase != Phase::Battling || !engine.awaiting().contains(&side) {
            return Vec::new();
        }
        let (turn, step) = (engine.turn, engine.step);
        let steps = engine.apply(cx, action.clone(), side);
        // None with this side still awaited: the action was invalid and nothing changed.
        if steps.is_none() && engine.awaiting().contains(&side) {
            return Vec::new();
        }
        let mut lines = vec![BattleMessage::Action {
            turn: turn as i64,
            step: step as i64,
            action,
        }];
        lines.extend(self.resolved(cx, steps, turn));
        lines
    }

    /// Only while battling: once this side's last turn is resolved and its digest sent, the result is out of its hands.
    pub fn forfeit(&mut self) -> Vec<BattleMessage> {
        if self.phase != Phase::Battling {
            return Vec::new();
        }
        self.phase = Phase::Finished(Some(Outcome::Loss));
        vec![BattleMessage::Forfeit {}]
    }

    /// The result to record (id, peer, outcome, BP), until `saved` is called.
    pub fn result_to_save(&self) -> Option<(String, Trainer, Outcome, i64)> {
        let Phase::Finished(Some(outcome)) = self.phase else {
            return None;
        };
        if self.result_handled {
            return None;
        }
        let points = if outcome == Outcome::Win {
            self.engine.as_ref().map_or(0, Engine::viewer_battle_points)
        } else {
            0
        };
        Some((self.id.clone(), self.peer.clone(), outcome, points))
    }

    /// After trying to save `result_to_save`; only a saved result is announced.
    pub fn saved(&mut self, ok: bool) -> Vec<BattleMessage> {
        if self.result_to_save().is_none() {
            return Vec::new();
        }
        self.result_handled = true;
        if ok {
            vec![BattleMessage::Recorded {
                battle: self.id.clone(),
            }]
        } else {
            Vec::new()
        }
    }

    pub fn receive(&mut self, cx: &Cx, message: BattleMessage) -> Vec<BattleMessage> {
        match (message, self.phase) {
            (
                BattleMessage::Accept {
                    trainer,
                    app_version,
                    seed_half,
                },
                Phase::Requesting,
            ) if trainer.id.eq_ignore_ascii_case(&self.peer.id) => {
                self.peer_seed_half = seed_half;
                if app_version != self.app_version {
                    self.phase = Phase::Ended(Ending::VersionMismatch);
                    return vec![BattleMessage::Cancel {}];
                }
                self.phase = Phase::ChoosingEntries;
            }
            (BattleMessage::Decline { reason }, Phase::Requesting) => {
                self.decline_reason = Some(reason);
                self.phase = Phase::Ended(Ending::Declined);
            }
            (BattleMessage::Ready {}, Phase::ChoosingEntries) if !self.peer_ready => {
                self.peer_ready = true;
                return self.send_party_if_both_ready();
            }
            (BattleMessage::Party { pokemon }, Phase::ExchangingParties) => {
                return self.start(cx, &pokemon);
            }
            (BattleMessage::Action { turn, step, action }, Phase::Battling) => {
                let other = self.other();
                let Some(engine) = self.engine.as_mut() else {
                    return self.desync();
                };
                if turn != engine.turn as i64
                    || step != engine.step as i64
                    || !engine.awaiting().contains(&other)
                {
                    return self.desync();
                }
                let steps = engine.apply(cx, action, other);
                if steps.is_none() && engine.awaiting().contains(&other) {
                    return self.desync();
                }
                return self.resolved(cx, steps, turn as u64);
            }
            (BattleMessage::Digest { turn, digest }, Phase::Battling | Phase::Finished(None)) => {
                self.peer_digests.insert(turn as u64, digest);
                self.compare_digests();
            }
            (BattleMessage::Forfeit {}, Phase::Battling | Phase::Finished(None)) => {
                // A forfeit is sent only while its sender's battle runs, so it wins over a result not yet matched.
                self.phase = Phase::Finished(Some(Outcome::Win));
            }
            (BattleMessage::Recorded { battle }, Phase::Finished(Some(_)))
                if battle.eq_ignore_ascii_case(&self.id) =>
            {
                self.peer_recorded = Some(battle);
            }
            (BattleMessage::Cancel {}, _) if self.is_before_battle() => {
                self.phase = Phase::Ended(Ending::PeerCancelled);
            }
            (BattleMessage::Cancel {}, Phase::Battling | Phase::Finished(None)) => {
                self.phase = Phase::Ended(Ending::PeerVoided);
            }
            _ => {}
        }
        Vec::new()
    }

    pub fn is_before_battle(&self) -> bool {
        matches!(
            self.phase,
            Phase::Requesting | Phase::Incoming | Phase::ChoosingEntries | Phase::ExchangingParties
        )
    }

    fn other(&self) -> Side {
        match self.side {
            Side::Requester => Side::Accepter,
            Side::Accepter => Side::Requester,
        }
    }

    fn send_party_if_both_ready(&mut self) -> Vec<BattleMessage> {
        if !self.is_ready || !self.peer_ready {
            return Vec::new();
        }
        let Some(entries) = self.entries.clone() else {
            return Vec::new();
        };
        self.phase = Phase::ExchangingParties;
        vec![BattleMessage::Party { pokemon: entries }]
    }

    fn start(&mut self, cx: &Cx, party: &[GamePokemon]) -> Vec<BattleMessage> {
        let theirs = self
            .size
            .allows_entry(party.len())
            .then(|| prepared(party, self.rule, cx.d))
            .flatten();
        let mine = self
            .entries
            .as_deref()
            .and_then(|e| prepared(e, self.rule, cx.d));
        let (Some(me), Some(theirs), Some(mine)) = (self.me.clone(), theirs, mine) else {
            self.phase = Phase::Ended(Ending::RefusedParty);
            return vec![BattleMessage::Cancel {}];
        };
        let mine_first = self.side == Side::Requester;
        let context = Context {
            battle_id: self.id.clone(),
            requester: if mine_first { &me.id } else { &self.peer.id }.clone(),
            accepter: if mine_first { &self.peer.id } else { &me.id }.clone(),
            rule: wire(&self.rule),
            size: wire(&self.size),
        };
        let (requester, accepter) = if mine_first {
            (mine, theirs)
        } else {
            (theirs, mine)
        };
        self.engine = Some(Engine::new(
            cx,
            context,
            requester,
            accepter,
            self.seed_half ^ self.peer_seed_half,
            self.side,
            &self.peer.name,
        ));
        self.phase = Phase::Battling;
        Vec::new()
    }

    /// After a resolution: the digest once the turn (with its mid-turn choices) is over, or the battle ends.
    fn resolved(&mut self, cx: &Cx, steps: Option<Vec<Step>>, turn: u64) -> Vec<BattleMessage> {
        let (Some(steps), Some(engine)) = (steps, self.engine.as_ref()) else {
            return Vec::new();
        };
        let over = engine.outcome().is_some();
        let next_turn = engine.turn;
        let digest = engine.digest(cx.d);
        self.last_steps = steps;
        self.resolutions += 1;
        if !over && next_turn == turn {
            return Vec::new();
        }
        if over {
            self.phase = Phase::Finished(None);
        }
        self.my_digests.insert(turn, digest.clone());
        self.compare_digests();
        vec![BattleMessage::Digest {
            turn: turn as i64,
            digest,
        }]
    }

    fn compare_digests(&mut self) {
        let turns: Vec<u64> = self.my_digests.keys().copied().collect();
        for turn in turns {
            let Some(theirs) = self.peer_digests.get(&turn) else {
                continue;
            };
            if self.my_digests.get(&turn) != Some(theirs) {
                self.phase = Phase::Ended(Ending::Desynced);
                return;
            }
            self.my_digests.remove(&turn);
            self.peer_digests.remove(&turn);
            if self.phase == Phase::Finished(None)
                && let Some(engine) = self.engine.as_ref()
                && let Some(outcome) = Outcome::of(engine)
                && turn == engine.turn
            {
                self.phase = Phase::Finished(Some(if self.side == Side::Requester {
                    outcome
                } else {
                    outcome.flipped()
                }));
            }
        }
    }

    /// The other side sent a line that cannot happen in the same battle.
    fn desync(&mut self) -> Vec<BattleMessage> {
        self.phase = Phase::Ended(Ending::Desynced);
        vec![BattleMessage::Cancel {}]
    }
}

// MARK: - Words (`HGSSLinkBattleScreen`, `LinkBattlePresentation`)

pub fn rule_name(rule: Rule, l: Language) -> String {
    l.s(if rule == Rule::Single {
        "싱글배틀"
    } else {
        "플랫배틀"
    })
}

pub fn size_name(size: Size, l: Language) -> String {
    match size {
        Size::Three => "3vs3".into(),
        Size::Six => "6vs6".into(),
        Size::Free => l.s("자유"),
    }
}

pub fn incoming_text(s: &Session, l: Language) -> String {
    l.t(
        "{name}에게서 연락이 왔습니다.\n{mode}({size})을 시작하겠습니까?",
        &[
            ("name", &s.peer.name),
            ("mode", &rule_name(s.rule, l)),
            ("size", &size_name(s.size, l)),
        ],
    )
}

/// "3승 1패", with draws "3승 1패 1무".
pub fn totals_text(wins: u32, losses: u32, draws: u32, l: Language) -> String {
    let (w, lo, d) = (wins.to_string(), losses.to_string(), draws.to_string());
    if draws > 0 {
        l.t(
            "{wins}승 {losses}패 {draws}무",
            &[("wins", &w), ("losses", &lo), ("draws", &d)],
        )
    } else {
        l.t("{wins}승 {losses}패", &[("wins", &w), ("losses", &lo)])
    }
}

/// The score against one trainer; nothing yet is "첫 대전".
pub fn record_text(record: Option<&Record>, l: Language) -> String {
    match record {
        Some(r) if r.wins + r.losses + r.draws > 0 => totals_text(r.wins, r.losses, r.draws, l),
        _ => l.s("첫 대전"),
    }
}

pub fn result_text(outcome: Outcome, peer: &str, me: &str, l: Language) -> String {
    let v = [("me", me), ("name", peer)];
    match outcome {
        Outcome::Win => l.t("{me|은/는} {name}에게 이겼다!", &v),
        Outcome::Loss => l.t("{me|은/는} {name}에게 졌다!", &v),
        Outcome::Draw => l.t("{me|은/는} {name|과/와} 비겼다!", &v),
    }
}

/// The original "Three Pokémon are needed." line for a size the party is too small for.
pub fn party_needed(size: Size, l: Language) -> String {
    l.s(if size == Size::Six {
        "포켓몬이 6마리 필요합니다."
    } else {
        "포켓몬이 3마리 필요합니다."
    })
}

/// Both apps must run the same build; the other side may be a Mac or a Windows PC.
pub fn version_text(l: Language) -> String {
    l.s("대전하려면 두 기기 모두 같은 버전으로 업데이트해 주세요.")
}

pub fn ending_text(ending: Ending, s: &Session, l: Language) -> String {
    let name = s.peer.name.as_str();
    let v = [("name", name)];
    match ending {
        Ending::Declined => match s.decline_reason {
            Some(Decline::NotEnoughPokemon) => {
                l.t("{name}의 포켓몬 수가 이 규칙에 맞지 않아요.", &v)
            }
            Some(Decline::Busy) => l.t("{name|은/는} 지금 대전할 수 없어요.", &v),
            Some(Decline::Unavailable) => l.s("지금은 신청할 수 없어요."),
            Some(Decline::RetryLater) => l.s("잠시 후 다시 신청해 주세요."),
            _ => l.t("{name}에게 거절당했습니다...", &v),
        },
        Ending::Cancelled => l.s("대전을 그만두었어요."),
        Ending::PeerCancelled => l.t("{name|이/가} 대전을 그만두었어요.", &v),
        Ending::Disconnected if s.engine.is_none() => {
            l.s("연결이 끊어졌어요.\n아무것도 바뀌지 않았어요.")
        }
        Ending::Disconnected => l.s("연결이 끊어졌어요. 이번 대전은 기록하지 않았어요."),
        Ending::TimedOut => l.s("답이 없어서 신청을 거두었어요."),
        Ending::VersionMismatch => version_text(l),
        Ending::Desynced => l.s("두 기기의 대전 결과가 달라 이번 대전은 기록하지 않았어요."),
        Ending::RefusedParty => l.t(
            "{name}의 포켓몬이 규칙에 맞지 않아요.\n대전을 끝내고 이 트레이너를 차단했어요.",
            &v,
        ),
        Ending::PeerVoided => l.t(
            "{name}의 기기에서 대전을 이어 갈 수 없어 이번 대전은 기록하지 않았어요.",
            &v,
        ),
    }
}

/// The Colosseum explanation (msg_0046 6, Single and Flat only) and one line for each size.
pub fn explanation(l: Language) -> Vec<String> {
    [
        "싱글배틀은 포켓몬을 1마리 이상 가진\n두 트레이너가 하는 배틀입니다.",
        "트레이너마다 한 번에\n포켓몬 1마리로 싸웁니다.",
        "플랫배틀은 레벨 50을 넘는\n포켓몬을 위한 배틀입니다.",
        "모든 포켓몬이 배틀 동안\n레벨 50이 됩니다.",
        "3vs3은 각자 포켓몬 3마리로 배틀합니다.",
        "6vs6은 각자 포켓몬 6마리로 배틀합니다.",
        "자유는 각자 포켓몬 1~6마리로 배틀합니다.\n두 트레이너의 수가 달라도 됩니다.",
    ]
    .iter()
    .map(|t| l.s(t))
    .collect()
}

/// A win the battle itself did not decide: the other trainer forfeited.
pub fn peer_forfeited(s: &Session) -> bool {
    if s.phase != Phase::Finished(Some(Outcome::Win)) {
        return false;
    }
    let decided = s.engine.as_ref().and_then(Outcome::of).map(|o| {
        if s.side == Side::Accepter {
            o.flipped()
        } else {
            o
        }
    });
    decided != Some(Outcome::Win)
}

/// The lines read before the battle closes (msg_0197 785–789, 956; the BP line; msg_0583 0 after a first record).
pub fn ending_pages(
    s: &Session,
    me: &str,
    first_record: bool,
    points: i64,
    l: Language,
) -> Vec<String> {
    match s.phase {
        Phase::Finished(Some(outcome)) => {
            let mut pages = Vec::new();
            if peer_forfeited(s) {
                pages.push(l.t("{name|이/가} 승부를 포기했다!", &[("name", &s.peer.name)]));
            }
            pages.push(result_text(outcome, &s.peer.name, me, l));
            if points > 0 {
                pages.push(l.t(
                    "{me|은/는} {points} BP를 받았다!",
                    &[("me", me), ("points", &points.to_string())],
                ));
            }
            if first_record {
                pages.push(l.s("통신대전 횟수와 결과 같은 대전 기록은"));
                pages.push(l.s("트레이너 카드 뒷면에 기록됩니다."));
            }
            pages
        }
        Phase::Ended(ending) => vec![ending_text(ending, s, l)],
        _ => Vec::new(),
    }
}

/// This side has chosen (or sent its last digest) and waits on the other trainer.
pub fn is_waiting(s: &Session) -> bool {
    match s.phase {
        Phase::Battling => s
            .engine
            .as_ref()
            .is_some_and(|e| !e.awaiting().contains(&s.side)),
        Phase::Finished(None) => true,
        _ => false,
    }
}

// MARK: - The record (`LinkBattleRecord.swift`)

/// The running score against one trainer, kept by that trainer's ID; the name is only the latest one seen.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct Record {
    pub name: String,
    pub wins: u32,
    pub losses: u32,
    pub draws: u32,
    /// Unix seconds.
    pub last_battle_at: i64,
}

/// A result saved here whose other side has not said it saved too.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct Unconfirmed {
    pub id: String,
    pub peer: String,
    pub outcome: Outcome,
    /// BP this win added, taken back with the result.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub battle_points: Option<u32>,
}

pub const HISTORY_LIMIT: usize = 16;

fn add_points(save: &mut GameSave, points: i64) {
    let total = i64::from(save.battle_points) + points;
    save.battle_points = total.clamp(0, i64::from(crate::shop::MAXIMUM_BATTLE_POINTS)) as u32;
}

/// `recordLinkBattle`: adds one result. False, changing nothing, when this battle is already counted.
pub fn record(
    save: &mut GameSave,
    id: &str,
    peer: &Trainer,
    outcome: Outcome,
    now: i64,
    points: i64,
) -> bool {
    if save
        .recent_link_battle_ids
        .iter()
        .any(|r| r.eq_ignore_ascii_case(id))
    {
        return false;
    }
    let entry = save
        .link_battle_records
        .entry(peer.id.clone())
        .or_insert_with(|| Record {
            name: peer.name.clone(),
            wins: 0,
            losses: 0,
            draws: 0,
            last_battle_at: now,
        });
    entry.name = peer.name.clone();
    entry.last_battle_at = now;
    match outcome {
        Outcome::Win => entry.wins += 1,
        Outcome::Loss => entry.losses += 1,
        Outcome::Draw => entry.draws += 1,
    }
    // Only a win pays, once per battle ID (the recent list refuses a repeat).
    let before = save.battle_points;
    if outcome == Outcome::Win {
        add_points(save, points);
    }
    let paid = save.battle_points - before;
    save.unconfirmed_link_battles.push(Unconfirmed {
        id: id.to_owned(),
        peer: peer.id.clone(),
        outcome,
        battle_points: (paid > 0).then_some(paid),
    });
    save.recent_link_battle_ids.push(id.to_owned());
    let over = save
        .recent_link_battle_ids
        .len()
        .saturating_sub(HISTORY_LIMIT);
    save.recent_link_battle_ids.drain(..over);
    true
}

/// The other side saved it too; the result stays.
pub fn confirm(save: &mut GameSave, id: &str) {
    save.unconfirmed_link_battles
        .retain(|e| !e.id.eq_ignore_ascii_case(id));
}

/// The other side did not save it: take back this one result.
pub fn retract(save: &mut GameSave, id: &str) {
    let Some(at) = save
        .unconfirmed_link_battles
        .iter()
        .position(|e| e.id.eq_ignore_ascii_case(id))
    else {
        return;
    };
    let entry = save.unconfirmed_link_battles.remove(at);
    add_points(save, -i64::from(entry.battle_points.unwrap_or(0)));
    // The ID stays in the recent list: it keeps being refused as a duplicate.
    if let Some(r) = save.link_battle_records.get_mut(&entry.peer) {
        match entry.outcome {
            Outcome::Win => r.wins = r.wins.saturating_sub(1),
            Outcome::Loss => r.losses = r.losses.saturating_sub(1),
            Outcome::Draw => r.draws = r.draws.saturating_sub(1),
        }
    }
}

/// "Did this battle get saved on your side?" A battle older than the last sixteen is answered as saved.
pub fn has_recorded(save: &GameSave, id: &str) -> bool {
    save.recent_link_battle_ids
        .iter()
        .any(|r| r.eq_ignore_ascii_case(id))
        || save.recent_link_battle_ids.len() >= HISTORY_LIMIT
}

/// `linkBattleTotals`: wins, losses, draws.
pub fn totals(save: &GameSave) -> (u32, u32, u32) {
    save.link_battle_records.values().fold((0, 0, 0), |t, r| {
        (t.0 + r.wins, t.1 + r.losses, t.2 + r.draws)
    })
}

/// `LinkBattleBlocker.message`: why a nearby battle cannot start now.
pub fn blocker(save: &GameSave) -> Option<&'static str> {
    use super::trade::Rejection;
    Some(match super::rules::block(save)? {
        Rejection::NoTrainerCard => "트레이너 카드를 먼저 만들어 주세요.",
        Rejection::BattleInProgress => "배틀 중이에요.\n배틀을 마친 뒤 대전해 주세요.",
        Rejection::NicknamePending => "잡은 포켓몬에게\n별명을 줄지 먼저 골라 주세요.",
        Rejection::EvolutionPending => "진화할 포켓몬이 있어요.\n진화 화면을 먼저 마쳐 주세요.",
        _ => return None,
    })
}

/// The answer to a reconciliation query (`battleOutcome(id, recorded: nil)`), from the save's recent battle IDs.
pub fn answer(message: &BattleMessage, save: &GameSave) -> Option<BattleMessage> {
    let BattleMessage::BattleOutcome {
        battle,
        recorded: None,
    } = message
    else {
        return None;
    };
    Some(BattleMessage::BattleOutcome {
        battle: battle.clone(),
        recorded: Some(has_recorded(save, battle)),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::link::pokemon_json;
    use crate::l10n::Language;
    use serde_json::Value;

    fn cases() -> Vec<Value> {
        let path = format!(
            "{}/data/fixtures/link-battles.json",
            env!("CARGO_MANIFEST_DIR")
        );
        serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json")
    }

    fn cx(data: &Data) -> Cx<'_> {
        Cx {
            d: data,
            lang: Language::Korean,
            link: true,
            mirrored: false,
            foe: None,
        }
    }

    fn raw(case: &Value, key: &str) -> Vec<GamePokemon> {
        serde_json::from_value(case[key].clone()).expect("party")
    }

    /// The worn saved party comes out healed (and for flat, lowered) exactly as the macOS app prepares it.
    #[test]
    fn parties_are_prepared_as_on_macos() {
        let data = Data::load();
        for case in cases() {
            let rule: Rule = serde_json::from_value(case["context"]["rule"].clone()).expect("rule");
            for (raw_key, key) in [("requesterRaw", "requester"), ("accepterRaw", "accepter")] {
                let ours = prepared(&raw(&case, raw_key), rule, &data).expect("prepared");
                let theirs: Vec<Value> = case[key].as_array().cloned().unwrap_or_default();
                assert_eq!(ours.len(), theirs.len());
                for (f, v) in ours.iter().zip(&theirs) {
                    let expected = pokemon_json(&data, &pokemon_from(&data, v).expect("reads"));
                    assert_eq!(pokemon_json(&data, f), expected, "{} {key}", case["name"]);
                }
            }
        }
    }

    fn trainer(id: &str, name: &str) -> Trainer {
        serde_json::from_value(serde_json::json!({"id": id, "name": name, "appearance": "male"}))
            .expect("trainer")
    }

    /// The first valid choice for `side`: a replacement mid-turn, otherwise a move.
    fn pick(engine: &Engine, side: Side) -> Vec<Action> {
        let shown = engine.viewer_game();
        let party: Vec<String> = shown
            .party
            .iter()
            .filter(|p| p.hp > 0 && p.id != shown.active)
            .map(|p| p.id.clone())
            .collect();
        let _ = side;
        let mut out: Vec<Action> = party
            .into_iter()
            .map(|id| Action::Replacement { _0: id })
            .collect();
        out.extend((0..4).map(|slot| Action::Move { slot }));
        out
    }

    /// Two sessions talk only through their lines: request, entries, the whole battle, digests and the record.
    #[test]
    fn two_apps_battle_to_a_settled_result() {
        let data = Data::load();
        let cx = cx(&data);
        let case = &cases()[0];
        let a = trainer("00000000-0000-4000-8000-0000000000A1", "Ethan");
        let b = trainer("00000000-0000-4000-8000-0000000000B2", "Lyra");
        let mut req = Session::requesting(
            b.clone(),
            a.clone(),
            Rule::Single,
            Size::Three,
            "0.3.11",
            "00000000-0000-4000-8000-000000000401".into(),
            11,
        );
        let mut acc = Session::incoming(&req.request_message().expect("request"), "0.3.11")
            .expect("incoming");
        assert_eq!(acc.phase, Phase::Incoming);
        let mut to_req = acc.accept(b.clone(), 22);
        let mut to_acc = Vec::new();
        let pump = |req: &mut Session,
                    acc: &mut Session,
                    to_req: &mut Vec<BattleMessage>,
                    to_acc: &mut Vec<BattleMessage>| {
            while !to_req.is_empty() || !to_acc.is_empty() {
                for m in std::mem::take(to_req) {
                    to_acc.extend(req.receive(&cx, m));
                }
                for m in std::mem::take(to_acc) {
                    to_req.extend(acc.receive(&cx, m));
                }
            }
        };
        pump(&mut req, &mut acc, &mut to_req, &mut to_acc);
        assert_eq!(req.phase, Phase::ChoosingEntries);
        to_acc.extend(req.enter(&cx, raw(case, "requesterRaw")));
        to_req.extend(acc.enter(&cx, raw(case, "accepterRaw")));
        pump(&mut req, &mut acc, &mut to_req, &mut to_acc);
        assert_eq!(req.phase, Phase::Battling);
        assert_eq!(acc.phase, Phase::Battling);
        for _ in 0..400 {
            if req.phase != Phase::Battling && acc.phase != Phase::Battling {
                break;
            }
            for (session, out) in [(&mut req, &mut to_acc), (&mut acc, &mut to_req)] {
                let side = session.side;
                let Some(engine) = session.engine.as_ref() else {
                    continue;
                };
                if session.phase != Phase::Battling || !engine.awaiting().contains(&side) {
                    continue;
                }
                for action in pick(engine, side) {
                    let lines = session.choose(&cx, action);
                    if !lines.is_empty() {
                        out.extend(lines);
                        break;
                    }
                }
            }
            pump(&mut req, &mut acc, &mut to_req, &mut to_acc);
        }
        let (Phase::Finished(Some(mine)), Phase::Finished(Some(theirs))) = (req.phase, acc.phase)
        else {
            panic!("{:?} {:?}", req.phase, acc.phase);
        };
        assert_eq!(theirs, mine.flipped());
        let (_, peer, outcome, points) = req.result_to_save().expect("result");
        assert_eq!((peer.name.as_str(), outcome), ("Lyra", mine));
        assert!(outcome != Outcome::Win || (3..=9).contains(&points));
        to_acc.extend(req.saved(true));
        pump(&mut req, &mut acc, &mut to_req, &mut to_acc);
        assert_eq!(acc.peer_recorded.as_deref(), Some(req.id.as_str()));
        assert!(req.result_to_save().is_none());
    }

    /// A line that cannot happen in the same battle voids it on both sides.
    #[test]
    fn an_impossible_action_desyncs() {
        let data = Data::load();
        let cx = cx(&data);
        let case = &cases()[0];
        let a = trainer("00000000-0000-4000-8000-0000000000A1", "Ethan");
        let b = trainer("00000000-0000-4000-8000-0000000000B2", "Lyra");
        let mut req =
            Session::requesting(b.clone(), a, Rule::Single, Size::Three, "1", "x".into(), 1);
        let mut acc = Session::incoming(&req.request_message().expect("request"), "1").expect("in");
        for m in acc.accept(b, 2) {
            req.receive(&cx, m);
        }
        let mut lines = req.enter(&cx, raw(case, "requesterRaw"));
        lines.extend(acc.enter(&cx, raw(case, "accepterRaw")));
        let (to_acc, to_req): (Vec<_>, Vec<_>) = (lines[..1].to_vec(), lines[1..].to_vec());
        let mut back = Vec::new();
        for m in to_acc {
            back.extend(acc.receive(&cx, m));
        }
        for m in to_req.into_iter().chain(back) {
            for r in req.receive(&cx, m) {
                acc.receive(&cx, r);
            }
        }
        assert_eq!(req.phase, Phase::Battling);
        let reply = req.receive(
            &cx,
            BattleMessage::Action {
                turn: 7,
                step: 0,
                action: Action::Move { slot: 0 },
            },
        );
        assert_eq!(req.phase, Phase::Ended(Ending::Desynced));
        assert_eq!(reply, vec![BattleMessage::Cancel {}]);
        acc.receive(&cx, BattleMessage::Cancel {});
        assert_eq!(acc.phase, Phase::Ended(Ending::PeerVoided));
    }

    /// Wrong sizes and other versions never start a battle.
    #[test]
    fn sizes_and_versions_are_checked() {
        assert!(Size::Three.allows_entry(3) && !Size::Three.allows_entry(2));
        assert!(Size::Six.allows_party(6) && !Size::Six.allows_party(5));
        assert!(Size::Free.allows_entry(1) && !Size::Free.allows_entry(7));
        let a = trainer("00000000-0000-4000-8000-0000000000A1", "Ethan");
        let b = trainer("00000000-0000-4000-8000-0000000000B2", "Lyra");
        let req = Session::requesting(b.clone(), a, Rule::Flat, Size::Six, "1.0", "x".into(), 1);
        let mut acc =
            Session::incoming(&req.request_message().expect("request"), "2.0").expect("in");
        assert!(!acc.peer_version_matches());
        acc.accept(b, 2);
        assert_eq!(acc.phase, Phase::Ended(Ending::VersionMismatch));
    }
}

#[cfg(test)]
mod version_tests {
    /// `VERSION` follows the macOS app's `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`.
    #[test]
    fn the_battle_version_is_the_macos_build() {
        let path = format!(
            "{}/../macos/Projects/App/Project.swift",
            env!("CARGO_MANIFEST_DIR")
        );
        let Ok(project) = std::fs::read_to_string(path) else {
            return;
        };
        let value = |key: &str| {
            let at = project.find(&format!("\"{key}\": \"")).expect("key") + key.len() + 5;
            project[at..]
                .split('"')
                .next()
                .unwrap_or_default()
                .to_owned()
        };
        let expected = format!(
            "{} ({})",
            value("MARKETING_VERSION"),
            value("CURRENT_PROJECT_VERSION")
        );
        assert_eq!(super::VERSION, expected);
    }
}

#[cfg(test)]
mod record_tests {
    use super::*;

    fn peer() -> Trainer {
        serde_json::from_value(serde_json::json!({"id": "00000000-0000-4000-8000-0000000000B2", "name": "Lyra", "appearance": "female"}))
            .expect("trainer")
    }

    /// `LinkBattleRecordTests`: a win pays once, a retraction takes the BP and the count back, the ID stays refused.
    #[test]
    fn a_result_is_recorded_once_and_can_be_taken_back() {
        let mut save = GameSave::default();
        assert!(record(&mut save, "a", &peer(), Outcome::Win, 10, 7));
        assert!(!record(&mut save, "a", &peer(), Outcome::Win, 11, 7));
        assert_eq!((save.battle_points, totals(&save)), (7, (1, 0, 0)));
        assert!(has_recorded(&save, "A"));
        retract(&mut save, "a");
        assert_eq!((save.battle_points, totals(&save)), (0, (0, 0, 0)));
        assert!(!record(&mut save, "a", &peer(), Outcome::Win, 12, 7));
        assert!(record(&mut save, "b", &peer(), Outcome::Loss, 12, 7));
        confirm(&mut save, "b");
        assert!(save.unconfirmed_link_battles.is_empty());
        assert_eq!(totals(&save), (0, 1, 0));
        for i in 0..20 {
            record(&mut save, &format!("x{i}"), &peer(), Outcome::Draw, 13, 0);
        }
        assert_eq!(save.recent_link_battle_ids.len(), HISTORY_LIMIT);
        assert!(has_recorded(&save, "never"));
    }
}
