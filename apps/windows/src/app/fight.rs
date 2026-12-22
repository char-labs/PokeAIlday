//! The wild battle inside the game panel: the two-screen view, its keys, the page playback and the pictures a
//! worker reads for it. The rules run in `adventure::command` on the pet window's save.

use super::starter::resource_root;
use pokeailday::adventure::{Page, Side};
use pokeailday::battle::TrainerAppearance;
use pokeailday::canvas::{Canvas, Image};
use pokeailday::l10n::Language;
use pokeailday::ui::battle::{self, Commands, Fighter, Mode, MoveButton, Numbers, Picture, Scene};
use pokeailday::ui::battle_party::{self, Picker, Select, SelectAction};
use pokeailday::ui::entrance::{self, Timeline};
use pokeailday::ui::gym_cut_in;
use pokeailday::ui::keys::Key;
use pokeailday::ui::text::Fonts;
use std::collections::{HashMap, VecDeque};
use std::rc::Rc;

/// Every page stays this long unless Enter turns it.
/// A page that plays a `Motion` stays until it ends and then this long (`page_ms`).
pub const PAGE_MS: u32 = 1_200;
/// After a page's motion, the text stays this long before the next page.
const AFTER_MOTION_MS: u32 = 400;
/// `LocalMoveTimeline` ticks per second.
pub const TICKS: f64 = 30.0;

const BACKDROP: &str = "HGSSBattlefieldArtwork/battlefield-general-0.png";
const SHADOW: &str = "HGSSPictureEffects/shadow.png";
const COMMANDS: &str = "HGSSBattlePartyArtwork/command-backdrop.png";
const METADATA: &str = "HGSSPokemonPictureMetadata/HGSSPokemonPictureMetadata.json";
const MANIFEST: &str = "HGSSGymLeaderArtwork/gym-leader-artwork-manifest.json";

/// What follows the last page.
#[derive(Clone, Debug, PartialEq)]
pub enum After {
    /// The battle goes on: the command screen.
    Command,
    /// It ended: show this, then leave (`true`: to the main menu, as after running).
    Leave(String, bool),
    /// A nearby battle waits on the other trainer: this line stays until their choice arrives (msg_0197 923).
    Wait(String),
}

pub struct View {
    pub player: Side,
    pub opponent: Side,
    pages: VecDeque<Page>,
    /// The page on screen while text plays.
    pub page: Option<Page>,
    pub after: After,
    pub mode: Mode,
    pub selected: usize,
    /// The ending line is up; the next beat leaves.
    pub leaving: Option<bool>,
    /// The page on screen is `After::Wait`'s line, not a step.
    holding: bool,
    /// A nearby battle: Run asks to forfeit, the Bag is refused, and steps arrive while the view plays.
    pub link: bool,
    /// Party ids and sides in save order, the one in battle, and a fainted lead awaiting a replacement.
    pub roster: Vec<(String, Side)>,
    pub active: String,
    pub forced: bool,
    /// The active Pokémon is held in (`playerSwitchTrapped`): 교체한다 shows line 78 on a voluntary switch.
    pub trapped: bool,
    /// `battleMenu = "party"`: the picker, and the select screen for the chosen slot.
    pub party: Option<PartyScreen>,
    /// `MoveLearningPanel(inBattle: true)` for roster slot `.0`, over the page that offered the move.
    pub learn: Option<(usize, pokeailday::ui::learn::Learn)>,
    /// A gym battle: Run asks to forfeit and reads 포기.
    pub gym: bool,
    /// A gauge trainer's class name: named alone in the entrance; 도망 stays and is refused.
    pub trainer: Option<String>,
    /// When the page on screen started, for its `Motion`.
    started: std::time::Instant,
    /// The named opponent (a Gym Leader, Green, Red or a Johto boss): the gym id and the name.
    pub named: Option<(&'static str, String)>,
    /// `HGSSGymCutInOverlay` before the battle: the leader, when it started and reduced motion.
    pub cut_in: Option<(gym_cut_in::Leader, std::time::Instant, bool)>,
    /// The gym battle ended: the gym, its leader and whether the player won, shown with the ending line.
    pub result: Option<(usize, String, bool)>,
    result_shown: bool,
    /// The party member whose level-up page just went up (`.pokemon([recipient], surface: .battle)`).
    pub grown: Option<String>,
    /// `BattleShownHPCheck`: the player's HP the HUD last drew, noted while drawing.
    shown: std::cell::RefCell<Option<Shown>>,
    /// Opponents (dex, name) already reported, once each.
    reported: Vec<(u32, String)>,
    /// `battle_hp_display_mismatch` for the panel to record.
    pub mismatch: Option<pokeailday::analytics::Event>,
    language: Language,
    /// `BattleEntranceTimeline` before the first command.
    pub entrance: Option<Entrance>,
    /// Reduced motion: an original move animation holds its middle frame.
    reduced: bool,
    /// The turn's original move animations, and whether a worker is simulating them.
    effects: Option<Effects>,
    effects_pending: bool,
}

use pokeailday::particle::moves::{Effects, Key as EffectKey};

/// The original animation a page's motion waits for or plays.
fn effect_key(m: &pokeailday::adventure::Motion) -> Option<EffectKey> {
    m.effect?;
    Some((m.move_id?, m.player_acts, m.variant))
}

/// The battle start: its timeline, when it started (once its pictures are read and after the cut-in), the
/// leader's id and the player's picture.
pub struct Entrance {
    timeline: Timeline,
    start: Option<std::time::Instant>,
    pub leader: Option<&'static str>,
    pub female: bool,
    /// BATTLE_ANIMATION_SHINY for the shiny sides, read with the first pictures.
    sparkle: Option<pokeailday::particle::moves::Sparkle>,
    sparkle_asked: bool,
}

pub struct PartyScreen {
    pub picker: Picker,
    pub select: Option<(usize, Select)>,
}

/// The player's Pokémon and HP the battle HUD drew, and on which screen (`BattleShownHPCheck.Shown`).
#[derive(Clone)]
struct Shown {
    dex: u32,
    name: String,
    hp: u32,
    source: &'static str,
}

/// What the panel should do after a key or a beat.
#[derive(Clone, Debug, PartialEq)]
pub enum Action {
    Command(pokeailday::adventure::Command),
    /// Leave the battle: to the main menu (`true`) or the meadow.
    Leave(bool),
    /// `battleMenu = "bag"`.
    Bag,
    /// 능력치를 본다 / 기술을 본다 on party slot `.0` (`.1`: the moves page).
    Summary(usize, bool),
    /// A page offers move `.1` to party member `.0` (an id).
    Offer(String, u16),
    /// The answer in `MoveLearningPanel`.
    Learned(pokeailday::ui::learn::Action),
}

impl View {
    pub fn new(player: Side, opponent: Side, language: Language) -> View {
        View {
            player,
            opponent,
            pages: VecDeque::new(),
            page: None,
            after: After::Command,
            mode: Mode::Main,
            selected: 0,
            leaving: None,
            holding: false,
            link: false,
            roster: Vec::new(),
            active: String::new(),
            forced: false,
            trapped: false,
            party: None,
            learn: None,
            gym: false,
            trainer: None,
            started: std::time::Instant::now(),
            named: None,
            cut_in: None,
            result: None,
            result_shown: false,
            grown: None,
            shown: std::cell::RefCell::new(None),
            reported: Vec::new(),
            mismatch: None,
            language,
            entrance: None,
            reduced: false,
            effects: None,
            effects_pending: false,
        }
    }

    /// The moves of the queued pages whose original animation is not simulated yet, asked once per turn.
    pub fn move_request(&mut self) -> Option<Vec<EffectKey>> {
        if self.effects_pending {
            return None;
        }
        let mut keys: Vec<EffectKey> = self
            .page
            .iter()
            .chain(&self.pages)
            .filter_map(|p| p.motion.as_ref())
            .filter(|m| m.original.is_none())
            .filter_map(effect_key)
            .collect();
        keys.sort();
        keys.dedup();
        if keys.is_empty() {
            return None;
        }
        self.effects_pending = true;
        Some(keys)
    }

    /// The worker simulated the turn's animations (`None`: the catalog could not be read). A move without an
    /// original script keeps the generic effect; the page on screen restarts its clock with the animation.
    pub fn moves_arrived(&mut self, effects: Option<Effects>) {
        self.effects_pending = false;
        let current = self
            .page
            .as_ref()
            .and_then(|p| p.motion.as_ref())
            .filter(|m| m.original.is_none())
            .and_then(effect_key);
        for page in self.page.iter_mut().chain(self.pages.iter_mut()) {
            let Some(m) = page.motion.as_mut().filter(|m| m.original.is_none()) else {
                continue;
            };
            let Some(key) = effect_key(m) else { continue };
            match effects.as_ref().and_then(|e| e.duration(key)) {
                Some(frames) => m.original = Some(frames.max(1) as u32),
                None => m.move_id = None,
            }
        }
        if current.is_some() && self.motion_waits().is_none() {
            self.started = std::time::Instant::now();
        }
        if effects.is_some() {
            self.effects = effects;
        }
    }

    /// The page on screen waits for its original animation (`Some`), holding its first frame.
    fn motion_waits(&self) -> Option<()> {
        let m = self.page.as_ref()?.motion.as_ref()?;
        (self.effects_pending && m.original.is_none() && effect_key(m).is_some()).then_some(())
    }

    /// Plays `BattleEntranceTimeline` before the command screen. `gym`: the leader's id and both parties' balls.
    pub fn begin_entrance(
        &mut self,
        reduced: bool,
        female: bool,
        gym: Option<(&'static str, [entrance::Ball; 6], [entrance::Ball; 6])>,
    ) {
        self.reduced = reduced;
        let timeline = Timeline::new(
            reduced,
            self.player.hp > 0,
            self.opponent.hp == 0,
            gym.map(|(_, opponent_balls, player_balls)| entrance::Gym {
                intro: Vec::new(),
                opponent_balls,
                player_balls,
            }),
        );
        self.entrance = Some(Entrance {
            timeline,
            start: None,
            leader: gym.map(|g| g.0),
            female,
            sparkle: None,
            sparkle_asked: reduced,
        });
    }

    /// The shiny sides (player, opponent) whose sparkle the next read should simulate, asked once.
    pub fn sparkle_request(&mut self) -> Option<[bool; 2]> {
        let shiny = [self.player.shiny, self.opponent.shiny];
        let e = self.entrance.as_mut()?;
        if e.sparkle_asked || e.start.is_some() || !shiny.iter().any(|s| *s) {
            return None;
        }
        e.sparkle_asked = true;
        Some(shiny)
    }

    /// The pictures arrived: the battle start runs from now, or from the cut-in's end, with the leader's intro.
    pub fn art_arrived(
        &mut self,
        art: &Art,
        sparkle: Option<pokeailday::particle::moves::Sparkle>,
    ) {
        let cut_in_left = self.cut_in_left();
        let Some(e) = &mut self.entrance else { return };
        if e.start.is_some() {
            return;
        }
        if let Some(catalog) = &art.entry {
            e.timeline.player_entry = catalog.duration(self.player.dex, true);
            e.timeline.opponent_entry = catalog.duration(self.opponent.dex, false);
        }
        if let Some(sparkle) = sparkle {
            e.timeline.player_sparkle = sparkle.duration(true);
            e.timeline.opponent_sparkle = sparkle.duration(false);
            e.sparkle = Some(sparkle);
        }
        if let (Some(leader), Some(gym), Some(manifest)) =
            (e.leader, &mut e.timeline.gym, &art.manifest)
            && let Some((_, intro)) = manifest.leader(leader)
        {
            gym.intro = intro.to_vec();
        }
        e.start = Some(std::time::Instant::now() + cut_in_left);
    }

    /// What is left of the cut-in.
    fn cut_in_left(&self) -> std::time::Duration {
        let Some(tick) = self.cut_in_tick() else {
            return std::time::Duration::ZERO;
        };
        let total = self.cut_in_total();
        std::time::Duration::from_secs_f64(f64::from(total - tick) / 60.0)
    }

    /// The battle start's 60 Hz tick while it plays (0 while its pictures are read or the cut-in plays).
    fn entrance_tick(&self) -> Option<i64> {
        let e = self.entrance.as_ref()?;
        let tick = e
            .start
            .map_or(0, |s| (s.elapsed().as_secs_f64() * 60.0) as i64);
        (tick < e.timeline.total()).then_some(tick)
    }

    /// The battle start has ended: drop it.
    fn settle_entrance(&mut self) {
        if self.entrance.is_some() && self.entrance_tick().is_none() {
            self.entrance = None;
        }
    }

    /// The ticks the page on screen animates: its move timeline or its defeat fade.
    fn ticks(&self) -> u32 {
        let Some(page) = &self.page else {
            return 0;
        };
        let motion = page.motion.as_ref().map_or(0, |m| m.duration());
        let experience = page.experience.map_or(0, |(from, to)| {
            pokeailday::adventure::experience_ticks(from, to)
        });
        // `LocalTrainerVictoryPresentation.slideFrames` at 60 Hz, in this clock's 30 Hz ticks.
        let slide = page
            .trainer
            .as_ref()
            .filter(|_| !self.reduced)
            .map_or(0, |(a, _)| match a {
                TrainerAppearance::Leaving => battle::TRAINER_EXIT_FRAMES,
                a if battle::trainer_slides(*a) => battle::TRAINER_SLIDE_FRAMES,
                _ => 0,
            } as u32)
            .div_ceil(2);
        motion
            .max(page.stage.map_or(0, pokeailday::adventure::defeat_ticks))
            .max(experience)
            .max(slide)
    }

    /// `LocalTrainerVictoryPresentation.frame`: the page's trainer, the battle-start frame that stages them and
    /// whether the message is still blank. None during the battle start and on the recovery screens.
    fn trainer_stage(&self) -> Option<(&str, entrance::Frame, bool)> {
        if self.entrance_tick().is_some() {
            return None;
        }
        let page = self.page.as_ref().filter(|p| !p.defeat)?;
        let (appearance, gym) = page.trainer.as_ref()?;
        let tick = if self.reduced {
            battle::TRAINER_SLIDE_FRAMES.max(battle::TRAINER_EXIT_FRAMES)
        } else {
            (self.started.elapsed().as_secs_f64() * 60.0) as i64
        };
        let (frame, blank) =
            battle::trainer_stage(*appearance, (self.player.hp, self.opponent.hp), tick);
        Some((gym.as_str(), frame, blank))
    }

    /// The cut-in's length in 60 Hz ticks (Red's wipe is shorter).
    fn cut_in_total(&self) -> u32 {
        self.cut_in.as_ref().map_or(0, |(leader, _, reduced)| {
            gym_cut_in::total_ticks(*leader, *reduced)
        })
    }

    /// The cut-in's 60 Hz tick while it plays.
    fn cut_in_tick(&self) -> Option<u32> {
        let start = self.cut_in.as_ref()?.1;
        let total = self.cut_in_total();
        let tick = (start.elapsed().as_secs_f64() * 60.0) as u32;
        (tick < total).then_some(tick)
    }

    /// The page's tick, while it or the cut-in still animates.
    pub fn motion_tick(&self) -> Option<u32> {
        if self.cut_in_tick().is_some()
            || self.entrance_tick().is_some()
            || self.motion_waits().is_some()
        {
            return Some(0);
        }
        let tick = self.tick();
        (tick < self.ticks()).then_some(tick)
    }

    /// Ticks since the page started.
    fn tick(&self) -> u32 {
        (self.started.elapsed().as_secs_f64() * TICKS) as u32
    }

    /// How long the page on screen stays: its animation and a short read, or the plain beat.
    pub fn page_ms(&self) -> u32 {
        if let Some(tick) = self.cut_in_tick() {
            // The first page waits under the cut-in.
            let total = self.cut_in_total();
            return f64::from(total - tick).mul_add(1000.0 / 60.0, f64::from(PAGE_MS)) as u32;
        }
        if self.page.as_ref().is_some_and(leaves) {
            // The trainer has left: the next page follows at once.
            return ((f64::from(self.ticks()) / TICKS * 1000.0) as u32).max(1);
        }
        match self.ticks() {
            0 => PAGE_MS,
            t => ((f64::from(t) / TICKS * 1000.0) as u32 + AFTER_MOTION_MS).max(PAGE_MS),
        }
    }

    /// The party after a command (HP, levels, who is in battle).
    pub fn update(&mut self, outcome: &pokeailday::adventure::Outcome) {
        self.roster = outcome.party.clone();
        self.active = outcome.active.clone();
        self.forced = outcome.forced;
        self.trapped = outcome.trapped;
    }

    fn open_party(&mut self, forced: bool) {
        self.party = Some(PartyScreen {
            picker: Picker {
                selected: 0,
                forced,
                gym: self.gym,
            },
            select: None,
        });
    }

    /// Queues a command's pages and what comes after them.
    /// Returns what the first page asks for (a move offer).
    pub fn play(&mut self, pages: Vec<Page>, after: After) -> Option<Action> {
        self.pages.extend(pages);
        self.after = after;
        self.advance()
    }

    /// A nearby battle's next pages: queued behind the page on screen, or shown now over the waiting line.
    pub fn queue(&mut self, pages: Vec<Page>, after: After) -> Option<Action> {
        // Nothing new (another trainer came or went): the player's cursor stays where it is.
        if pages.is_empty() && after == self.after {
            return None;
        }
        self.pages.extend(pages);
        self.after = after;
        if self.page.is_none() || self.holding {
            return self.advance();
        }
        None
    }

    /// A line of text over the sides of `after` (or the sides on screen).
    pub fn text_page(&self, after: Option<&Page>, message: String) -> Page {
        let (player, opponent) = after.map_or_else(
            || (self.player.clone(), self.opponent.clone()),
            |p| (p.player.clone(), p.opponent.clone()),
        );
        Page {
            learning: None,
            level_up: None,
            level_up_of: None,
            defeat: false,
            motion: None,
            stage: None,
            experience: None,
            trainer: None,
            message,
            player,
            opponent,
        }
    }

    /// The ending line is queued (`After::Leave`).
    pub fn leaves(&self) -> bool {
        matches!(self.after, After::Leave(..))
    }

    pub fn after_now(&self) -> After {
        self.after.clone()
    }

    pub fn playing(&self) -> bool {
        self.page.is_some() || self.leaving.is_some()
    }

    /// `chooseBattleLearnedMove`: the page that offered the move gives way to the receipt pages.
    pub fn receipt(&mut self, lines: Vec<String>) {
        self.learn = None;
        let Some(page) = self.page.clone() else {
            return;
        };
        let mut pages: VecDeque<Page> = lines
            .into_iter()
            .map(|message| Page {
                message,
                learning: None,
                level_up: None,
                level_up_of: None,
                motion: None,
                stage: None,
                experience: None,
                ..page.clone()
            })
            .collect();
        if let Some(first) = pages.pop_front() {
            self.page = Some(first);
        }
        while let Some(last) = pages.pop_back() {
            self.pages.push_front(last);
        }
    }

    /// `BattleShownHPCheck.takeMismatch` (spec 2026-12-16-battle-hp-display-mismatch-analytics): a page where the
    /// player is hit starts from other HP than the HUD last drew; once per opponent, never in a nearby battle.
    fn check_shown_hp(&mut self, page: &Page) {
        let Some(start) = page.motion.as_ref().map(|m| m.player_hp) else {
            return;
        };
        let opponent = (page.opponent.dex, page.opponent.name.clone());
        if self.link
            || page.experience.is_some()
            || page.stage.is_some()
            || self.reported.contains(&opponent)
        {
            return;
        }
        let shown = self.shown.borrow().clone();
        let Some(shown) = shown.filter(|s| {
            (s.dex, s.name.as_str()) == (page.player.dex, page.player.name.as_str())
                && s.hp != start
        }) else {
            return;
        };
        self.reported.push(opponent);
        let mut properties = vec![
            ("shownHP", shown.hp.into()),
            ("startHP", start.into()),
            ("maxHP", page.player.max_hp.into()),
            ("shownFrom", shown.source.to_owned().into()),
        ];
        // Left out once the battle has ended, as macOS reads `game.battle`.
        if !self.leaves() {
            let kind = match (&self.trainer, self.gym) {
                (Some(_), _) => "trainer",
                (None, true) => "gym",
                (None, false) => "wild",
            };
            properties.push(("battleKind", kind.to_owned().into()));
        }
        self.mismatch = Some(pokeailday::analytics::Event::new(
            "battle_hp_display_mismatch",
            properties,
        ));
    }

    /// The next page, or the rest state once the queue is empty. Returns a leave when the ending line was up.
    pub fn advance(&mut self) -> Option<Action> {
        if let Some(to_menu) = self.leaving.take() {
            return Some(Action::Leave(to_menu));
        }
        self.holding = false;
        if let Some(page) = self.pages.pop_front() {
            self.check_shown_hp(&page);
            self.player = page.player.clone();
            self.opponent = page.opponent.clone();
            let offer = page.learning.clone();
            if page.level_up_of.is_some() {
                self.grown = page.level_up_of.clone();
            }
            self.page = Some(page);
            self.started = std::time::Instant::now();
            return offer.map(|(id, m)| Action::Offer(id, m));
        }
        // The ending line keeps a trainer who has already slid in where they stand.
        let trainer = self
            .page
            .take()
            .filter(|p| !p.defeat)
            .filter(|p| !leaves(p))
            .and_then(|p| p.trainer)
            .map(|(appearance, gym)| (settled(appearance), gym));
        match self.after.clone() {
            After::Command => {
                self.mode = Mode::Main;
                self.selected = 0;
                if self.forced {
                    self.open_party(true);
                }
            }
            After::Leave(line, to_menu) => {
                self.result_shown = self.result.is_some();
                self.started = std::time::Instant::now();
                self.page = (!line.is_empty() || self.result_shown).then(|| Page {
                    learning: None,
                    level_up: None,
                    level_up_of: None,
                    defeat: false,
                    motion: None,
                    stage: None,
                    experience: None,
                    trainer,
                    message: line,
                    player: self.player.clone(),
                    opponent: self.opponent.clone(),
                });
                if self.page.is_none() {
                    return Some(Action::Leave(to_menu));
                }
                self.leaving = Some(to_menu);
            }
            After::Wait(line) => {
                self.holding = true;
                self.page = Some(Page {
                    learning: None,
                    level_up: None,
                    level_up_of: None,
                    defeat: false,
                    motion: None,
                    stage: None,
                    experience: None,
                    trainer,
                    message: line,
                    player: self.player.clone(),
                    opponent: self.opponent.clone(),
                });
            }
        }
        None
    }

    pub fn key(&mut self, key: Key) -> Option<Action> {
        if self.cut_in_tick().is_some() {
            return None;
        }
        self.settle_entrance();
        if let Some(tick) = self.entrance_tick() {
            // `confirmAnnouncement`: Enter shortens the announcement's hold once the motion is done.
            if key == Key::Confirm
                && let Some(e) = self.entrance.as_mut().filter(|e| e.start.is_some())
            {
                e.timeline.confirm(tick);
            }
            return None;
        }
        if let Some((_, panel)) = &mut self.learn {
            return panel.key(key).map(Action::Learned);
        }
        if self.holding {
            // Waiting on the other trainer: Enter does nothing, Esc asks to forfeit (spec screen 5).
            return matches!(key, Key::Cancel | Key::Back)
                .then_some(Action::Command(pokeailday::adventure::Command::Run));
        }
        if self.playing() {
            return match key {
                Key::Confirm | Key::Cancel | Key::Back => self.advance(),
                _ => None,
            };
        }
        if self.party.is_some() {
            return self.party_key(key);
        }
        match self.mode {
            Mode::Moves => self.moves_key(key),
            _ => self.main_key(key),
        }
    }

    /// `gymPartyPicker` and `HGSSBattleSelectPokemonPanel`.
    fn party_key(&mut self, key: Key) -> Option<Action> {
        let count = self.roster.len();
        let screen = self.party.as_mut()?;
        if let Some((slot, select)) = &mut screen.select {
            let slot = *slot;
            match select.key(key)? {
                SelectAction::Back => screen.select = None,
                SelectAction::Shift => {
                    let (id, side) = self.roster.get(slot)?;
                    // CheckCanSwitchPokemon: 77, 76, then 78 naming the active Pokémon held in.
                    let held = (self.trapped && !self.forced)
                        .then(|| self.roster.iter().find(|(i, _)| *i == self.active))
                        .flatten();
                    let refusal = battle_party::shift_refusal(
                        &side.name,
                        side.hp,
                        *id == self.active,
                        held.map(|(_, a)| a.name.as_str()),
                        self.language,
                    );
                    match refusal {
                        Some(line) => select.message = Some(line),
                        None => {
                            let id = id.clone();
                            self.party = None;
                            return Some(Action::Command(pokeailday::adventure::Command::Switch(
                                id,
                            )));
                        }
                    }
                }
                SelectAction::Summary => return Some(Action::Summary(slot, false)),
                SelectAction::Moves => return Some(Action::Summary(slot, true)),
            }
            return None;
        }
        let picker = &mut screen.picker;
        match key {
            Key::Cancel | Key::Back if !picker.forced => self.party = None,
            Key::Confirm if picker.selected < count => {
                screen.select = Some((picker.selected, Select::new()));
            }
            Key::Confirm if Some(picker.selected) == picker.cancel_index(count) => {
                self.party = None
            }
            Key::Confirm => {
                self.party = None;
                return Some(Action::Command(pokeailday::adventure::Command::Run));
            }
            _ => picker.key(key, count),
        }
        None
    }

    fn main_key(&mut self, key: Key) -> Option<Action> {
        let can_fight = self.player.hp > 0;
        match key {
            Key::Up => self.selected = 0,
            Key::Down if self.selected == 0 => self.selected = 2,
            Key::Left if self.selected > 1 => self.selected -= 1,
            Key::Right if (1..3).contains(&self.selected) => self.selected += 1,
            Key::Confirm => match self.selected {
                0 if can_fight => {
                    self.mode = Mode::Moves;
                    self.selected = 0;
                }
                1 => return Some(Action::Bag),
                2 => return Some(Action::Command(pokeailday::adventure::Command::Run)),
                3 => self.open_party(false),
                _ => {}
            },
            _ => {}
        }
        None
    }

    fn moves_key(&mut self, key: Key) -> Option<Action> {
        let count = self.player.moves.len().min(4);
        let cancel = count;
        match key {
            Key::Cancel | Key::Back => {
                self.mode = Mode::Main;
                self.selected = 0;
            }
            Key::Left if self.selected < cancel && self.selected % 2 == 1 => self.selected -= 1,
            Key::Right
                if self.selected < cancel
                    && self.selected.is_multiple_of(2)
                    && self.selected + 1 < count =>
            {
                self.selected += 1
            }
            Key::Up if self.selected == cancel => self.selected = count.saturating_sub(1),
            Key::Up if self.selected >= 2 => self.selected -= 2,
            Key::Down if self.selected < cancel && self.selected + 2 < count => self.selected += 2,
            Key::Down => self.selected = cancel,
            Key::Confirm if self.selected == cancel => {
                self.mode = Mode::Main;
                self.selected = 0;
            }
            Key::Confirm => {
                let usable = self
                    .player
                    .moves
                    .get(self.selected)
                    .is_some_and(|m| m.pp > 0);
                if usable {
                    return Some(Action::Command(pokeailday::adventure::Command::Fight(
                        self.selected,
                    )));
                }
            }
            _ => {}
        }
        None
    }

    /// The pictures this view needs that `art` does not hold yet.
    pub fn missing(&self, art: &Art) -> Vec<String> {
        let mut names = vec![BACKDROP.to_owned(), SHADOW.to_owned(), COMMANDS.to_owned()];
        names.extend((0..10).map(|d| format!("PartyUI/party-number-{d}.png")));
        names.push("PartyUI/party-number-level.png".into());
        names.push("PartyUI/party-number-slash.png".into());
        names.extend(battle_party::files());
        if let Some((leader, ..)) = &self.cut_in {
            names.extend(gym_cut_in::files(*leader));
        }
        // A Kanto leader's picture for `HGSSGymLeaderOverlay`'s result.
        if let Some(gym) = self
            .named
            .as_ref()
            .and_then(|n| pokeailday::ui::badges::IDS.iter().position(|id| *id == n.0))
        {
            names.push(leader_sprite(gym));
        }
        for (side, back) in [(&self.player, true), (&self.opponent, false)] {
            names.extend(sheet_names(side, back));
        }
        if let Some(e) = &self.entrance {
            names.extend(entrance_files(e, art, self.player.ball.as_deref()));
        }
        // The front cells of a trainer who appears on a page.
        if let Some(manifest) = &art.manifest {
            for (_, gym) in self
                .page
                .iter()
                .chain(&self.pages)
                .filter_map(|p| p.trainer.as_ref())
            {
                let cells = manifest.leader(gym).map_or(&[][..], |(cells, _)| cells);
                names.extend(
                    cells
                        .iter()
                        .map(|c| format!("HGSSGymLeaderArtwork/{}.png", c.image)),
                );
            }
        }
        names.sort();
        names.dedup();
        names.retain(|n| !art.images.contains_key(n));
        names
    }

    /// Both screens, top over bottom, into a 512 × 768 content canvas.
    /// `lower` draws the lower screen instead of the commands (the bag in battle).
    pub fn draw(
        &self,
        content: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        art: &Art,
        lower: Option<&dyn Fn(&mut Canvas)>,
        k: f64,
    ) {
        let fades = self
            .page
            .as_ref()
            .and_then(|p| p.stage)
            .map(|stage| pokeailday::adventure::defeat_fades(stage, self.tick()));
        if let Some(page) = self.page.as_ref().filter(|p| p.defeat) {
            battle::defeat_scene(content, fonts, &page.message, k);
            if let Some((_, _, black)) = fades.filter(|f| f.2 > 0.0) {
                // `defeatBlack` over the rescue screen.
                pokeailday::ui::hgss::fill_rect(
                    content,
                    pokeailday::ui::hgss::Rect::new(0.0, 0.0, 512.0, 384.0),
                    0,
                    black,
                    k,
                );
            }
            return;
        }
        let image = |name: &str| art.images.get(name).and_then(|i| i.as_deref());
        // `HGSSDefeatTimeline`: the player's Pokémon is gone, and a fainted opponent too.
        let hidden = [fades.is_some(), fades.is_some() && self.opponent.hp == 0];
        // `BattleEntranceTimeline.frame(at:)` while the battle starts.
        let entrance_frame = self
            .entrance
            .as_ref()
            .zip(self.entrance_tick())
            .map(|(e, tick)| e.timeline.frame(tick));
        // `HGSSPokemonEntry.sample`: the entry animation's pose and affine track on each side.
        let entries: Vec<pokeailday::entry::Sample> =
            [(&self.player, true), (&self.opponent, false)]
                .iter()
                .map(|(side, back)| {
                    let tick = entrance_frame.as_ref().and_then(|f| {
                        if *back {
                            f.player_entry
                        } else {
                            f.opponent_entry
                        }
                    });
                    art.entry
                        .as_ref()
                        .map_or_else(Default::default, |c| c.sample(side.dex, *back, tick))
                })
                .collect();
        let poses: Vec<Option<Image>> = [(&self.player, true), (&self.opponent, false)]
            .iter()
            .zip(hidden)
            .zip(&entries)
            .map(|(((side, back), hidden), entry)| {
                if hidden {
                    return None;
                }
                sheet_names(side, *back)
                    .iter()
                    .find_map(|n| image(n))
                    .map(|sheet| sheet.crop(entry.pose * 80, 0, 80, 80))
            })
            .collect();
        // `LocalMoveTimeline.frame(at:)`: the HP scroll, the lunge and the generic effect.
        let motion = self.page.as_ref().and_then(|p| p.motion.as_ref());
        let tick = self.motion_tick();
        // The original animation's particle plane, when the page plays one.
        let original = motion
            .zip(tick)
            .filter(|(m, _)| m.original.is_some())
            .and_then(|(m, t)| {
                m.effect_progress(t)?;
                let frames = i64::from(m.original?);
                let frame = if self.reduced {
                    frames / 2
                } else {
                    i64::from(t - m.windup())
                };
                Some((effect_key(m)?, frame))
            });
        let particles = original.and_then(|(key, frame)| {
            let pixels = self.effects.as_ref()?.plane(key, frame)?;
            Some(Image {
                width: 256,
                height: 192,
                pixels,
            })
        });
        let sprites = match (original, self.effects.as_ref()) {
            (Some((key, frame)), Some(effects)) => {
                let point = |side: &Side, back: bool| {
                    art.pictures
                        .get(&side.dex.to_string())?
                        .point(back, side.female == Some(true))
                };
                effects.sprites(
                    key,
                    frame,
                    (point(&self.player, true), point(&self.opponent, false)),
                )
            }
            _ => Vec::new(),
        };
        // `HGSSMoveTaskVisuals`: the pictures' shakes, slides and fades; still under reduced motion.
        let shadow = |side: &Side| {
            art.pictures
                .get(&side.dex.to_string())
                .map_or(0, |p| i64::from(p.shadow_height))
        };
        // `footDistance`: 40 minus the picture's y offset (DS).
        let foot = |side: &Side, back: bool| {
            art.pictures
                .get(&side.dex.to_string())
                .and_then(|p| p.y_offset(back, side.female == Some(true)))
                .map(|o| f64::from(40 - o))
        };
        let tasks = original
            .filter(|_| !self.reduced)
            .and_then(|(key, frame)| {
                self.effects.as_ref()?.pictures(
                    key,
                    frame,
                    (shadow(&self.player), shadow(&self.opponent)),
                    (foot(&self.player, true), foot(&self.opponent, false)),
                )
            })
            .unwrap_or_default();
        // `HGSSBattleScene.cloneCommands`: the move's copies of the pictures.
        let battler = |side: &Side, back: bool| {
            let metrics = art.pictures.get(&side.dex.to_string());
            let female = side.female == Some(true);
            pokeailday::particle::clones::Battler {
                center: metrics
                    .and_then(|p| p.body_center(back, female))
                    .unwrap_or(if back { (128.0, 224.0) } else { (384.0, 120.0) }),
                foot: foot(side, back),
                shadow: if back { 0 } else { shadow(side) },
                flipped_offset: metrics
                    .and_then(|p| p.y_offset(!back, female))
                    .map(i64::from),
            }
        };
        let battlers = (battler(&self.player, true), battler(&self.opponent, false));
        let shadows = (shadow(&self.player), shadow(&self.opponent));
        let clones = original
            .filter(|_| !self.reduced)
            .and_then(|(key, frame)| {
                Some(self.effects.as_ref()?.clones(key, frame, shadows, battlers))
            })
            .unwrap_or_default();
        let raster = original
            .filter(|_| !self.reduced)
            .and_then(|(key, frame)| self.effects.as_ref()?.raster(key, frame));
        // Opcode 31's BG2 copy, placed by the picture pose of its position frame.
        let picture_copy = original.filter(|_| !self.reduced).and_then(|(key, frame)| {
            let effects = self.effects.as_ref()?;
            let point = |side: &Side, back: bool| {
                art.pictures
                    .get(&side.dex.to_string())
                    .and_then(|p| p.point(back, side.female == Some(true)))
                    .unwrap_or(if back { (128.0, 224.0) } else { (384.0, 100.0) })
            };
            let copy = effects.picture_copy(
                key,
                frame,
                (point(&self.player, true), point(&self.opponent, false)),
                shadows,
            )?;
            let (side, back) = if copy.player {
                (&self.player, true)
            } else {
                (&self.opponent, false)
            };
            let sides = effects.pictures(
                key,
                copy.position_frame,
                shadows,
                (battlers.0.foot, battlers.1.foot),
            )?;
            let offset = if copy.player {
                sides.0.offset
            } else {
                sides.1.offset
            };
            let center = battler(side, back).center;
            Some((copy, (center.0 + offset.0, center.1 + offset.1)))
        });
        let window = original
            .filter(|_| !self.reduced)
            .and_then(|(key, frame)| self.effects.as_ref()?.window(key, frame, shadows, battlers));
        // `HGSSBattleScene.sourceBackground`: the move's own background over the battle background's map.
        let move_background = original.and_then(|(key, frame)| {
            let background: pokeailday::particle::visuals::Background = tasks.2;
            let fade = background
                .tint
                .filter(|t| t.amount > 0.0)
                .map(|t| (t.rgb555 as u16, (t.amount * 16.0).round() as i64));
            let pixels = self.effects.as_ref()?.background(
                key,
                frame,
                image(BACKDROP)?,
                background.offset,
                fade,
                background.grayscale,
            )?;
            Some(Image {
                width: 256,
                height: 192,
                pixels,
            })
        });
        let (player_hp, opponent_hp, player_dx, opponent_dx, effect) = match (motion, tick) {
            (Some(m), Some(t)) => {
                let progress = m.effect_progress(t).filter(|_| m.original.is_none());
                let lunge = progress
                    .filter(|_| m.lunges)
                    .map_or(0.0, |p| (p * std::f64::consts::PI).sin() * 12.0);
                (
                    m.hp(t, m.player_hp, self.player.hp),
                    m.hp(t, m.opponent_hp, self.opponent.hp),
                    if m.player_acts { lunge } else { 0.0 },
                    if m.player_acts { 0.0 } else { -lunge },
                    progress.zip(m.effect).map(|(p, kind)| battle::Effect {
                        kind,
                        progress: p,
                        targets_player: m.targets_player,
                    }),
                )
            }
            _ => (self.player.hp, self.opponent.hp, 0.0, 0.0, None),
        };
        // `BattleShownHPCheck.note`: the HP the HUD settles on (a skipped scroll is not a mismatch), skipped while
        // the HUD slides in.
        if entrance_frame
            .as_ref()
            .is_none_or(|f| f.player_hud_x == 0.0)
        {
            *self.shown.borrow_mut() = Some(Shown {
                dex: self.player.dex,
                name: self.player.name.clone(),
                hp: self.player.hp,
                source: if entrance_frame.is_some() {
                    "entrance"
                } else if self.page.is_some() {
                    "page"
                } else {
                    "idle"
                },
            });
        }
        // `LocalBattleExperiencePresentation`: the rail fills and the level counts up.
        let (experience, levels_left) = match self.page.as_ref().and_then(|p| p.experience) {
            Some((from, to)) => {
                let (fraction, crossed) = pokeailday::adventure::experience_at(
                    from,
                    to,
                    self.motion_tick().unwrap_or(u32::MAX),
                );
                (fraction, (to / 100 - from / 100 - crossed).max(0) as u32)
            }
            None => (self.player.experience, 0),
        };
        fn fighter<'a>(
            side: &Side,
            hp: u32,
            dx: f64,
            pose: Option<&'a Image>,
            entry: pokeailday::entry::Sample,
            task: pokeailday::particle::visuals::Picture,
            art: &Art,
        ) -> Fighter<'a> {
            Fighter {
                name: side.name.clone(),
                level: side.level,
                hp,
                dx,
                max_hp: side.max_hp,
                female: side.female,
                status: side.status.clone(),
                picture: pose,
                metrics: art.pictures.get(&side.dex.to_string()).copied(),
                entry,
                task,
            }
        }
        let digits: Vec<Option<&Image>> = (0..10)
            .map(|d| image(&format!("PartyUI/party-number-{d}.png")))
            .collect();
        let art_image = |name: &str| art.images.get(name).and_then(|i| i.as_deref());
        let (leader_cells, gauge_cells) = match (&art.manifest, self.entrance.as_ref()) {
            (Some(m), Some(e)) => (
                e.leader
                    .and_then(|l| m.leader(l))
                    .map_or(&[][..], |(cells, _)| cells),
                &m.party_gauge.cells[..],
            ),
            _ => (&[][..], &[][..]),
        };
        let sparkle =
            entrance_frame
                .as_ref()
                .and_then(|f| f.sparkle)
                .and_then(|(player, frame)| {
                    let pixels = self
                        .entrance
                        .as_ref()?
                        .sparkle
                        .as_ref()?
                        .plane(player, frame)?;
                    Some(Image {
                        width: 256,
                        height: 192,
                        pixels,
                    })
                });
        let intro = entrance_frame.as_ref().map(|frame| battle::Intro {
            frame,
            art: &art_image,
            female: self.entrance.as_ref().is_some_and(|e| e.female),
            leader: leader_cells,
            gauge: gauge_cells,
            ball: self.player.ball.as_deref().unwrap_or("pokeBall"),
            sparkle: sparkle.as_ref(),
        });
        // A trainer who appears on a page reuses the battle start's leader drawing.
        let staged = self.trainer_stage();
        let staged_cells = match (&art.manifest, &staged) {
            (Some(m), Some((gym, ..))) => m.leader(gym).map_or(&[][..], |(cells, _)| cells),
            _ => &[][..],
        };
        let intro = intro.or_else(|| {
            staged.as_ref().map(|(_, frame, _)| battle::Intro {
                frame,
                art: &art_image,
                female: false,
                leader: staged_cells,
                gauge: &[],
                ball: "pokeBall",
                sparkle: None,
            })
        });
        let intro_message = entrance_frame.as_ref().map(|f| {
            let (id, leader) = self
                .named
                .as_ref()
                .map_or(("", ""), |n| (n.0, n.1.as_str()));
            let (player, opponent) = (self.player.name.as_str(), self.opponent.name.as_str());
            let language = self.language;
            match f.message {
                entrance::Message::Blank => " ".to_owned(),
                entrance::Message::Wild => {
                    language.t("야생 {pokemon|이/가} 나타났다!", &[("pokemon", opponent)])
                }
                // A gauge trainer is named by class alone (`challengeMessage`).
                entrance::Message::Challenge => match &self.trainer {
                    Some(name) => language.t("{name|이/가} 승부를 걸어왔다!", &[("name", name)]),
                    None => gym_cut_in::challenge_line(id, leader, language),
                },
                entrance::Message::SentOut => match &self.trainer {
                    Some(name) => language.t(
                        "{name|이/가} {pokemon|을/를} 내보냈다!",
                        &[("name", name), ("pokemon", opponent)],
                    ),
                    None => gym_cut_in::sent_out_line(id, leader, opponent, language),
                },
                entrance::Message::Go => language.t("가랏! {pokemon}!", &[("pokemon", player)]),
            }
        });
        let scene = Scene {
            intro,
            player: Fighter {
                level: self.player.level.saturating_sub(levels_left),
                ..fighter(
                    &self.player,
                    player_hp,
                    player_dx,
                    poses[0].as_ref(),
                    entries[0],
                    tasks.0,
                    art,
                )
            },
            opponent: fighter(
                &self.opponent,
                opponent_hp,
                opponent_dx,
                poses[1].as_ref(),
                entries[1],
                tasks.1,
                art,
            ),
            effect,
            particles: particles.as_ref(),
            move_background: move_background.as_ref(),
            sprites: &sprites,
            clones: &clones,
            window: window.as_ref(),
            picture_copy: picture_copy.as_ref().map(|(c, p)| (c, *p)),
            raster: raster.as_deref(),
            brightness: original
                .filter(|_| !self.reduced)
                .and_then(|(key, frame)| Some(self.effects.as_ref()?.brightness(key, frame)))
                .unwrap_or((0.0, 0)),
            background: tasks.2,
            // `LocalTrainerVictoryPresentation`: no line while the trainer slides in.
            message: intro_message
                .or_else(|| staged.as_ref().filter(|s| s.2).map(|_| " ".to_owned()))
                .unwrap_or_else(|| {
                    self.page
                        .as_ref()
                        .map(|p| p.message.clone())
                        .unwrap_or_default()
                }),
            experience,
            backdrop: image(BACKDROP),
            shadow: image(SHADOW),
            numbers: Numbers {
                digits,
                level: image("PartyUI/party-number-level.png"),
                slash: image("PartyUI/party-number-slash.png"),
            },
        };
        scene.draw(content, fonts, language, k);
        if let Some((scene_white, dialogue_white, _)) = fades {
            use pokeailday::ui::hgss::{Rect, WHITE, fill_rect};
            fill_rect(
                content,
                Rect::new(0.0, 0.0, 512.0, 288.0),
                WHITE,
                scene_white,
                k,
            );
            fill_rect(
                content,
                Rect::new(0.0, 288.0, 512.0, 96.0),
                WHITE,
                dialogue_white,
                k,
            );
        }
        if let Some((gym, leader, won)) = self
            .result
            .as_ref()
            .filter(|_| self.result_shown && self.page.is_some())
        {
            let line = if *won {
                language.t("{leaderName}에게 승리!", &[("leaderName", leader.as_str())])
            } else {
                language.s("다음 도전을 준비하자.")
            };
            gym_cut_in::draw_result(content, fonts, image(&leader_sprite(*gym)), &line, k);
        }
        if let (Some(tick), Some((cut_in, _, reduced))) = (self.cut_in_tick(), &self.cut_in) {
            let leader = self.named.as_ref().map_or("", |n| n.1.as_str());
            let images: Vec<Option<&Image>> = gym_cut_in::files(*cut_in)
                .iter()
                .map(|n| art.images.get(n).and_then(|i| i.as_deref()))
                .collect();
            if let Some(seed) = cut_in.red {
                let frame = gym_cut_in::red_frame(tick, *reduced, seed);
                gym_cut_in::draw_red(content, &frame, &images, k);
            } else {
                let frame = gym_cut_in::frame(tick, *reduced);
                gym_cut_in::draw(content, fonts, &frame, *cut_in, leader, &images, k);
            }
        }
        if let Some((values, totals)) = self.page.as_ref().and_then(|p| p.level_up) {
            battle::level_up_window(content, fonts, language, &values, totals, k);
        }
        let moves: Vec<MoveButton> = self
            .player
            .moves
            .iter()
            .map(|m| MoveButton {
                name: m.name.clone(),
                type_id: m.type_id.clone(),
                type_name: m.type_name.clone(),
                pp: m.pp,
                max_pp: m.max_pp,
            })
            .collect();
        let lower_screen = lower;
        let commands = Commands {
            mode: if self.playing() || self.entrance_tick().is_some() {
                Mode::Waiting
            } else {
                self.mode
            },
            selected: self.selected,
            party_count: 1,
            moves: &moves,
            can_run: true,
            gym: self.gym,
            backdrop: image(COMMANDS),
        };
        let mut bottom = Canvas::new(content.width, (384.0 * k).round() as u32, 0);
        match lower_screen {
            Some(draw) => draw(&mut bottom),
            None => commands.draw(&mut bottom, fonts, language, k),
        }
        let offset = (384.0 * k).round() as usize * content.width as usize;
        let end = (offset + bottom.pixels.len()).min(content.pixels.len());
        content.pixels[offset..end].copy_from_slice(&bottom.pixels[..end - offset]);
    }

    /// The button under a lower-screen point (content coordinates), as `selected` counts it.
    /// A pointer on the party screens (lower-screen content point): hover moves the cursor, a click chooses.
    pub fn party_pointer(
        &mut self,
        fonts: &Fonts,
        (x, y): (f64, f64),
        click: bool,
    ) -> Option<Action> {
        let point = (x, y - 384.0);
        let count = self.roster.len();
        let language = self.language;
        let screen = self.party.as_mut()?;
        if let Some((_, select)) = &mut screen.select {
            if select.message.is_some() {
                if click {
                    select.message = None;
                }
                return None;
            }
            select.selected = select.hit(point)?;
        } else {
            screen.picker.selected = screen.picker.hit(fonts, language, count, point)?;
        }
        if click {
            self.party_key(Key::Confirm)
        } else {
            None
        }
    }

    pub fn hit(&self, (x, y): (f64, f64)) -> Option<usize> {
        if self.playing() || y < 384.0 || self.party.is_some() {
            return None;
        }
        let point = (x, y - 384.0);
        match self.mode {
            Mode::Moves => (0..self.player.moves.len().min(4))
                .find(|&i| battle::move_rect(i).contains(point))
                .or_else(|| {
                    battle::cancel_rect()
                        .contains(point)
                        .then_some(self.player.moves.len().min(4))
                }),
            _ => (0..4).find(|&i| battle::command_rect(i).contains(point)),
        }
    }
}

/// The party screens over the lower screen: the select screen for a chosen slot, else the picker.
pub fn draw_party(
    view: &View,
    canvas: &mut Canvas,
    party: &pokeailday::ui::party::Party,
    fonts: &Fonts,
    language: Language,
    art: &Art,
    k: f64,
) {
    let Some(screen) = &view.party else {
        return;
    };
    let image = |name: &str| art.images.get(name).and_then(|i| i.as_deref());
    match &screen.select {
        Some((slot, select)) => {
            let files = battle_party::files();
            let select_art = battle_party::SelectArt {
                background: image(&files[0]),
                cursor: [
                    image(&files[1]),
                    image(&files[2]),
                    image(&files[3]),
                    image(&files[4]),
                ],
            };
            let side = view.roster.get(*slot).map(|(_, s)| s);
            let icon = party.icons().get(*slot).and_then(|i| i.as_deref());
            select.draw(
                canvas,
                fonts,
                language,
                side.map_or("", |s| s.name.as_str()),
                side.and_then(|s| s.female),
                icon,
                &select_art,
                k,
            );
        }
        None => screen.picker.draw(canvas, party, fonts, language, k),
    }
}

/// `HGSSPokemonEntry` sheets in the order macOS falls back: the female sheet, then the male one.
fn sheet_names(side: &Side, back: bool) -> Vec<String> {
    pokeailday::entry::sheet_names(
        side.dex,
        side.unown_form.as_deref(),
        side.female == Some(true),
        side.shiny,
        back,
    )
}

/// Pictures read for the battle, kept while the panel is open.
#[derive(Default)]
pub struct Art {
    pub images: HashMap<String, Option<Rc<Image>>>,
    pub pictures: HashMap<String, Picture>,
    /// `gym-leader-artwork-manifest.json`: the leaders' front cells and the party gauge.
    pub manifest: Option<entrance::Manifest>,
    /// `HGSSPokemonEntry.json`: each species' entry animation.
    pub entry: Option<pokeailday::entry::Catalog>,
}

/// What a worker read.
pub struct Fetched {
    pub images: Vec<(String, Option<Image>)>,
    pub pictures: Option<HashMap<String, Picture>>,
    pub manifest: Option<entrance::Manifest>,
    pub entry: Option<pokeailday::entry::Catalog>,
    pub sparkle: Option<pokeailday::particle::moves::Sparkle>,
    /// A turn's original move animations (`Some(None)`: asked, but the catalog could not be read).
    pub moves: Option<Option<Effects>>,
}

/// One picture under the resources; a pet sprite's sheet is cut to its first frame, as `PokemonSpriteLoader` does.
pub fn read(root: &std::path::Path, name: &str) -> Option<Image> {
    let frame = name
        .strip_prefix("PokemonSprites/")
        .and_then(|f| f.strip_suffix(".png")?.parse::<u32>().ok());
    match frame {
        Some(dex) => Image::first_frame(&root.join("PokemonSprites"), dex),
        None => Image::load(&root.join(name)),
    }
}

/// Simulates a turn's original move animations on a worker and posts `message` with a `Box<Fetched>`.
pub fn fetch_moves(window: usize, message: u32, keys: Vec<EffectKey>) {
    std::thread::spawn(move || {
        let effects =
            resource_root().and_then(|r| Effects::read(&r.join("HGSSMoveEffects"), &keys));
        let fetched = Box::into_raw(Box::new(Fetched {
            images: Vec::new(),
            pictures: None,
            manifest: None,
            entry: None,
            sparkle: None,
            moves: Some(effects),
        }));
        // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
        unsafe {
            if windows_sys::Win32::UI::WindowsAndMessaging::PostMessageW(
                window as windows_sys::Win32::Foundation::HWND,
                message,
                0,
                fetched as isize,
            ) == 0
            {
                drop(Box::from_raw(fetched));
            }
        }
    });
}

/// Reads `names` (and the picture metadata when asked) on a worker and posts `message` with a `Box<Fetched>`.
pub fn fetch(
    window: usize,
    message: u32,
    names: Vec<String>,
    metadata: bool,
    shiny: Option<[bool; 2]>,
) {
    std::thread::spawn(move || {
        let root = resource_root();
        let images = names
            .into_iter()
            .map(|n| {
                let image = root.as_ref().and_then(|r| read(r, &n));
                (n, image)
            })
            .collect();
        #[derive(serde::Deserialize)]
        struct Catalog {
            records: HashMap<String, Picture>,
        }
        let pictures = metadata
            .then(|| {
                let bytes = std::fs::read(root.as_ref()?.join(METADATA)).ok()?;
                serde_json::from_slice::<Catalog>(&bytes)
                    .ok()
                    .map(|c| c.records)
            })
            .flatten();
        let manifest = metadata
            .then(|| entrance::Manifest::parse(&std::fs::read(root.as_ref()?.join(MANIFEST)).ok()?))
            .flatten();
        let entry = metadata
            .then(|| {
                pokeailday::entry::Catalog::parse(
                    &std::fs::read(
                        root.as_ref()?
                            .join("HGSSPokemonEntry/HGSSPokemonEntry.json"),
                    )
                    .ok()?,
                )
            })
            .flatten();
        let sparkle = shiny.and_then(|shiny| {
            pokeailday::particle::moves::Sparkle::read(
                &root.as_ref()?.join("HGSSMoveEffects"),
                shiny,
            )
        });
        let fetched = Box::into_raw(Box::new(Fetched {
            images,
            pictures,
            manifest,
            entry,
            sparkle,
            moves: None,
        }));
        // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
        unsafe {
            if windows_sys::Win32::UI::WindowsAndMessaging::PostMessageW(
                window as windows_sys::Win32::Foundation::HWND,
                message,
                0,
                fetched as isize,
            ) == 0
            {
                drop(Box::from_raw(fetched));
            }
        }
    });
}

/// The page only shows the trainer sliding out (`TrainerAppearance.leaving`).
fn leaves(page: &Page) -> bool {
    matches!(&page.trainer, Some((TrainerAppearance::Leaving, _)))
}

/// A trainer who slid in stays where they stand.
fn settled(appearance: TrainerAppearance) -> TrainerAppearance {
    match appearance {
        TrainerAppearance::Entering => TrainerAppearance::Standing,
        TrainerAppearance::WonBattle => TrainerAppearance::WonStanding,
        other => other,
    }
}

/// The battle start's pictures: the intro field and platforms, the player's back cells, the ball cells, and
/// for a gym the leader's front cells and the party gauge (once the manifest names them).
fn entrance_files(e: &Entrance, art: &Art, player_ball: Option<&str>) -> Vec<String> {
    let who = if e.female { "female" } else { "male" };
    let mut names = vec![
        "HGSSBattlefieldArtwork/battlefield-general-0-intro.png".to_owned(),
        "HGSSBattlefieldArtwork/platform-grass-player-0.png".to_owned(),
        "HGSSBattlefieldArtwork/platform-grass-opponent-0.png".to_owned(),
    ];
    names.extend((0..8).map(|c| format!("HGSSTrainerBackArtwork/trainer-back-{who}-{c}.png")));
    names.extend((0..10).map(|c| format!("CaptureBalls/capture-pokeBall-{c:02}.png")));
    if let Some(ball) = player_ball.filter(|b| *b != "pokeBall") {
        names.extend((0..10).map(|c| format!("CaptureBalls/capture-{ball}-{c:02}.png")));
    }
    if let (Some(leader), Some(manifest)) = (e.leader, &art.manifest) {
        let cells = manifest.leader(leader).map_or(&[][..], |(cells, _)| cells);
        names.extend(
            cells
                .iter()
                .chain(&manifest.party_gauge.cells)
                .map(|c| format!("HGSSGymLeaderArtwork/{}.png", c.image)),
        );
    }
    names
}

/// `HGSSGymLeaderSpriteStore`: the leader's picture for gym `index`.
fn leader_sprite(index: usize) -> String {
    let id = pokeailday::ui::badges::IDS
        .get(index)
        .copied()
        .unwrap_or("boulder");
    format!("TrainerSprites/{id}.png")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn side(hp: u32) -> Side {
        Side {
            name: "파이리".into(),
            level: 5,
            hp,
            max_hp: 20,
            female: Some(false),
            status: None,
            dex: 4,
            unown_form: None,
            shiny: false,
            ball: None,
            experience: 0.0,
            moves: vec![pokeailday::adventure::MoveSlot {
                name: "할퀴기".into(),
                type_id: "normal".into(),
                type_name: "노말".into(),
                pp: 35,
                max_pp: 35,
            }],
        }
    }

    #[test]
    fn unown_uses_its_form_sheets() {
        let mut unown = side(20);
        unown.dex = 201;
        unown.unown_form = Some("k".into());
        assert_eq!(
            sheet_names(&unown, false),
            ["HGSSPokemonEntry/201-k-front-male.png"]
        );
        assert_eq!(
            sheet_names(&side(20), true),
            ["HGSSPokemonEntry/004-back-male.png"]
        );
    }

    #[test]
    fn an_offered_move_gives_way_to_its_receipt() {
        let mut v = View::new(side(20), side(20), Language::Korean);
        let page = |m: &str, learning: Option<(String, u16)>| Page {
            learning,
            level_up: None,
            level_up_of: None,
            defeat: false,
            motion: None,
            stage: None,
            experience: None,
            trainer: None,
            message: m.into(),
            player: side(20),
            opponent: side(0),
        };
        let first = v.play(
            vec![page("offer", Some(("a".into(), 44))), page("next", None)],
            After::Command,
        );
        assert_eq!(first, Some(Action::Offer("a".into(), 44)));
        v.receipt(vec!["1".into(), "2".into()]);
        assert_eq!(v.page.as_ref().map(|p| p.message.as_str()), Some("1"));
        assert_eq!(v.key(Key::Confirm), None);
        assert_eq!(v.page.as_ref().map(|p| p.message.as_str()), Some("2"));
        v.key(Key::Confirm);
        assert_eq!(v.page.as_ref().map(|p| p.message.as_str()), Some("next"));
    }

    #[test]
    fn pages_play_then_the_commands_return() {
        let mut v = View::new(side(20), side(20), Language::Korean);
        let page = |m: &str| Page {
            learning: None,
            level_up: None,
            level_up_of: None,
            defeat: false,
            motion: None,
            stage: None,
            experience: None,
            trainer: None,
            message: m.into(),
            player: side(20),
            opponent: side(10),
        };
        v.play(vec![page("a"), page("b")], After::Command);
        assert_eq!(v.page.as_ref().map(|p| p.message.as_str()), Some("a"));
        assert_eq!(v.key(Key::Confirm), None);
        assert_eq!(v.opponent.hp, 10);
        assert_eq!(v.key(Key::Confirm), None);
        assert!(!v.playing() && v.mode == Mode::Main);
        assert_eq!(v.key(Key::Confirm), None);
        assert_eq!(v.mode, Mode::Moves);
        assert!(matches!(v.key(Key::Confirm), Some(Action::Command(_))));
        v.key(Key::Down);
        assert_eq!(v.selected, 1);
        v.key(Key::Confirm);
        assert_eq!(v.mode, Mode::Main);
    }

    #[test]
    fn running_shows_the_line_then_leaves_for_the_menu() {
        let mut v = View::new(side(20), side(20), Language::Korean);
        v.selected = 2;
        assert_eq!(
            v.key(Key::Confirm),
            Some(Action::Command(pokeailday::adventure::Command::Run))
        );
        v.play(Vec::new(), After::Leave("무사히 도망쳤다!".into(), true));
        assert!(v.playing());
        assert_eq!(v.key(Key::Confirm), Some(Action::Leave(true)));
    }

    /// A trainer page slides for 23 VBlanks (12 ticks here) with a blank line, then the ending line keeps them
    /// standing; the recovery screens never stage them.
    #[test]
    fn a_trainer_page_slides_then_stays_through_the_ending_line() {
        let mut v = View::new(side(20), side(20), Language::Korean);
        let page = |m: &str, trainer: Option<TrainerAppearance>, defeat: bool| Page {
            learning: None,
            level_up: None,
            level_up_of: None,
            defeat,
            motion: None,
            stage: None,
            experience: None,
            trainer: trainer.map(|a| (a, "zephyr".to_owned())),
            message: m.into(),
            player: side(0),
            opponent: side(20),
        };
        v.play(
            vec![page("won", Some(TrainerAppearance::WonBattle), false)],
            After::Leave("bye".into(), false),
        );
        assert_eq!(v.ticks(), 12);
        assert!(
            v.motion_tick().is_some(),
            "the slide keeps the motion timer"
        );
        assert!(v.page_ms() >= PAGE_MS);
        let (gym, frame, blank) = v.trainer_stage().expect("staged");
        assert_eq!(
            (gym, frame.leader, blank),
            ("zephyr", Some((0, 336.0, 50.0)), true)
        );
        assert_eq!((frame.player_hud_x, frame.opponent_hud_x), (256.0, -256.0));
        v.key(Key::Confirm);
        assert_eq!(
            v.page.as_ref().and_then(|p| p.trainer.clone()),
            Some((TrainerAppearance::WonStanding, "zephyr".to_owned()))
        );
        assert_eq!(v.ticks(), 0, "standing does not slide again");
        let mut reduced = View::new(side(20), side(20), Language::Korean);
        reduced.reduced = true;
        reduced.play(
            vec![page("won", Some(TrainerAppearance::WonBattle), false)],
            After::Command,
        );
        assert_eq!(reduced.ticks(), 0);
        let (_, frame, blank) = reduced.trainer_stage().expect("staged");
        assert_eq!((frame.leader, blank), (Some((0, 224.0, 50.0)), false));
        let mut exit = View::new(side(20), side(20), Language::Korean);
        exit.play(
            vec![page("line", Some(TrainerAppearance::Leaving), false)],
            After::Leave("bye".into(), false),
        );
        assert_eq!(exit.ticks(), 8);
        assert!(exit.page_ms() < PAGE_MS, "it moves on by itself");
        exit.key(Key::Confirm);
        assert_eq!(exit.page.as_ref().and_then(|p| p.trainer.clone()), None);
        let mut rescue = View::new(side(20), side(20), Language::Korean);
        rescue.play(
            vec![page("rescue", Some(TrainerAppearance::WonStanding), true)],
            After::Leave("bye".into(), false),
        );
        assert!(rescue.trainer_stage().is_none());
        rescue.key(Key::Confirm);
        assert_eq!(rescue.page.as_ref().and_then(|p| p.trainer.clone()), None);
    }

    /// A move page holds its first frame while the worker simulates it; without a catalog it plays the generic
    /// effect, and the turn is asked for once.
    #[test]
    fn a_move_page_waits_for_its_original_animation_once() {
        let mut v = View::new(side(20), side(20), Language::Korean);
        let motion = pokeailday::adventure::Motion {
            player_hp: 20,
            opponent_hp: 20,
            effect: Some("impact"),
            player_acts: true,
            targets_player: false,
            lunges: true,
            move_id: Some(52),
            variant: 0,
            original: None,
        };
        let page = Page {
            learning: None,
            level_up: None,
            level_up_of: None,
            defeat: false,
            motion: Some(motion),
            stage: None,
            experience: None,
            trainer: None,
            message: "파이리의 불꽃세례!".into(),
            player: side(20),
            opponent: side(10),
        };
        v.play(vec![page.clone(), page], After::Command);
        assert_eq!(v.move_request(), Some(vec![(52, true, 0)]));
        assert_eq!(v.move_request(), None, "asked once while pending");
        assert_eq!(v.motion_tick(), Some(0), "held while it is simulated");
        v.moves_arrived(None);
        let m = v.page.as_ref().and_then(|p| p.motion.as_ref()).unwrap();
        assert_eq!((m.move_id, m.duration()), (None, 48), "the generic effect");
        assert_eq!(v.move_request(), None);
    }

    /// `cantSwitchMessage`: 77 and 76 first, then 78 naming the held-in active Pokémon; a forced switch goes through.
    #[test]
    fn shift_refuses_a_trapped_active_pokemon() {
        let mut v = View::new(side(20), side(20), Language::Korean);
        let mut active = side(20);
        active.name = "코뿌리".into();
        v.roster = vec![
            ("lead".into(), active),
            ("bench".into(), side(20)),
            ("down".into(), side(0)),
        ];
        v.active = "lead".into();
        v.trapped = true;
        let shift = |v: &mut View, slot: usize| {
            v.open_party(v.forced);
            v.party.as_mut().unwrap().select = Some((slot, Select::new()));
            let action = v.key(Key::Confirm);
            let message = v
                .party
                .as_ref()
                .and_then(|p| p.select.as_ref())
                .and_then(|(_, s)| s.message.clone());
            (action, message)
        };
        assert_eq!(
            shift(&mut v, 1),
            (None, Some("코뿌리를 돌아오게 할 수 없습니다!".into()))
        );
        assert_eq!(
            shift(&mut v, 2).1,
            Some("파이리는 싸우기 위한 기력이 남아있지 않습니다!".into())
        );
        v.forced = true;
        assert_eq!(
            shift(&mut v, 1).0,
            Some(Action::Command(pokeailday::adventure::Command::Switch(
                "bench".into()
            )))
        );
    }

    /// `BattleShownHPCheckTests`: a hit page that starts from other HP than the HUD showed is reported once per
    /// opponent with numbers only; the same HP or a nearby battle is not.
    #[test]
    fn a_hit_from_other_hp_than_shown_is_reported_once() {
        let hit = |start: u32, end: u32| Page {
            learning: None,
            level_up: None,
            level_up_of: None,
            defeat: false,
            motion: Some(pokeailday::adventure::Motion {
                player_hp: start,
                opponent_hp: 20,
                effect: None,
                player_acts: false,
                targets_player: true,
                lunges: true,
                move_id: None,
                variant: 0,
                original: None,
            }),
            stage: None,
            experience: None,
            trainer: None,
            message: "hit".into(),
            player: side(end),
            opponent: side(20),
        };
        let mut v = View::new(side(20), side(20), Language::Korean);
        *v.shown.borrow_mut() = Some(Shown {
            dex: 4,
            name: "파이리".into(),
            hp: 20,
            source: "idle",
        });
        v.play(vec![hit(20, 15)], After::Command);
        assert!(v.mismatch.take().is_none(), "the same HP");
        v.pages.push_back(hit(10, 5));
        v.advance();
        let event = v.mismatch.take().expect("reported");
        assert_eq!(event.name, "battle_hp_display_mismatch");
        assert_eq!(event.property("shownHP"), Some(&20u32.into()));
        assert_eq!(event.property("startHP"), Some(&10u32.into()));
        assert_eq!(
            event.property("battleKind"),
            Some(&"wild".to_owned().into())
        );
        v.pages.push_back(hit(1, 0));
        v.advance();
        assert!(v.mismatch.is_none(), "once per opponent");
        let mut link = View::new(side(20), side(20), Language::Korean);
        link.link = true;
        link.play(vec![hit(3, 1)], After::Command);
        assert!(link.mismatch.is_none(), "not in a nearby battle");
    }
}
