//! macOS `L10n` and `LearningText.attach`: keys are the Korean originals, English comes from the same
//! `localization-en.json` the macOS app ships, `{name}` fills values and `{name|이/가}` picks the Korean particle.

use std::collections::HashMap;
use std::sync::OnceLock;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Language {
    Korean,
    English,
}

fn english() -> &'static HashMap<String, String> {
    static CATALOG: OnceLock<HashMap<String, String>> = OnceLock::new();
    CATALOG.get_or_init(|| {
        serde_json::from_str(include_str!(
            "../../macos/Projects/Domains/Pet/Domain/Resources/localization-en.json"
        ))
        .unwrap_or_default()
    })
}

/// Lines only the Windows app has (its settings, notifications and update check), with their English.
const WINDOWS_ENGLISH: &[(&str, &str)] = &[
    ("진화 취소  Ctrl+C", "Stop Evolution  Ctrl+C"),
    (
        "먼 곳에서 반가운 소식이 왔습니다!\n창문 너머에도 포켓몬이 찾아왔대요!",
        "Good news from far away!\nPokémon have come through the window too!",
    ),
    (
        "짜잔! 새 창가에서도 포켓몬이\n트레이너 곁을 지킨다고 하네요!",
        "Ta-da! Even by a new window, Pokémon\nstay right by their Trainers' side!",
    ),
    ("이 PC의 모험", "Adventure on this PC"),
    (
        "모험은 이 PC에 자동으로 저장됩니다.",
        "Your adventure is saved on this PC automatically.",
    ),
    ("알림", "Notifications"),
    ("알림이 꺼져 있습니다", "Notifications are off"),
    (
        "지금은 Windows가 알림을 잠시 보이지 않아요",
        "Windows is holding notifications back for now",
    ),
    ("받으러 가기", "Get it"),
    ("업데이트를 확인하고 있어요…", "Checking for updates…"),
    ("최신 버전이에요", "You have the latest version"),
    (
        "아직 Windows 업데이트 정보가 없어요",
        "No Windows update information yet",
    ),
    (
        "업데이트 정보를 가져오지 못했어요. 잠시 뒤 다시 확인해 주세요.",
        "Couldn't get update information. Please check again in a moment.",
    ),
    (
        "새 버전 {version}이 있어요",
        "Version {version} is available",
    ),
    // Nearby battle lines that name a Mac on macOS: the other trainer may be on Windows here.
    (
        "대전하려면 두 기기 모두 같은 버전으로 업데이트해 주세요.",
        "To battle, update both devices to the same version.",
    ),
    (
        "두 기기의 대전 결과가 달라 이번 대전은 기록하지 않았어요.",
        "The two devices got different results, so this battle wasn't recorded.",
    ),
    (
        "{name}의 기기에서 대전을 이어 갈 수 없어 이번 대전은 기록하지 않았어요.",
        "{name}'s device couldn't continue the battle, so it wasn't recorded.",
    ),
    (
        "{name}에게 {given|을/를} 보내고\n{received|을/를} 받았어요!",
        "You sent {given} to {name}\nand received {received}!",
    ),
    (
        "교환할 상대를 골라 주세요. (외 {count}명)",
        "Choose a Trainer to trade with. ({count} more)",
    ),
    (
        "대전할 트레이너를 골라 주세요. (외 {count}명)",
        "Choose a Trainer to battle. ({count} more)",
    ),
];

impl Language {
    /// `L10n.t(source, values)`.
    pub fn t(self, source: &str, values: &[(&str, &str)]) -> String {
        match self {
            Language::Korean => render(source, true, values),
            Language::English => {
                let windows = WINDOWS_ENGLISH
                    .iter()
                    .find(|(ko, _)| *ko == source)
                    .map(|(_, en)| *en);
                match windows.or_else(|| english().get(source).map(String::as_str)) {
                    Some(template) => render(template, false, values),
                    None => render(source, true, values),
                }
            }
        }
    }

    /// `L10n.t(source, context:)`: other languages look up `"<source>#<context>"`.
    pub fn c(self, source: &str, context: &str) -> String {
        match (self, english().get(&format!("{source}#{context}"))) {
            (Language::English, Some(template)) => render(template, false, &[]),
            _ => self.s(source),
        }
    }

    /// `L10n.t(source)` without values.
    pub fn s(self, source: &str) -> String {
        self.t(source, &[])
    }
}

fn render(template: &str, korean: bool, values: &[(&str, &str)]) -> String {
    let mut out = String::with_capacity(template.len());
    let mut rest = template;
    while let Some(open) = rest.find('{') {
        let Some(close) = rest[open..].find('}').map(|c| open + c) else {
            break;
        };
        out.push_str(&rest[..open]);
        let body = &rest[open + 1..close];
        let (name, particle) = match body.split_once('|') {
            Some((n, p)) => (n, Some(p)),
            None => (body, None),
        };
        let valid = !name.is_empty() && name.chars().all(char::is_alphanumeric);
        match values
            .iter()
            .find(|(key, _)| *key == name)
            .filter(|_| valid)
        {
            Some((_, value)) if korean => out.push_str(&attach(particle, value)),
            Some((_, value)) => out.push_str(value),
            None => out.push_str(&rest[open..=close]),
        }
        rest = &rest[close + 1..];
    }
    out.push_str(rest);
    if !korean && template.starts_with('{') {
        let mut chars = out.chars();
        if let Some(first) = chars.next().filter(|c| c.is_lowercase()) {
            return first.to_uppercase().chain(chars).collect();
        }
    }
    out
}

/// `LearningText.attach`: the particle form that fits the name's last syllable.
pub fn attach(particle: Option<&str>, name: &str) -> String {
    let Some(particle) = particle else {
        return name.to_owned();
    };
    let Some((consonant, vowel)) = particle.split_once('/') else {
        return format!("{name}{particle}");
    };
    if name.is_empty() {
        return String::new();
    }
    let last = final_consonant(name);
    let rieul_uses_vowel = consonant == "으로";
    let form = if last == 0 || (rieul_uses_vowel && last == 8) {
        vowel
    } else {
        consonant
    };
    format!("{name}{form}")
}

fn final_consonant(name: &str) -> u32 {
    let Some(last) = name.chars().rev().find(|c| c.is_alphanumeric()) else {
        return 0;
    };
    let value = last as u32;
    match value {
        0xAC00..=0xD7A3 => (value - 0xAC00) % 28,
        48..=57 => [21, 8, 0, 16, 0, 0, 1, 8, 8, 0][(value - 48) as usize],
        _ => match last.to_ascii_lowercase() {
            'l' | 'r' => 8,
            'm' => 16,
            'n' => 4,
            _ => 0,
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fills_values_and_particles_like_macos() {
        let ko = Language::Korean;
        assert_eq!(
            ko.t("너의 이름은 {name|이구나/구나}?", &[("name", "골드")]),
            "너의 이름은 골드구나?"
        );
        assert_eq!(
            ko.t("너의 이름은 {name|이구나/구나}?", &[("name", "민준")]),
            "너의 이름은 민준이구나?"
        );
        assert_eq!(attach(Some("으로/로"), "길"), "길로");
        assert_eq!(attach(Some("이/가"), "HP"), "HP가");
        let en = Language::English;
        assert_eq!(
            en.t("너의 이름은 {name|이구나/구나}?", &[("name", "Gold")]),
            "Your name is Gold?"
        );
        assert_eq!(en.s("예"), "YES");
        assert_eq!(en.s("없는 문구"), "없는 문구");
    }
}
