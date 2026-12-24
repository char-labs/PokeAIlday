//! macOS `HGSSTradeScreen` (spec 2026-11-22-local-network-trade): find a trainer by their card, put up one Pokémon
//! each, and settle once both confirm the pair. The screen draws what `link::center` holds and turns keys and
//! clicks into `Action`s; the app carries them out.

use crate::battle::unown::icon_file;
use std::rc::Rc;

use super::Assets;
use super::field::{DIALOGUE_LINE, dialogue_frame, dialogue_text};
use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::Key;
use super::nearby_blocks::{BlockPanel, Card, Outcome};
use super::text::{self, Face, Fonts, Style};
use super::trainer_card::id_text;
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::link::center::{Completed, Status, ending_text};
use crate::link::message::Trainer;
use crate::link::pokemon::GamePokemon;
use crate::link::trade::{Phase, Rejection, Session};

/// The card art's own reds (palette 0 of a/0/4/9).
pub const CARD_FILL: u32 = 0xFFAD9C;
pub const CARD_BAND: u32 = 0xFFCEC5;
pub const CARD_EDGE: u32 = 0xD65229;
/// `HGSSTrainerCardScreen.ink`.
pub(super) const CARD_INK: u32 = 0x4A4A4A;

/// `NearbyPage`: three trainers fit under the player's own card. The cursor indexes the whole list, followed by
/// the footer buttons.
#[derive(Clone, Copy)]
pub(super) struct NearbyPage {
    pub count: usize,
    pub cursor: usize,
}

impl NearbyPage {
    const SIZE: usize = 3;

    fn last(self) -> usize {
        self.count.saturating_sub(1) / Self::SIZE
    }

    fn number(self) -> usize {
        self.last().min(self.cursor / Self::SIZE)
    }

    /// The list indices on this page.
    pub fn shown(self) -> std::ops::Range<usize> {
        let start = self.number() * Self::SIZE;
        start..(start + Self::SIZE).min(self.count)
    }

    /// The cursor one page back or on, around the ends; `None` with one page.
    pub fn turned(self, forward: bool) -> Option<usize> {
        let pages = self.last() + 1;
        let end = self.count.saturating_sub(1);
        let page = (self.number() + if forward { 1 } else { pages - 1 }) % pages;
        (pages > 1).then(|| end.min(page * Self::SIZE + self.cursor.min(end) % Self::SIZE))
    }

    /// The cursor after the list changed: on the same trainer, or on the footer when they left, so the next Enter
    /// does not ask someone else.
    pub fn relocated(cursor: usize, old: &[String], new: &[String]) -> usize {
        match old.get(cursor) {
            Some(id) => new.iter().position(|n| n == id).unwrap_or(new.len()),
            None if old.is_empty() => 0,
            None => new.len() + cursor - old.len(),
        }
    }

    /// `NearbyPageButtons`: ◀ and ▶ at the right of the title line.
    fn arrows(self, fonts: &Fonts) -> [Rect; 2] {
        let label = fonts.width(Style::medium(18.0, WHITE), &self.label());
        [
            Rect::new(504.0 - 28.0 - 8.0 - label - 8.0 - 28.0, 0.0, 28.0, 36.0),
            Rect::new(504.0 - 28.0, 0.0, 28.0, 36.0),
        ]
    }

    fn label(self) -> String {
        format!("{} / {}", self.number() + 1, self.last() + 1)
    }

    pub fn draw(self, canvas: &mut Canvas, fonts: &Fonts, k: f64) {
        if self.last() == 0 {
            return;
        }
        let [previous, next] = self.arrows(fonts);
        let style = Style::medium(18.0, WHITE);
        let y = 8.0;
        for (rect, glyph) in [(previous, "◀"), (next, "▶")] {
            let x = rect.x + (rect.w - fonts.width(style, glyph)) / 2.0;
            text::draw(fonts, canvas, style, glyph, (x, y), k, 1.0);
        }
        let x = previous.x + previous.w + 8.0;
        text::draw(fonts, canvas, style, &self.label(), (x, y), k, 1.0);
    }

    /// The cursor after a click on an arrow.
    pub fn clicked(self, fonts: &Fonts, point: (f64, f64)) -> Option<usize> {
        let side = self.arrows(fonts).iter().position(|r| r.contains(point))?;
        self.turned(side == 1)
    }
}

/// A party member as the choosing list shows it.
#[derive(Clone, Debug, PartialEq)]
pub struct Member {
    pub id: String,
    pub dex: u32,
    /// Unown's form (`unown::file_key`).
    pub form: Option<String>,
    pub name: String,
    pub level: u32,
    /// Fainted, edited or a Volt Tackle the other app cannot take: drawn dimmed, still pressable for the reason.
    pub dimmed: bool,
}

/// What the screen shows, taken from the app on each change.
#[derive(Clone, Debug, Default)]
pub struct Snapshot {
    pub me: Option<Trainer>,
    pub block: Option<Rejection>,
    pub unsettled: bool,
    pub status: Option<Status>,
    /// Trainers to ask, then blocked ones (true).
    pub rows: Vec<(Trainer, bool)>,
    /// 차단 관리: blocked cards, then trainers nearby (`nearby_blocks::cards`), and how many are blocked.
    pub blocks: Vec<Card>,
    pub blocked_count: usize,
    pub notice: Option<String>,
    pub session: Option<Session>,
    pub completed: Option<Completed>,
    pub party: Vec<Member>,
    /// Dex number, species and display name of every species, for the other side's preview and offer.
    pub names: Vec<(u32, String, String)>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Action {
    Request(Trainer),
    /// Block (true) or lift a trainer by ID, after the 차단 관리 question.
    Block(String, bool),
    Accept,
    Decline,
    Cancel,
    Confirm,
    Offer(String),
    /// The cursor points at a party Pokémon (or nothing).
    Preview(Option<String>),
    Dismiss,
    Finish,
    Close,
}

/// What a target does: an `Action` for the app, or the screen's own 차단 관리.
#[derive(Clone, Debug, PartialEq)]
enum Pick {
    Act(Action),
    Blocks,
    Ask(Card),
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Input {
    Mouse,
    Keyboard,
}

pub struct TradeScreen {
    cursor: usize,
    input: Option<Input>,
    /// Why the last offer was refused, in the strip.
    notice: Option<String>,
    phase: Option<Phase>,
    lower: Option<Rc<Image>>,
    cards: [Option<Rc<Image>>; 2],
    icons: std::cell::RefCell<std::collections::HashMap<String, Option<Rc<Image>>>>,
    assets: Rc<Assets>,
    blocks: Option<BlockPanel>,
    /// The lobby\'s trainers as last seen, to keep the cursor on the same one.
    ids: Vec<String>,
}

/// The pictures the screen reads, for a worker to read ahead.
pub fn files() -> Vec<String> {
    [
        "lower-background",
        "card-trainer-male",
        "card-trainer-female",
    ]
    .iter()
    .map(|n| format!("HGSSTrainerCardArtwork/{n}.png"))
    .collect()
}

fn label_style(size: f64) -> Style {
    Style::new(Face::Regular, size, WHITE)
}

/// `label`: white with the card ink one step down-right.
pub(super) fn label(
    canvas: &mut Canvas,
    fonts: &Fonts,
    line: &str,
    (x, y): (f64, f64),
    size: f64,
    k: f64,
) {
    let shadow = Style::new(Face::Regular, size, CARD_INK);
    text::draw(fonts, canvas, shadow, line, (x + 2.0, y + 2.0), k, 1.0);
    text::draw(fonts, canvas, label_style(size), line, (x, y), k, 1.0);
}

/// `hgssFit`: the size that keeps `line` within `width`, down to half.
pub(super) fn fit(fonts: &Fonts, style: Style, line: &str, width: f64) -> Style {
    let natural = fonts.width(style, line);
    if natural <= width || natural <= 0.0 {
        return style;
    }
    Style {
        size: style.size * (width / natural).max(0.5),
        ..style
    }
}

impl TradeScreen {
    /// The pictures read for the screen, the trade sequence's artwork among them.
    pub fn assets(&self) -> &Assets {
        &self.assets
    }

    pub fn new(assets: Rc<Assets>) -> TradeScreen {
        let read = |n: &str| assets.image(&format!("HGSSTrainerCardArtwork/{n}.png"));
        TradeScreen {
            cursor: 0,
            input: None,
            notice: None,
            phase: None,
            lower: read("lower-background"),
            cards: [read("card-trainer-male"), read("card-trainer-female")],
            icons: Default::default(),
            assets,
            blocks: None,
            ids: Vec::new(),
        }
    }

    /// A menu icon by its file (`unown::icon_file`).
    fn icon(&self, file: &str) -> Option<Rc<Image>> {
        self.icons
            .borrow_mut()
            .entry(file.to_owned())
            .or_insert_with(|| self.assets.image(file))
            .clone()
    }

    /// The session moved on: the cursor starts again (`onChange(of: session?.phase)`).
    pub fn sync(&mut self, snap: &Snapshot) {
        let phase = snap.session.as_ref().map(|s| s.phase);
        if phase != self.phase {
            self.phase = phase;
            // An incoming request starts on 아니요 so a key already pressed does not accept it.
            self.cursor = usize::from(phase == Some(Phase::Incoming));
            self.input = None;
            self.notice = None;
            self.blocks = None;
        }
        let ids: Vec<String> = snap.rows.iter().map(|r| r.0.id.clone()).collect();
        if ids != self.ids {
            if phase.is_none() && self.blocks.is_none() {
                self.cursor = NearbyPage::relocated(self.cursor, &self.ids, &ids);
            }
            self.ids = ids;
        }
    }

    /// The party member the cursor shows the other side, when it may.
    pub fn focused(&self, snap: &Snapshot) -> Option<String> {
        let can = snap.block.is_none() && snap.session.as_ref().is_some_and(Session::can_offer);
        (self.input.is_some() && can)
            .then(|| snap.party.get(self.cursor).map(|m| m.id.clone()))
            .flatten()
    }

    pub fn offer_refused(&mut self, rejection: Option<Rejection>, language: Language) {
        self.notice = rejection.map(|r| language.s(r.message()));
    }

    // MARK: Drawing

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        snap: &Snapshot,
        language: Language,
        k: f64,
    ) {
        if let Some(lower) = &self.lower {
            canvas.draw_picture(lower, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some(blocks) = &self.blocks {
            return blocks.draw(canvas, fonts, &snap.blocks, snap.blocked_count, language, k);
        }
        if let Some(done) = &snap.completed {
            // The panel plays `ui::trade_sequence` over this; the line shows while its pictures load and when
            // animations are off.
            let line = language.t(
                "{name}에게 {given|을/를} 보내고\n{received|을/를} 받았어요!",
                &[
                    ("name", &done.peer.name),
                    ("given", &species(snap, &done.given).1),
                    ("received", &species(snap, &done.received).1),
                ],
            );
            return self.dialogue(
                canvas,
                fonts,
                &line,
                Some(&done.peer),
                &[language.s("확인")],
                language,
                k,
            );
        }
        if let Some(block) = snap.block {
            return self.dialogue(
                canvas,
                fonts,
                &language.s(block.message()),
                None,
                &[language.s("돌아가기")],
                language,
                k,
            );
        }
        let Some(session) = &snap.session else {
            return self.lobby(canvas, fonts, snap, language, k);
        };
        let name = [("name", session.peer.name.as_str())];
        match session.phase {
            Phase::Requesting => self.dialogue(
                canvas,
                fonts,
                &language.t("{name}의 답을 기다리고 있어요…", &name),
                Some(&session.peer),
                &[language.s("그만두기")],
                language,
                k,
            ),
            Phase::Incoming => self.dialogue(
                canvas,
                fonts,
                &language.t("{name|이/가} 교환을 신청했어요.\n교환할까요?", &name),
                Some(&session.peer),
                &[language.s("예"), language.s("아니요"), language.s("차단")],
                language,
                k,
            ),
            Phase::Choosing | Phase::Settled => {
                self.choosing(canvas, fonts, snap, session, language, k)
            }
            Phase::Ended(ending) => self.dialogue(
                canvas,
                fonts,
                &ending_text(language, ending, &session.peer),
                Some(&session.peer),
                &[language.s("확인")],
                language,
                k,
            ),
        }
    }

    /// `HGSSTradeTrainerRow` at (`x`, `y`), 496 × 60.
    #[allow(clippy::too_many_arguments)]
    fn row(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        trainer: &Trainer,
        caption: Option<&str>,
        selected: bool,
        (x, y): (f64, f64),
        opacity: f64,
        k: f64,
    ) {
        let rect = Rect::new(x, y, 496.0, 60.0);
        hgss::fill_frame(canvas, rect, 6.0, 0.0, CARD_FILL, opacity, k);
        // The picture frame of the card layer (x 170…238, y 48…120), shown from the head down.
        let card = &self.cards[usize::from(trainer.appearance != "male")];
        if let Some(card) = card {
            let face = card.crop(172, 50, 36, 26);
            canvas.draw_picture(
                &face,
                ((x + 10.0) * k, (y + 4.0) * k),
                (72.0 * k, 52.0 * k),
                opacity,
            );
        }
        let caption_style = Style::new(Face::Regular, 16.0, CARD_EDGE);
        let name_style = Style::new(Face::Regular, 22.0, CARD_INK);
        let (ch, nh) = (
            fonts.line_height(Face::Regular, 16.0),
            fonts.line_height(Face::Regular, 22.0),
        );
        let height = caption.map_or(nh, |_| ch + 4.0 + nh);
        let mut top = y + (60.0 - height) / 2.0;
        if let Some(caption) = caption {
            text::draw(
                fonts,
                canvas,
                caption_style,
                caption,
                (x + 94.0, top),
                k,
                opacity,
            );
            top += ch + 4.0;
        }
        text::draw(
            fonts,
            canvas,
            name_style,
            &trainer.name,
            (x + 94.0, top),
            k,
            opacity,
        );
        // The ID No. box on the right.
        let id_style = Style::new(Face::Regular, 20.0, CARD_INK);
        let id = id_text(&trainer.id);
        let (lw, iw) = (fonts.width(id_style, "ID No."), fonts.width(id_style, &id));
        let lh = fonts.line_height(Face::Regular, 20.0);
        let box_w = lw + 8.0 + iw + 20.0;
        let band = Rect::new(
            x + 486.0 - box_w,
            y + (60.0 - lh - 8.0) / 2.0,
            box_w,
            lh + 8.0,
        );
        hgss::fill_frame(canvas, band, 6.0, 0.0, CARD_BAND, opacity, k);
        text::draw(
            fonts,
            canvas,
            id_style,
            "ID No.",
            (band.x + 10.0, band.y + 4.0),
            k,
            opacity * 0.75,
        );
        text::draw(
            fonts,
            canvas,
            id_style,
            &id,
            (band.x + 18.0 + lw, band.y + 4.0),
            k,
            opacity,
        );
        let (line, color) = if selected {
            (3.0, WHITE)
        } else {
            (2.0, CARD_EDGE)
        };
        hgss::stroke_frame(canvas, rect, 6.0, 0.0, line, color, opacity, k);
    }

    fn heading(canvas: &mut Canvas, fonts: &Fonts, line: &str, k: f64) {
        label(canvas, fonts, line, (12.0, 8.0), 22.0, k);
    }

    /// The bottom strip at (8, 336), 496 × 44: a status line and the screen's buttons, right-aligned.
    fn strip_buttons(fonts: &Fonts, titles: &[String]) -> Vec<Rect> {
        let mut right = 504.0;
        let mut rects: Vec<Rect> = titles
            .iter()
            .rev()
            .map(|t| {
                let w = hgss::button_width(fonts, t);
                right -= w;
                let r = Rect::new(right, 340.0, w, 36.0);
                right -= 8.0;
                r
            })
            .collect();
        rects.reverse();
        rects
    }

    #[allow(clippy::too_many_arguments)]
    fn strip(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        line: &str,
        titles: &[String],
        first: usize,
        disabled_first: bool,
        k: f64,
    ) {
        let rects = Self::strip_buttons(fonts, titles);
        let left = rects.first().map_or(504.0, |r| r.x - 8.0);
        let rows = text::wrap(fonts, label_style(18.0), line, left - 8.0);
        let lh = fonts.line_height(Face::Regular, 18.0);
        let top = 336.0 + (44.0 - lh * rows.len().min(2) as f64) / 2.0;
        for (i, row) in rows.iter().take(2).enumerate() {
            label(canvas, fonts, row, (8.0, top + i as f64 * lh), 18.0, k);
        }
        for (i, (title, rect)) in titles.iter().zip(rects).enumerate() {
            let state = if i == 0 && disabled_first {
                ButtonState::Disabled
            } else if self.cursor == first + i {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, title, rect, state, false, k);
        }
    }

    /// The dialogue box along the bottom with its buttons in a 112-point column on the right.
    fn dialogue_buttons(count: usize) -> Vec<Rect> {
        let top = 384.0 - (44.0 * count as f64 + 4.0 * count.saturating_sub(1) as f64);
        (0..count)
            .map(|i| Rect::new(400.0, top + i as f64 * 48.0, 112.0, 44.0))
            .collect()
    }

    #[allow(clippy::too_many_arguments)]
    fn dialogue(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        line: &str,
        peer: Option<&Trainer>,
        buttons: &[String],
        language: Language,
        k: f64,
    ) {
        Self::heading(canvas, fonts, &language.s("교환"), k);
        if let Some(peer) = peer {
            self.row(canvas, fonts, peer, None, false, (8.0, 100.0), 1.0, k);
        }
        let panel = Rect::new(
            0.0,
            384.0 - (DIALOGUE_LINE * 2.0 + 32.0),
            388.0,
            DIALOGUE_LINE * 2.0 + 32.0,
        );
        dialogue_frame(canvas, panel, k);
        dialogue_text(
            canvas,
            fonts,
            line,
            (panel.x + 24.0, panel.y + 16.0),
            INK,
            k,
        );
        for (i, (title, rect)) in buttons
            .iter()
            .zip(Self::dialogue_buttons(buttons.len()))
            .enumerate()
        {
            let state = if self.cursor == i {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, title, rect, state, false, k);
        }
    }

    fn page(&self, snap: &Snapshot) -> NearbyPage {
        NearbyPage {
            count: snap.rows.len(),
            cursor: self.cursor,
        }
    }

    /// The lobby is up, not a session, a result or the reason trading is closed.
    fn in_lobby(snap: &Snapshot) -> bool {
        snap.session.is_none() && snap.completed.is_none() && snap.block.is_none()
    }

    fn lobby(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        snap: &Snapshot,
        language: Language,
        k: f64,
    ) {
        Self::heading(canvas, fonts, &language.s("교환"), k);
        if let Some(me) = &snap.me {
            self.row(
                canvas,
                fonts,
                me,
                Some(&language.s("나")),
                false,
                (8.0, 36.0),
                1.0,
                k,
            );
        }
        let nearby = snap.rows.len();
        let heading = if nearby > 0 {
            language.s("근처 트레이너")
        } else if snap.status == Some(Status::Searching) {
            language.s("근처 트레이너를 찾고 있어요…")
        } else {
            String::new()
        };
        label(canvas, fonts, &heading, (12.0, 104.0), 18.0, k);
        let page = self.page(snap);
        page.draw(canvas, fonts, k);
        for (slot, i) in page.shown().enumerate() {
            let (trainer, blocked) = &snap.rows[i];
            let caption = blocked.then(|| language.s("차단한 트레이너"));
            let opacity = if *blocked { 0.6 } else { 1.0 };
            let y = 126.0 + 68.0 * slot as f64;
            self.row(
                canvas,
                fonts,
                trainer,
                caption.as_deref(),
                self.cursor == i,
                (8.0, y),
                opacity,
                k,
            );
        }
        if nearby == 0 {
            let panel = Rect::new(0.0, 150.0, 512.0, DIALOGUE_LINE * 3.0 + 32.0);
            dialogue_frame(canvas, panel, k);
            for (i, row) in empty_text(snap.status, language)
                .split('\n')
                .take(3)
                .enumerate()
            {
                let at = (panel.x + 24.0, panel.y + 16.0 + i as f64 * DIALOGUE_LINE);
                text::draw(
                    fonts,
                    canvas,
                    super::field::dialogue_style(INK),
                    row,
                    at,
                    k,
                    1.0,
                );
            }
        }
        let open = snap.rows.iter().filter(|r| !r.1).count();
        let line = if snap.unsettled {
            language.s(Rejection::PendingTrade.message())
        } else if let Some(notice) = &snap.notice {
            notice.clone()
        } else if nearby > page.shown().len() {
            language.s("← →로 목록을 넘겨요.")
        } else if open == 0 {
            String::new()
        } else {
            language.s("교환할 상대를 골라 주세요.")
        };
        self.strip(
            canvas,
            fonts,
            &line,
            &[language.s("차단 관리"), language.s("돌아가기")],
            nearby,
            false,
            k,
        );
    }

    fn choosing(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        snap: &Snapshot,
        session: &Session,
        language: Language,
        k: f64,
    ) {
        Self::heading(
            canvas,
            fonts,
            &language.t("{name|과/와} 교환", &[("name", &session.peer.name)]),
            k,
        );
        let row_style = Style::new(Face::Regular, 18.0, INK);
        let lh = fonts.line_height(Face::Regular, 18.0);
        for (i, m) in snap.party.iter().enumerate() {
            let rect = Rect::new(8.0, 36.0 + 48.0 * i as f64, 236.0, 44.0);
            let offered = session.my_offer.as_ref().is_some_and(|p| p.id == m.id);
            let opacity = if m.dimmed { 0.6 } else { 1.0 };
            let fill = if offered {
                (CARD_BAND, 1.0)
            } else {
                (WHITE, 0.92)
            };
            hgss::fill_frame(canvas, rect, 4.0, 0.0, fill.0, fill.1 * opacity, k);
            if let Some(icon) = self.icon(&icon_file(m.dex, m.form.as_deref())) {
                canvas.draw_picture(
                    &icon,
                    ((rect.x + 8.0) * k, (rect.y + 2.0) * k),
                    (40.0 * k, 40.0 * k),
                    opacity,
                );
            }
            let level = format!("Lv.{}", m.level);
            let lw = fonts.width(row_style, &level);
            let ty = rect.y + (44.0 - lh) / 2.0;
            let name_style = fit(fonts, row_style, &m.name, 236.0 - 16.0 - 40.0 - 12.0 - lw);
            text::draw(
                fonts,
                canvas,
                name_style,
                &m.name,
                (rect.x + 54.0, ty),
                k,
                opacity,
            );
            text::draw(
                fonts,
                canvas,
                row_style,
                &level,
                (rect.x + 228.0 - lw, ty),
                k,
                opacity,
            );
            let (line, color) = if self.cursor == i {
                (3.0, WHITE)
            } else {
                (1.0, INK)
            };
            hgss::stroke_frame(canvas, rect, 4.0, 0.0, line, color, 1.0, k);
        }
        let shown = |p: &GamePokemon| {
            let (dex, name) = species(snap, p);
            let icon = icon_file(dex, p.unown_form.as_deref());
            (icon, name, p.progression.profile.level.clamp(0, 100) as u32)
        };
        self.offer_box(
            canvas,
            fonts,
            &language.s("나"),
            session.my_offer.as_ref().map(shown),
            session.i_confirmed,
            None,
            None,
            64.0,
            (256.0, 36.0),
            language,
            k,
        );
        let status = (session.phase == Phase::Choosing).then(|| {
            language.s(if session.their_offer.is_none() {
                "고르는 중"
            } else if session.my_offer.is_none() {
                "제시함"
            } else {
                "확인 대기"
            })
        });
        let focus = session
            .their_focus_preview()
            .and_then(|d| u32::try_from(d).ok());
        self.offer_box(
            canvas,
            fonts,
            &session.peer.name,
            session.their_offer.as_ref().map(shown),
            session.they_confirmed,
            focus.map(|d| {
                (
                    icon_file(d, None),
                    snap.names
                        .iter()
                        .find(|n| n.0 == d)
                        .map(|n| n.2.clone())
                        .unwrap_or_default(),
                )
            }),
            status,
            56.0,
            (256.0, 188.0),
            language,
            k,
        );
        let line = self
            .notice
            .clone()
            .unwrap_or_else(|| status_text(session, &snap.names, language));
        let buttons = if session.phase == Phase::Settled {
            vec![]
        } else {
            vec![language.s("교환한다"), language.s("그만두기")]
        };
        self.strip(
            canvas,
            fonts,
            &line,
            &buttons,
            snap.party.len(),
            !session.can_confirm(),
            k,
        );
    }

    #[allow(clippy::too_many_arguments)]
    fn offer_box(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        title: &str,
        pokemon: Option<(String, String, u32)>,
        confirmed: bool,
        focus: Option<(String, String)>,
        status: Option<String>,
        icon_size: f64,
        (x, y): (f64, f64),
        language: Language,
        k: f64,
    ) {
        let rect = Rect::new(x, y, 248.0, 144.0);
        hgss::fill_frame(canvas, rect, 6.0, 0.0, WHITE, 0.92, k);
        let small = Style::new(Face::Regular, 16.0, INK);
        let sh = fonts.line_height(Face::Regular, 16.0);
        let inner = (x + 8.0, y + 8.0, 232.0);
        // The header: the title on the left, the other side's state on the right.
        let right: Option<(String, u32)> = if confirmed {
            Some((language.s("확인!"), CARD_EDGE))
        } else if focus.is_some() {
            None
        } else {
            status.map(|s| (s, CARD_EDGE))
        };
        let mut right_w = right.as_ref().map_or(0.0, |(s, _)| fonts.width(small, s));
        if let (false, Some((file, name))) = (confirmed, &focus) {
            // "보는 중" over the species, with its 16-point icon.
            let tiny = Style::new(Face::Regular, 12.0, CARD_EDGE);
            let nw = fonts
                .width(
                    Style {
                        color: CARD_EDGE,
                        ..small
                    },
                    name,
                )
                .max(fonts.width(tiny, &language.s("보는 중")));
            right_w = 16.0 + 4.0 + nw;
            let left = inner.0 + inner.2 - right_w;
            if let Some(icon) = self.icon(file) {
                canvas.draw_picture(
                    &icon,
                    (left * k, (inner.1 + 2.0) * k),
                    (16.0 * k, 16.0 * k),
                    1.0,
                );
            }
            text::draw(
                fonts,
                canvas,
                tiny,
                &language.s("보는 중"),
                (left + 20.0, inner.1 - 4.0),
                k,
                1.0,
            );
            text::draw(
                fonts,
                canvas,
                Style {
                    color: CARD_EDGE,
                    ..small
                },
                name,
                (left + 20.0, inner.1 + 8.0),
                k,
                1.0,
            );
        } else if let Some((s, color)) = &right {
            text::draw(
                fonts,
                canvas,
                Style {
                    color: *color,
                    ..small
                },
                s,
                (inner.0 + inner.2 - right_w, inner.1),
                k,
                1.0,
            );
        }
        let title_style = fit(fonts, small, title, inner.2 - right_w - 8.0);
        text::draw(
            fonts,
            canvas,
            title_style,
            title,
            (inner.0, inner.1),
            k,
            1.0,
        );
        let body_top = inner.1 + sh + 4.0;
        let body_h = y + 136.0 - body_top;
        match pokemon {
            Some((file, name, level)) => {
                let name_style = fit(fonts, Style::new(Face::Regular, 20.0, INK), &name, inner.2);
                let level_style = Style::new(Face::Regular, 18.0, INK);
                let (nh, lh) = (
                    fonts.line_height(Face::Regular, 20.0),
                    fonts.line_height(Face::Regular, 18.0),
                );
                let total = icon_size + 4.0 + nh + 4.0 + lh;
                let mut top = body_top + (body_h - total) / 2.0;
                if let Some(icon) = self.icon(&file) {
                    let left = x + (248.0 - icon_size) / 2.0;
                    canvas.draw_picture(
                        &icon,
                        (left * k, top * k),
                        (icon_size * k, icon_size * k),
                        1.0,
                    );
                }
                top += icon_size + 4.0;
                let nw = fonts.width(name_style, &name);
                text::draw(
                    fonts,
                    canvas,
                    name_style,
                    &name,
                    (x + (248.0 - nw) / 2.0, top),
                    k,
                    1.0,
                );
                top += nh + 4.0;
                let level = format!("Lv.{level}");
                let lw = fonts.width(level_style, &level);
                text::draw(
                    fonts,
                    canvas,
                    level_style,
                    &level,
                    (x + (248.0 - lw) / 2.0, top),
                    k,
                    1.0,
                );
            }
            None => {
                let q = Style::new(Face::Regular, 32.0, INK);
                let (qw, qh) = (fonts.width(q, "?"), fonts.line_height(Face::Regular, 32.0));
                let at = (x + (248.0 - qw) / 2.0, body_top + (body_h - qh) / 2.0);
                text::draw(fonts, canvas, q, "?", at, k, 0.4);
            }
        }
        hgss::stroke_frame(
            canvas,
            rect,
            6.0,
            0.0,
            2.0,
            if confirmed { CARD_EDGE } else { INK },
            1.0,
            k,
        );
    }

    // MARK: Input

    /// Every step is one column of choices followed by its buttons; arrows walk it and Enter picks.
    fn actions(&self, snap: &Snapshot) -> Vec<Option<Pick>> {
        let act = |a: Action| Some(Pick::Act(a));
        if snap.completed.is_some() {
            return vec![act(Action::Finish)];
        }
        if snap.block.is_some() {
            return vec![act(Action::Close)];
        }
        let Some(session) = &snap.session else {
            let rows = snap.rows.iter().map(|(t, blocked)| {
                if *blocked {
                    Some(Pick::Ask(Card {
                        id: t.id.clone(),
                        name: Some(t.name.clone()),
                        blocked: true,
                    }))
                } else {
                    (!snap.unsettled).then(|| Pick::Act(Action::Request(t.clone())))
                }
            });
            return rows
                .chain([Some(Pick::Blocks), act(Action::Close)])
                .collect();
        };
        match session.phase {
            Phase::Requesting => vec![act(Action::Cancel)],
            Phase::Incoming => vec![
                act(Action::Accept),
                act(Action::Decline),
                Some(Pick::Ask(Card {
                    id: session.peer.id.clone(),
                    name: Some(session.peer.name.clone()),
                    blocked: false,
                })),
            ],
            Phase::Ended(_) => vec![act(Action::Dismiss)],
            Phase::Settled => vec![None],
            Phase::Choosing => {
                let offers = snap.party.iter().map(|m| {
                    session
                        .can_offer()
                        .then(|| Pick::Act(Action::Offer(m.id.clone())))
                });
                let confirm = session.can_confirm().then_some(Pick::Act(Action::Confirm));
                offers.chain([confirm, act(Action::Cancel)]).collect()
            }
        }
    }

    /// Carries out a pick: 차단 관리 opens here, everything else goes to the app.
    fn pick(&mut self, pick: Option<Pick>) -> Option<Action> {
        match pick? {
            Pick::Act(action) => Some(action),
            Pick::Blocks => {
                self.blocks = Some(BlockPanel::new());
                None
            }
            Pick::Ask(card) => {
                self.blocks = Some(BlockPanel::ask(card));
                None
            }
        }
    }

    fn blocks_outcome(&mut self, outcome: Option<Outcome>) -> Option<Action> {
        match outcome? {
            Outcome::Change { id, blocked, leave } => {
                if leave {
                    self.blocks = None;
                }
                Some(Action::Block(id, blocked))
            }
            Outcome::Back => {
                self.blocks = None;
                None
            }
        }
    }

    pub fn key(&mut self, key: Key, snap: &Snapshot) -> Option<Action> {
        if let Some(blocks) = &mut self.blocks {
            let outcome = blocks.key(key, &snap.blocks, snap.blocked_count);
            return self.blocks_outcome(outcome);
        }
        if matches!(key, Key::Left | Key::Right)
            && Self::in_lobby(snap)
            && let Some(cursor) = self.page(snap).turned(key == Key::Right)
        {
            self.cursor = cursor;
            return None;
        }
        let actions = self.actions(snap);
        let count = actions.len().max(1);
        let cursor = self.cursor.min(count - 1);
        match key {
            Key::Up | Key::Left => {
                self.cursor = (cursor + count - 1) % count;
                self.input = Some(Input::Keyboard);
                None
            }
            Key::Down | Key::Right => {
                self.cursor = (cursor + 1) % count;
                self.input = Some(Input::Keyboard);
                None
            }
            Key::Confirm => self.pick(actions.get(cursor).cloned().flatten()),
            Key::Cancel | Key::Back => {
                if snap.completed.is_some() {
                    Some(Action::Finish)
                } else if let Some(session) = &snap.session {
                    match session.phase {
                        Phase::Settled => None,
                        Phase::Ended(_) => Some(Action::Dismiss),
                        Phase::Incoming => Some(Action::Decline),
                        _ => Some(Action::Cancel),
                    }
                } else {
                    Some(Action::Close)
                }
            }
            _ => None,
        }
    }

    /// The hit rectangles in cursor order.
    fn targets(&self, fonts: &Fonts, snap: &Snapshot, language: Language) -> Vec<Rect> {
        if snap.completed.is_some() || snap.block.is_some() {
            return Self::dialogue_buttons(1);
        }
        let Some(session) = &snap.session else {
            // Trainers on the other pages have no rectangle to hit.
            let shown = self.page(snap).shown();
            let rows = (0..snap.rows.len()).map(|i| match i.checked_sub(shown.start) {
                Some(slot) if i < shown.end => {
                    Rect::new(8.0, 126.0 + 68.0 * slot as f64, 496.0, 60.0)
                }
                _ => Rect::new(0.0, 0.0, 0.0, 0.0),
            });
            let strip = [language.s("차단 관리"), language.s("돌아가기")];
            return rows.chain(Self::strip_buttons(fonts, &strip)).collect();
        };
        match session.phase {
            Phase::Requesting | Phase::Ended(_) => Self::dialogue_buttons(1),
            Phase::Incoming => Self::dialogue_buttons(3),
            Phase::Settled => vec![],
            Phase::Choosing => {
                let rows = (0..snap.party.len())
                    .map(|i| Rect::new(8.0, 36.0 + 48.0 * i as f64, 236.0, 44.0));
                let buttons =
                    Self::strip_buttons(fonts, &[language.s("교환한다"), language.s("그만두기")]);
                rows.chain(buttons).collect()
            }
        }
    }

    /// Moves the cursor to what the pointer is over; true when it moved.
    pub fn hover(
        &mut self,
        point: (f64, f64),
        fonts: &Fonts,
        snap: &Snapshot,
        language: Language,
    ) -> bool {
        if let Some(blocks) = &mut self.blocks {
            let blocked = snap.blocked_count;
            return blocks
                .pointer(point, false, fonts, &snap.blocks, blocked, language)
                .0;
        }
        let hit = self
            .targets(fonts, snap, language)
            .iter()
            .position(|r| r.contains(point));
        let before = (self.cursor, self.input);
        match hit {
            Some(i) => {
                self.cursor = i;
                self.input = Some(Input::Mouse);
            }
            None if self.input == Some(Input::Mouse) => self.input = None,
            None => {}
        }
        before != (self.cursor, self.input)
    }

    pub fn click(
        &mut self,
        point: (f64, f64),
        fonts: &Fonts,
        snap: &Snapshot,
        language: Language,
    ) -> Option<Action> {
        if let Some(blocks) = &mut self.blocks {
            let blocked = snap.blocked_count;
            let outcome = blocks
                .pointer(point, true, fonts, &snap.blocks, blocked, language)
                .1;
            return self.blocks_outcome(outcome);
        }
        if Self::in_lobby(snap)
            && let Some(cursor) = self.page(snap).clicked(fonts, point)
        {
            self.cursor = cursor;
            return None;
        }
        let hit = self
            .targets(fonts, snap, language)
            .iter()
            .position(|r| r.contains(point))?;
        self.cursor = hit;
        let pick = self.actions(snap).get(hit).cloned().flatten();
        self.pick(pick)
    }
}

/// A traded Pokémon's dex number and display name (its nickname when it has one).
pub fn species(snap: &Snapshot, p: &GamePokemon) -> (u32, String) {
    let found = snap
        .names
        .iter()
        .find(|n| n.1 == p.progression.profile.species_name);
    let dex = found.map_or(0, |n| n.0);
    let name = p
        .nickname
        .clone()
        .or_else(|| found.map(|n| n.2.clone()))
        .unwrap_or_default();
    (dex, name)
}

/// `HGSSTradeScreen.emptyText(for:)`.
pub fn empty_text(status: Option<Status>, language: Language) -> String {
    match status {
        Some(Status::Unavailable) => language.s("네트워크에 연결할 수 없어요.\nWi‑Fi 연결을 확인해 주세요."),
        _ => language.s("근처에 교환할 수 있는 트레이너가 없어요.\n같은 Wi‑Fi에서 상대가 앱을 켰는지 확인해 주세요."),
    }
}

/// Says before confirming that the received Pokémon evolves and uses its item up (spec 2026-12-17 Johto §3).
fn evolution_notice(
    offer: &GamePokemon,
    names: &[(u32, String, String)],
    language: Language,
) -> Option<String> {
    let dex = names
        .iter()
        .find(|n| n.1 == offer.progression.profile.species_name)?
        .0;
    let held = offer.held_item.as_deref()?;
    let target = crate::pokemon::HELD_ITEM_TRADE_EVOLUTIONS
        .iter()
        .find(|e| e.0 == dex && e.1 == held)?
        .2;
    let target = &names.iter().find(|n| n.0 == target)?.2;
    let catalog = crate::items::catalog();
    let item = crate::items::held(&catalog, held)?.name(language);
    Some(language.t(
        "받으면 {target|으로/로} 진화하고\n{item|은/는} 없어져요.",
        &[("target", target), ("item", item)],
    ))
}

/// `HGSSTradeScreen.status(_:)`.
pub fn status_text(
    session: &Session,
    names: &[(u32, String, String)],
    language: Language,
) -> String {
    let name = [("name", session.peer.name.as_str())];
    if session.phase == Phase::Settled {
        language.s("교환하고 있어요…")
    } else if session.my_offer.is_none() {
        language.s(if session.supports_focus_preview {
            "가리키는 포켓몬은 상대에게 보여요."
        } else {
            "보낼 포켓몬을 골라 주세요."
        })
    } else if session.their_offer.is_none() {
        language.t("{name|이/가} 포켓몬을 고르고 있어요…", &name)
    } else if session.i_confirmed {
        language.t("{name}의 확인을 기다리고 있어요…", &name)
    } else if let Some(line) = session
        .their_offer
        .as_ref()
        .and_then(|p| evolution_notice(p, names, language))
    {
        line
    } else if session.they_confirmed {
        language.t("{name|이/가} 확인했어요. 교환할까요?", &name)
    } else {
        language.s("이 포켓몬들을 교환할까요?")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::link::pokemon::GamePokemon;
    use crate::ui::reference;

    fn card(name: &str, n: u32, look: &str) -> Trainer {
        serde_json::from_value(serde_json::json!({
            "id": format!("0A1B2C3D-0000-4000-8000-{n:012}"), "name": name, "appearance": look
        }))
        .expect("card")
    }

    fn samples() -> Vec<GamePokemon> {
        let path = format!(
            "{}/data/fixtures/game-pokemon.json",
            env!("CARGO_MANIFEST_DIR")
        );
        serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json")
    }

    fn snapshot() -> Snapshot {
        let names = [
            (1, "Bulbasaur", "이상해씨"),
            (25, "Pikachu", "피카츄"),
            (130, "Gyarados", "갸라도스"),
        ];
        Snapshot {
            me: Some(card("골드", 1, "male")),
            status: Some(Status::Searching),
            rows: vec![
                (card("Lyra", 2, "female"), false),
                (card("실버", 3, "male"), true),
            ],
            party: vec![
                Member {
                    id: "A".into(),
                    dex: 1,
                    form: None,
                    name: "이상해씨".into(),
                    level: 5,
                    dimmed: false,
                },
                Member {
                    id: "B".into(),
                    dex: 25,
                    form: None,
                    name: "번개쥐대장".into(),
                    level: 22,
                    dimmed: true,
                },
            ],
            names: names
                .iter()
                .map(|(d, s, n)| (*d, s.to_string(), n.to_string()))
                .collect(),
            ..Snapshot::default()
        }
    }

    #[test]
    fn a_long_list_turns_by_threes() {
        let page = |cursor| NearbyPage { count: 7, cursor };
        assert_eq!((page(1).shown(), page(4).shown()), (0..3, 3..6));
        // The footer keeps the last page up.
        assert_eq!((page(6).shown(), page(8).shown()), (6..7, 6..7));
        assert_eq!(
            (page(1).turned(true), page(4).turned(true)),
            (Some(4), Some(6))
        );
        assert_eq!(
            (page(0).turned(false), page(6).turned(true)),
            (Some(6), Some(0))
        );
        let one = NearbyPage {
            count: 3,
            cursor: 1,
        };
        assert_eq!(one.turned(true), None);
        let ids = |names: &[&str]| names.iter().map(|n| n.to_string()).collect::<Vec<_>>();
        let (old, new) = (ids(&["a", "b", "c"]), ids(&["c", "a"]));
        let moved = |cursor| NearbyPage::relocated(cursor, &old, &new);
        assert_eq!(
            (moved(2), moved(1), moved(4)),
            (0, 2, 3),
            "stays, left, footer"
        );

        let mut snap = snapshot();
        snap.rows = (2..9)
            .map(|n| (card(&format!("친구{n}"), n, "male"), false))
            .collect();
        let mut screen = TradeScreen::new(Rc::new(reference::assets()));
        screen.sync(&snap);
        screen.key(Key::Right, &snap);
        assert_eq!(screen.cursor, 3);
        render(&screen, &snap, "trade-lobby-page-2");
        let fonts = reference::fonts();
        let l = Language::Korean;
        // The second row of page two asks its own trainer.
        let picked = screen.click((20.0, 200.0), &fonts, &snap, l);
        assert_eq!(picked, Some(Action::Request(snap.rows[4].0.clone())));
        screen.click((495.0, 10.0), &fonts, &snap, l);
        assert_eq!(screen.cursor, 6);
        snap.rows.remove(0);
        screen.sync(&snap);
        assert_eq!(screen.cursor, 5, "still on the same trainer");
    }

    fn render(screen: &TradeScreen, snap: &Snapshot, name: &str) -> Canvas {
        let fonts = reference::fonts();
        let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
        screen.draw(&mut canvas, &fonts, snap, Language::Korean, 1.0);
        reference::save(name, &canvas);
        canvas
    }

    #[test]
    fn an_offer_that_evolves_by_its_item_says_so() {
        let names = [
            (95, "Onix".to_owned(), "롱스톤".to_owned()),
            (208, "Steelix".to_owned(), "강철톤".to_owned()),
        ];
        let mut offer = samples().remove(0);
        offer.progression.profile.species_name = "Onix".into();
        offer.held_item = None;
        assert_eq!(evolution_notice(&offer, &names, Language::Korean), None);
        offer.held_item = Some("kings-rock".into());
        assert_eq!(evolution_notice(&offer, &names, Language::Korean), None);
        offer.held_item = Some("metal-coat".into());
        assert_eq!(
            evolution_notice(&offer, &names, Language::Korean).as_deref(),
            Some("받으면 강철톤으로 진화하고\n금속코트는 없어져요.")
        );
    }

    /// Every step draws without leaving the 512 × 384 screen blank, and the keys walk the same targets as clicks.
    #[test]
    fn each_step_draws_and_keys_follow_the_targets() {
        let screen = TradeScreen::new(Rc::new(reference::assets()));
        let fonts = reference::fonts();
        let mut snap = snapshot();
        let lobby = render(&screen, &snap, "trade-lobby");
        assert!(lobby.pixels.iter().any(|&p| p != 0xFF00_0000));
        let lyra = card("Lyra", 2, "female");
        let mut session = Session::incoming(lyra.clone(), "S".into(), true, true, true);
        snap.session = Some(session.clone());
        render(&screen, &snap, "trade-incoming");
        session.accept(&card("골드", 1, "male"));
        let s = samples();
        session.offer(s[0].clone(), "R".into());
        session.receive(
            crate::link::message::TradeMessage::Focus {
                dex_number: Some(130),
            },
            |_| true,
        );
        snap.session = Some(session.clone());
        render(&screen, &snap, "trade-choosing");
        session.receive(
            crate::link::message::TradeMessage::Offer {
                pokemon: Box::new(s[2].clone()),
                revision: "T".into(),
            },
            |_| true,
        );
        snap.session = Some(session);
        render(&screen, &snap, "trade-choosing-both");
        for state in [snapshot(), snap] {
            let targets = screen.targets(&fonts, &state, Language::Korean);
            assert_eq!(targets.len(), screen.actions(&state).len());
            assert!(
                targets
                    .iter()
                    .all(|r| r.x >= 0.0 && r.x + r.w <= 512.0 && r.y + r.h <= 384.0)
            );
        }
    }

    /// macOS 517a75cc: an incoming request starts on 아니요, Esc declines, and 차단 asks once then blocks.
    #[test]
    fn an_incoming_request_can_be_blocked_after_one_question() {
        let mut screen = TradeScreen::new(Rc::new(reference::assets()));
        let mut snap = snapshot();
        let lyra = card("Lyra", 2, "female");
        snap.session = Some(Session::incoming(
            lyra.clone(),
            "S".into(),
            true,
            true,
            true,
        ));
        screen.sync(&snap);
        assert_eq!(screen.key(Key::Confirm, &snap), Some(Action::Decline));
        assert_eq!(screen.key(Key::Cancel, &snap), Some(Action::Decline));
        screen.key(Key::Down, &snap);
        assert_eq!(screen.key(Key::Confirm, &snap), None);
        render(&screen, &snap, "trade-block-question");
        assert_eq!(
            screen.key(Key::Confirm, &snap),
            None,
            "아니요 is the default"
        );
        assert!(screen.blocks.is_none());
        assert_eq!(screen.key(Key::Confirm, &snap), None);
        screen.key(Key::Up, &snap);
        assert_eq!(
            screen.key(Key::Confirm, &snap),
            Some(Action::Block(lyra.id.clone(), true))
        );
        assert!(screen.blocks.is_none());
    }

    /// The lobby's 차단 관리 opens the list; a blocked row asks to lift the block.
    #[test]
    fn the_lobby_opens_block_management() {
        let mut screen = TradeScreen::new(Rc::new(reference::assets()));
        let mut snap = snapshot();
        snap.blocks = crate::ui::nearby_blocks::cards(
            &[snap.rows[1].0.id.clone()],
            &Default::default(),
            &snap.rows.iter().map(|r| r.0.clone()).collect::<Vec<_>>(),
        );
        snap.blocked_count = 1;
        screen.key(Key::Down, &snap);
        assert_eq!(screen.key(Key::Confirm, &snap), None);
        screen.key(Key::Left, &snap);
        assert_eq!(
            screen.key(Key::Confirm, &snap),
            Some(Action::Block(snap.rows[1].0.id.clone(), false))
        );
        screen.key(Key::Down, &snap);
        assert_eq!(screen.key(Key::Confirm, &snap), None);
        render(&screen, &snap, "trade-block-list");
        assert!(screen.blocks.is_some());
        assert_eq!(screen.key(Key::Cancel, &snap), None);
        assert!(screen.blocks.is_none());
    }
}
