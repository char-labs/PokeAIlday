//! Nearby trade and battle with the macOS app on the same wire (spec 2026-12-14-windows-trade-and-link-battle).
//! The files under `data/fixtures` are written by the macOS app's `CrossPlatformFixtureTests`; the tests here read
//! the same files, so the two apps cannot drift apart unnoticed.

pub mod battle;
pub mod battle_center;
pub mod center;
pub mod legality;
pub mod mdns;
pub mod message;
pub mod net;
pub mod pokemon;
pub mod rules;
pub mod trade;
