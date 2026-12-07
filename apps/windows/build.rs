// Embeds app.manifest as resource RT_MANIFEST #1. The .res file is written here, so neither a resource
// compiler nor mt.exe is needed: MSVC link.exe and lld-link (cargo-xwin on a Mac) both take it as is.
fn main() {
    println!("cargo:rerun-if-changed=app.manifest");
    let windows = std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows");
    let msvc = std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc");
    if !(windows && msvc) {
        return;
    }
    let manifest = std::fs::read("app.manifest").expect("app.manifest");
    let res = std::path::Path::new(&std::env::var("OUT_DIR").unwrap()).join("manifest.res");
    std::fs::write(&res, resource_file(&manifest)).expect("write manifest.res");
    println!("cargo:rustc-link-arg-bins=/MANIFEST:NO");
    println!("cargo:rustc-link-arg-bins={}", res.display());
}

/// A .res file: the empty entry every .res starts with, then RT_MANIFEST (24) named 1.
fn resource_file(data: &[u8]) -> Vec<u8> {
    let mut out = entry_header(0, 0, 0, 0, 0).to_vec();
    out.extend(entry_header(data.len() as u32, 24, 1, 0x1030, 0x0409));
    out.extend_from_slice(data);
    out.resize(out.len().next_multiple_of(4), 0);
    out
}

fn entry_header(size: u32, kind: u16, name: u16, flags: u16, language: u16) -> [u8; 32] {
    let mut h = [0u8; 32];
    h[0..4].copy_from_slice(&size.to_le_bytes());
    h[4..8].copy_from_slice(&32u32.to_le_bytes()); // header size
    h[8..12].copy_from_slice(&[0xFF, 0xFF, kind as u8, (kind >> 8) as u8]);
    h[12..16].copy_from_slice(&[0xFF, 0xFF, name as u8, (name >> 8) as u8]);
    // 16..20 data version
    h[20..22].copy_from_slice(&flags.to_le_bytes());
    h[22..24].copy_from_slice(&language.to_le_bytes());
    // 24..32 version, characteristics
    h
}
