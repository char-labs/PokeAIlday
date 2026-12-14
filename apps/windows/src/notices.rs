//! macOS `GameNotificationCoordinator` for the tray (docs/specs/2026-12-13-windows-settings.md): what deserves a
//! notice in the save, and a ledger so each happening is announced once while the app runs. Gym rematches are
//! announced from a timer, not the save (`rematch`).

use crate::battle::data::Data;
use crate::l10n::Language;
use crate::save::GameSave;
use std::collections::VecDeque;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Notice {
    pub key: String,
    pub title: String,
    pub body: String,
}

/// `scheduleRematches`' weekly notice, shown when the leader's slot opens.
pub fn rematch(badge: crate::battle::gym::GymBadge, language: Language) -> Notice {
    use crate::battle::gym::rematch;
    let hours = rematch::hours(badge);
    let time = language.t(
        "오늘 {start}~{end} · {city} 체육관",
        &[
            ("start", &format!("{}:00", hours.start)),
            ("end", &format!("{}:59", hours.end - 1)),
            ("city", &badge.city(language)),
        ],
    );
    Notice {
        key: format!("rematch-{}", badge.raw()),
        title: language.t(
            "{leader} 관장의 재대결 신청!",
            &[("leader", &badge.leader_name(language))],
        ),
        body: format!("{time}\n{}", rematch::invitation(badge, language)),
    }
}

/// The pending happenings `Ledger::observe` watches, read cheaply from the save: the wild encounter, then each
/// member's evolution and next move.
pub fn keys(save: &GameSave) -> Vec<String> {
    let mut out: Vec<String> = save
        .encounter
        .pending
        .iter()
        .map(|w| format!("encounter-{}", w.id))
        .collect();
    for member in &save.party {
        if let Some(target) = &member.pending_evolution {
            out.push(format!("evolution-{}-{target}", member.id));
        }
        if let Some(move_id) = member.pending_moves.first() {
            out.push(format!("learning-{}-{move_id}", member.id));
        }
    }
    out
}

/// The macOS lines for one of `keys`; None once it is no longer pending.
pub fn notice(save: &GameSave, data: &Data, key: &str, language: Language) -> Option<Notice> {
    let make = |title: String, body: String| {
        Some(Notice {
            key: key.to_owned(),
            title,
            body,
        })
    };
    if key.starts_with("encounter-") {
        // A gauge trainer is announced as a challenge (spec 2026-12-04-local-trainer-battles item 21).
        if let Some(class) = save
            .encounter
            .pending_trainer
            .as_ref()
            .and_then(|t| t.class())
        {
            return make(
                language.s("트레이너와 눈이 마주쳤어요!"),
                language.t(
                    "{name|이/가} 승부를 걸어왔어요! 배틀에서 맞서 볼까요?",
                    &[("name", &class.name(language))],
                ),
            );
        }
        return make(
            language.s("풀숲에서 바스락…!"),
            language.s("야생 포켓몬이 나타났어요! 누가 찾아왔는지 확인해 볼까요?"),
        );
    }
    let rest = key
        .strip_prefix("evolution-")
        .or_else(|| key.strip_prefix("learning-"))?;
    let member = save
        .party
        .iter()
        .find(|m| rest.starts_with(&format!("{}-", m.id)))?;
    let fighter = crate::adventure::trainer(save, data)
        .party
        .into_iter()
        .find(|f| f.id == member.id)?;
    let name = fighter.name(data, language);
    if key.starts_with("evolution-") {
        return make(
            language.s("어라? 몸이 반짝이고 있어요!"),
            language.t(
                "{name|이/가} 진화를 하고 싶어요! 새로운 모습이 궁금하지 않나요?",
                &[("name", &name)],
            ),
        );
    }
    let move_id = i64::from(*member.pending_moves.first()?);
    make(
        language.s("새로운 기술이 떠올랐어요!"),
        language.t(
            "{pokemon|은/는} 새로 {move|을/를} 배우고 싶다!",
            &[
                ("pokemon", &name),
                ("move", &data.move_name(Some(move_id), "", language)),
            ],
        ),
    )
}

/// `token-level-…`: the pet ate tokens and grew.
pub fn level_up(member_id: &str, name: &str, level: u32, language: Language) -> Notice {
    Notice {
        key: format!("token-level-{member_id}-{level}"),
        title: language.s("펫이 토큰을 먹고 레벨업했어요!"),
        body: language.t(
            "{name|은/는} 레벨 {level|이/가} 되었다!",
            &[("name", name), ("level", &level.to_string())],
        ),
    }
}

/// `Ledger`: what was already announced, the last 500.
#[derive(Default)]
pub struct Ledger {
    initialized: bool,
    seen: VecDeque<String>,
}

impl Ledger {
    /// The pending keys not announced yet. The first look only learns what was already pending at launch.
    pub fn observe(&mut self, keys: Vec<String>) -> Vec<String> {
        if !self.initialized {
            self.initialized = true;
            for key in keys {
                self.remember(key);
            }
            return Vec::new();
        }
        keys.into_iter().filter(|k| self.once(k)).collect()
    }

    /// Whether the happening is new; it counts as announced from now on.
    pub fn once(&mut self, key: &str) -> bool {
        if self.seen.iter().any(|k| k == key) {
            return false;
        }
        self.remember(key.to_owned());
        true
    }

    fn remember(&mut self, key: String) {
        if self.seen.len() >= 500 {
            self.seen.pop_front();
        }
        self.seen.push_back(key);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn keys_of(k: &[&str]) -> Vec<String> {
        k.iter().map(|s| s.to_string()).collect()
    }

    /// Launch learns what is pending; later each new happening is announced once, and one that comes back with
    /// the same key stays quiet (`ledger.seen`).
    /// `GameNotificationCoordinator.scheduleRematches`' text.
    #[test]
    fn the_rematch_notice_names_the_slot_and_the_gym() {
        let n = rematch(crate::battle::gym::GymBadge::Boulder, Language::Korean);
        assert_eq!(n.title, "웅 관장의 재대결 신청!");
        assert_eq!(
            n.body,
            "오늘 18:00~23:59 · 회색시티 체육관\n내 바위 포켓몬들이 얼마나 단단해졌는지 보러 와!"
        );
    }

    #[test]
    fn each_happening_is_announced_once() {
        let mut ledger = Ledger::default();
        assert!(ledger.observe(keys_of(&["encounter-a"])).is_empty());
        assert!(ledger.observe(keys_of(&["encounter-a"])).is_empty());
        assert_eq!(
            ledger.observe(keys_of(&["encounter-a", "evolution-x"])),
            keys_of(&["evolution-x"])
        );
        assert!(ledger.observe(vec![]).is_empty());
        assert!(ledger.observe(keys_of(&["evolution-x"])).is_empty());
        assert!(ledger.once("token-level-x-6"));
        assert!(!ledger.once("token-level-x-6"));
    }

    #[test]
    fn the_ledger_keeps_the_last_500() {
        let mut ledger = Ledger::default();
        for i in 0..600 {
            ledger.once(&format!("k{i}"));
        }
        assert_eq!(ledger.seen.len(), 500);
        assert!(ledger.once("k0"));
        assert!(!ledger.once("k599"));
    }

    /// The macOS lines, filled from a save whose lead wants to evolve and learn.
    #[test]
    fn the_notices_read_the_save() {
        let data = Data::load();
        let mut lead = crate::pokemon::PartyPokemon::new(
            &data.catalog,
            "Charmander",
            16,
            "00000000-0000-0000-0000-0000000000FF".into(),
            8,
        )
        .expect("lead");
        lead.pending_evolution = Some("Charmeleon".into());
        lead.pending_moves = vec![52];
        let mut pet = crate::growth::Pet::starter("Charmander");
        pet.level = 16;
        let save = GameSave {
            pet: Some(pet),
            party: vec![lead],
            ..GameSave::default()
        };
        let notices: Vec<Notice> = keys(&save)
            .iter()
            .filter_map(|k| notice(&save, &data, k, Language::Korean))
            .collect();
        assert_eq!(notices.len(), 2);
        assert_eq!(notices[0].title, "어라? 몸이 반짝이고 있어요!");
        assert!(
            notices[0].body.contains("진화를 하고 싶어요"),
            "{}",
            notices[0].body
        );
        assert!(
            notices[1].body.ends_with("배우고 싶다!"),
            "{}",
            notices[1].body
        );
        let level = level_up("x", "파이리", 6, Language::Korean);
        assert_eq!(level.body, "파이리는 레벨 6이 되었다!");
    }
}
