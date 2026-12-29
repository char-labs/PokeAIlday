use super::{sprite_folder, wide};
use pokeailday::{award::Award, l10n::Language, save::GameSave};
use std::path::PathBuf;
use windows_sys::Win32::Foundation::HWND;
use windows_sys::Win32::UI::WindowsAndMessaging::{MB_ICONERROR, MessageBoxW};

pub(super) fn save_card(game: GameSave, lang: Language) {
    let Some(path) = ask_where(std::ptr::null_mut(), "PokeAIlday.png", "png") else {
        return;
    };
    let png = sprite_folder().and_then(|dir| Award::new(&game, lang)?.png(dir.parent()?));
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
        let chosen = GetSaveFileNameW(&mut dialog) != 0;
        if com {
            CoUninitialize();
        }
        chosen
    };
    let end = file.iter().position(|c| *c == 0)?;
    chosen.then(|| std::ffi::OsString::from_wide(&file[..end]).into())
}
