//! The GitHub profile pet (docs/specs/2026-12-23-windows-github-profile-pet.md, macOS `GitHubProfilePet` and
//! `GitHubPetCoordinator`): the first party Pokémon as a GIF in the user's `<login>/<login>` README. Nothing here
//! touches the network until the user presses GitHub 연결; the shell runs all of it on one worker.

pub mod api;
pub mod coordinator;
pub mod gif;
pub mod readme;
