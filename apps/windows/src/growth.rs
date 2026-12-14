//! Token growth v3, ported from macOS `PetProgression.applyTokenDelta`.
//! One experience point costs `1000 × level² / 25` tokens (level floor 5), 100 points per level, max level 100.

use serde::{Deserialize, Serialize};

pub const MAX_EXPERIENCE: u32 = 10_000;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Pet {
    pub species: String,
    pub level: u32,
    pub experience: u32,
    /// Tokens left over after the last whole experience point.
    pub remaining_tokens: u64,
}

impl Pet {
    pub fn starter(species: &str) -> Self {
        Pet {
            species: species.to_owned(),
            level: 5,
            // `PetProfile(level: 5, experience: level × 100)`, as macOS starts its starters.
            experience: 500,
            remaining_tokens: 0,
        }
    }

    /// Saves from before the starter kept `level × 100` began at 0 and needed 600 points for the first level;
    /// they move up to the level's floor so growth matches macOS from here.
    pub fn normalize(&mut self) -> bool {
        let floor = self.level.min(100) * 100;
        let moved = self.experience < floor;
        self.experience = self.experience.max(floor);
        moved
    }

    /// Adds newly observed tokens and returns the levels gained.
    // ponytail: evolution and move learning are out of the first Windows slice; the species never changes here.
    pub fn apply_tokens(&mut self, delta: u64) -> u32 {
        if delta == 0 || self.level >= 100 {
            return 0;
        }
        let mut tokens = self.remaining_tokens + delta;
        let mut earned = 0;
        while self.experience + earned < MAX_EXPERIENCE {
            let level = u64::from((5).max((self.experience + earned) / 100));
            let cost = 1_000 * level * level / 25;
            if tokens < cost {
                break;
            }
            tokens -= cost;
            earned += 1;
        }
        self.experience += earned;
        self.remaining_tokens = if self.experience >= MAX_EXPERIENCE {
            0
        } else {
            tokens
        };
        let before = self.level;
        self.level = self.level.max((self.experience / 100).min(100));
        self.level - before
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pet(level: u32, experience: u32) -> Pet {
        Pet {
            species: "Pikachu".into(),
            level,
            experience,
            remaining_tokens: 0,
        }
    }

    // Same case as macOS PetProgressionTests.awardsOneExperienceForEachThousandNewTokens.
    #[test]
    fn awards_one_experience_for_each_thousand_new_tokens() {
        let mut p = pet(5, 500);
        assert_eq!(p.apply_tokens(100_000), 1);
        assert_eq!((p.level, p.experience), (6, 600));
    }

    // Same case as macOS levelOneHundredReceivesNoTokenOrDesktopExperience.
    #[test]
    fn level_one_hundred_receives_no_more_tokens() {
        let mut p = pet(99, 9_990);
        p.apply_tokens(100_000_000);
        assert_eq!(
            (p.level, p.experience, p.remaining_tokens),
            (100, 10_000, 0)
        );
        let before = p.clone();
        assert_eq!(p.apply_tokens(100_000_000), 0);
        assert_eq!(p, before);
    }

    #[test]
    fn the_same_usage_grows_the_same_regardless_of_batch_size() {
        let mut whole = Pet::starter("Pikachu");
        let mut pieces = Pet::starter("Pikachu");
        whole.apply_tokens(2_345_678);
        for _ in 0..2_345 {
            pieces.apply_tokens(1_000);
        }
        pieces.apply_tokens(678);
        assert_eq!(whole, pieces);
    }

    /// macOS starts a starter at `level × 100` (`GamePokemon(species:level:)`), so 100 points (1000 tokens
    /// each at level 5) reach level 6, as `awards_one_experience_for_each_thousand_new_tokens`.
    #[test]
    fn the_starter_reaches_level_six_after_one_hundred_points() {
        let mut p = Pet::starter("Pikachu");
        p.apply_tokens(99_999);
        assert_eq!((p.level, p.experience, p.remaining_tokens), (5, 599, 999));
        p.apply_tokens(1);
        assert_eq!((p.level, p.experience), (6, 600));
    }

    #[test]
    fn saves_that_began_at_zero_move_to_the_level_floor() {
        let mut p = pet(9, 993);
        assert!(!p.normalize());
        let mut early = pet(5, 120);
        assert!(early.normalize());
        assert_eq!(early.experience, 500);
    }
}
