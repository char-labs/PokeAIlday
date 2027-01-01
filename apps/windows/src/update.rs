//! The settings' update check (docs/specs/2026-12-13-windows-settings.md): the release feed's `windows` entry against
//! this build's version. The request itself is the app's (WinHTTP, on a worker, only when the button is pressed).

use serde::Deserialize;

/// The same feed the macOS app reads; its macOS fields are left alone.
pub const FEED: &str = "https://pokeailday.com/releases/latest.json";
/// The most of the feed read; it is a few hundred bytes.
pub const MAX_BYTES: usize = 64 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Found {
    Latest,
    Available {
        version: String,
        notes: String,
        page: String,
    },
    /// The feed has no Windows entry yet.
    NoWindows,
}

#[derive(Deserialize)]
struct Feed {
    windows: Option<Entry>,
}

#[derive(Deserialize)]
struct Entry {
    version: String,
    #[serde(rename = "downloadPage")]
    download_page: Localized,
    #[serde(default)]
    notes: Option<Localized>,
}

#[derive(Deserialize)]
struct Localized {
    ko: String,
    en: String,
}

/// What the feed says against `current`; None when it does not parse or its page is not `https:`.
pub fn read(feed: &[u8], current: &str, korean: bool) -> Option<Found> {
    let feed: Feed = serde_json::from_slice(feed).ok()?;
    let Some(entry) = feed.windows else {
        return Some(Found::NoWindows);
    };
    let pick = |l: &Localized| if korean { l.ko.clone() } else { l.en.clone() };
    if !newer(&entry.version, current)? {
        return Some(Found::Latest);
    }
    let page = pick(&entry.download_page);
    if !page.starts_with("https://") {
        return None;
    }
    Some(Found::Available {
        version: entry.version,
        notes: entry.notes.as_ref().map(pick).unwrap_or_default(),
        page,
    })
}

/// The Lounge TV's news for each Windows version (macOS `AppVersionNotice.newsByVersion`): what changed, told as
/// Pokémon-world news in the radio shows' tone, no numbers and no app words. Add one with each version bump.
const NEWS_BY_VERSION: &[(&str, &[&str])] = &[
    (
        "0.1.0",
        &[
            "관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다!",
            "먼 곳에서 반가운 소식이 왔습니다!\n창문 너머에도 포켓몬이 찾아왔대요!",
            "짜잔! 새 창가에서도 포켓몬이\n트레이너 곁을 지킨다고 하네요!",
            "다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다!",
        ],
    ),
    (
        "1.0.0",
        &[
            "관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다!",
            "오늘의 소식! 창문 너머 이웃 마을과\n통신 케이블이 이어졌대요!",
            "짜잔! 이제 이웃 마을 트레이너와도\n교환하고 승부할 수 있대요!",
            "또 다른 소식! 더 많은 AI 도구와도\n파트너가 함께 자란대요!",
            "짜잔! Cursor와 Gemini CLI, Copilot,\nAntigravity와 OpenCode래요!",
            "다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다!",
        ],
    ),
    (
        "1.0.1",
        &[
            "관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다!",
            "오늘의 소식! 모험을 기리는\n표창장을 받을 수 있대요!",
            "짜잔! 파트너의 늠름한 모습과\n모아 온 배지가 함께 담긴대요!",
            "사천왕에게 이긴 기록도\n빠짐없이 적어 준다니, 멋지죠?",
            "여러분의 표창장에는\n어떤 모험이 담겨 있을까요?",
            "다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다!",
        ],
    ),
    (
        "1.0.2",
        &[
            "관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다!",
            "트레이너 여러분!\n모험은 잘하고 계신가요?",
            "가끔 길을 가다 보면\n작은 돌부리에 걸리기도 하죠?",
            "짜잔! 모험길을 가로막던\n작은 문제를 고쳤답니다!",
            "오늘도 파트너와 함께\n즐거운 모험을 떠나세요!",
            "다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다!",
        ],
    ),
];

/// `AppVersionNotice.news(upTo:)`: the newest news no later than `current`, None before the first.
pub fn news(current: &str) -> Option<&'static [&'static str]> {
    NEWS_BY_VERSION
        .iter()
        .filter(|(v, _)| newer(v, current) == Some(false))
        .max_by(|a, b| match newer(a.0, b.0) {
            Some(true) => std::cmp::Ordering::Greater,
            _ if a.0 == b.0 => std::cmp::Ordering::Equal,
            _ => std::cmp::Ordering::Less,
        })
        .map(|(_, pages)| *pages)
}

/// Whether dotted version `a` is past `b` (`0.10.0` > `0.9.3`); None when either is not numbers.
pub fn newer(a: &str, b: &str) -> Option<bool> {
    let parts = |v: &str| -> Option<Vec<u64>> { v.split('.').map(|p| p.parse().ok()).collect() };
    let (mut a, mut b) = (parts(a)?, parts(b)?);
    let n = a.len().max(b.len());
    a.resize(n, 0);
    b.resize(n, 0);
    Some(a > b)
}

#[cfg(test)]
mod tests {
    use super::*;

    const FEED_WITH_WINDOWS: &str = r#"{
        "version": "0.3.11", "build": 48,
        "downloadPage": {"ko": "https://pokeailday.vercel.app/#download", "en": "https://pokeailday.vercel.app/en/#download"},
        "windows": {
            "version": "0.2.0",
            "downloadPage": {"ko": "https://pokeailday.vercel.app/#windows", "en": "https://pokeailday.vercel.app/en/#windows"},
            "notes": {"ko": "설정이 생겼어요.", "en": "Settings are here."}
        }
    }"#;

    #[test]
    fn a_newer_windows_build_is_offered_in_the_language() {
        let found = read(FEED_WITH_WINDOWS.as_bytes(), "0.1.0", false);
        assert_eq!(
            found,
            Some(Found::Available {
                version: "0.2.0".into(),
                notes: "Settings are here.".into(),
                page: "https://pokeailday.vercel.app/en/#windows".into(),
            })
        );
        assert_eq!(
            read(FEED_WITH_WINDOWS.as_bytes(), "0.2.0", true),
            Some(Found::Latest)
        );
        assert_eq!(
            read(FEED_WITH_WINDOWS.as_bytes(), "0.10.0", true),
            Some(Found::Latest)
        );
    }

    /// The committed feed reads: once it has a `windows` entry, every older build is offered it and it is the latest
    /// for itself. Its notes and page are there in both languages.
    #[test]
    fn the_committed_feed_offers_its_windows_version_to_older_builds() {
        let feed = include_bytes!("../../web/public/releases/latest.json");
        for korean in [true, false] {
            match read(feed, "0.1.0", korean).expect("the feed reads") {
                Found::Available {
                    version,
                    notes,
                    page,
                } => {
                    assert_eq!(read(feed, &version, korean), Some(Found::Latest));
                    assert!(!notes.is_empty() && page.starts_with("https://"));
                }
                found => assert_eq!(found, Found::NoWindows),
            }
        }
    }

    /// From the beta to 1.0.0, then patch, minor and major updates; never back to an older one.
    #[test]
    fn every_kind_of_update_is_offered_once() {
        let offered = |current: &str, latest: &str| {
            let feed = FEED_WITH_WINDOWS.replace("0.2.0", latest);
            matches!(
                read(feed.as_bytes(), current, true),
                Some(Found::Available { .. })
            )
        };
        let versions = [
            "0.1.0", "1.0.0", "1.0.1", "1.0.10", "1.1.0", "1.10.0", "2.0.0",
        ];
        for (i, current) in versions.iter().enumerate() {
            for (j, latest) in versions.iter().enumerate() {
                assert_eq!(offered(current, latest), j > i, "{current} -> {latest}");
            }
        }
    }

    /// A feed without a Windows entry says there is nothing for Windows; a broken one is a failure.
    #[test]
    fn a_macos_feed_alone_has_no_windows_entry() {
        let mac = br#"{"version": "0.4.6", "build": 66}"#;
        assert_eq!(read(mac, "0.1.0", true), Some(Found::NoWindows));
        assert_eq!(read(b"<html>", "0.1.0", true), None);
        let http = FEED_WITH_WINDOWS.replace(
            "https://pokeailday.vercel.app/#windows",
            "http://example.invalid",
        );
        assert_eq!(read(http.as_bytes(), "0.1.0", true), None);
    }

    #[test]
    fn the_tv_shows_this_version_s_news() {
        // A version bump adds its own news (AGENTS.md, as `release-preflight.py` checks for macOS).
        let version = env!("CARGO_PKG_VERSION");
        assert!(
            NEWS_BY_VERSION.iter().any(|n| n.0 == version),
            "{version} has no TV news"
        );
        let pages = news(version).expect("every version has news");
        assert_eq!(pages.len(), 6);
        assert!(news("0.0.9").is_none());
        assert_eq!(
            news("9.9.9"),
            news(NEWS_BY_VERSION.last().map_or("", |n| n.0))
        );
        for page in NEWS_BY_VERSION.iter().flat_map(|n| n.1.iter()) {
            assert!(page.lines().count() <= 2, "{page}");
            assert_ne!(
                crate::l10n::Language::English.s(page),
                *page,
                "{page} has no English"
            );
        }
    }

    #[test]
    fn versions_compare_by_number() {
        assert_eq!(newer("0.10.0", "0.9.3"), Some(true));
        assert_eq!(newer("1.0", "1.0.0"), Some(false));
        assert_eq!(newer("1.0.1", "1.0"), Some(true));
        assert_eq!(newer("1.x", "1.0"), None);
    }
}
