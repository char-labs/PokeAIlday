//! `MachineTeachingPanel` and `EvolutionStonePanel`, the bag's party screens with ABLE!/UNABLE! cards.
//!
//! `MachineTeachingPanel`: a TM/HM from the bag (HGSS `PartyMenu_HandleUseTMHMonMon`). The party cards show
//! 배울 수 있다!/배울 수 없다!/이미 배웠다 in place of HP; a compatible Pokémon with a free slot learns at once, one that
//! knows four moves goes through the shared learn panel (msg_0300 53/60/61/62).

use super::keys::{self, Key};
use super::party::{Overlay, Party};
use crate::adventure::MachineStatus;
use crate::l10n::Language;

/// The prompt bar sits 6 points under the 328-point grid, as on the party screen.
const BAR_Y: f64 = 334.0;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Party,
    Learning,
    Done,
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub enum Action {
    Close,
    /// The member knows four moves: the learn panel opens for it.
    Learn(usize),
    /// Teach member `.0` into move slot `.1`.
    Teach(usize, usize),
}

pub struct Member {
    pub name: String,
    pub moves: usize,
    pub status: MachineStatus,
}

pub struct Machine {
    pub item: String,
    pub move_name: String,
    pub members: Vec<Member>,
    pub phase: Phase,
    /// `index`: the card under the cursor; `members.len()` is 돌아가기.
    pub index: usize,
    /// One message box at a time; Enter shows the next page.
    pages: Vec<String>,
}

/// `MachineTeachingPanel.bootMessages`: the bag's pages before the party opens (msg_0010 59/60/61).
pub fn boot_messages(hidden: bool, move_name: &str, language: Language) -> Vec<String> {
    vec![
        language.s(if hidden {
            "비전머신을 기동했다."
        } else {
            "기술머신을 기동했다."
        }),
        language.t("{move|이/가}\n기록되어 있었다.", &[("move", move_name)]),
        language.t(
            "{move|을/를}\n포켓몬에게 가르치겠습니까?",
            &[("move", move_name)],
        ),
    ]
}

fn compatibility(status: MachineStatus, language: Language) -> String {
    language.s(match status {
        MachineStatus::Compatible => "배울 수 있다!",
        MachineStatus::Incompatible | MachineStatus::Unavailable => "배울 수 없다!",
        MachineStatus::AlreadyKnown => "이미 배웠다",
    })
}

impl Machine {
    pub fn new(item: String, move_name: String, members: Vec<Member>) -> Machine {
        Machine {
            item,
            move_name,
            members,
            phase: Phase::Party,
            index: 0,
            pages: Vec::new(),
        }
    }

    /// The party grid as this screen shows it.
    pub fn overlay(&self, party: &mut Party, language: Language) {
        party.selected = self.index.min(self.members.len().saturating_sub(1));
        party.back_selected = self.index == self.members.len() && self.pages.is_empty();
        party.recovery = Some(Overlay {
            prompt: language.s("어느 포켓몬에게 가르칠까?"),
            bar_y: BAR_Y,
            full_background: true,
            compatibility: self
                .members
                .iter()
                .map(|m| compatibility(m.status, language))
                .collect(),
            result: self.pages.first().map(|p| (p.clone(), true)),
            ..Overlay::default()
        });
    }

    fn select(&mut self, row: usize, language: Language) -> Option<Action> {
        let member = self.members.get(row)?;
        self.index = row;
        let pokemon = member.name.as_str();
        let name = self.move_name.as_str();
        match member.status {
            MachineStatus::Compatible if member.moves >= 4 => {
                self.phase = Phase::Learning;
                Some(Action::Learn(row))
            }
            MachineStatus::Compatible => Some(Action::Teach(row, member.moves)),
            MachineStatus::AlreadyKnown => {
                self.pages = vec![language.t(
                    "{pokemon|은/는} 이미\n{move|을/를} 알고 있다!",
                    &[("pokemon", pokemon), ("move", name)],
                )];
                None
            }
            MachineStatus::Incompatible | MachineStatus::Unavailable => {
                self.pages = vec![
                    language.t(
                        "{pokemon|과/와} {move|은/는}\n맞지 않는다!",
                        &[("pokemon", pokemon), ("move", name)],
                    ),
                    language.t("{move|은/는} 배울 수 없다!", &[("move", name)]),
                ];
                None
            }
        }
    }

    /// The move was taught: the receipt pages, then the bag.
    pub fn taught(&mut self, pages: Vec<String>) {
        self.pages = pages;
        self.phase = Phase::Done;
    }

    pub fn failed(&mut self, language: Language) {
        self.pages =
            vec![language.s("기술을 가르치지 못했습니다. 가방과 포켓몬 상태를 확인해 주세요.")];
        self.phase = Phase::Party;
    }

    /// Giving up or putting off in the learn panel returns to the party.
    pub fn learning_closed(&mut self) {
        self.phase = Phase::Party;
    }

    /// The next page; after the last page of a lesson the bag returns, as HGSS exits the party menu.
    fn advance(&mut self) -> Option<Action> {
        if !self.pages.is_empty() {
            self.pages.remove(0);
        }
        (self.pages.is_empty() && self.phase == Phase::Done).then_some(Action::Close)
    }

    pub fn key(&mut self, key: Key, language: Language) -> Option<Action> {
        if !self.pages.is_empty() || self.phase == Phase::Done {
            match key {
                Key::Confirm => return self.advance(),
                // Esc closes the dialogue box only; the party stays until the next Esc.
                Key::Cancel | Key::Back => {
                    self.pages.clear();
                    self.phase = Phase::Party;
                }
                _ => {}
            }
            return None;
        }
        match key {
            Key::Cancel | Key::Back => Some(Action::Close),
            Key::Confirm if self.index == self.members.len() => Some(Action::Close),
            Key::Confirm => self.select(self.index, language),
            _ => {
                let count = self.members.len() as i32;
                self.index = keys::party_move(key, self.index as i32, count) as usize;
                None
            }
        }
    }

    /// A click on a card (`slot`) or 돌아가기 (`back`); the first click on a card only moves the cursor.
    pub fn click(&mut self, slot: Option<usize>, back: bool, language: Language) -> Option<Action> {
        if !self.pages.is_empty() || self.phase == Phase::Done {
            return self.advance();
        }
        if back {
            return Some(Action::Close);
        }
        let slot = slot?;
        if self.index == slot {
            return self.select(slot, language);
        }
        self.index = slot;
        None
    }
}

/// `EvolutionStonePanel` (party_menu.c `PartyMenu_HandleUseItemOnMon`): the cards show 사용할 수 있다!/사용할 수
/// 없다!; an able Pokémon evolves at once, an unable one gets msg_0300 102 and the bag returns.
pub struct Stone {
    pub item: String,
    /// Per member, whether the stone fits.
    pub able: Vec<bool>,
    pub index: usize,
    pages: Vec<String>,
    closes: bool,
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub enum StoneAction {
    Close,
    /// Play member `.0`'s evolution scene; the stone is used at its congratulations.
    Evolve(usize),
}

impl Stone {
    pub fn new(item: String, able: Vec<bool>) -> Stone {
        Stone {
            item,
            able,
            index: 0,
            pages: Vec::new(),
            closes: false,
        }
    }

    pub fn overlay(&self, party: &mut Party, language: Language) {
        party.selected = self.index.min(self.able.len().saturating_sub(1));
        party.back_selected = self.index == self.able.len() && self.pages.is_empty();
        party.recovery = Some(Overlay {
            prompt: language.s("어느 포켓몬에게 사용할까요?"),
            bar_y: BAR_Y,
            full_background: true,
            compatibility: self
                .able
                .iter()
                .map(|&a| {
                    language.s(if a {
                        "사용할 수 있다!"
                    } else {
                        "사용할 수 없다!"
                    })
                })
                .collect(),
            result: self.pages.first().map(|p| (p.clone(), true)),
            ..Overlay::default()
        });
    }

    /// The save refused at the scene's congratulations: the stone stays.
    pub fn failed(&mut self, language: Language) {
        self.pages = vec![language.s("진화를 저장하지 못했어요. 돌은 가방에 남아 있어요.")];
        self.closes = false;
    }

    fn select(&mut self, row: usize, language: Language) -> Option<StoneAction> {
        let able = *self.able.get(row)?;
        self.index = row;
        if able {
            return Some(StoneAction::Evolve(row));
        }
        self.pages = vec![language.s("사용해도 효과가 없다!")];
        self.closes = true;
        None
    }

    fn advance(&mut self) -> Option<StoneAction> {
        if !self.pages.is_empty() {
            self.pages.remove(0);
        }
        (self.pages.is_empty() && self.closes).then_some(StoneAction::Close)
    }

    pub fn key(&mut self, key: Key, language: Language) -> Option<StoneAction> {
        if !self.pages.is_empty() {
            return matches!(key, Key::Confirm | Key::Cancel | Key::Back)
                .then(|| self.advance())
                .flatten();
        }
        match key {
            Key::Cancel | Key::Back => Some(StoneAction::Close),
            Key::Confirm if self.index == self.able.len() => Some(StoneAction::Close),
            Key::Confirm => self.select(self.index, language),
            _ => {
                let count = self.able.len() as i32;
                self.index = keys::party_move(key, self.index as i32, count) as usize;
                None
            }
        }
    }

    pub fn click(
        &mut self,
        slot: Option<usize>,
        back: bool,
        language: Language,
    ) -> Option<StoneAction> {
        if !self.pages.is_empty() {
            return self.advance();
        }
        if back {
            return Some(StoneAction::Close);
        }
        let slot = slot?;
        if self.index == slot {
            return self.select(slot, language);
        }
        self.index = slot;
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn member(name: &str, moves: usize, status: MachineStatus) -> Member {
        Member {
            name: name.into(),
            moves,
            status,
        }
    }

    #[test]
    fn a_stone_evolves_an_able_member_and_explains_an_unable_one() {
        let language = Language::Korean;
        let mut screen = Stone::new("moonStone".into(), vec![false, true]);
        assert_eq!(screen.key(Key::Confirm, language), None);
        assert_eq!(screen.pages[0], "사용해도 효과가 없다!");
        assert_eq!(screen.key(Key::Confirm, language), Some(StoneAction::Close));
        let mut screen = Stone::new("moonStone".into(), vec![false, true]);
        screen.key(Key::Right, language);
        assert_eq!(
            screen.key(Key::Confirm, language),
            Some(StoneAction::Evolve(1))
        );
    }

    #[test]
    fn a_compatible_member_learns_and_the_others_explain_why_not() {
        let language = Language::Korean;
        let mut screen = Machine::new(
            "tm35".into(),
            "화염방사".into(),
            vec![
                member("파이리", 3, MachineStatus::Compatible),
                member("꼬부기", 4, MachineStatus::Incompatible),
                member("리자드", 4, MachineStatus::Compatible),
                member("이상해씨", 4, MachineStatus::AlreadyKnown),
            ],
        );
        assert_eq!(
            screen.key(Key::Confirm, language),
            Some(Action::Teach(0, 3))
        );
        screen.index = 1;
        assert_eq!(screen.key(Key::Confirm, language), None);
        assert_eq!(screen.pages[0], "꼬부기와 화염방사는\n맞지 않는다!");
        assert_eq!(screen.key(Key::Confirm, language), None);
        assert_eq!(screen.pages[0], "화염방사는 배울 수 없다!");
        screen.key(Key::Confirm, language);
        screen.index = 3;
        screen.key(Key::Confirm, language);
        assert_eq!(screen.pages[0], "이상해씨는 이미\n화염방사를 알고 있다!");
        screen.key(Key::Cancel, language);
        screen.index = 2;
        assert_eq!(screen.key(Key::Confirm, language), Some(Action::Learn(2)));
        assert_eq!(screen.phase, Phase::Learning);
        screen.taught(vec!["1".into(), "2".into()]);
        assert_eq!(screen.key(Key::Confirm, language), None);
        assert_eq!(screen.key(Key::Confirm, language), Some(Action::Close));
        assert_eq!(
            boot_messages(false, "화염방사", language)[2],
            "화염방사를\n포켓몬에게 가르치겠습니까?"
        );
    }
}
