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
    leader_notice(
        badge.raw(),
        &badge.leader_name(language),
        &badge.city(language),
        rematch::hours(badge),
        &rematch::invitation(badge, language),
        language,
    )
}

/// The same notice for a Johto leader (`JohtoGym.schedule`, `invitation`).
pub fn johto_rematch(badge: crate::battle::johto::JohtoGymBadge, language: Language) -> Notice {
    leader_notice(
        badge.raw(),
        &badge.leader_name(language),
        &badge.city(language),
        badge.hours(),
        &badge.invitation(language),
        language,
    )
}

fn leader_notice(
    id: &str,
    leader: &str,
    city: &str,
    hours: std::ops::Range<u32>,
    invitation: &str,
    language: Language,
) -> Notice {
    let time = language.t(
        "오늘 {start}~{end} · {city} 체육관",
        &[
            ("start", &format!("{}:00", hours.start)),
            ("end", &format!("{}:59", hours.end - 1)),
            ("city", city),
        ],
    );
    Notice {
        key: format!("rematch-{id}"),
        title: language.t("{leader} 관장의 재대결 신청!", &[("leader", leader)]),
        body: format!("{time}\n{invitation}"),
    }
}

/// `firstActivityNotices`: the one-time guide after the starter, by toast id and seconds from then.
pub const FIRST_ACTIVITY: [(&str, i64); 2] = [("30m", 30 * 60), ("1d", 24 * 3_600)];

/// Its title and body, naming the starter (spec 2026-12-21-first-activity-guide-and-quit-analytics).
pub fn first_activity(name: &str, language: Language) -> (String, String) {
    (
        language.s("아직 AI 코딩 도구 작업이 보이지 않아요"),
        language.t(
            "Claude Code, Codex, Cursor 같은 AI 코딩 도구로 작업하면 {name|이/가} 경험치를 얻어요. Claude·ChatGPT 앱을 써도 자라요.",
            &[("name", name)],
        ),
    )
}

/// The URL scheme a clicked toast starts the app with: `pokeailday-pet:<30m|1d|badge id>`.
pub const SCHEME: &str = "pokeailday-pet";

/// What a clicked toast opens.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Click {
    /// `openFirstActivityNotice`: which of `FIRST_ACTIVITY`.
    Guide(&'static str),
    /// `.gymRematch`: the badge case on this leader.
    Rematch(&'static str),
}

impl Click {
    /// Every target, in the order the number sent to a running app counts them.
    fn all() -> impl Iterator<Item = Click> {
        use crate::battle::{gym::GymBadge, johto::JohtoGymBadge};
        let kanto = GymBadge::ALL.into_iter().map(|b| Click::Rematch(b.raw()));
        let johto = JohtoGymBadge::ALL
            .into_iter()
            .map(|b| Click::Rematch(b.raw()));
        let guides = FIRST_ACTIVITY.into_iter().map(|(id, _)| Click::Guide(id));
        guides.chain(kanto).chain(johto)
    }

    fn id(self) -> &'static str {
        match self {
            Click::Guide(id) | Click::Rematch(id) => id,
        }
    }

    pub fn number(self) -> usize {
        Click::all().position(|c| c == self).unwrap_or(0)
    }

    pub fn from_number(number: usize) -> Option<Click> {
        Click::all().nth(number)
    }

    pub fn url(self) -> String {
        format!("{SCHEME}:{}", self.id())
    }

    /// Any program or page can call the scheme, so only the known targets count.
    pub fn from_url(url: &str) -> Option<Click> {
        let id = url.strip_prefix(SCHEME)?.strip_prefix(':')?;
        Click::all().find(|c| c.id() == id.trim_matches('/'))
    }
}

/// One leader's weekly rematch notice: the gym id, its local weekday (1 = Sunday) and opening hour, and the text.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Rematch {
    pub id: &'static str,
    pub weekday: u32,
    pub hour: u32,
    pub notice: Notice,
}

/// `scheduleRematches(unlocked:johtoUnlocked:)`: the Kanto leaders after the eighth Kanto badge, the Johto leaders
/// after the eighth Johto badge.
pub fn rematches(kanto: bool, johto: bool, language: Language) -> Vec<Rematch> {
    use crate::battle::{gym::GymBadge, gym::rematch as kanto_rematch, johto::JohtoGymBadge};
    let mut out = Vec::new();
    if kanto {
        out.extend(GymBadge::ALL.into_iter().map(|b| Rematch {
            id: b.raw(),
            weekday: kanto_rematch::schedule(b).0,
            hour: kanto_rematch::hours(b).start,
            notice: rematch(b, language),
        }));
    }
    if johto {
        out.extend(JohtoGymBadge::ALL.into_iter().map(|b| Rematch {
            id: b.raw(),
            weekday: b.schedule().0,
            hour: b.hours().start,
            notice: johto_rematch(b, language),
        }));
    }
    out
}

/// The days ahead of each slot start strictly after local `today` (1 = Sunday) and `second` of the day, for
/// `weeks` weeks. macOS repeats one notification a week; Windows' scheduled toasts do not repeat.
pub fn starts(weekday: u32, hour: u32, today: u32, second: u32, weeks: u32) -> Vec<u32> {
    let mut days = (weekday + 7 - today.clamp(1, 7)) % 7;
    if days == 0 && second >= hour * 3_600 {
        days = 7;
    }
    (0..weeks).map(|week| days + week * 7).collect()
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
    if let Some(egg) = save
        .encounter
        .egg
        .as_ref()
        .filter(|e| e.is_ready_to_hatch())
    {
        out.push(format!("hatch-{}", egg.id));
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
    if let Some(id) = key.strip_prefix("hatch-") {
        save.encounter
            .egg
            .as_ref()
            .filter(|e| e.id == id && e.is_ready_to_hatch())?;
        return make(
            language.s("어라? 알이 움직이고 있어요!"),
            language.s("곧 알이 태어날 것 같아요. 패널을 열어 지켜봐 주세요."),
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
    fn a_clicked_toast_only_opens_known_targets() {
        let all: Vec<Click> = Click::all().collect();
        assert_eq!(all.len(), 18);
        for click in all {
            assert_eq!(Click::from_url(&click.url()), Some(click));
            assert_eq!(Click::from_number(click.number()), Some(click));
        }
        assert_eq!(
            Click::from_url("pokeailday-pet://1d/"),
            Some(Click::Guide("1d"))
        );
        assert_eq!(Click::from_url("pokeailday-pet:--quit"), None);
        assert_eq!(Click::from_url("https:boulder"), None);
        assert_eq!(Click::from_number(18), None);
    }

    #[test]
    fn the_rematch_notice_names_the_slot_and_the_gym() {
        let n = rematch(crate::battle::gym::GymBadge::Boulder, Language::Korean);
        assert_eq!(n.title, "웅 관장의 재대결 신청!");
        assert_eq!(
            n.body,
            "오늘 18:00~23:59 · 회색시티 체육관\n내 바위 포켓몬들이 얼마나 단단해졌는지 보러 와!"
        );
    }

    /// Johto leaders join after the eighth Johto badge, each on its own weekday and slot.
    #[test]
    fn johto_rematch_notices_follow_their_schedule() {
        use crate::battle::johto::JohtoGymBadge;
        assert_eq!(rematches(true, false, Language::Korean).len(), 8);
        let all = rematches(true, true, Language::Korean);
        assert_eq!(all.len(), 16);
        let chuck = all
            .iter()
            .find(|r| r.id == "storm")
            .map(|r| (r.weekday, r.hour));
        assert_eq!(chuck, Some((4, 18)), "Chuck: Wednesday evening");
        let n = johto_rematch(JohtoGymBadge::Zephyr, Language::Korean);
        assert_eq!(n.title, "비상 관장의 재대결 신청!");
        assert!(n.body.starts_with("오늘 18:00~23:59 · 도라지시티 체육관\n"));
        // Wednesday 19:00: Chuck's slot has started, so the next is a week on; Saturday's is three days away.
        assert_eq!(starts(4, 18, 4, 19 * 3_600, 2), vec![7, 14]);
        assert_eq!(starts(7, 18, 4, 19 * 3_600, 1), vec![3]);
        assert_eq!(starts(4, 18, 4, 17 * 3_600, 1), vec![0]);
        let english = johto_rematch(JohtoGymBadge::Rising, Language::English);
        assert!(
            !english.title.chars().any(|c| ('가'..='힣').contains(&c)),
            "{}",
            english.title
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

    /// `hatch-<egg id>` once the egg is ready, with the macOS lines; nothing while it still grows.
    #[test]
    fn a_ready_egg_is_announced_once() {
        let mut save = GameSave::default();
        let egg = crate::battle::egg::Egg {
            id: "E1".into(),
            dex_number: 172,
            remaining_tokens: 5,
            received_at: 0,
        };
        save.encounter.egg = Some(egg);
        assert!(keys(&save).is_empty());
        if let Some(e) = save.encounter.egg.as_mut() {
            e.remaining_tokens = 0;
        }
        assert_eq!(keys(&save), ["hatch-E1"]);
        let notice = notice(&save, &Data::load(), "hatch-E1", Language::Korean);
        assert_eq!(
            notice.map(|n| (n.title, n.body)),
            Some((
                "어라? 알이 움직이고 있어요!".to_owned(),
                "곧 알이 태어날 것 같아요. 패널을 열어 지켜봐 주세요.".to_owned()
            ))
        );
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
