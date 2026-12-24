//! macOS `HGSSLinkBattleScreen` and `HGSSLinkBattleEntryScreen` (spec 2026-11-28-local-network-battle, screens 2–4):
//! the list of trainers with the score against each, the Colosseum's rule windows, the wait for an answer, the
//! incoming request, and choosing entries on the party grid. The battle itself plays on the battle screens.
//! The screen draws what `link::battle_center` holds and turns keys and clicks into `Action`s.

use std::rc::Rc;

use super::Assets;
use super::field::{DIALOGUE_LINE, dialogue_frame, dialogue_text};
use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::{self, Key};
use super::nearby_blocks::{BlockPanel, Card, Outcome};
use super::party::{Overlay, Party};
use super::text::{self, Face, Fonts, Style};
use super::trade::{CARD_BAND, CARD_EDGE, CARD_FILL, CARD_INK, NearbyPage, fit, label};
use super::trainer_card::id_text;
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::link::battle::{Phase, explanation, party_needed, rule_name, size_name};
use crate::link::center::Status;
use crate::link::message::{Rule, Size, Trainer};

/// The prompt bar under the 328-point grid, as on the TM screen.
const BAR_Y: f64 = 334.0;
const PROMPT_GOLD: u32 = 0xE8A308;

#[derive(Clone, Debug, PartialEq)]
pub struct Peer {
    pub trainer: Trainer,
    /// Same app version: it can be asked.
    pub matches: bool,
    pub record: String,
}

/// What the screen shows, taken from the app on each change.
#[derive(Clone, Debug, Default)]
pub struct Snapshot {
    pub me: Option<Trainer>,
    /// The player's own totals line.
    pub totals: String,
    /// `linkBattleBlocker.message`.
    pub blocker: Option<String>,
    pub status: Option<Status>,
    pub peers: Vec<Peer>,
    pub notice: Option<String>,
    pub phase: Option<Phase>,
    /// The other trainer of the session and the score against them.
    pub peer: Option<(Trainer, String)>,
    /// The session's line: the request, the wait or the ending.
    pub text: String,
    /// The result pages once the battle is decided.
    pub result: Vec<String>,
    pub size: Option<Size>,
    /// This side already entered.
    pub ready: bool,
    pub party: usize,
    /// Party names as the entry screen's messages read them.
    pub names: Vec<String>,
    /// 차단 관리: blocked cards, then trainers nearby (`nearby_blocks::cards`), and how many are blocked.
    pub blocks: Vec<Card>,
    pub blocked_count: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Action {
    Request(Trainer, Rule, Size),
    Answer(bool),
    /// Block (true) or lift a trainer by ID, after the 차단 관리 question.
    Block(String, bool),
    Cancel,
    /// Back to the list after an ending or a result.
    Dismiss,
    /// The chosen entries, as party indices in order.
    Enter(Vec<usize>),
    Close,
}

#[derive(Clone, Debug, PartialEq)]
enum Picking {
    Level(Trainer),
    Size(Trainer, Rule),
}

#[derive(Default)]
struct Entry {
    entries: Vec<usize>,
    /// Cards, then 결정 (`party`) and 돌아가기.
    cursor: usize,
    menu: Option<usize>,
    message: Option<String>,
}

pub struct LinkBattleScreen {
    cursor: usize,
    picking: Option<Picking>,
    pages: Vec<String>,
    result_page: usize,
    chosen: Option<Trainer>,
    phase: Option<Phase>,
    entry: Entry,
    lower: Option<Rc<Image>>,
    cards: [Option<Rc<Image>>; 2],
    blocks: Option<BlockPanel>,
    /// The lobby\'s trainers as last seen, to keep the cursor on the same one.
    ids: Vec<String>,
}

/// An incoming question starts on No: it can replace a window the player was pressing Enter in.
const INCOMING_CURSOR: usize = 1;

struct Choice {
    title: String,
    dimmed: bool,
}

impl LinkBattleScreen {
    pub fn new(assets: &Assets) -> LinkBattleScreen {
        let read = |n: &str| assets.image(&format!("HGSSTrainerCardArtwork/{n}.png"));
        LinkBattleScreen {
            cursor: 0,
            picking: None,
            pages: Vec::new(),
            result_page: 0,
            chosen: None,
            phase: None,
            entry: Entry::default(),
            lower: read("lower-background"),
            cards: [read("card-trainer-male"), read("card-trainer-female")],
            blocks: None,
            ids: Vec::new(),
        }
    }

    /// The session moved on: the windows close and the cursor starts again (`onChange(of: session?.phase)`).
    pub fn sync(&mut self, snap: &Snapshot) {
        if snap.phase != self.phase {
            if snap.phase != Some(Phase::ChoosingEntries) || self.phase.is_none() {
                self.entry = Entry::default();
                // 6vs6 with exactly six: all are in, in party order; only the order can change.
                if snap.size == Some(Size::Six) && snap.party == 6 {
                    self.entry.entries = (0..6).collect();
                }
            }
            self.phase = snap.phase;
            self.cursor = if snap.phase == Some(Phase::Incoming) {
                INCOMING_CURSOR
            } else {
                0
            };
            self.picking = None;
            self.pages.clear();
            self.result_page = 0;
            self.blocks = None;
        }
        let ids: Vec<String> = snap.peers.iter().map(|p| p.trainer.id.clone()).collect();
        if ids != self.ids {
            if snap.phase.is_none() && self.blocks.is_none() && !self.asking() {
                self.cursor = NearbyPage::relocated(self.cursor, &self.ids, &ids);
            }
            self.ids = ids;
        }
    }

    /// The entry screen is up: the panel draws the party grid with `entry_overlay`.
    pub fn choosing_entries(&self, snap: &Snapshot) -> bool {
        snap.phase == Some(Phase::ChoosingEntries)
    }

    // MARK: Words

    fn options(&self, picking: &Picking, snap: &Snapshot, l: Language) -> Vec<Choice> {
        match picking {
            Picking::Level(_) => [
                rule_name(Rule::Single, l),
                rule_name(Rule::Flat, l),
                l.s("설명 듣기"),
                l.s("그만두기"),
            ]
            .into_iter()
            .map(|title| Choice {
                title,
                dimmed: false,
            })
            .collect(),
            Picking::Size(..) => [Size::Three, Size::Six, Size::Free]
                .into_iter()
                .map(|size| Choice {
                    title: size_name(size, l),
                    dimmed: !size.allows_party(snap.party),
                })
                .chain(std::iter::once(Choice {
                    title: l.s("그만두기"),
                    dimmed: false,
                }))
                .collect(),
        }
    }

    fn pick(&mut self, next: Option<Picking>, snap: &Snapshot, l: Language) {
        self.cursor = match &next {
            Some(p) => {
                let options = self.options(p, snap, l);
                options.iter().position(|c| !c.dimmed).unwrap_or(0)
            }
            // Back on the trainer the windows were about.
            None => self.focused().map_or(0, |f| Self::position(snap, &f)),
        };
        self.picking = next;
    }

    fn choose_option(&mut self, index: usize, snap: &Snapshot, l: Language) -> Option<Action> {
        let picking = self.picking.clone()?;
        match picking {
            Picking::Level(peer) => match index {
                0 => self.pick(Some(Picking::Size(peer, Rule::Single)), snap, l),
                1 => self.pick(Some(Picking::Size(peer, Rule::Flat)), snap, l),
                2 => {
                    self.pages = explanation(l);
                    self.cursor = 0;
                }
                _ => self.pick(None, snap, l),
            },
            Picking::Size(peer, rule) => {
                let sizes = [Size::Three, Size::Six, Size::Free];
                let Some(&size) = sizes.get(index) else {
                    self.pick(None, snap, l);
                    return None;
                };
                if size.allows_party(snap.party) {
                    self.pick(None, snap, l);
                    return Some(Action::Request(peer, rule, size));
                }
                self.pages = vec![party_needed(size, l)];
            }
        }
        None
    }

    fn choose_peer(&mut self, peer: &Peer, snap: &Snapshot, l: Language) {
        self.chosen = Some(peer.trainer.clone());
        if peer.matches {
            self.pick(Some(Picking::Level(peer.trainer.clone())), snap, l);
        } else {
            self.cursor = 0;
            self.pages = vec![crate::link::battle::version_text(l)];
        }
    }

    fn position(snap: &Snapshot, trainer: &Trainer) -> usize {
        let same = |p: &Peer| p.trainer.id == trainer.id;
        snap.peers.iter().position(same).unwrap_or(0)
    }

    /// While a window asks, the page of the trainer it is about.
    fn page(&self, snap: &Snapshot) -> NearbyPage {
        NearbyPage {
            count: snap.peers.len(),
            cursor: match self.focused().filter(|_| self.asking()) {
                Some(f) => Self::position(snap, &f),
                None => self.cursor,
            },
        }
    }

    fn asking(&self) -> bool {
        self.picking.is_some() || !self.pages.is_empty()
    }

    /// Which list row sits in which slot: with a box open it covers the third slot, so two rows show.
    fn slots(&self, snap: &Snapshot) -> Vec<(usize, usize)> {
        let page = self.page(snap);
        let shown = page.shown();
        if !self.asking() || shown.len() <= 2 {
            return shown.enumerate().collect();
        }
        let start = page
            .cursor
            .saturating_sub(1)
            .clamp(shown.start, shown.end - 2);
        vec![(0, start), (1, start + 1)]
    }

    fn focused(&self) -> Option<Trainer> {
        match &self.picking {
            Some(Picking::Level(p) | Picking::Size(p, _)) => Some(p.clone()),
            None => self.chosen.clone(),
        }
    }

    /// The buttons of the dialogue the session shows, or None for the lobby and the entry screen.
    fn session_buttons(snap: &Snapshot, l: Language) -> Option<Vec<String>> {
        if snap.blocker.is_some() && snap.phase.is_none() {
            return Some(vec![l.s("돌아가기")]);
        }
        Some(match snap.phase? {
            Phase::Requesting => vec![l.s("그만두기")],
            Phase::Incoming => vec![l.s("예"), l.s("아니요"), l.s("차단")],
            Phase::ExchangingParties | Phase::Battling | Phase::Finished(None) => Vec::new(),
            Phase::Finished(Some(_)) | Phase::Ended(_) => vec![l.s("확인")],
            Phase::ChoosingEntries => return None,
        })
    }

    fn session_text(&self, snap: &Snapshot) -> String {
        match snap.phase {
            Some(Phase::Finished(Some(_))) => snap
                .result
                .get(self.result_page.min(snap.result.len().saturating_sub(1)))
                .cloned()
                .unwrap_or_default(),
            None => snap.blocker.clone().unwrap_or_default(),
            _ => snap.text.clone(),
        }
    }

    fn read_result(&mut self, snap: &Snapshot) -> Option<Action> {
        if self.result_page + 1 < snap.result.len() {
            self.result_page += 1;
            None
        } else {
            Some(Action::Dismiss)
        }
    }

    // MARK: Drawing

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, snap: &Snapshot, l: Language, k: f64) {
        if let Some(lower) = &self.lower {
            canvas.draw_picture(lower, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some(blocks) = &self.blocks {
            return blocks.draw(canvas, fonts, &snap.blocks, snap.blocked_count, l, k);
        }
        if let Some(buttons) = Self::session_buttons(snap, l) {
            label(canvas, fonts, &l.s("대전"), (12.0, 8.0), 22.0, k);
            if let Some((peer, record)) = &snap.peer {
                self.row(
                    canvas,
                    fonts,
                    peer,
                    None,
                    Some(record),
                    false,
                    false,
                    (8.0, 100.0),
                    k,
                );
            }
            return self.dialogue(canvas, fonts, &self.session_text(snap), &buttons, k);
        }
        self.lobby(canvas, fonts, snap, l, k);
        if let Some(page) = self.pages.first() {
            self.dialogue(canvas, fonts, page, &[], k);
        } else if let Some(picking) = &self.picking {
            let question = l.s(if matches!(picking, Picking::Level(_)) {
                "어떤 배틀 모드로 하겠습니까?"
            } else {
                "몇 마리로 배틀하겠습니까?"
            });
            self.menu(canvas, fonts, &self.options(picking, snap, l), k);
            self.dialogue(canvas, fonts, &question, &[], k);
        }
    }

    fn lobby(&self, canvas: &mut Canvas, fonts: &Fonts, snap: &Snapshot, l: Language, k: f64) {
        label(canvas, fonts, &l.s("대전"), (12.0, 8.0), 22.0, k);
        if let Some(me) = &snap.me {
            self.row(
                canvas,
                fonts,
                me,
                Some(&l.s("나")),
                Some(&snap.totals),
                false,
                false,
                (8.0, 36.0),
                k,
            );
        }
        let page = self.page(snap);
        if !self.asking() {
            page.draw(canvas, fonts, k);
        }
        if !snap.peers.is_empty() {
            label(canvas, fonts, &l.s("근처 트레이너"), (12.0, 104.0), 18.0, k);
        }
        let focus = self.focused();
        for (slot, index) in self.slots(snap) {
            let peer = &snap.peers[index];
            let selected = if self.asking() {
                focus.as_ref().is_some_and(|f| f.id == peer.trainer.id)
            } else {
                self.cursor == index
            };
            let record = if peer.matches {
                peer.record.clone()
            } else {
                l.s("버전 다름")
            };
            let y = 126.0 + 68.0 * slot as f64;
            self.row(
                canvas,
                fonts,
                &peer.trainer,
                None,
                Some(&record),
                selected,
                !peer.matches,
                (8.0, y),
                k,
            );
        }
        if snap.peers.is_empty() {
            let text = if snap.status == Some(Status::Unavailable) {
                super::trade::empty_text(snap.status, l)
            } else {
                l.s("근처에 대전할 수 있는 트레이너가 없어요.\n같은 Wi‑Fi에서 상대가 앱을 켰는지 확인해 주세요.")
            };
            let panel = Rect::new(0.0, 150.0, 512.0, DIALOGUE_LINE * 3.0 + 32.0);
            dialogue_frame(canvas, panel, k);
            dialogue_text(
                canvas,
                fonts,
                &text,
                (panel.x + 24.0, panel.y + 16.0),
                INK,
                k,
            );
        }
        if !self.asking() {
            let line = snap.notice.clone().unwrap_or_else(|| {
                if snap.peers.len() > page.shown().len() {
                    l.s("← →로 목록을 넘겨요.")
                } else if snap.peers.is_empty() {
                    String::new()
                } else {
                    l.s("대전할 트레이너를 골라 주세요.")
                }
            });
            self.strip(
                canvas,
                fonts,
                &line,
                &[l.s("차단 관리"), l.s("돌아가기")],
                self.cursor.checked_sub(snap.peers.len()),
                k,
            );
        }
    }

    /// `HGSSTradeTrainerRow(record:)` at (`x`, `y`), 496 × 60: the ID moves under the name, the score on the right.
    #[allow(clippy::too_many_arguments)]
    fn row(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        trainer: &Trainer,
        caption: Option<&str>,
        record: Option<&str>,
        selected: bool,
        dimmed: bool,
        (x, y): (f64, f64),
        k: f64,
    ) {
        let rect = Rect::new(x, y, 496.0, 60.0);
        hgss::fill_frame(canvas, rect, 6.0, 0.0, CARD_FILL, 1.0, k);
        if let Some(card) = &self.cards[usize::from(trainer.appearance != "male")] {
            let face = card.crop(172, 50, 36, 26);
            canvas.draw_picture(
                &face,
                ((x + 10.0) * k, (y + 4.0) * k),
                (72.0 * k, 52.0 * k),
                1.0,
            );
        }
        let name = Style::new(Face::Regular, 22.0, CARD_INK);
        let small = Style::new(Face::Regular, 16.0, CARD_EDGE);
        let (nh, sh) = (
            fonts.line_height(Face::Regular, 22.0),
            fonts.line_height(Face::Regular, 16.0),
        );
        let top = y + (60.0 - nh - 4.0 - sh) / 2.0;
        text::draw(fonts, canvas, name, &trainer.name, (x + 94.0, top), k, 1.0);
        let mut left = x + 94.0;
        if let Some(caption) = caption {
            text::draw(
                fonts,
                canvas,
                small,
                caption,
                (left, top + nh + 4.0),
                k,
                1.0,
            );
            left += fonts.width(small, caption) + 8.0;
        }
        let id = Style::new(Face::Regular, 16.0, CARD_INK);
        text::draw(fonts, canvas, id, "ID No.", (left, top + nh + 4.0), k, 0.75);
        let lw = fonts.width(id, "ID No.");
        text::draw(
            fonts,
            canvas,
            id,
            &id_text(&trainer.id),
            (left + lw + 8.0, top + nh + 4.0),
            k,
            1.0,
        );
        if let Some(record) = record {
            let style = fit(
                fonts,
                Style::new(Face::Regular, 20.0, CARD_INK),
                record,
                180.0,
            );
            let lh = fonts.line_height(Face::Regular, style.size);
            let w = fonts.width(style, record) + 20.0;
            let band = Rect::new(x + 486.0 - w, y + (60.0 - lh - 8.0) / 2.0, w, lh + 8.0);
            hgss::fill_frame(canvas, band, 6.0, 0.0, CARD_BAND, 1.0, k);
            text::draw(
                fonts,
                canvas,
                style,
                record,
                (band.x + 10.0, band.y + 4.0),
                k,
                1.0,
            );
        }
        if dimmed {
            hgss::fill_frame(canvas, rect, 6.0, 0.0, hgss::SLATE, 0.6, k);
        }
        let (line, color) = if selected {
            (3.0, WHITE)
        } else {
            (2.0, CARD_EDGE)
        };
        hgss::stroke_frame(canvas, rect, 6.0, 0.0, line, color, 1.0, k);
    }

    /// The strip's buttons, right-aligned with 8 points between them.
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

    fn strip(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        line: &str,
        titles: &[String],
        selected: Option<usize>,
        k: f64,
    ) {
        let rects = Self::strip_buttons(fonts, titles);
        let left = rects.first().map_or(504.0, |r| r.x);
        let style = Style::new(Face::Regular, 18.0, WHITE);
        let rows = text::wrap(fonts, style, line, left - 16.0);
        let lh = fonts.line_height(Face::Regular, 18.0);
        let top = 336.0 + (44.0 - lh * rows.len().min(2) as f64) / 2.0;
        for (i, row) in rows.iter().take(2).enumerate() {
            label(canvas, fonts, row, (8.0, top + i as f64 * lh), 18.0, k);
        }
        for (i, (title, rect)) in titles.iter().zip(rects).enumerate() {
            let state = if selected == Some(i) {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, title, rect, state, false, k);
        }
    }

    fn dialogue_buttons(count: usize) -> Vec<Rect> {
        let top = 384.0 - (44.0 * count as f64 + 4.0 * count.saturating_sub(1) as f64);
        (0..count)
            .map(|i| Rect::new(400.0, top + i as f64 * 48.0, 112.0, 44.0))
            .collect()
    }

    fn dialogue(&self, canvas: &mut Canvas, fonts: &Fonts, line: &str, buttons: &[String], k: f64) {
        let width = if buttons.is_empty() { 512.0 } else { 388.0 };
        let h = DIALOGUE_LINE * 2.0 + 32.0;
        let panel = Rect::new(0.0, 384.0 - h, width, h);
        dialogue_frame(canvas, panel, k);
        // `HGSSDialogueText` wraps inside the box the buttons leave.
        let style = super::field::dialogue_style(INK);
        let line = text::wrap(fonts, style, line, panel.w - 48.0).join("\n");
        dialogue_text(
            canvas,
            fonts,
            &line,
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

    /// The rule window: the right column above the dialogue box, as at the Colosseum counter.
    fn menu_rows(count: usize) -> Vec<Rect> {
        let (w, h) = (168.0, 40.0);
        let bottom = 384.0 - (DIALOGUE_LINE * 2.0 + 32.0) - 12.0;
        let top = bottom - 8.0 - count as f64 * (h + 4.0) + 4.0;
        (0..count)
            .map(|i| Rect::new(512.0 - 12.0 - 8.0 - w, top + i as f64 * (h + 4.0), w, h))
            .collect()
    }

    fn menu(&self, canvas: &mut Canvas, fonts: &Fonts, options: &[Choice], k: f64) {
        let rows = Self::menu_rows(options.len());
        let (Some(first), Some(last)) = (rows.first(), rows.last()) else {
            return;
        };
        let window = Rect::new(
            first.x - 8.0,
            first.y - 8.0,
            first.w + 16.0,
            last.y + last.h + 8.0 - first.y + 8.0,
        );
        hgss::fill_frame(canvas, window, hgss::RADIUS_PANEL, 1.0, WHITE, 1.0, k);
        hgss::stroke_frame(
            canvas,
            window,
            hgss::RADIUS_CONTROL,
            1.0,
            4.0,
            PROMPT_GOLD,
            1.0,
            k,
        );
        for (i, (option, rect)) in options.iter().zip(rows).enumerate() {
            let state = match (self.cursor == i, option.dimmed) {
                (true, _) => ButtonState::Selected,
                (false, true) => ButtonState::Disabled,
                _ => ButtonState::Normal,
            };
            hgss::button(canvas, fonts, &option.title, rect, state, false, k);
        }
    }

    // MARK: Entry screen

    fn maximum(snap: &Snapshot) -> usize {
        if snap.size == Some(Size::Three) { 3 } else { 6 }
    }

    fn can_confirm(&self, snap: &Snapshot) -> bool {
        snap.size
            .is_some_and(|s| s.allows_entry(self.entry.entries.len()))
    }

    fn entry_menu(&self, l: Language) -> Vec<String> {
        let entered = self.entry.entries.contains(&self.entry.cursor);
        vec![
            l.s(if entered {
                "참가 취소"
            } else {
                "참가하기"
            }),
            l.s("그만두기"),
        ]
    }

    /// msg_0300 152–157 and 150.
    fn order_text(position: Option<usize>, l: Language) -> String {
        const ORDER: [&str; 6] = [
            "첫 번째",
            "두 번째",
            "세 번째",
            "네 번째",
            "다섯 번째",
            "여섯 번째",
        ];
        l.s(position
            .and_then(|p| ORDER.get(p).copied())
            .unwrap_or("참가 안 함"))
    }

    /// The party grid as the entry screen shows it: FIRST–SIXTH or NOT ENTERED on each card, the context menu,
    /// and 결정 beside 돌아가기.
    pub fn entry_overlay(&self, party: &mut Party, snap: &Snapshot, l: Language) {
        let e = &self.entry;
        let waiting = snap.ready;
        party.selected = e.cursor.min(snap.party.saturating_sub(1));
        party.back_selected = waiting || e.cursor == snap.party + 1;
        party.recovery = Some(Overlay {
            prompt: l.s(if waiting {
                "상대의 선택을 기다리고 있습니다.\n잠시 기다려 주십시오."
            } else {
                "포켓몬을 고르고 결정해 주세요."
            }),
            bar_y: BAR_Y,
            list_bottom: 328.0,
            full_background: true,
            list: e.menu.map(|cursor| (self.entry_menu(l), cursor, 176.0)),
            compatibility: (0..snap.party)
                .map(|i| Self::order_text(e.entries.iter().position(|&x| x == i), l))
                .collect(),
            result: e.message.clone().map(|m| (m, true)),
            extra: (!waiting).then(|| {
                (
                    l.c("결정", "참가 포켓몬"),
                    e.cursor == snap.party,
                    !self.can_confirm(snap),
                )
            }),
            ..Overlay::default()
        });
    }

    fn entry_confirm(&mut self, snap: &Snapshot, l: Language) -> Option<Action> {
        if !self.can_confirm(snap) {
            self.entry.message = Some(if snap.size == Some(Size::Free) {
                l.s("포켓몬을 선택해 주십시오")
            } else {
                party_needed(snap.size.unwrap_or(Size::Three), l)
            });
            return None;
        }
        Some(Action::Enter(self.entry.entries.clone()))
    }

    fn entry_choose(&mut self, option: usize, snap: &Snapshot, l: Language) {
        self.entry.menu = None;
        if option != 0 {
            return;
        }
        let slot = self.entry.cursor;
        if let Some(at) = self.entry.entries.iter().position(|&x| x == slot) {
            self.entry.entries.remove(at);
        } else if self.entry.entries.len() >= Self::maximum(snap) {
            self.entry.message = Some(l.s("포켓몬은 3마리까지만\n참가할 수 있습니다."));
        } else {
            self.entry.entries.push(slot);
            // HGSS moves the cursor to CONFIRM once the last place is filled.
            if self.entry.entries.len() == Self::maximum(snap) {
                self.entry.cursor = snap.party;
            }
        }
    }

    fn entry_key(&mut self, key: Key, snap: &Snapshot, l: Language) -> Option<Action> {
        if self.entry.message.is_some() {
            if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                self.entry.message = None;
            }
            return None;
        }
        if snap.ready {
            // Enter does nothing here: only Esc (or a click on 돌아가기) leaves after confirming.
            return matches!(key, Key::Cancel | Key::Back).then_some(Action::Cancel);
        }
        if let Some(cursor) = self.entry.menu {
            let count = self.entry_menu(l).len();
            match key {
                Key::Up => self.entry.menu = Some((cursor + count - 1) % count),
                Key::Down => self.entry.menu = Some((cursor + 1) % count),
                Key::Confirm => self.entry_choose(cursor, snap, l),
                Key::Cancel | Key::Back => self.entry.menu = None,
                _ => {}
            }
            return None;
        }
        match key {
            Key::Confirm if self.entry.cursor == snap.party => self.entry_confirm(snap, l),
            Key::Confirm if self.entry.cursor > snap.party => Some(Action::Cancel),
            Key::Confirm => {
                self.entry.menu = Some(0);
                None
            }
            Key::Cancel | Key::Back => Some(Action::Cancel),
            // The grid as on the party screen; past it, the bar's 결정 and 돌아가기 side by side.
            _ => {
                let party = snap.party;
                let cursor = self.entry.cursor;
                self.entry.cursor = match key {
                    Key::Left | Key::Right if cursor >= party => {
                        if cursor == party {
                            party + 1
                        } else {
                            party
                        }
                    }
                    _ => keys::party_move(key, cursor.min(party) as i32, party as i32) as usize,
                };
                None
            }
        }
    }

    fn entry_click(
        &mut self,
        point: (f64, f64),
        fonts: &Fonts,
        snap: &Snapshot,
        l: Language,
    ) -> Option<Action> {
        if self.entry.message.is_some() {
            self.entry.message = None;
            return None;
        }
        let back = super::party::back_rect(fonts, l, Some(BAR_Y));
        if back.contains(point) {
            return Some(Action::Cancel);
        }
        if snap.ready {
            return None;
        }
        if super::party::extra_rect(fonts, &l.c("결정", "참가 포켓몬"), back).contains(point)
        {
            self.entry.cursor = snap.party;
            return self.entry_confirm(snap, l);
        }
        if let Some(cursor) = self.entry.menu {
            let count = self.entry_menu(l).len();
            let hit = (0..count).find(|&i| {
                super::party::menu_row(self.entry.cursor, i, count, 176.0, 328.0).contains(point)
            });
            self.entry.menu = None;
            if let Some(i) = hit {
                let _ = cursor;
                self.entry_choose(i, snap, l);
            }
            return None;
        }
        let slot = (0..snap.party).find(|&i| super::party::card_rect(i).contains(point))?;
        self.entry.cursor = slot;
        self.entry.menu = Some(0);
        None
    }

    // MARK: Input

    /// Every step is one column of choices; arrows walk it and Enter picks.
    pub fn key(&mut self, key: Key, snap: &Snapshot, l: Language) -> Option<Action> {
        if let Some(blocks) = &mut self.blocks {
            let outcome = blocks.key(key, &snap.blocks, snap.blocked_count);
            return self.blocks_outcome(outcome);
        }
        if self.choosing_entries(snap) {
            return self.entry_key(key, snap, l);
        }
        if let Some(buttons) = Self::session_buttons(snap, l) {
            let count = buttons.len();
            return match key {
                Key::Up | Key::Left | Key::Down | Key::Right if count > 0 => {
                    let step = if matches!(key, Key::Up | Key::Left) {
                        count - 1
                    } else {
                        1
                    };
                    self.cursor = (self.cursor.min(count - 1) + step) % count;
                    None
                }
                Key::Confirm if count > 0 => self.press(self.cursor.min(count - 1), snap),
                Key::Cancel | Key::Back => match snap.phase {
                    None => Some(Action::Close),
                    Some(Phase::Requesting) => Some(Action::Cancel),
                    Some(Phase::Incoming) => Some(Action::Answer(false)),
                    Some(Phase::Finished(Some(_))) => self.read_result(snap),
                    Some(Phase::Ended(_)) => Some(Action::Dismiss),
                    _ => None,
                },
                _ => None,
            };
        }
        if !self.pages.is_empty() {
            if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                self.pages.remove(0);
            }
            return None;
        }
        let count = match &self.picking {
            Some(p) => self.options(p, snap, l).len(),
            None => snap.peers.len() + 2,
        };
        if matches!(key, Key::Left | Key::Right)
            && self.picking.is_none()
            && let Some(cursor) = self.page(snap).turned(key == Key::Right)
        {
            self.cursor = cursor;
            return None;
        }
        match key {
            Key::Up | Key::Left => self.cursor = (self.cursor.min(count - 1) + count - 1) % count,
            Key::Down | Key::Right => self.cursor = (self.cursor.min(count - 1) + 1) % count,
            Key::Confirm => return self.pick_row(self.cursor.min(count - 1), snap, l),
            Key::Cancel | Key::Back => {
                if self.picking.is_some() {
                    self.pick(None, snap, l);
                } else {
                    return Some(Action::Close);
                }
            }
            _ => {}
        }
        None
    }

    fn pick_row(&mut self, index: usize, snap: &Snapshot, l: Language) -> Option<Action> {
        if self.picking.is_some() {
            return self.choose_option(index, snap, l);
        }
        match snap.peers.get(index).cloned() {
            Some(peer) => {
                self.choose_peer(&peer, snap, l);
                None
            }
            None if index == snap.peers.len() => {
                self.blocks = Some(BlockPanel::new());
                None
            }
            None => Some(Action::Close),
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

    /// The session dialogue's button `index`.
    fn press(&mut self, index: usize, snap: &Snapshot) -> Option<Action> {
        match snap.phase {
            None => Some(Action::Close),
            Some(Phase::Requesting) => Some(Action::Cancel),
            Some(Phase::Incoming) if index == 2 => {
                let (peer, _) = snap.peer.as_ref()?;
                self.blocks = Some(BlockPanel::ask(Card {
                    id: peer.id.clone(),
                    name: Some(peer.name.clone()),
                    blocked: false,
                }));
                None
            }
            Some(Phase::Incoming) => Some(Action::Answer(index == 0)),
            Some(Phase::Finished(Some(_))) => self.read_result(snap),
            Some(Phase::Ended(_)) => Some(Action::Dismiss),
            _ => None,
        }
    }

    /// A click at a content point; hovering only moves the cursor (`false`: nothing changed).
    pub fn pointer(
        &mut self,
        point: (f64, f64),
        click: bool,
        fonts: &Fonts,
        snap: &Snapshot,
        l: Language,
    ) -> Option<Action> {
        if let Some(blocks) = &mut self.blocks {
            let blocked = snap.blocked_count;
            let outcome = blocks
                .pointer(point, click, fonts, &snap.blocks, blocked, l)
                .1;
            return self.blocks_outcome(outcome);
        }
        if self.choosing_entries(snap) {
            return if click {
                self.entry_click(point, fonts, snap, l)
            } else {
                None
            };
        }
        if let Some(buttons) = Self::session_buttons(snap, l) {
            let hit = Self::dialogue_buttons(buttons.len())
                .iter()
                .position(|r| r.contains(point));
            if let Some(i) = hit {
                self.cursor = i;
                if click {
                    return self.press(i, snap);
                }
            } else if click
                && buttons.len() == 1
                && matches!(snap.phase, Some(Phase::Finished(Some(_))))
            {
                return self.read_result(snap);
            }
            return None;
        }
        if !self.pages.is_empty() {
            if click {
                self.pages.remove(0);
            }
            return None;
        }
        if let Some(p) = self.picking.clone() {
            let count = self.options(&p, snap, l).len();
            let hit = Self::menu_rows(count)
                .iter()
                .position(|r| r.contains(point));
            match hit {
                Some(i) => {
                    self.cursor = i;
                    if click {
                        return self.choose_option(i, snap, l);
                    }
                }
                None if click => self.pick(None, snap, l),
                None => {}
            }
            return None;
        }
        if click && let Some(cursor) = self.page(snap).clicked(fonts, point) {
            self.cursor = cursor;
            return None;
        }
        let row = self.slots(snap).into_iter().find_map(|(slot, index)| {
            Rect::new(8.0, 126.0 + 68.0 * slot as f64, 496.0, 60.0)
                .contains(point)
                .then_some(index)
        });
        let back = Self::strip_buttons(fonts, &[l.s("차단 관리"), l.s("돌아가기")])
            .iter()
            .position(|r| r.contains(point))
            .map(|i| snap.peers.len() + i);
        let index = row.or(back)?;
        self.cursor = index;
        if click {
            self.pick_row(index, snap, l)
        } else {
            None
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn trainer(name: &str, id: &str) -> Trainer {
        serde_json::from_value(serde_json::json!({"id": id, "name": name, "appearance": "female"}))
            .expect("trainer")
    }

    fn lobby() -> (LinkBattleScreen, Snapshot) {
        let snap = Snapshot {
            me: Some(trainer("Gold", "00000000-0000-4000-8000-000000000001")),
            totals: "0승 0패".into(),
            peers: vec![
                Peer {
                    trainer: trainer("Lyra", "00000000-0000-4000-8000-000000000002"),
                    matches: true,
                    record: "첫 대전".into(),
                },
                Peer {
                    trainer: trainer("Kris", "00000000-0000-4000-8000-000000000003"),
                    matches: false,
                    record: String::new(),
                },
            ],
            party: 3,
            ..Snapshot::default()
        };
        (LinkBattleScreen::new(&Assets::preloaded(Vec::new())), snap)
    }

    /// Lyra → 싱글배틀 → 3vs3 sends the request; 6vs6 needs six and says so instead.
    #[test]
    fn the_rule_windows_ask_mode_then_size() {
        let (mut s, snap) = lobby();
        let l = Language::Korean;
        assert_eq!(s.key(Key::Confirm, &snap, l), None);
        assert!(matches!(s.picking, Some(Picking::Level(_))));
        assert_eq!(s.key(Key::Confirm, &snap, l), None);
        assert!(matches!(s.picking, Some(Picking::Size(_, Rule::Single))));
        assert_eq!(s.cursor, 0, "3vs3 is the first size the party can enter");
        s.cursor = 1;
        assert_eq!(s.key(Key::Confirm, &snap, l), None);
        assert_eq!(s.pages, ["포켓몬이 6마리 필요합니다."]);
        s.key(Key::Confirm, &snap, l);
        s.cursor = 0;
        assert_eq!(
            s.key(Key::Confirm, &snap, l),
            Some(Action::Request(
                snap.peers[0].trainer.clone(),
                Rule::Single,
                Size::Three
            ))
        );
    }

    /// A trainer on another build is listed but only gets the update line.
    #[test]
    fn another_version_only_explains() {
        let (mut s, snap) = lobby();
        let l = Language::Korean;
        s.cursor = 1;
        assert_eq!(s.key(Key::Confirm, &snap, l), None);
        assert!(s.picking.is_none());
        assert_eq!(
            s.pages,
            ["대전하려면 두 기기 모두 같은 버전으로 업데이트해 주세요."]
        );
    }

    /// Three entries for 3vs3: the order shows on the cards, the cursor jumps to 결정, and 결정 sends them.
    #[test]
    fn entries_are_chosen_in_order() {
        let (mut s, mut snap) = lobby();
        let l = Language::Korean;
        snap.phase = Some(Phase::ChoosingEntries);
        snap.size = Some(Size::Three);
        s.sync(&snap);
        // Left of the first card is 결정, then 돌아가기 beside it.
        s.key(Key::Left, &snap, l);
        assert_eq!(s.entry.cursor, 3);
        s.key(Key::Right, &snap, l);
        assert_eq!(s.entry.cursor, 4);
        assert_eq!(s.key(Key::Confirm, &snap, l), Some(Action::Cancel));
        for slot in [2, 0, 1] {
            s.entry.cursor = slot;
            s.key(Key::Confirm, &snap, l);
            s.key(Key::Confirm, &snap, l);
        }
        assert_eq!(s.entry.entries, [2, 0, 1]);
        assert_eq!(s.entry.cursor, 3, "on 결정");
        assert_eq!(
            s.key(Key::Confirm, &snap, l),
            Some(Action::Enter(vec![2, 0, 1]))
        );
        // Taking one back leaves 결정 refusing with the original line.
        s.entry.cursor = 0;
        s.key(Key::Confirm, &snap, l);
        s.key(Key::Confirm, &snap, l);
        s.entry.cursor = 3;
        assert_eq!(s.key(Key::Confirm, &snap, l), None);
        assert_eq!(
            s.entry.message.as_deref(),
            Some("포켓몬이 3마리 필요합니다.")
        );
    }

    /// An incoming request starts on 아니요; Esc says no.
    #[test]
    fn an_incoming_request_starts_on_no() {
        let (mut s, mut snap) = lobby();
        let l = Language::Korean;
        snap.phase = Some(Phase::Incoming);
        s.sync(&snap);
        assert_eq!(s.key(Key::Confirm, &snap, l), Some(Action::Answer(false)));
        s.key(Key::Up, &snap, l);
        assert_eq!(s.key(Key::Confirm, &snap, l), Some(Action::Answer(true)));
        assert_eq!(s.key(Key::Cancel, &snap, l), Some(Action::Answer(false)));
    }
}
