//! Local save: `%APPDATA%\PokeAIlday\local-v1\game.json`, sealed with DPAPI for the current Windows user.
//! Writes go to a temporary file first; the previous good save is kept as `game.backup.json`.

use crate::growth::Pet;
use crate::pokemon::PartyPokemon;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

pub const VERSION: u32 = 1;

/// The Trainer Card (macOS `TrainerProfile`): a name of up to 7 characters, the picture, and an ID drawn
/// once (a UUID string) that renaming keeps.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Trainer {
    pub name: String,
    /// `male` or `female`, as the macOS save.
    pub appearance: String,
    pub id: String,
}

/// The pet's right-click toggles and size (macOS `PetDisplayPreferences`, kept there in UserDefaults).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Display {
    /// "펫 고정": the pet does not walk.
    pub pinned: bool,
    pub mini: bool,
    pub shows_name: bool,
    pub shows_experience: bool,
    /// The pet scale in quarters: macOS `petScale` 0.5...3 in 0.25 steps, 0.75 by default.
    pub scale_quarters: u8,
    /// `lounge-intro-seen-v3`: the Lounge's first-visit note has shown on this PC.
    pub lounge_intro_seen: bool,
    /// Settings (docs/specs/2026-12-13-windows-settings.md): the tray's notifications, on unless turned off.
    pub notifications_off: bool,
    /// `LanguagePreference`: the system's, or a fixed language.
    pub language: LanguageChoice,
    /// `LoungeSetting` off: the menu opens the shop, PC and communication itself.
    pub lounge_off: bool,
    /// `pet-page-seen`: the main menu's 펫 page was opened, so its 새로 badge is gone.
    pub pet_page_seen: bool,
    /// `NearbyPreferences.visible` off: the card is not advertised and no request is taken.
    pub nearby_hidden: bool,
    /// `NearbyPreferences.trades` off: trade requests are refused as unavailable.
    pub trade_requests_off: bool,
    /// `NearbyPreferences.battles` off: battle requests are refused as unavailable.
    pub battle_requests_off: bool,
    /// `first-activity-notices-pending`: the two first-activity toasts wait for the first activity growth.
    pub first_activity_pending: bool,
    /// `game-panel-zoom` in thousandths: the game panel keeps the size the user gave it.
    pub panel_zoom: u16,
    /// `game-panel-zoom-dragged`: sized by dragging an edge, so it is kept as dragged.
    pub panel_dragged: bool,
}

/// `LanguagePreference`: follow Windows, or a fixed language.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LanguageChoice {
    #[default]
    System,
    Korean,
    English,
}

impl LanguageChoice {
    /// The language in use; `system_korean` is whether Windows' UI language is Korean.
    pub fn korean(self, system_korean: bool) -> bool {
        match self {
            LanguageChoice::System => system_korean,
            LanguageChoice::Korean => true,
            LanguageChoice::English => false,
        }
    }
}

impl Display {
    /// `preferences.visible && preferences.trades`: an incoming trade request may be asked of the player.
    pub fn takes_trade_requests(&self) -> bool {
        !self.nearby_hidden && !self.trade_requests_off
    }

    /// `preferences.visible && preferences.battles`.
    pub fn takes_battle_requests(&self) -> bool {
        !self.nearby_hidden && !self.battle_requests_off
    }

    pub const SCALE_QUARTERS: std::ops::RangeInclusive<u8> = 2..=12;

    pub fn scale(&self) -> f64 {
        f64::from(self.scale_quarters.clamp(2, 12)) / 4.0
    }

    /// macOS `stepPetScale`: one 25% step inside the range; every step draws its own size
    /// (`pet_layout::sprite_pixels`).
    pub fn step_scale(&mut self, steps: i8) {
        if self.can_step(steps) {
            self.scale_quarters = self
                .scale_quarters
                .clamp(2, 12)
                .saturating_add_signed(steps);
        }
    }

    /// Whether "크게"/"작게" stays inside the range, for greying the menu item.
    pub fn can_step(&self, steps: i8) -> bool {
        self.scale_quarters
            .clamp(2, 12)
            .checked_add_signed(steps)
            .is_some_and(|next| Self::SCALE_QUARTERS.contains(&next))
    }
}

impl Default for Display {
    fn default() -> Self {
        Display {
            pinned: true,
            mini: false,
            shows_name: true,
            shows_experience: true,
            scale_quarters: 3,
            lounge_intro_seen: false,
            notifications_off: false,
            language: LanguageChoice::System,
            lounge_off: false,
            pet_page_seen: false,
            nearby_hidden: false,
            trade_requests_off: false,
            battle_requests_off: false,
            first_activity_pending: false,
            panel_zoom: 1000,
            panel_dragged: false,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct GameSave {
    pub version: u32,
    pub pet: Option<Pet>,
    /// Saves from before the Trainer Card have none.
    #[serde(default)]
    pub trainer: Option<Trainer>,
    #[serde(default)]
    pub display: Display,
    /// The party; the first member is `pet`. Saves from before the party get it at launch.
    #[serde(default)]
    pub party: Vec<crate::pokemon::PartyPokemon>,
    /// `TrainerGame.money`, 5,000 at the start as on macOS.
    #[serde(default = "starting_money")]
    pub money: u32,
    /// `TrainerGame.battlePoints`, at most 9,999.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub battle_points: u32,
    /// When the starter was chosen, in Unix seconds (`adventureStartedAt`); saves from before have none.
    #[serde(default)]
    pub adventure_started_at: Option<i64>,
    /// The bag (`TrainerGame.inventory`); saves from before it start with the macOS starting items.
    #[serde(default)]
    pub inventory: crate::items::Inventory,
    /// The wild side of `TrainerGame` (W4): the encounter gauge, the waiting Pokémon and the dex records.
    #[serde(default)]
    pub encounter: crate::adventure::Encounter,
    /// `TrainerGame.unsettledTrade`: a nearby trade the other side may not have saved.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unsettled_trade: Option<crate::link::rules::TradeRecord>,
    /// `recentTradeIDs`, the last 16.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub recent_trade_ids: Vec<String>,
    /// `blockedTraders`, the last 64 trainer IDs.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub blocked_traders: Vec<String>,
    /// `blockedTrainerNames`: the names seen when blocking, so the block list names trainers who are not around.
    #[serde(default, skip_serializing_if = "std::collections::BTreeMap::is_empty")]
    pub blocked_trainer_names: std::collections::BTreeMap<String, String>,
    /// `linkBattleRecords`: the running score against each nearby trainer, by trainer ID.
    #[serde(default, skip_serializing_if = "std::collections::BTreeMap::is_empty")]
    pub link_battle_records: std::collections::BTreeMap<String, crate::link::battle::Record>,
    /// `unconfirmedLinkBattles`: results saved here whose other side has not said it saved too.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub unconfirmed_link_battles: Vec<crate::link::battle::Unconfirmed>,
    /// `recentLinkBattleIDs`, the last 16.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub recent_link_battle_ids: Vec<String>,
    /// Product analytics (`analyticsProfile`, `analyticsMilestones`, token growth summaries); game rules never read it.
    #[serde(default, skip_serializing_if = "is_default")]
    pub analytics: crate::analytics::State,
    pub window_x: i32,
    pub window_y: i32,
}

fn is_default<T: Default + PartialEq>(value: &T) -> bool {
    *value == T::default()
}

fn starting_money() -> u32 {
    5_000
}

impl Default for GameSave {
    fn default() -> Self {
        GameSave {
            version: VERSION,
            pet: None,
            trainer: None,
            display: Display::default(),
            party: Vec::new(),
            money: starting_money(),
            battle_points: 0,
            adventure_started_at: None,
            inventory: crate::items::Inventory::default(),
            encounter: crate::adventure::Encounter::default(),
            unsettled_trade: None,
            recent_trade_ids: Vec::new(),
            blocked_traders: Vec::new(),
            blocked_trainer_names: Default::default(),
            link_battle_records: Default::default(),
            unconfirmed_link_battles: Vec::new(),
            recent_link_battle_ids: Vec::new(),
            analytics: Default::default(),
            window_x: i32::MIN,
            window_y: i32::MIN,
        }
    }
}

pub struct SaveStore {
    main: PathBuf,
    backup: PathBuf,
}

impl SaveStore {
    pub fn new(folder: &Path) -> Self {
        SaveStore {
            main: folder.join("game.json"),
            backup: folder.join("game.backup.json"),
        }
    }

    /// The main save, or the backup when the main one is missing or damaged. `None` means a new game.
    pub fn load(&self) -> Option<GameSave> {
        self.load_reporting().map(|(save, _)| save)
    }

    /// `load`, and whether the backup stood in for the main save (`startup_result: recoveredFromBackup`).
    pub fn load_reporting(&self) -> Option<(GameSave, bool)> {
        [&self.main, &self.backup]
            .into_iter()
            .enumerate()
            .find_map(|(i, path)| Some((decode(&fs::read(path).ok()?)?, i == 1)))
    }

    /// On error nothing is replaced, so the caller keeps its previous state.
    pub fn store(&self, save: &GameSave) -> io::Result<()> {
        let folder = self.main.parent().expect("save path has a folder");
        fs::create_dir_all(folder)?;
        let bytes = seal(&serde_json::to_vec(save)?)?;
        let temp = folder.join("game.json.tmp");
        let mut file = fs::File::create(&temp)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
        drop(file);
        if fs::read(&self.main).ok().and_then(|b| decode(&b)).is_some() {
            fs::rename(&self.main, &self.backup)?;
        }
        fs::rename(&temp, &self.main)
    }

    /// `removeLocalSave`: keeps one copy as `before-reset-<time>.pokeaildaysave`, then removes the backup and the
    /// save, in that order, so a failure before the last step leaves the adventure loadable.
    pub fn reset(&self, now: i64) -> io::Result<()> {
        let files = [&self.main, &self.backup];
        let Some(source) = files.into_iter().find(|f| f.exists()) else {
            return Ok(());
        };
        fs::copy(
            source,
            self.main
                .with_file_name(format!("before-reset-{now}.pokeaildaysave")),
        )?;
        for file in [&self.backup, &self.main] {
            if file.exists() {
                fs::remove_file(file)?;
            }
        }
        Ok(())
    }
}

fn decode(bytes: &[u8]) -> Option<GameSave> {
    let save: GameSave = serde_json::from_slice(&unseal(bytes)?).ok()?;
    (save.version == VERSION).then_some(save)
}

#[cfg(windows)]
pub fn seal(plain: &[u8]) -> io::Result<Vec<u8>> {
    dpapi::protect(plain)
}

#[cfg(windows)]
pub fn unseal(sealed: &[u8]) -> Option<Vec<u8>> {
    dpapi::unprotect(sealed)
}

// ponytail: other platforms only run the unit tests, so the bytes pass through unsealed there.
#[cfg(not(windows))]
pub fn seal(plain: &[u8]) -> io::Result<Vec<u8>> {
    Ok(plain.to_vec())
}

#[cfg(not(windows))]
pub fn unseal(sealed: &[u8]) -> Option<Vec<u8>> {
    Some(sealed.to_vec())
}

#[cfg(windows)]
mod dpapi {
    use std::io;
    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData, CryptUnprotectData,
    };

    fn blob(bytes: &[u8]) -> CRYPT_INTEGER_BLOB {
        CRYPT_INTEGER_BLOB {
            cbData: bytes.len() as u32,
            pbData: bytes.as_ptr() as *mut u8,
        }
    }

    fn take(out: CRYPT_INTEGER_BLOB) -> Vec<u8> {
        // SAFETY: DPAPI returned `cbData` bytes at `pbData`, owned by us until LocalFree.
        let bytes = unsafe { std::slice::from_raw_parts(out.pbData, out.cbData as usize) }.to_vec();
        unsafe { LocalFree(out.pbData.cast()) };
        bytes
    }

    pub fn protect(plain: &[u8]) -> io::Result<Vec<u8>> {
        let input = blob(plain);
        let mut out = CRYPT_INTEGER_BLOB {
            cbData: 0,
            pbData: std::ptr::null_mut(),
        };
        // SAFETY: pointers are valid for the call; optional arguments are null.
        let ok = unsafe {
            CryptProtectData(
                &input,
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            )
        };
        if ok == 0 {
            Err(io::Error::last_os_error())
        } else {
            Ok(take(out))
        }
    }

    pub fn unprotect(sealed: &[u8]) -> Option<Vec<u8>> {
        let input = blob(sealed);
        let mut out = CRYPT_INTEGER_BLOB {
            cbData: 0,
            pbData: std::ptr::null_mut(),
        };
        // SAFETY: as in `protect`.
        let ok = unsafe {
            CryptUnprotectData(
                &input,
                std::ptr::null_mut(),
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            )
        };
        (ok != 0).then(|| take(out))
    }
}

fn is_zero(value: &u32) -> bool {
    *value == 0
}

impl GameSave {
    /// `TrainerGame.lead`: the first Pokémon that has not fainted, or the first of all. The desktop pet, the tokens and
    /// the GitHub profile pet follow it; the party's order stays.
    pub fn lead_index(&self) -> usize {
        self.party.iter().position(|p| p.hp > 0).unwrap_or(0)
    }

    pub fn lead(&self) -> Option<&PartyPokemon> {
        self.party.get(self.lead_index())
    }

    /// Species, level and experience of the lead: `pet` holds the first member's, the others carry their own.
    pub fn lead_growth(&self) -> Option<&Pet> {
        match self.lead_index() {
            0 => self.pet.as_ref(),
            i => self.party[i].growth.as_ref(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// macOS `TrainerGame.lead`: a fainted first Pokémon hands over to the next healthy one and gets it back healed.
    #[test]
    fn the_lead_is_the_first_pokemon_that_can_stand() {
        let member = |hp, species: Option<&str>| PartyPokemon {
            hp,
            growth: species.map(Pet::starter),
            ..PartyPokemon::default()
        };
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![
                member(0, None),
                member(0, Some("Eevee")),
                member(5, Some("Pikachu")),
            ],
            ..GameSave::default()
        };
        let species = |s: &GameSave| s.lead_growth().map(|g| g.species.clone());
        assert_eq!(species(&save).as_deref(), Some("Pikachu"));
        save.party[2].hp = 0;
        assert_eq!(species(&save).as_deref(), Some("Charmander"));
        save.party[0].hp = 9;
        save.party[2].hp = 9;
        assert_eq!(save.lead_index(), 0);
        assert!(GameSave::default().lead().is_none());
    }

    #[test]
    /// macOS e25fc1a1: 크게/작게 visit every 25% step, 100% to 75% included, and stop at the range's ends.
    fn pet_scale_steps_through_every_quarter() {
        let mut display = Display::default();
        assert_eq!(display.scale(), 0.75);
        display.step_scale(1);
        display.step_scale(-1);
        assert_eq!(display.scale_quarters, 3);
        display.step_scale(1);
        display.step_scale(1);
        assert_eq!(display.scale_quarters, 5);
        display.scale_quarters = 12;
        assert!(!display.can_step(1));
        display.step_scale(1);
        assert_eq!(display.scale_quarters, 12);
        display.scale_quarters = 2;
        assert!(!display.can_step(-1) && display.can_step(1));
        display.step_scale(-1);
        assert_eq!(display.scale_quarters, 2);
    }

    #[test]
    fn saves_without_display_settings_get_the_macos_defaults() {
        let old: GameSave =
            serde_json::from_str(r#"{"version":1,"pet":null,"window_x":0,"window_y":0}"#).unwrap();
        assert_eq!(old.display, Display::default());
        assert!(old.display.pinned && old.display.shows_name && old.display.shows_experience);
    }

    /// macOS c092492d: every battle waits on the meadow; a saved 기존 choice is read, ignored and dropped.
    #[test]
    fn a_saved_classic_waiting_choice_is_dropped() {
        let old: GameSave = serde_json::from_str(
            r#"{"version":1,"pet":null,"window_x":0,"window_y":0,"display":{"classic_waiting":true,"mini":true}}"#,
        )
        .unwrap();
        assert!(old.display.mini);
        let again = serde_json::to_string(&old).unwrap();
        assert!(!again.contains("classic_waiting"));
    }

    fn store(name: &str) -> (SaveStore, PathBuf) {
        let dir =
            std::env::temp_dir().join(format!("pokeailday-save-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        (SaveStore::new(&dir), dir)
    }

    fn game(experience: u32) -> GameSave {
        let mut pet = Pet::starter("Pikachu");
        pet.experience = experience;
        GameSave {
            pet: Some(pet),
            ..GameSave::default()
        }
    }

    #[test]
    fn a_new_folder_is_a_new_game() {
        assert_eq!(store("new").0.load(), None);
    }

    #[test]
    fn the_last_store_wins_and_the_previous_one_becomes_the_backup() {
        let (s, dir) = store("roundtrip");
        s.store(&game(1)).unwrap();
        s.store(&game(2)).unwrap();
        assert_eq!(s.load(), Some(game(2)));
        assert_eq!(
            decode(&fs::read(dir.join("game.backup.json")).unwrap()),
            Some(game(1))
        );
    }

    #[test]
    fn a_reset_keeps_a_copy_and_starts_over() {
        let (store, dir) = store("reset");
        store.reset(7).unwrap();
        assert!(!dir.join("before-reset-7.pokeaildaysave").exists());
        let mut save = GameSave::default();
        store.store(&save).unwrap();
        save.window_x = 42;
        store.store(&save).unwrap();
        store.reset(7).unwrap();
        assert!(store.load().is_none());
        let copy = fs::read(dir.join("before-reset-7.pokeaildaysave")).unwrap();
        assert_eq!(decode(&copy).map(|s| s.window_x), Some(42));
    }

    #[test]
    fn a_damaged_save_recovers_from_the_backup() {
        let (s, dir) = store("damaged");
        s.store(&game(1)).unwrap();
        s.store(&game(2)).unwrap();
        assert_eq!(s.load_reporting(), Some((game(2), false)));
        fs::write(dir.join("game.json"), b"{broken").unwrap();
        assert_eq!(s.load_reporting(), Some((game(1), true)));
        s.store(&game(3)).unwrap();
        assert_eq!(
            decode(&fs::read(dir.join("game.backup.json")).unwrap()),
            Some(game(1)),
            "a damaged main never replaces the backup"
        );
    }

    #[test]
    fn an_unknown_version_is_not_loaded() {
        let (s, _) = store("version");
        s.store(&GameSave {
            version: 99,
            ..GameSave::default()
        })
        .unwrap();
        assert_eq!(s.load(), None);
    }
}
