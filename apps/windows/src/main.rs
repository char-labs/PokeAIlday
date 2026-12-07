#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(windows)]
mod app;

fn main() {
    #[cfg(windows)]
    app::run();
    #[cfg(not(windows))]
    eprintln!(
        "PokeAIlday for Windows runs only on Windows; use `cargo test` for the core on other systems."
    );
}
