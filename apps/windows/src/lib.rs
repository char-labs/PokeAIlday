//! Platform-independent core of the PokeAIlday Windows pet: growth, transcript usage, the local save,
//! the pet picture and its dance.
//! The Win32 shell lives in the binary so this crate builds and tests on any OS.

pub mod activity;
pub mod adventure;
pub mod award;
pub mod analytics;
pub mod assets;
pub mod battle;
pub mod briefcase;
pub mod canvas;
pub mod entry;
pub mod github;
pub mod growth;
pub mod items;
pub mod l10n;
pub mod link;
pub mod lounge;
pub mod nameplate;
pub mod notices;
pub mod others;
pub mod particle;
pub mod pet_layout;
pub mod pet_surface;
pub mod pokemon;
pub mod recovery;
pub mod save;
pub mod shop;
pub mod sprite;
pub mod sqlite;
pub mod storage;
pub mod ui;
pub mod update;
pub mod usage;
pub mod walk;
