//! Platform-independent core of the PokeAIlday Windows pet: growth, transcript usage, the local save,
//! the pet picture and its dance.
//! The Win32 shell lives in the binary so this crate builds and tests on any OS.

pub mod growth;
pub mod motion;
pub mod save;
pub mod sprite;
pub mod usage;
