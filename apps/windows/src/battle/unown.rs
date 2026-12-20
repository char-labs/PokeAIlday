//! macOS `TrainerGame+Unown.swift` (Johto stage 6, spec 2026-12-17-johto-generation decision 15): Unown's 28 forms,
//! collected apart from the Pokédex.

use super::fighter::Fighter;
use super::game::Trainer;
use crate::pokemon::Random;

pub const DEX: u32 = 201;
pub const LETTERS: [&str; 26] = [
    "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p", "q", "r", "s",
    "t", "u", "v", "w", "x", "y", "z",
];
/// The asset and save names: the 26 letters, then `!` and `?`.
pub const FORMS: [&str; 28] = [
    "a",
    "b",
    "c",
    "d",
    "e",
    "f",
    "g",
    "h",
    "i",
    "j",
    "k",
    "l",
    "m",
    "n",
    "o",
    "p",
    "q",
    "r",
    "s",
    "t",
    "u",
    "v",
    "w",
    "x",
    "y",
    "z",
    "exclamation",
    "question",
];

/// `appearanceName`'s file key: `201-k` for Unown K, the dex number otherwise (`PokemonAppearance.fileKey`).
pub fn file_key(dex: u32, form: Option<&str>) -> String {
    match form {
        Some(form) if dex == DEX && form != "a" => format!("{dex}-{form}"),
        _ => dex.to_string(),
    }
}

/// `PokemonMenuIcons/menu-<key>.png`.
pub fn icon_file(dex: u32, form: Option<&str>) -> String {
    format!("PokemonMenuIcons/menu-{}.png", file_key(dex, form))
}

/// The `HGSSPokemonEntry` sheet stem: `201-k` for Unown K, the zero-padded dex otherwise.
pub fn entry_key(dex: u32, form: Option<&str>) -> String {
    match form {
        Some(f) if dex == DEX && f != "a" => file_key(dex, form),
        _ => format!("{dex:03}"),
    }
}

impl Trainer {
    /// `localUnownForm`: half the draws come from forms not caught yet; `!` and `?` join once A–Z are all caught.
    /// Its own stream, so a seed's other encounters stay the same.
    pub fn draw_unown_form(&self, seed: u64) -> String {
        let mut random = Random(seed ^ 0x556E_6F77_6E00_00C9);
        let open: &[&str] = if LETTERS
            .iter()
            .all(|l| self.unown_forms.iter().any(|f| f == l))
        {
            &FORMS
        } else {
            &LETTERS
        };
        let missing: Vec<&str> = open
            .iter()
            .copied()
            .filter(|f| !self.unown_forms.iter().any(|c| c == f))
            .collect();
        if !missing.is_empty() && random.next(2) == 0 {
            return missing[random.next(missing.len())].to_owned();
        }
        open[random.next(open.len())].to_owned()
    }

    /// `recordUnownForm`: an Unown without a form (none were made before stage 6) counts as A.
    pub fn record_unown_form(&mut self, pet: &Fighter) {
        if pet.species != "Unown" {
            return;
        }
        let form = pet.unown_form.clone().unwrap_or_else(|| "a".into());
        if !self.unown_forms.contains(&form) {
            self.unown_forms.push(form);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn forms_open_after_the_letters_and_prefer_missing_ones() {
        let mut t = Trainer::new(Vec::new());
        for seed in 0..200 {
            assert!(LETTERS.contains(&t.draw_unown_form(seed).as_str()));
        }
        t.unown_forms = LETTERS.iter().map(|l| l.to_string()).collect();
        let draws: Vec<String> = (0..200).map(|s| t.draw_unown_form(s)).collect();
        assert!(draws.iter().any(|f| f == "exclamation") && draws.iter().any(|f| f == "question"));
        assert_eq!(file_key(201, Some("k")), "201-k");
        assert_eq!(file_key(201, Some("a")), "201");
        assert_eq!(file_key(25, None), "25");
        assert_eq!(
            icon_file(201, Some("question")),
            "PokemonMenuIcons/menu-201-question.png"
        );
        assert_eq!(entry_key(201, Some("k")), "201-k");
        assert_eq!(entry_key(25, Some("k")), "025");
    }
}
