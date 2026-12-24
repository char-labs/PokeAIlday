//! macOS `RecoveryItemPanel` in the field: pick a Pokémon (and a move for PP items) on the party grid, answer the
//! app's YES/NO, watch HP or PP rise, then any input returns to the bag (`PartyMenu_ItemUseFunc_WaitTextPrinterThenExit`).

use super::keys::Key;
use super::party::{self, Overlay, Party};
use crate::canvas::Point;
use crate::items::ItemData;
use crate::l10n::Language;
use crate::pokemon::PartyPokemon;
use crate::recovery;

/// One party member as the recovery screen needs it.
#[derive(Clone)]
pub struct Target {
    pub pokemon: PartyPokemon,
    pub name: String,
    pub max_hp: u32,
    pub move_names: Vec<String>,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Step {
    Party,
    Moves(usize),
    Confirm {
        slot: Option<usize>,
        yes: bool,
    },
    /// HP or PP rising from the old value; the result line follows.
    Rising,
    Result,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    /// Back to the bag.
    Back,
    Use {
        index: usize,
        slot: Option<usize>,
    },
    /// The input after a battle preview (`onNextInput`): now the item is used and takes the turn.
    Spend {
        index: usize,
        slot: Option<usize>,
    },
}

/// `updateDisplay`: HP rises over 24 steps 25 ms apart; `countUp`: PP rises one a frame.
const HP_STEPS: f64 = 24.0;
const HP_STEP_S: f64 = 0.025;
const PP_STEP_S: f64 = 1.0 / 60.0;

/// The HP before the use, the move slot and its PP before (PP items), the result line, and when the rise began.
type Rise = (u32, Option<(usize, u8)>, String, f64);

pub struct Recovery {
    pub item: ItemData,
    step: Step,
    /// "사용해도 효과가 없습니다." in place of the prompt until the next key.
    no_effect: bool,
    /// The values before the use, the line to show after the rise, and when it began.
    rise: Option<Rise>,
    /// `restoreInBattle`: the target and move slot of a use only shown so far.
    preview: Option<(usize, Option<usize>)>,
}

impl Recovery {
    pub fn new(item: ItemData) -> Recovery {
        Recovery {
            item,
            step: Step::Party,
            no_effect: false,
            rise: None,
            preview: None,
        }
    }

    fn is_pp(&self) -> bool {
        self.item.category == "pp"
    }

    /// `canChoose`: PP items open the move list for anyone; others need an effect.
    fn can_choose(&self, target: &Target) -> bool {
        self.is_pp() || recovery::can_use(&self.item, &target.pokemon, target.max_hp, None)
    }

    /// The card the cursor opens on: the lead, or the first Pokémon the item can be used on when the lead cannot take
    /// it, since an unusable card is dimmed together with its cursor (macOS dd714ab2).
    pub fn first_choice(&self, targets: &[Target]) -> usize {
        if targets.first().is_some_and(|t| self.can_choose(t)) {
            return 0;
        }
        targets.iter().position(|t| self.can_choose(t)).unwrap_or(0)
    }

    /// Lays the prompt, the list and the result over `party` for drawing.
    pub fn overlay(&self, party: &mut Party, targets: &[Target], language: Language) {
        let target = targets.get(party.selected);
        let item_name = self.item.name(language);
        let prompt = if self.no_effect {
            language.s("사용해도 효과가 없습니다.")
        } else {
            match (self.step, target) {
                (Step::Confirm { .. }, Some(t)) => language.t(
                    "{pokemon}에게 {item|을/를} 사용하겠습니까?",
                    &[("pokemon", &t.name), ("item", item_name)],
                ),
                (Step::Moves(_), _) => language.s("어느 기술을 회복할까요?"),
                _ => language.s("어느 포켓몬에게 사용할까요?"),
            }
        };
        let moves = |cursor: usize, t: &Target| {
            let mut titles: Vec<String> = t
                .pokemon
                .moves
                .iter()
                .zip(&t.move_names)
                .map(|(m, name)| format!("{name}  {}/{}", m.pp, m.max_pp))
                .collect();
            titles.push(language.s("그만두기"));
            (titles, cursor, 224.0)
        };
        let list = match (self.step, target) {
            (Step::Moves(cursor), Some(t)) => Some(moves(cursor, t)),
            (Step::Confirm { yes, .. }, _) => Some((
                vec![language.s("예"), language.s("아니요")],
                usize::from(!yes),
                176.0,
            )),
            // The move list stays open under the result, as `answer` leaves `moveSelection` on.
            (Step::Rising | Step::Result, Some(t))
                if self.rise.as_ref().is_some_and(|r| r.1.is_some()) =>
            {
                Some(moves(
                    self.rise.as_ref().and_then(|r| r.1).map_or(0, |p| p.0),
                    t,
                ))
            }
            _ => None,
        };
        for (member, t) in party.members.iter_mut().zip(targets) {
            member.hp = t.pokemon.hp;
        }
        party.recovery = Some(Overlay {
            prompt,
            bar_y: party::RECOVERY_GRID_BOTTOM + 12.0,
            list_bottom: party::RECOVERY_GRID_BOTTOM,
            trailing: false,
            list,
            disabled: targets.iter().map(|t| !self.can_choose(t)).collect(),
            dim: None,
            full_background: false,
            compatibility: Vec::new(),
            extra: None,
            // In battle the line is up while the card rises.
            result: (self.step == Step::Result
                || self.step == Step::Rising && self.preview.is_some())
            .then(|| {
                let waits = self.step == Step::Result;
                self.rise.as_ref().map(|r| (r.2.clone(), waits))
            })
            .flatten(),
        });
    }

    pub fn key(&mut self, key: Key, party: &mut Party, targets: &[Target]) -> Option<Action> {
        if matches!(self.step, Step::Rising) {
            return None;
        }
        if self.step == Step::Result {
            let next = match self.preview {
                Some((index, slot)) => Action::Spend { index, slot },
                None => Action::Back,
            };
            return matches!(key, Key::Confirm | Key::Cancel | Key::Back).then_some(next);
        }
        self.no_effect = false;
        let index = party.selected.min(targets.len().saturating_sub(1));
        let target = targets.get(index)?;
        match self.step {
            Step::Confirm { slot, yes } => match key {
                Key::Up | Key::Down => self.step = Step::Confirm { slot, yes: !yes },
                Key::Confirm if yes => return Some(Action::Use { index, slot }),
                Key::Confirm | Key::Cancel | Key::Back => {
                    self.step = slot.map_or(Step::Party, Step::Moves);
                }
                _ => {}
            },
            Step::Moves(cursor) => {
                let count = target.pokemon.moves.len() + 1;
                match key {
                    Key::Up => self.step = Step::Moves((cursor + count - 1) % count),
                    Key::Down => self.step = Step::Moves((cursor + 1) % count),
                    Key::Number(n) if (1..count as i32).contains(&n) => {
                        self.step = Step::Moves(n as usize - 1)
                    }
                    Key::Confirm => self.choose_move(target, cursor),
                    Key::Cancel | Key::Back => self.step = Step::Party,
                    _ => {}
                }
            }
            Step::Party => match key {
                Key::Cancel | Key::Back => return Some(Action::Back),
                Key::Confirm => self.choose(target),
                Key::Up | Key::Down | Key::Left | Key::Right => {
                    let selectable: Vec<usize> = (0..targets.len())
                        .filter(|&i| self.can_choose(&targets[i]))
                        .collect();
                    let next =
                        super::keys::grid_move(key, index as i32, targets.len() as i32, 2) as usize;
                    if selectable.contains(&next) {
                        party.selected = next;
                    }
                }
                _ => {}
            },
            Step::Rising | Step::Result => {}
        }
        None
    }

    /// A click on a card or a list row acts like moving there and pressing Enter.
    pub fn click(
        &mut self,
        point: Point,
        party: &mut Party,
        targets: &[Target],
        fonts: &super::text::Fonts,
        language: Language,
    ) -> Option<Action> {
        if matches!(self.step, Step::Rising | Step::Result) {
            return self.key(Key::Confirm, party, targets);
        }
        // `HGSSPromptBar`'s 돌아가기: NO, close the move list, or leave.
        if party::back_rect(fonts, language, Some(party::RECOVERY_GRID_BOTTOM + 12.0))
            .contains(point)
        {
            return self.key(Key::Cancel, party, targets);
        }
        let rows = match self.step {
            Step::Moves(_) => targets
                .get(party.selected)
                .map(|t| (t.pokemon.moves.len() + 1, 224.0)),
            Step::Confirm { .. } => Some((2, 176.0)),
            _ => None,
        };
        if let Some((count, width)) = rows {
            let hit = (0..count).find(|&i| {
                party::menu_row(party.selected, i, count, width, party::RECOVERY_GRID_BOTTOM)
                    .contains(point)
            })?;
            self.step = match self.step {
                Step::Moves(_) => Step::Moves(hit),
                Step::Confirm { slot, .. } => Step::Confirm {
                    slot,
                    yes: hit == 0,
                },
                other => other,
            };
            return self.key(Key::Confirm, party, targets);
        }
        let slot = (0..targets.len()).find(|&i| party::card_rect(i).contains(point))?;
        if !self.can_choose(&targets[slot]) {
            return None;
        }
        party.selected = slot;
        self.key(Key::Confirm, party, targets)
    }

    fn choose(&mut self, target: &Target) {
        if self.is_pp() {
            self.step = Step::Moves(0);
        } else if recovery::can_use(&self.item, &target.pokemon, target.max_hp, None) {
            self.step = Step::Confirm {
                slot: None,
                yes: true,
            };
        }
    }

    fn choose_move(&mut self, target: &Target, cursor: usize) {
        if cursor == target.pokemon.moves.len() {
            self.step = Step::Party;
        } else if !recovery::can_use(&self.item, &target.pokemon, target.max_hp, Some(cursor)) {
            self.no_effect = true;
        } else {
            self.step = Step::Confirm {
                slot: Some(cursor),
                yes: true,
            };
        }
    }

    /// The use went through: `before` is the target as it was, `line` the result; the rise starts at `now`.
    pub fn used(&mut self, before: &PartyPokemon, slot: Option<usize>, line: String, now: f64) {
        let pp = slot.and_then(|s| before.moves.get(s).map(|m| (s, m.pp)));
        self.rise = Some((before.hp, pp, line, now));
        self.step = Step::Rising;
    }

    /// In battle the card (and the battle's HP bar) rises first, one HP a frame, and nothing is used until the next
    /// input (`BattlePartyTask_UseRestorationItem`).
    pub fn previewed(
        &mut self,
        before: &PartyPokemon,
        target: (usize, Option<usize>),
        line: String,
        now: f64,
    ) {
        self.used(before, target.1, line, now);
        self.preview = Some(target);
    }

    /// The shown HP and PP at `now` for the target `after`; false once the rise has ended and the line shows.
    pub fn frame(&mut self, target: &mut Target, after: &PartyPokemon, now: f64) -> bool {
        let Some((hp, pp, _, start)) = &self.rise else {
            return false;
        };
        let t = now - start;
        let mut done = true;
        if let Some((slot, from)) = *pp {
            let to = after.moves.get(slot).map_or(from, |m| m.pp);
            let shown = (f64::from(from) + (t / PP_STEP_S).floor()).min(f64::from(to)) as u8;
            if let Some(m) = target.pokemon.moves.get_mut(slot) {
                m.pp = shown;
            }
            done &= shown >= to;
        } else if self.preview.is_some() {
            let shown = hp.saturating_add((t / PP_STEP_S) as u32).min(after.hp);
            target.pokemon.hp = shown;
            done &= shown >= after.hp;
        } else {
            let tick = (t / HP_STEP_S).floor().min(HP_STEPS);
            let shown = f64::from(*hp) + (f64::from(after.hp) - f64::from(*hp)) * tick / HP_STEPS;
            target.pokemon.hp = shown as u32;
            done &= tick >= HP_STEPS;
        }
        if done {
            target.pokemon = after.clone();
            self.step = Step::Result;
        }
        !done
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pokemon::MoveSlot;

    fn target(hp: u32) -> Target {
        Target {
            pokemon: PartyPokemon {
                id: String::new(),
                ivs: [0; 6],
                nature: "hardy".into(),
                ability_slot: 0,
                hp,
                moves: vec![MoveSlot {
                    id: 10,
                    pp: 30,
                    max_pp: 35,
                }],
                processed_moves: Vec::new(),
                pending_moves: Vec::new(),
                nickname: None,
                held_item: None,
                status: None,
                ..PartyPokemon::default()
            },
            name: "파이리".into(),
            max_hp: 20,
            move_names: vec!["할퀴기".into()],
        }
    }

    fn item(id: &str) -> ItemData {
        crate::items::catalog()
            .into_iter()
            .find(|i| i.id == id)
            .unwrap()
    }

    #[test]
    fn a_potion_asks_then_rises_then_returns_to_the_bag() {
        let mut party = Party::load(&super::super::Assets::preloaded(Vec::new()), Vec::new());
        let targets = [target(9)];
        let mut r = Recovery::new(item("potion"));
        assert_eq!(r.key(Key::Confirm, &mut party, &targets), None);
        assert_eq!(
            r.step,
            Step::Confirm {
                slot: None,
                yes: true
            }
        );
        r.key(Key::Down, &mut party, &targets);
        r.key(Key::Confirm, &mut party, &targets);
        assert_eq!(r.step, Step::Party, "NO returns to the party");
        r.key(Key::Confirm, &mut party, &targets);
        assert_eq!(
            r.key(Key::Confirm, &mut party, &targets),
            Some(Action::Use {
                index: 0,
                slot: None
            })
        );
        let mut shown = targets[0].clone();
        let after = PartyPokemon {
            hp: 20,
            ..shown.pokemon.clone()
        };
        r.used(&shown.pokemon.clone(), None, "line".into(), 0.0);
        assert!(r.frame(&mut shown, &after, 0.3));
        assert!(shown.pokemon.hp > 9 && shown.pokemon.hp < 20);
        assert_eq!(
            r.key(Key::Confirm, &mut party, &targets),
            None,
            "keys wait for the rise"
        );
        assert!(!r.frame(&mut shown, &after, 0.7));
        assert_eq!(
            r.key(Key::Confirm, &mut party, &targets),
            Some(Action::Back)
        );
    }

    /// In battle the HP rises one a frame and the item is only used by the input after it.
    #[test]
    fn a_battle_use_is_shown_before_it_is_spent() {
        let mut party = Party::load(&super::super::Assets::preloaded(Vec::new()), Vec::new());
        let mut targets = [target(9)];
        let before = targets[0].pokemon.clone();
        let after = PartyPokemon {
            hp: 15,
            ..before.clone()
        };
        let mut r = Recovery::new(item("potion"));
        r.previewed(&before, (0, None), "line".into(), 0.0);
        assert!(r.frame(&mut targets[0], &after, 0.055));
        assert_eq!(targets[0].pokemon.hp, 12);
        r.overlay(&mut party, &targets, Language::Korean);
        let line = party.recovery.as_ref().and_then(|o| o.result.clone());
        assert_eq!(line, Some(("line".into(), false)), "no ▼ yet");
        assert_eq!(r.key(Key::Confirm, &mut party, &targets), None);
        assert!(!r.frame(&mut targets[0], &after, 0.11));
        assert_eq!(targets[0].pokemon.hp, 15);
        assert_eq!(
            r.key(Key::Confirm, &mut party, &targets),
            Some(Action::Spend {
                index: 0,
                slot: None
            })
        );
    }

    /// macOS dd714ab2: with a Revive the cursor opens on the fainted Pokémon, not on the healthy lead.
    #[test]
    fn the_cursor_opens_on_a_pokemon_the_item_can_be_used_on() {
        let targets = [target(20), target(0), target(0)];
        assert_eq!(Recovery::new(item("revive")).first_choice(&targets), 1);
        assert_eq!(
            Recovery::new(item("potion")).first_choice(&[target(9), target(1)]),
            0
        );
        assert_eq!(Recovery::new(item("revive")).first_choice(&[target(20)]), 0);
    }

    #[test]
    fn an_ether_on_a_full_move_has_no_effect() {
        let mut party = Party::load(&super::super::Assets::preloaded(Vec::new()), Vec::new());
        let mut full = target(20);
        full.pokemon.moves[0].pp = 35;
        let targets = [full];
        let mut r = Recovery::new(item("ether"));
        r.key(Key::Confirm, &mut party, &targets);
        assert_eq!(r.step, Step::Moves(0));
        r.key(Key::Confirm, &mut party, &targets);
        assert!(r.no_effect);
        r.key(Key::Down, &mut party, &targets);
        r.key(Key::Confirm, &mut party, &targets);
        assert_eq!(r.step, Step::Party, "그만두기");
    }
}
