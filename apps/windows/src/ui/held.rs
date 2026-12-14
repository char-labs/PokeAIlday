//! macOS `HeldItemPanel`: give one bag item to a party Pokémon. One already holding something is asked about before
//! the swap; the result line waits for input, then the panel returns to where GIVE started.

use super::keys::{self, Key};
use super::party::{self, Overlay, Party};
use crate::canvas::Point;
use crate::items::HeldRejection;
use crate::l10n::Language;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Phase {
    Party,
    /// "… already holds …", waiting for input.
    Holding,
    Asking {
        no: bool,
    },
    Done,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Back,
    Give(usize),
}

/// The prompt bar sits 6 points under the 328-point grid; YES/NO sits 8 points above the dialogue window.
const BAR_Y: f64 = 334.0;
const LIST_BOTTOM: f64 = 384.0 - 96.0;

pub struct Held {
    /// The item's display name.
    pub item: String,
    pub item_id: String,
    phase: Phase,
    message: String,
}

impl Held {
    pub fn new(item_id: String, item: String) -> Held {
        Held {
            item,
            item_id,
            phase: Phase::Party,
            message: String::new(),
        }
    }

    /// `select(_:)`: `held` is the name of what the Pokémon already holds.
    pub fn select(
        &mut self,
        slot: usize,
        name: &str,
        held: Option<&str>,
        language: Language,
    ) -> Option<Action> {
        let Some(held) = held else {
            return Some(Action::Give(slot));
        };
        self.message = language.t(
            "{pokemon|은/는} 이미\n{item|을/를} 지니고 있다.",
            &[("pokemon", name), ("item", held)],
        );
        self.phase = Phase::Holding;
        None
    }

    /// `give(to:)`'s line: the rejection, the swap, or the plain give.
    pub fn given(
        &mut self,
        result: Result<Option<String>, HeldRejection>,
        name: &str,
        language: Language,
    ) {
        self.message = match result {
            Err(rejection) => rejection.message(name, language),
            Ok(Some(old)) => language.t(
                "{old|을/를} 가방에 넣고\n{new|을/를} 지니게 했다.",
                &[("old", &old), ("new", &self.item)],
            ),
            Ok(None) => language.t(
                "{pokemon}에게\n{item|을/를} 지니게 했다!",
                &[("pokemon", name), ("item", &self.item)],
            ),
        };
        self.phase = Phase::Done;
    }

    pub fn overlay(&self, party: &mut Party, language: Language) {
        party.recovery = Some(Overlay {
            prompt: language.s("어느 포켓몬에게 지니게 할까요?"),
            bar_y: BAR_Y,
            list_bottom: LIST_BOTTOM,
            trailing: true,
            list: match self.phase {
                Phase::Asking { no } => Some((
                    vec![language.s("예"), language.s("아니요")],
                    usize::from(no),
                    176.0,
                )),
                _ => None,
            },
            disabled: Vec::new(),
            dim: None,
            full_background: false,
            compatibility: Vec::new(),
            extra: None,
            result: (self.phase != Phase::Party).then(|| {
                (
                    self.message.clone(),
                    !matches!(self.phase, Phase::Asking { .. }),
                )
            }),
        });
    }

    /// `handle(_:)`. `holding(slot)` names what a member holds.
    pub fn key(
        &mut self,
        key: Key,
        party: &mut Party,
        names: &[(String, Option<String>)],
        language: Language,
    ) -> Option<Action> {
        if matches!(key, Key::Cancel | Key::Back) {
            return Some(Action::Back);
        }
        match self.phase {
            Phase::Party => match key {
                Key::Confirm if party.back_selected => return Some(Action::Back),
                Key::Confirm => {
                    let (name, held) = names.get(party.selected)?;
                    return self.select(party.selected, name, held.as_deref(), language);
                }
                Key::Up | Key::Down | Key::Left | Key::Right | Key::Number(_) => {
                    let count = names.len();
                    let index = if party.back_selected {
                        count
                    } else {
                        party.selected
                    };
                    let next = keys::party_move(key, index as i32, count as i32) as usize;
                    party.back_selected = next == count;
                    if !party.back_selected {
                        party.selected = next;
                    }
                }
                _ => {}
            },
            Phase::Asking { no } => match key {
                Key::Confirm if no => return Some(Action::Back),
                Key::Confirm => return Some(Action::Give(party.selected)),
                Key::Up | Key::Down => self.phase = Phase::Asking { no: !no },
                _ => {}
            },
            Phase::Holding if key == Key::Confirm => {
                self.message = language.s("지닌 도구를 바꿀까요?");
                self.phase = Phase::Asking { no: false };
            }
            Phase::Done if key == Key::Confirm => return Some(Action::Back),
            Phase::Holding | Phase::Done => {}
        }
        None
    }

    pub fn click(
        &mut self,
        point: Point,
        party: &mut Party,
        names: &[(String, Option<String>)],
        fonts: &super::text::Fonts,
        language: Language,
    ) -> Option<Action> {
        match self.phase {
            Phase::Party => {
                if party::back_rect(fonts, language, Some(BAR_Y)).contains(point) {
                    return Some(Action::Back);
                }
                let slot = (0..names.len()).find(|&i| party::card_rect(i).contains(point))?;
                if party.selected != slot || party.back_selected {
                    party.selected = slot;
                    party.back_selected = false;
                    return None;
                }
                self.key(Key::Confirm, party, names, language)
            }
            Phase::Asking { .. } => {
                let hit = (0..2)
                    .find(|&i| party::menu_row(0, i, 2, 176.0, LIST_BOTTOM).contains(point))?;
                self.phase = Phase::Asking { no: hit == 1 };
                self.key(Key::Confirm, party, names, language)
            }
            Phase::Holding | Phase::Done => self.key(Key::Confirm, party, names, language),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_holder_is_asked_before_the_swap() {
        let ko = Language::Korean;
        let mut party = Party::load(&super::super::Assets::preloaded(Vec::new()), Vec::new());
        let names = vec![("파이리".to_owned(), Some("상처약".to_owned()))];
        let mut held = Held::new("ether".into(), "PP에이드".into());
        assert_eq!(held.key(Key::Confirm, &mut party, &names, ko), None);
        assert_eq!(held.message, "파이리는 이미\n상처약을 지니고 있다.");
        held.key(Key::Confirm, &mut party, &names, ko);
        assert_eq!(held.message, "지닌 도구를 바꿀까요?");
        assert_eq!(
            held.key(Key::Confirm, &mut party, &names, ko),
            Some(Action::Give(0))
        );
        held.given(Ok(Some("상처약".into())), "파이리", ko);
        assert_eq!(
            held.message,
            "상처약을 가방에 넣고\nPP에이드를 지니게 했다."
        );
        assert_eq!(
            held.key(Key::Confirm, &mut party, &names, ko),
            Some(Action::Back)
        );
    }
}
