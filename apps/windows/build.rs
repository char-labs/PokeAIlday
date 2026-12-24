// Embeds app.manifest (RT_MANIFEST #1), the version resource (RT_VERSION #1) and, when `make windows-build` has
// written target/icon/app.ico (scripts/make-icon.py), the app icon (RT_GROUP_ICON #1). The .res file is written
// here, so neither a resource compiler nor mt.exe is needed: MSVC link.exe and lld-link (cargo-xwin on a Mac)
// both take it as is. The shell shows the version's FileDescription and the icon as the app's name and logo in
// the notification header, the taskbar and Task Manager.
fn main() {
    println!("cargo:rerun-if-changed=app.manifest");
    println!("cargo:rerun-if-changed=target/icon/app.ico");
    // The Mixpanel project tokens are built in (`option_env!` in src/app/analytics.rs).
    println!("cargo:rerun-if-env-changed=POKEAILDAY_MIXPANEL_TOKEN_DEBUG");
    println!("cargo:rerun-if-env-changed=POKEAILDAY_MIXPANEL_TOKEN_RELEASE");
    // The GitHub App Client ID (`option_env!` in src/app/github.rs).
    println!("cargo:rerun-if-env-changed=POKEAILDAY_GITHUB_APP_CLIENT_ID");
    let windows = std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows");
    let msvc = std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc");
    if !(windows && msvc) {
        return;
    }
    let manifest = std::fs::read("app.manifest").expect("app.manifest");
    let mut res = entry(&[], 0, 0, 0, 0);
    res.extend(entry(&manifest, 24, 1, 0x1030, 0x0409));
    res.extend(entry(&version_info(), 16, 1, 0x0030, 0x0409));
    if let Ok(ico) = std::fs::read("target/icon/app.ico") {
        res.extend(icons(&ico));
    }
    let path = std::path::Path::new(&std::env::var("OUT_DIR").unwrap()).join("manifest.res");
    std::fs::write(&path, res).expect("write manifest.res");
    println!("cargo:rustc-link-arg-bins=/MANIFEST:NO");
    println!("cargo:rustc-link-arg-bins={}", path.display());
}

/// One .res entry: a 32-byte header, then `data` padded to 4 bytes.
fn entry(data: &[u8], kind: u16, name: u16, flags: u16, language: u16) -> Vec<u8> {
    let mut out = vec![0u8; 32];
    out[0..4].copy_from_slice(&(data.len() as u32).to_le_bytes());
    out[4..8].copy_from_slice(&32u32.to_le_bytes()); // header size
    out[8..12].copy_from_slice(&[0xFF, 0xFF, kind as u8, (kind >> 8) as u8]);
    out[12..16].copy_from_slice(&[0xFF, 0xFF, name as u8, (name >> 8) as u8]);
    // 16..20 data version
    out[20..22].copy_from_slice(&flags.to_le_bytes());
    out[22..24].copy_from_slice(&language.to_le_bytes());
    // 24..32 version, characteristics
    out.extend_from_slice(data);
    out.resize(out.len().next_multiple_of(4), 0);
    out
}

/// An .ico file as RT_ICON #1…n and RT_GROUP_ICON #1 (the directory with resource ids for file offsets).
fn icons(ico: &[u8]) -> Vec<u8> {
    let u16_at = |i: usize| u16::from_le_bytes([ico[i], ico[i + 1]]);
    let u32_at = |i: usize| u32::from_le_bytes([ico[i], ico[i + 1], ico[i + 2], ico[i + 3]]);
    if ico.len() < 6 || u16_at(2) != 1 {
        return Vec::new();
    }
    let count = u16_at(4) as usize;
    let mut out = Vec::new();
    let mut group = vec![0, 0, 1, 0];
    group.extend_from_slice(&(count as u16).to_le_bytes());
    for i in 0..count {
        let at = 6 + 16 * i;
        let (size, offset) = (u32_at(at + 8) as usize, u32_at(at + 12) as usize);
        let Some(image) = ico.get(offset..offset + size) else {
            return Vec::new();
        };
        let id = i as u16 + 1;
        out.extend(entry(image, 3, id, 0x1010, 0x0409));
        group.extend_from_slice(&ico[at..at + 12]);
        group.extend_from_slice(&id.to_le_bytes());
    }
    out.extend(entry(&group, 14, 1, 0x1030, 0x0409));
    out
}

/// A version resource node: header, NUL-terminated UTF-16 key, value and children, each 4-byte aligned.
fn node(key: &str, value: &[u8], value_length: u16, text: bool, children: &[Vec<u8>]) -> Vec<u8> {
    let mut out = vec![0u8; 6];
    for unit in key.encode_utf16().chain([0]) {
        out.extend_from_slice(&unit.to_le_bytes());
    }
    out.resize(out.len().next_multiple_of(4), 0);
    out.extend_from_slice(value);
    for child in children {
        out.resize(out.len().next_multiple_of(4), 0);
        out.extend_from_slice(child);
    }
    let length = out.len() as u16;
    out[0..2].copy_from_slice(&length.to_le_bytes());
    out[2..4].copy_from_slice(&value_length.to_le_bytes());
    out[4..6].copy_from_slice(&u16::from(text).to_le_bytes());
    out
}

fn string(key: &str, value: &str) -> Vec<u8> {
    let units: Vec<u16> = value.encode_utf16().chain([0]).collect();
    let bytes: Vec<u8> = units.iter().flat_map(|u| u.to_le_bytes()).collect();
    node(key, &bytes, units.len() as u16, true, &[])
}

/// VS_VERSIONINFO: the package version and the names the shell shows.
fn version_info() -> Vec<u8> {
    let version = env!("CARGO_PKG_VERSION");
    let parts: Vec<u32> = version
        .split('.')
        .map(|p| p.parse().unwrap_or(0))
        .chain([0; 4])
        .take(4)
        .collect();
    let (ms, ls) = (parts[0] << 16 | parts[1], parts[2] << 16 | parts[3]);
    let mut fixed = Vec::new();
    for value in [
        0xFEEF_04BDu32, // signature
        0x0001_0000,    // structure version
        ms,
        ls, // file version
        ms,
        ls,          // product version
        0x3F,        // flags mask
        0,           // flags
        0x0004_0004, // VOS_NT_WINDOWS32
        1,           // VFT_APP
        0,
        0,
        0,
    ] {
        fixed.extend_from_slice(&value.to_le_bytes());
    }
    let strings = node(
        "040904B0",
        &[],
        0,
        true,
        &[
            string("FileDescription", "PokeAIlday"),
            string("ProductName", "PokeAIlday"),
            string("FileVersion", version),
            string("ProductVersion", version),
            string("InternalName", "pokeailday"),
            string("OriginalFilename", "pokeailday.exe"),
        ],
    );
    let translation = node("Translation", &[0x09, 0x04, 0xB0, 0x04], 4, false, &[]);
    node(
        "VS_VERSION_INFO",
        &fixed,
        fixed.len() as u16,
        false,
        &[
            node("StringFileInfo", &[], 0, true, &[strings]),
            node("VarFileInfo", &[], 0, true, &[translation]),
        ],
    )
}
