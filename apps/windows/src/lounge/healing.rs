//! `LoungeHealing`: the nurse's heal as HGSS plays it (scr_seq_0003 _01AA…_02B2, PokecenterAnimRun). The heal pose
//! hands the balls over, one ball per Pokémon goes on the tray, the balls and the monitor blink, the nurse faces back,
//! and after the result line the player takes the balls and the nurse bows. Frames are the field's 30 Hz ones, two
//! Lounge ticks each. No sound plays; the wait keeps the jingle's place.

use super::field::Facing;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    /// PlayerGive: animation 0 for 21 frames.
    Give,
    /// The nurse faces west and a ball goes on the tray every 14 frames.
    Balls,
    /// The balls' and the monitor's texture patterns.
    Machine,
    /// The nurse faces south and the result line waits to be read.
    Result,
    /// PlayerReceive: animation 1 for 21 frames.
    Receive,
    /// NurseJoyBow for 8 frames, then Delay4.
    Bow,
}

/// What a stage's end brings (`LoungeWalker.Event`'s heal cases).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HealEvent {
    Taken,
    Done,
    Bowed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Healing {
    pub balls: usize,
    pub stage: Stage,
    /// Ticks into the stage.
    tick: u32,
}

const TICKS_PER_FRAME: u32 = 2;
const POSE_FRAMES: u32 = 21;
const FRAMES_PER_BALL: u32 = 14;
/// pc_moni's 73 frames outlast pc_mb's 68 and the jingle.
const MACHINE_FRAMES: u32 = 73;
const BOW_FRAMES: u32 = 8;
const REST_FRAMES: u32 = 4;
/// Each heal pose picture holds 4 frames.
const FRAMES_PER_PICTURE: u32 = 4;
/// pcwoman1.17, the bow.
const BOW_PICTURE: usize = 16;

impl Healing {
    pub fn new(balls: usize) -> Healing {
        Healing {
            balls: balls.min(6),
            stage: Stage::Give,
            tick: 0,
        }
    }

    /// pc_moni's picture on the idle machine: dim under half the charge, the middle from half, the brightest when ready.
    pub fn idle_monitor_picture(progress: f64) -> usize {
        if progress >= 1.0 {
            3
        } else if progress >= 0.5 {
            2
        } else {
            1
        }
    }

    /// Whether frames move it: the result line waits for the player.
    pub fn is_running(&self) -> bool {
        self.stage != Stage::Result
    }

    fn frame(&self) -> u32 {
        self.tick / TICKS_PER_FRAME
    }

    fn stage_ticks(&self) -> Option<u32> {
        let frames = match self.stage {
            Stage::Give | Stage::Receive => POSE_FRAMES,
            Stage::Balls => FRAMES_PER_BALL * self.balls as u32,
            Stage::Machine => MACHINE_FRAMES,
            Stage::Bow => BOW_FRAMES + REST_FRAMES,
            Stage::Result => return None,
        };
        Some(frames * TICKS_PER_FRAME)
    }

    /// The heal sheet's picture, or None when the player shows the walking sheet again.
    pub fn player_picture(&self) -> Option<usize> {
        let shown = (self.frame() / FRAMES_PER_PICTURE).min(5) as usize;
        match self.stage {
            Stage::Give => Some(shown),
            Stage::Balls | Stage::Machine | Stage::Result => Some(5),
            Stage::Receive => Some(6 + shown),
            Stage::Bow => None,
        }
    }

    /// The nurse's picture: her facing's standing picture (row × 4) or the bow.
    pub fn nurse_picture(&self) -> usize {
        match self.stage {
            Stage::Balls | Stage::Machine => Facing::Left as usize * 4,
            Stage::Bow if self.frame() < BOW_FRAMES => BOW_PICTURE,
            _ => Facing::Down as usize * 4,
        }
    }

    pub fn balls_shown(&self) -> usize {
        match self.stage {
            Stage::Balls => (self.frame() / FRAMES_PER_BALL + 1).min(self.balls as u32) as usize,
            Stage::Machine => self.balls,
            _ => 0,
        }
    }

    /// The pattern frame while the machine runs; None shows the models' own first picture.
    pub fn machine_frame(&self) -> Option<u32> {
        (self.stage == Stage::Machine).then(|| self.frame())
    }

    /// One tick; the event a stage's end brings.
    pub fn advance(&mut self) -> Option<HealEvent> {
        let ticks = self.stage_ticks()?;
        self.tick += 1;
        if self.tick < ticks {
            return None;
        }
        self.tick = 0;
        match self.stage {
            Stage::Give => {
                self.stage = if self.balls > 0 {
                    Stage::Balls
                } else {
                    Stage::Machine
                };
                return Some(HealEvent::Taken);
            }
            Stage::Balls => self.stage = Stage::Machine,
            Stage::Machine => {
                self.stage = Stage::Result;
                return Some(HealEvent::Done);
            }
            Stage::Receive => self.stage = Stage::Bow,
            Stage::Bow => return Some(HealEvent::Bowed),
            Stage::Result => {}
        }
        None
    }

    /// The result line was read: the player takes the balls back.
    pub fn hand_back(&mut self) {
        if self.stage == Stage::Result {
            self.stage = Stage::Receive;
            self.tick = 0;
        }
    }
}

/// A texture pattern of lounge-heal.json: `[frame, texture]` keys, each texture holding until the next key.
pub fn pattern_texture(keys: &[[u32; 2]], frame: u32) -> usize {
    keys.iter()
        .rev()
        .find(|k| k[0] <= frame)
        .map_or(0, |k| k[1] as usize)
}

/// `chargeLine`: what the nurse says of a charge that is not full yet, in words and never the numbers behind it.
pub fn charge_line(progress: f64) -> &'static str {
    match progress {
        p if p < 0.2 => "회복 기계가 이제 막\n충전을 시작했습니다.",
        p if p < 0.5 => "회복 기계가 충전되고 있습니다.\n아직 절반은 되지 않았습니다.",
        p if p < 0.8 => "회복 기계가\n절반 넘게 충전됐습니다.",
        _ => "회복 기계가 거의 다 충전됐습니다.\n조금만 더 기다려 주십시오.",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `theHealMachineScreenBrightensWithTheCharge`'s picture choice.
    #[test]
    fn the_idle_screen_brightens_with_the_charge() {
        let pictures: Vec<usize> = [0.0, 0.49, 0.5, 0.99, 1.0, 1.5]
            .into_iter()
            .map(Healing::idle_monitor_picture)
            .collect();
        assert_eq!(pictures, [1, 1, 2, 2, 3, 3]);
    }

    /// One ball: PlayerGive 21, one ball 14 and the machine 73 frames at 30 Hz, then the result waits; the bow
    /// ends it 21 + 12 frames after the hand-back.
    #[test]
    fn the_heal_plays_its_stages_in_the_original_s_frames() {
        let mut h = Healing::new(1);
        let mut events = Vec::new();
        let mut ticks = 0;
        while h.is_running() {
            ticks += 1;
            if let Some(e) = h.advance() {
                events.push((ticks, e));
            }
            assert!(ticks < 1_000);
        }
        assert_eq!(
            events,
            [
                (42, HealEvent::Taken),
                (2 * (21 + 14 + 73), HealEvent::Done)
            ]
        );
        assert_eq!(h.advance(), None);
        assert_eq!(h.player_picture(), Some(5));
        h.hand_back();
        assert_eq!(h.player_picture(), Some(6));
        let mut ticks = 0;
        let bowed = loop {
            ticks += 1;
            if let Some(e) = h.advance() {
                break (ticks, e);
            }
        };
        assert_eq!(bowed, (2 * (21 + 8 + 4), HealEvent::Bowed));
    }

    #[test]
    fn balls_go_on_the_tray_one_by_one_and_the_nurse_bows() {
        let mut h = Healing::new(9);
        assert_eq!(h.balls, 6);
        assert_eq!((h.player_picture(), h.nurse_picture()), (Some(0), 4));
        for _ in 0..42 {
            h.advance();
        }
        assert_eq!(
            (h.stage, h.balls_shown(), h.nurse_picture()),
            (Stage::Balls, 1, 8)
        );
        for _ in 0..28 {
            h.advance();
        }
        assert_eq!(h.balls_shown(), 2);
        (h.stage, h.tick) = (Stage::Bow, 0);
        assert_eq!(h.nurse_picture(), BOW_PICTURE);
        assert_eq!(pattern_texture(&[[0, 0], [1, 1], [5, 2]], 4), 1);
    }
}
