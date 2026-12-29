use super::{sprite_folder, starter, wide};
use pokeailday::{award::Award, l10n::Language, save::GameSave};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};
use std::thread::JoinHandle;
use windows_sys::Win32::Foundation::HWND;
use windows_sys::Win32::UI::WindowsAndMessaging::{MB_ICONERROR, MessageBoxW};

pub(super) struct Job {
    worker: JoinHandle<()>,
    accepted: Arc<OnceLock<bool>>,
}

impl Job {
    pub(super) fn start(game: GameSave, lang: Language) -> Option<Self> {
        let accepted = Arc::new(OnceLock::new());
        let decision = accepted.clone();
        let worker = std::thread::Builder::new()
            .name("award".into())
            .spawn(move || {
                let Some(path) = choose(std::ptr::null_mut(), "PokeAIlday.png", "png", || {
                    decision.set(true).is_ok()
                }) else {
                    return;
                };
                save_card(game, lang, path);
            })
            .ok()?;
        Some(Self { worker, accepted })
    }

    pub(super) fn is_finished(&self) -> bool {
        self.worker.is_finished()
    }

    /// Shutdown and confirmation compete for a single decision. A dialog that has
    /// not returned cannot start writing after shutdown wins.
    pub(super) fn finish(self) {
        if *self.accepted.get_or_init(|| false) {
            let _ = self.worker.join();
        } else if !self.worker.is_finished() {
            use std::os::windows::io::AsRawHandle;
            use windows_sys::Win32::System::Threading::GetThreadId;
            use windows_sys::Win32::UI::WindowsAndMessaging::{PostThreadMessageW, WM_QUIT};
            // SAFETY: the handle belongs to this worker. Its modal loop may not
            // exist yet, so never wait for it or rely on the post for cancellation.
            unsafe {
                let id = GetThreadId(self.worker.as_raw_handle());
                if id != 0 {
                    PostThreadMessageW(id, WM_QUIT, 0, 0);
                }
            }
        }
    }
}

fn save_card(game: GameSave, lang: Language, path: PathBuf) {
    let png = sprite_folder()
        .and_then(|dir| Award::new(&game, lang)?.png(dir.parent()?, &starter::font_folder()?));
    if !png.is_some_and(|data| store_png(&path, &data).is_ok()) {
        let msg = wide(lang.s("모험 카드를 만들지 못했어요."));
        // SAFETY: both UTF-16 strings live through the modal call on this worker.
        unsafe {
            MessageBoxW(
                std::ptr::null_mut(),
                msg.as_ptr(),
                wide("PokeAIlday").as_ptr(),
                MB_ICONERROR,
            );
        }
    }
}

// A failed export must leave an existing file intact.
fn store_png(path: &std::path::Path, data: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    let tmp = path.with_file_name(format!(".{}.tmp", pokeailday::analytics::new_uuid()));
    let mut file = std::fs::File::create_new(&tmp)?;
    let result = file.write_all(data).and_then(|_| file.sync_all());
    drop(file);
    let result = result.and_then(|_| std::fs::rename(&tmp, path));
    if result.is_err() {
        let _ = std::fs::remove_file(tmp);
    }
    result
}

/// Shared native save dialog. Called on an export worker, never under an APP borrow.
pub(super) fn ask_where(owner: HWND, name: &str, ext: &str) -> Option<PathBuf> {
    choose(owner, name, ext, || true)
}

fn choose(owner: HWND, name: &str, ext: &str, accept: impl FnOnce() -> bool) -> Option<PathBuf> {
    use std::os::windows::ffi::OsStringExt;
    use windows_sys::Win32::System::Com::{
        COINIT_APARTMENTTHREADED, CoInitializeEx, CoUninitialize,
    };
    use windows_sys::Win32::UI::Controls::Dialogs::{
        GetSaveFileNameW, OFN_HIDEREADONLY, OFN_NOCHANGEDIR, OFN_OVERWRITEPROMPT,
        OFN_PATHMUSTEXIST, OPENFILENAMEW,
    };
    let mut file = wide(name);
    file.resize(4096, 0);
    // `wide` ends each part with a null; a second one ends the list.
    let filter = wide(format!("{}\0*.{ext}\0", ext.to_uppercase()));
    let extension = wide(ext);
    let mut dialog = OPENFILENAMEW {
        lStructSize: size_of::<OPENFILENAMEW>() as u32,
        hwndOwner: owner,
        lpstrFilter: filter.as_ptr(),
        lpstrFile: file.as_mut_ptr(),
        nMaxFile: file.len() as u32,
        lpstrDefExt: extension.as_ptr(),
        Flags: OFN_HIDEREADONLY | OFN_NOCHANGEDIR | OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST,
        ..Default::default()
    };
    // SAFETY: the buffers outlive the call; COM is left again only when this call entered it.
    let chosen = unsafe {
        let com = CoInitializeEx(std::ptr::null(), COINIT_APARTMENTTHREADED as u32) >= 0;
        let chosen = GetSaveFileNameW(&mut dialog) != 0 && accept();
        if com {
            CoUninitialize();
        }
        chosen
    };
    let end = file.iter().position(|c| *c == 0)?;
    chosen.then(|| std::ffi::OsString::from_wide(&file[..end]).into())
}
