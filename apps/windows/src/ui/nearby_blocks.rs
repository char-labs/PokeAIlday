//! macOS `NearbyBlockPanel` (517a75cc): 차단 관리 on both nearby lobbies. Blocked cards (newest first, named even
//! when the trainer is not around) and nearby trainers, four to a page; a card asks before it is blocked or lifted.
//! The list is shared by trade and battle (`TrainerGame.blockedTraders`).

use std::collections::BTreeMap;

use super::field::{DIALOGUE_LINE, dialogue_frame, dialogue_text};
use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::Key;
use super::main_menu::MENU_GREEN;
use super::text::{Fonts, Style};
use super::trade::{fit, label};
use crate::canvas::Canvas;
use crate::l10n::Language;
use crate::link::message::Trainer;
use crate::link::rules::BLOCKED_LIMIT;

const PAGE: usize = 4;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Card {
    pub id: String,
    pub name: Option<String>,
    pub blocked: bool,
}

impl Card {
    /// `title(_:)`: the name (when known) and the Trainer Card's ID No.
    fn title(&self) -> String {
        let id = format!("ID No. {}", super::trainer_card::id_text(&self.id));
        match &self.name {
            Some(name) => format!("{name}  {id}"),
            None => id,
        }
    }
}

/// `NearbyBlockPanel.cards`: blocked cards, newest first, then nearby trainers who are not blocked.
pub fn cards(
    blocked: &[String],
    names: &BTreeMap<String, String>,
    nearby: &[Trainer],
) -> Vec<Card> {
    let name_of = |id: &str| {
        names.get(id).cloned().or_else(|| {
            nearby
                .iter()
                .find(|t| t.id.eq_ignore_ascii_case(id))
                .map(|t| t.name.clone())
        })
    };
    let mut cards: Vec<Card> = blocked
        .iter()
        .rev()
        .map(|id| Card {
            id: id.clone(),
            name: name_of(id),
            blocked: true,
        })
        .collect();
    for t in nearby {
        if !cards.iter().any(|c| c.id.eq_ignore_ascii_case(&t.id)) {
            cards.push(Card {
                id: t.id.clone(),
                name: Some(t.name.clone()),
                blocked: false,
            });
        }
    }
    cards
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// Block (true) or lift the card; `leave` closes the panel afterwards.
    Change {
        id: String,
        blocked: bool,
        leave: bool,
    },
    Back,
}

#[derive(Debug, Default)]
pub struct BlockPanel {
    selection: usize,
    /// The card asked about.
    target: Option<Card>,
    /// Opened on one card (an incoming request or a blocked row): finishing leaves the panel.
    direct: bool,
    /// 예 is under the cursor; 아니요 is the default, so an Enter already in flight changes nothing.
    yes: bool,
    error: Option<&'static str>,
}

fn row_rect(slot: usize) -> Rect {
    Rect::new(16.0, 44.0 + slot as f64 * 56.0, 480.0, 50.0)
}

fn answer_rects(count: usize) -> Vec<Rect> {
    let top = 384.0 - (44.0 * count as f64 + 4.0 * count.saturating_sub(1) as f64);
    (0..count)
        .map(|i| Rect::new(400.0, top + i as f64 * 48.0, 112.0, 44.0))
        .collect()
}

/// ◀, ▶ and 돌아가기 along the bottom.
fn footer_rects(fonts: &Fonts, language: Language) -> [Rect; 3] {
    let back = hgss::button_width(fonts, &language.s("돌아가기"));
    [
        Rect::new(260.0, 336.0, 44.0, 44.0),
        Rect::new(352.0, 336.0, 44.0, 44.0),
        Rect::new(504.0 - back, 336.0, back, 44.0),
    ]
}

impl BlockPanel {
    pub fn new() -> Self {
        Self::default()
    }

    /// Straight to the question about one card.
    pub fn ask(card: Card) -> Self {
        BlockPanel {
            target: Some(card),
            direct: true,
            ..Self::default()
        }
    }

    fn back(&mut self) -> Option<Outcome> {
        if self.target.is_none() || self.direct {
            return Some(Outcome::Back);
        }
        self.target = None;
        self.yes = false;
        self.error = None;
        None
    }

    fn change(&mut self, blocked_count: usize) -> Option<Outcome> {
        let card = self.target.clone()?;
        let blocking = !card.blocked;
        if blocking && blocked_count >= BLOCKED_LIMIT {
            self.error = Some("차단 목록이 가득 찼어요. 먼저 한 명을 해제해 주세요.");
            return None;
        }
        let leave = self.direct;
        self.target = None;
        self.yes = false;
        self.selection = 0;
        Some(Outcome::Change {
            id: card.id,
            blocked: blocking,
            leave,
        })
    }

    fn choose(&mut self, cards: &[Card], index: usize) {
        if let Some(card) = cards.get(index) {
            self.selection = index;
            self.target = Some(card.clone());
            self.yes = false;
        }
    }

    pub fn key(&mut self, key: Key, cards: &[Card], blocked_count: usize) -> Option<Outcome> {
        if self.target.is_some() {
            return match key {
                Key::Up | Key::Down | Key::Left | Key::Right => {
                    self.yes = !self.yes;
                    None
                }
                Key::Confirm if self.error.is_none() && self.yes => self.change(blocked_count),
                Key::Confirm | Key::Cancel | Key::Back => self.back(),
                _ => None,
            };
        }
        let count = cards.len();
        match key {
            Key::Up | Key::Left if count > 0 => {
                self.selection = (self.selection.min(count - 1) + count - 1) % count;
                None
            }
            Key::Down | Key::Right if count > 0 => {
                self.selection = (self.selection.min(count - 1) + 1) % count;
                None
            }
            Key::Confirm if count > 0 => {
                self.choose(cards, self.selection.min(count - 1));
                None
            }
            Key::Confirm | Key::Cancel | Key::Back => Some(Outcome::Back),
            _ => None,
        }
    }

    /// Points the cursor at what is under `point`; a click presses it. True in the pair when something moved.
    pub fn pointer(
        &mut self,
        point: (f64, f64),
        click: bool,
        fonts: &Fonts,
        cards: &[Card],
        blocked_count: usize,
        language: Language,
    ) -> (bool, Option<Outcome>) {
        if self.target.is_some() {
            let count = if self.error.is_some() { 1 } else { 2 };
            let Some(hit) = answer_rects(count).iter().position(|r| r.contains(point)) else {
                return (false, None);
            };
            let moved = self.error.is_none() && self.yes != (hit == 0);
            if self.error.is_none() {
                self.yes = hit == 0;
            }
            let outcome = click
                .then(|| self.key(Key::Confirm, cards, blocked_count))
                .flatten();
            return (moved || click, outcome);
        }
        let start = self.selection.min(cards.len().saturating_sub(1)) / PAGE * PAGE;
        if let Some(slot) =
            (0..PAGE.min(cards.len().saturating_sub(start))).find(|&i| row_rect(i).contains(point))
        {
            let moved = self.selection != start + slot;
            self.selection = start + slot;
            if click {
                self.choose(cards, start + slot);
            }
            return (moved || click, None);
        }
        let [prev, next, back] = footer_rects(fonts, language);
        if !click {
            return (false, None);
        }
        if back.contains(point) {
            return (true, Some(Outcome::Back));
        }
        let pages = cards.len().div_ceil(PAGE);
        if pages > 1 && (prev.contains(point) || next.contains(point)) {
            let page = start / PAGE;
            let page = if prev.contains(point) {
                (page + pages - 1) % pages
            } else {
                (page + 1) % pages
            };
            self.selection = page * PAGE;
            return (true, None);
        }
        (false, None)
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        cards: &[Card],
        blocked_count: usize,
        language: Language,
        k: f64,
    ) {
        label(
            canvas,
            fonts,
            &language.s("차단 관리"),
            (12.0, 8.0),
            22.0,
            k,
        );
        if let Some(card) = &self.target {
            let title = card.title();
            let style = fit(fonts, Style::medium(20.0, WHITE), &title, 480.0);
            label(canvas, fonts, &title, (16.0, 120.0), style.size, k);
            let panel = Rect::new(
                0.0,
                384.0 - (DIALOGUE_LINE * 2.0 + 32.0),
                388.0,
                DIALOGUE_LINE * 2.0 + 32.0,
            );
            dialogue_frame(canvas, panel, k);
            let line = match self.error {
                Some(error) => language.s(error),
                None if card.blocked => language.s("차단을 풀까요?"),
                None => language.s("교환과 대전 신청을 차단할까요?"),
            };
            dialogue_text(
                canvas,
                fonts,
                &line,
                (panel.x + 24.0, panel.y + 16.0),
                INK,
                k,
            );
            let titles = if self.error.is_some() {
                vec![language.s("돌아가기")]
            } else {
                vec![language.s("예"), language.s("아니요")]
            };
            for (i, (title, rect)) in titles.iter().zip(answer_rects(titles.len())).enumerate() {
                let selected = self.error.is_some() || (i == 0) == self.yes;
                let state = if selected {
                    ButtonState::Selected
                } else {
                    ButtonState::Normal
                };
                hgss::button(canvas, fonts, title, rect, state, false, k);
            }
            return;
        }
        if cards.is_empty() {
            let panel = Rect::new(0.0, 150.0, 512.0, DIALOGUE_LINE * 2.0 + 32.0);
            dialogue_frame(canvas, panel, k);
            dialogue_text(
                canvas,
                fonts,
                &language.s("차단한 트레이너도 근처 트레이너도 없어요."),
                (panel.x + 24.0, panel.y + 16.0),
                INK,
                k,
            );
        }
        let selection = self.selection.min(cards.len().saturating_sub(1));
        let start = selection / PAGE * PAGE;
        for (slot, card) in cards.iter().skip(start).take(PAGE).enumerate() {
            let rect = row_rect(slot);
            let fill = if start + slot == selection {
                hgss::DARK_GREEN
            } else {
                MENU_GREEN
            };
            hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, fill, 1.0, k);
            let action = language.s(if card.blocked {
                "차단 해제"
            } else {
                "차단"
            });
            let style = Style::medium(18.0, WHITE);
            let action_width = fonts.width(style, &action);
            let title = card.title();
            let style = fit(fonts, style, &title, rect.w - action_width - 40.0);
            let y = rect.y + (rect.h - fonts.line_height(style.face, style.size)) / 2.0;
            label(canvas, fonts, &title, (rect.x + 12.0, y), style.size, k);
            label(
                canvas,
                fonts,
                &action,
                (rect.x + rect.w - 12.0 - action_width, y),
                18.0,
                k,
            );
        }
        let count = blocked_count.to_string();
        label(
            canvas,
            fonts,
            &language.t("차단 목록 · {count}명", &[("count", &count)]),
            (8.0, 346.0),
            18.0,
            k,
        );
        let [prev, next, back] = footer_rects(fonts, language);
        let pages = cards.len().div_ceil(PAGE);
        if pages > 1 {
            hgss::button(canvas, fonts, "◀", prev, ButtonState::Normal, false, k);
            let page = format!("{} / {pages}", start / PAGE + 1);
            let width = fonts.width(Style::medium(18.0, WHITE), &page);
            label(canvas, fonts, &page, (328.0 - width / 2.0, 346.0), 18.0, k);
            hgss::button(canvas, fonts, "▶", next, ButtonState::Normal, false, k);
        }
        hgss::button(
            canvas,
            fonts,
            &language.s("돌아가기"),
            back,
            ButtonState::Normal,
            false,
            k,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn trainer(id: &str, name: &str) -> Trainer {
        Trainer {
            id: id.into(),
            name: name.into(),
            appearance: "male".into(),
        }
    }

    /// `blockListKeyboardRequiresConfirmationAndReachesOfflineCards` and `manualBlockNeverEvictsAnExistingCard`.
    #[test]
    fn the_keyboard_asks_first_and_reaches_offline_cards() {
        let blocked: Vec<String> = (0..BLOCKED_LIMIT).map(|i| format!("ID{i:02}")).collect();
        let names = BTreeMap::from([("ID00".to_string(), "Gold".to_string())]);
        let list = cards(&blocked, &names, &[trainer("NEAR", "Lyra")]);
        assert_eq!(list.len(), BLOCKED_LIMIT + 1);
        assert_eq!(list[0].id, format!("ID{:02}", BLOCKED_LIMIT - 1));
        let mut panel = BlockPanel::new();
        // ↑ wraps to the last card: the trainer nearby, not blocked; the full list refuses a new block.
        assert_eq!(panel.key(Key::Up, &list, blocked.len()), None);
        panel.key(Key::Confirm, &list, blocked.len());
        assert_eq!(panel.key(Key::Confirm, &list, blocked.len()), None);
        assert!(panel.target.is_none());
        panel.key(Key::Confirm, &list, blocked.len());
        panel.key(Key::Up, &list, blocked.len());
        assert_eq!(panel.key(Key::Confirm, &list, blocked.len()), None);
        assert!(panel.error.is_some());
        panel.key(Key::Confirm, &list, blocked.len());
        // ↑ again reaches the oldest block, named though offline; 예 lifts it.
        panel.key(Key::Up, &list, blocked.len());
        assert_eq!(list[panel.selection].name.as_deref(), Some("Gold"));
        panel.key(Key::Confirm, &list, blocked.len());
        panel.key(Key::Down, &list, blocked.len());
        assert_eq!(
            panel.key(Key::Confirm, &list, blocked.len()),
            Some(Outcome::Change {
                id: "ID00".into(),
                blocked: false,
                leave: false
            })
        );
        assert_eq!(
            panel.key(Key::Cancel, &list, blocked.len()),
            Some(Outcome::Back)
        );
    }

    /// An incoming request's 차단 asks once and leaves the panel.
    #[test]
    fn a_direct_question_leaves_when_answered() {
        let card = Card {
            id: "G".into(),
            name: Some("Gold".into()),
            blocked: false,
        };
        let mut panel = BlockPanel::ask(card);
        panel.key(Key::Left, &[], 0);
        assert_eq!(
            panel.key(Key::Confirm, &[], 0),
            Some(Outcome::Change {
                id: "G".into(),
                blocked: true,
                leave: true
            })
        );
        let mut panel = BlockPanel::ask(Card {
            id: "G".into(),
            name: None,
            blocked: true,
        });
        assert_eq!(panel.key(Key::Confirm, &[], 0), Some(Outcome::Back));
    }
}
