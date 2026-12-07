//! Local save: `%APPDATA%\PokeAIlday\local-v1\game.json`, sealed with DPAPI for the current Windows user.
//! Writes go to a temporary file first; the previous good save is kept as `game.backup.json`.

use crate::growth::Pet;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

pub const VERSION: u32 = 1;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GameSave {
    pub version: u32,
    pub pet: Option<Pet>,
    pub window_x: i32,
    pub window_y: i32,
}

impl Default for GameSave {
    fn default() -> Self {
        GameSave {
            version: VERSION,
            pet: None,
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
        [&self.main, &self.backup]
            .into_iter()
            .find_map(|path| decode(&fs::read(path).ok()?))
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
}

fn decode(bytes: &[u8]) -> Option<GameSave> {
    let save: GameSave = serde_json::from_slice(&unseal(bytes)?).ok()?;
    (save.version == VERSION).then_some(save)
}

#[cfg(windows)]
fn seal(plain: &[u8]) -> io::Result<Vec<u8>> {
    dpapi::protect(plain)
}

#[cfg(windows)]
fn unseal(sealed: &[u8]) -> Option<Vec<u8>> {
    dpapi::unprotect(sealed)
}

// ponytail: other platforms only run the unit tests, so the bytes pass through unsealed there.
#[cfg(not(windows))]
fn seal(plain: &[u8]) -> io::Result<Vec<u8>> {
    Ok(plain.to_vec())
}

#[cfg(not(windows))]
fn unseal(sealed: &[u8]) -> Option<Vec<u8>> {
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

#[cfg(test)]
mod tests {
    use super::*;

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
    fn a_damaged_save_recovers_from_the_backup() {
        let (s, dir) = store("damaged");
        s.store(&game(1)).unwrap();
        s.store(&game(2)).unwrap();
        fs::write(dir.join("game.json"), b"{broken").unwrap();
        assert_eq!(s.load(), Some(game(1)));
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
