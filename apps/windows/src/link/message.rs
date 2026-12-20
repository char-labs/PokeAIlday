//! The lines two apps send each other, in the JSON Swift's `Codable` writes for `TradeMessage` and
//! `BattleLinkMessage`: `{"case": {"_0": first unnamed value, "label": named value}}`, `{}` for no values, and
//! optional values left out when nil.

use serde::{Deserialize, Serialize};

use super::pokemon::GamePokemon;

/// `TradeTrainer`: what a nearby trainer sees of the player. Decoding checks it as macOS does: a UUID (written
/// back in capitals), a name that normalises to something, and a known appearance.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(try_from = "RawTrainer")]
pub struct Trainer {
    pub id: String,
    pub name: String,
    /// `male` or `female`.
    pub appearance: String,
}

#[derive(Deserialize)]
struct RawTrainer {
    id: String,
    name: String,
    appearance: String,
}

impl TryFrom<RawTrainer> for Trainer {
    type Error = &'static str;

    fn try_from(raw: RawTrainer) -> Result<Self, Self::Error> {
        let id = uuid(&raw.id).ok_or("not a UUID")?;
        let name = normalized_name(&raw.name).ok_or("empty trainer name")?;
        if raw.appearance != "male" && raw.appearance != "female" {
            return Err("unknown appearance");
        }
        Ok(Trainer {
            id,
            name,
            appearance: raw.appearance,
        })
    }
}

/// `TrainerProfile.normalizedName`: trimmed and cut to 7 characters; empty text is not a name.
pub fn normalized_name(text: &str) -> Option<String> {
    let cut: String = text.trim().chars().take(7).collect();
    let cut = cut.trim().to_owned();
    (!cut.is_empty()).then_some(cut)
}

/// A UUID in `uuidString` form (capitals), or None.
pub fn uuid(text: &str) -> Option<String> {
    let groups: Vec<&str> = text.split('-').collect();
    let shaped = groups.iter().map(|g| g.len()).eq([8, 4, 4, 4, 12])
        && groups
            .iter()
            .all(|g| g.bytes().all(|b| b.is_ascii_hexdigit()));
    shaped.then(|| text.to_ascii_uppercase())
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TradeMessage {
    #[serde(rename_all = "camelCase")]
    Request {
        #[serde(rename = "_0")]
        trainer: Trainer,
        session: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        previews_focus: Option<bool>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        accepts_volt_tackle: Option<bool>,
        /// It reads #152-251 and their moves. Older apps neither send nor read it.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        accepts_johto: Option<bool>,
        /// macOS 0.4.x: the asker reads `unavailable` replies; older apps only read `decline`.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        detailed_replies: Option<bool>,
    },
    #[serde(rename_all = "camelCase")]
    Accept {
        #[serde(rename = "_0")]
        trainer: Trainer,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        previews_focus: Option<bool>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        accepts_volt_tackle: Option<bool>,
        /// It reads #152-251 and their moves. Older apps neither send nor read it.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        accepts_johto: Option<bool>,
    },
    Decline {},
    /// Why a request was not put to the player (macOS 0.4.x), sent only to an asker with `detailed_replies`.
    Unavailable {
        #[serde(rename = "_0")]
        reason: RequestFailure,
    },
    #[serde(rename_all = "camelCase")]
    Focus {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        dex_number: Option<i64>,
    },
    Offer {
        #[serde(rename = "_0")]
        pokemon: Box<GamePokemon>,
        revision: String,
    },
    ConfirmOffers {
        mine: String,
        theirs: String,
    },
    Committed {},
    Unsettled {
        #[serde(rename = "_0")]
        session: String,
    },
    Outcome {
        #[serde(rename = "_0")]
        session: String,
        saved: bool,
    },
    Cancel {},
    OfferRefused {},
}

/// `TradeRequestFailure`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum RequestFailure {
    Busy,
    Unavailable,
    RetryLater,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Rule {
    Single,
    Flat,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Size {
    Three,
    Six,
    Free,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Decline {
    Refused,
    NotEnoughPokemon,
    Busy,
    /// macOS 0.4.x: the asked trainer cannot take requests now, or asked to retry later.
    Unavailable,
    RetryLater,
}

/// `BattleLinkAction`: the engine's own type is the wire's.
pub use crate::battle::link::Action;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum BattleMessage {
    #[serde(rename_all = "camelCase")]
    Request {
        #[serde(rename = "_0")]
        trainer: Trainer,
        #[serde(rename = "battleID")]
        battle_id: String,
        rule: Rule,
        size: Size,
        app_version: String,
        seed_half: u64,
    },
    #[serde(rename_all = "camelCase")]
    Accept {
        #[serde(rename = "_0")]
        trainer: Trainer,
        app_version: String,
        seed_half: u64,
    },
    Decline {
        #[serde(rename = "_0")]
        reason: Decline,
    },
    Ready {},
    Party {
        #[serde(rename = "_0")]
        pokemon: Vec<GamePokemon>,
    },
    Action {
        turn: i64,
        step: i64,
        #[serde(rename = "_2")]
        action: Action,
    },
    Digest {
        turn: i64,
        #[serde(rename = "_1")]
        digest: String,
    },
    Forfeit {},
    Recorded {
        #[serde(rename = "_0")]
        battle: String,
    },
    BattleOutcome {
        #[serde(rename = "_0")]
        battle: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        recorded: Option<bool>,
    },
    Cancel {},
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn round_trip<T: Serialize + for<'a> Deserialize<'a>>(file: &str) -> usize {
        let path = format!("{}/data/fixtures/{file}", env!("CARGO_MANIFEST_DIR"));
        let lines: Vec<Value> =
            serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json");
        for line in &lines {
            let message: T =
                serde_json::from_value(line.clone()).unwrap_or_else(|e| panic!("{line}: {e}"));
            assert_eq!(&serde_json::to_value(&message).expect("writes"), line);
        }
        lines.len()
    }

    /// Every line the macOS app sends is read and written back exactly.
    #[test]
    fn macos_lines_round_trip() {
        assert_eq!(round_trip::<TradeMessage>("trade-messages.json"), 13);
        assert_eq!(round_trip::<BattleMessage>("battle-messages.json"), 14);
    }

    /// macOS 0.4.2's request coordination lines, as Swift's `Codable` writes them.
    #[test]
    fn request_coordination_lines_match_macos() {
        let unavailable: TradeMessage =
            serde_json::from_str(r#"{"unavailable":{"_0":"retryLater"}}"#).expect("reads");
        assert_eq!(
            unavailable,
            TradeMessage::Unavailable {
                reason: RequestFailure::RetryLater
            }
        );
        let request: TradeMessage = serde_json::from_value(serde_json::json!({"request": {
            "_0": {"id": "0A1B2C3D-0000-4000-8000-00000000ABCD", "name": "Gold", "appearance": "male"},
            "session": "S", "detailedReplies": true}}))
        .expect("reads");
        assert!(matches!(
            request,
            TradeMessage::Request {
                detailed_replies: Some(true),
                ..
            }
        ));
        for (line, reason) in [
            (r#"{"decline":{"_0":"unavailable"}}"#, Decline::Unavailable),
            (r#"{"decline":{"_0":"retryLater"}}"#, Decline::RetryLater),
        ] {
            let read: BattleMessage = serde_json::from_str(line).expect("reads");
            assert_eq!(read, BattleMessage::Decline { reason });
            assert_eq!(serde_json::to_string(&read).expect("writes"), line);
        }
    }

    /// `TradeTrainer(from:)`: a card that macOS would not decode is not read here either.
    #[test]
    fn a_trainer_card_is_checked_like_macos() {
        let read = |id: &str, name: &str, look: &str| {
            serde_json::from_value::<Trainer>(
                serde_json::json!({"id": id, "name": name, "appearance": look}),
            )
            .ok()
        };
        let id = "0a1b2c3d-0000-4000-8000-00000000abcd";
        let card = read(id, "  Ethan the Great ", "male").expect("reads");
        assert_eq!(
            (card.id.as_str(), card.name.as_str()),
            ("0A1B2C3D-0000-4000-8000-00000000ABCD", "Ethan t")
        );
        assert!(read(id, "   ", "male").is_none());
        assert!(read(id, "Lyra", "robot").is_none());
        assert!(read("not-a-uuid", "Lyra", "female").is_none());
    }
}
