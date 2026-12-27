//! Download builds read relative resource paths directly from the executable.
//! Developer builds and absolute fixture paths keep using the filesystem.
use std::path::Path;

#[cfg(feature = "bundled")]
include!("../target/bundle.rs");

pub fn read(path: impl AsRef<Path>) -> std::io::Result<Vec<u8>> {
    let path = path.as_ref();
    #[cfg(feature = "bundled")]
    if path.is_relative() {
        let key = path.to_string_lossy().replace('\\', "/");
        let i = FILES
            .binary_search_by_key(&key.as_str(), |entry| entry.0)
            .map_err(|_| std::io::ErrorKind::NotFound)?;
        return Ok(FILES[i].1.to_vec());
    }
    std::fs::read(path)
}

pub fn names(folder: &Path) -> Vec<String> {
    #[cfg(feature = "bundled")]
    if folder.is_relative() {
        return FILES
            .iter()
            .filter_map(|(key, _)| {
                let path = Path::new(key);
                if path.parent()? != folder {
                    return None;
                }
                Some(path.file_name()?.to_str()?.to_owned())
            })
            .collect();
    }
    std::fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|entry| entry.file_name().into_string().ok())
        .collect()
}

#[cfg(all(test, feature = "bundled"))]
#[test]
fn standalone_resources() {
    assert!(FILES.windows(2).all(|pair| pair[0].0 < pair[1].0));
    assert!(crate::sprite::load(Path::new("PokemonSprites"), 1).is_some());
    assert!(crate::ui::text::Fonts::load(Path::new("Fonts")).is_some());
    assert!(
        names(Path::new("HGSSNamingArtwork"))
            .iter()
            .any(|n| n.ends_with(".png"))
    );
    assert!(read("soak.ps1").is_err());
}
