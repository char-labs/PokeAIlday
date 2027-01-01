//! macOS `ReadmePetBlock`: the profile README's pet block. The app only ever adds or removes these lines;
//! everything outside the markers stays byte for byte.

use crate::l10n::Language;

pub const GIF_PATH: &str = "pokeailday-pet.gif";
pub const BRANCH: &str = "pokeailday";

/// Keep the user's layout and all text outside a single managed block.
pub fn migrated(readme: &str, login: &str) -> Option<String> {
    let (before, rest) = readme.split_once(START)?;
    let (block, after) = rest.split_once(END)?;
    if before.contains(END) || rest.contains(START) || after.contains(END) {
        return None;
    }
    let url =
        format!("https://raw.githubusercontent.com/{login}/{login}/refs/heads/{BRANCH}/{GIF_PATH}");
    let updated = block
        .replace(&format!("src=\"./{GIF_PATH}\""), &format!("src=\"{url}\""))
        .replace(&format!("src='./{GIF_PATH}'"), &format!("src='{url}'"))
        .replace(&format!("](./{GIF_PATH})"), &format!("]({url})"));
    (updated != block).then(|| format!("{before}{START}{updated}{END}{after}"))
}

const START: &str = "<!-- pokeailday-pet:start -->";
const END: &str = "<!-- pokeailday-pet:end -->";
/// Shared with the macOS app, so a Mac and a PC see each other's ownership.
const OWNER: &str = "<!-- pokeailday-pet:mac ";
const OWNER_END: &str = " -->";

fn owner_line(owner: &str) -> String {
    format!("{OWNER}{owner}{OWNER_END}")
}

/// A GIF's width: the little-endian 16 bits after its 6-byte signature.
fn width(gif: &[u8]) -> u16 {
    match gif {
        [_, _, _, _, _, _, low, high, ..] => u16::from_le_bytes([*low, *high]),
        _ => 640,
    }
}

/// The linked image alone, for pasting by hand after "GIF로 저장".
pub fn image(language: Language, gif: &[u8]) -> String {
    let alt = language.s("PokeAIlday에서 키우는 내 대표 펫");
    format!(
        "<div align=\"center\">\n<a href=\"https://pokeailday.com/#github-pet\">\n  <img src=\"./{GIF_PATH}\" \
         alt=\"{alt}\" width=\"{}\" />\n</a>\n</div>",
        width(gif)
    )
}

fn block(language: Language, owner: &str, gif: &[u8]) -> String {
    format!(
        "{START}\n{}\n{}\n{END}",
        owner_line(owner),
        image(language, gif)
    )
}

/// The owner line's place inside the block.
fn owner_range(readme: &str) -> Option<std::ops::Range<usize>> {
    let from = readme.find(START)? + START.len();
    let to = readme[from..].find(END).map_or(readme.len(), |i| from + i);
    let start = from + readme[from..to].find(OWNER)?;
    let id = start + OWNER.len();
    let length = readme[id..to].find(OWNER_END)?;
    let name = &readme[id..id + length];
    (!name.is_empty() && !name.contains(' ')).then_some(start..id + length + OWNER_END.len())
}

/// The README with the block at the top, owned by `owner`. A block it already has stays where the user moved it and
/// only its owner line changes; None when nothing needs to change.
pub fn inserting(
    readme: Option<&str>,
    language: Language,
    owner: &str,
    gif: &[u8],
) -> Option<String> {
    let Some(readme) = readme else {
        return Some(block(language, owner, gif) + "\n");
    };
    let Some(from) = readme.find(START) else {
        return Some(block(language, owner, gif) + "\n\n" + readme);
    };
    let line = owner_line(owner);
    if let Some(range) = owner_range(readme) {
        return (readme[range.clone()] != line)
            .then(|| format!("{}{line}{}", &readme[..range.start], &readme[range.end..]));
    }
    let (before, after) = readme.split_at(from + START.len());
    let newline = if after.starts_with("\r\n") {
        "\r\n"
    } else {
        "\n"
    };
    Some(format!("{before}{newline}{line}{after}"))
}

/// Whether the block names another device. A block without an owner line belongs to anyone.
pub fn is_owned_by_another(readme: &str, owner: &str) -> bool {
    owner_range(readme).is_some_and(|range| readme[range] != owner_line(owner))
}

/// The README without the block and the blank line after it; None when there is no block.
pub fn removing(readme: &str) -> Option<String> {
    let from = readme.find(START)?;
    let inside = from + START.len();
    let end = inside + readme[inside..].find(END)? + END.len();
    let mut rest = &readme[end..];
    for _ in 0..2 {
        rest = rest.strip_prefix('\n').unwrap_or(rest);
    }
    Some(format!("{}{rest}", &readme[..from]))
}

#[cfg(test)]
mod tests {
    use super::*;

    const KO: Language = Language::Korean;
    /// A GIF header 640 px wide.
    const GIF: &[u8] = b"GIF89a\x80\x02\x8e\x00";

    fn korean() -> String {
        block(KO, "m1", GIF)
    }

    /// The same text as macOS `ReadmePetBlockTests`: both apps read each other's block.
    #[test]
    fn the_block_links_the_gif_to_the_guide() {
        assert_eq!(
            korean(),
            r##"<!-- pokeailday-pet:start -->
<!-- pokeailday-pet:mac m1 -->
<div align="center">
<a href="https://pokeailday.com/#github-pet">
  <img src="./pokeailday-pet.gif" alt="PokeAIlday에서 키우는 내 대표 펫" width="640" />
</a>
</div>
<!-- pokeailday-pet:end -->"##
        );
        let english = block(Language::English, "m1", b"GIF89a\x40\x01\x47\x00");
        assert!(english.contains(r#"alt="My PokeAIlday pet" width="320""#));
    }

    #[test]
    fn the_block_goes_on_top_and_stays_where_it_is() {
        let ko = korean();
        assert_eq!(
            inserting(Some("# Hi\n\ntext"), KO, "m1", GIF),
            Some(format!("{ko}\n\n# Hi\n\ntext"))
        );
        assert_eq!(inserting(None, KO, "m1", GIF), Some(format!("{ko}\n")));
        let moved = format!("# Hi\n\n{ko}\n\nmore").replace("640", "450");
        assert_eq!(inserting(Some(&moved), KO, "m1", GIF), None);
        assert_eq!(
            inserting(Some(&moved), KO, "m2", GIF),
            Some(moved.replace("mac m1", "mac m2"))
        );
        assert!(is_owned_by_another(&moved, "m2") && !is_owned_by_another(&moved, "m1"));
    }

    #[test]
    fn an_earlier_block_gets_an_owner_line() {
        for newline in ["\n", "\r\n"] {
            let old = format!("a{newline}{START}{newline}mine{newline}{END}");
            assert!(!is_owned_by_another(&old, "m1"));
            assert_eq!(
                inserting(Some(&old), KO, "m1", GIF),
                Some(old.replace(
                    "start -->",
                    &format!("start -->{newline}<!-- pokeailday-pet:mac m1 -->")
                ))
            );
        }
    }

    #[test]
    fn removing_takes_only_the_block_and_its_blank_line() {
        let ko = korean();
        assert_eq!(
            removing(&format!("# Hi\n\n{ko}\n\nmore\n")).as_deref(),
            Some("# Hi\n\nmore\n")
        );
        assert_eq!(removing("# Hi\n"), None);
        let original = "a\r\nb";
        let inserted = inserting(Some(original), KO, "m1", GIF).unwrap();
        assert_eq!(removing(&inserted).as_deref(), Some(original));
    }
}
