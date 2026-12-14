//! `LoungeEscort`: the link counters' escort (docs/specs/2026-12-01-lounge-one-room.md), as the original's wireless
//! reception walks the player in (scr_seq_0004 _0ABA…_0C04, pinned e1d5a46) and back out (_0222, _0288, _02A0): a
//! sidestep to the counter gate, the gate opens (c_pc04_op), two steps, it closes, a step, the back door opens
//! (p_door_op), a step in, the player hides, the door closes and the field fades out. The screen opens then; closing it
//! plays the way out. No sound plays.

use super::{Event, Facing, Place, Service, Spot, Tile, Walker};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    /// One walking step, or the turn on the spot (WalkOnSpotNormalNorth), each a walking step's frames.
    Step(Facing),
    TurnOnSpot(Facing),
    GateOpening,
    GateClosing,
    DoorOpening,
    DoorClosing,
    /// The player hides or shows at once (SetInvisible, SetVisible).
    Hide,
    Show,
    FadeOut,
    Inside,
    FadeIn,
}

/// Both door animations run 10 frames (a/1/0/6 219, 220, 35, 36).
pub const DOOR_FRAMES: i32 = 10;
/// The gate turns 10° a frame (c_pc04_op).
pub const GATE_DEGREES_PER_FRAME: f64 = 10.0;
/// The back door's row; the escort walks the counter's column from the plaza row below the counter to it.
pub const DOOR_ROW: i32 = 2;

pub const GOING_IN: [Stage; 13] = [
    Stage::Step(Facing::Right),
    Stage::TurnOnSpot(Facing::Up),
    Stage::GateOpening,
    Stage::Step(Facing::Up),
    Stage::Step(Facing::Up),
    Stage::GateClosing,
    Stage::Step(Facing::Up),
    Stage::DoorOpening,
    Stage::Step(Facing::Up),
    Stage::Hide,
    Stage::DoorClosing,
    Stage::FadeOut,
    Stage::Inside,
];
pub const COMING_OUT: [Stage; 10] = [
    Stage::FadeIn,
    Stage::DoorOpening,
    Stage::Show,
    Stage::Step(Facing::Down),
    Stage::Step(Facing::Down),
    Stage::DoorClosing,
    Stage::GateOpening,
    Stage::Step(Facing::Down),
    Stage::Step(Facing::Down),
    Stage::GateClosing,
];

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Escort {
    pub service: Service,
    /// The counter's gate and door column: one east of the stand, as the sidestep (_0BDC) goes.
    pub column: i32,
    pub script: &'static [Stage],
    pub index: usize,
    /// Frames into a door or fade stage.
    pub frame: i32,
    /// The gate's and the door's animation frame, 0 closed … 9 open; they hold between stages.
    pub gate_frame: i32,
    pub door_frame: i32,
    pub hidden: bool,
}

impl Escort {
    pub fn stage(&self) -> Stage {
        self.script[self.index]
    }

    /// The gate or door at this stage's frame: opening counts up, closing down.
    fn pose(&mut self) {
        match self.stage() {
            Stage::GateOpening => self.gate_frame = self.frame,
            Stage::GateClosing => self.gate_frame = DOOR_FRAMES - 1 - self.frame,
            Stage::DoorOpening => self.door_frame = self.frame,
            Stage::DoorClosing => self.door_frame = DOOR_FRAMES - 1 - self.frame,
            _ => {}
        }
    }

    /// The escort's darkness this frame, 0…1, in the field fade's levels.
    pub fn darkness(&self) -> f64 {
        let level =
            |levels: &[i32]| f64::from(levels[(self.frame as usize).min(levels.len() - 1)]) / 16.0;
        match self.stage() {
            Stage::FadeOut => level(&Walker::FADE_OUT),
            Stage::Inside => 1.0,
            Stage::FadeIn => level(&Walker::FADE_IN),
            _ => 0.0,
        }
    }
}

impl Walker {
    /// After the receptionist's line: walk in through this counter. Only the link counters escort.
    pub fn start_escort(&mut self, spot: Spot) {
        if self.escort.is_some() || !matches!(spot.service, Service::Trade | Service::Battle) {
            return;
        }
        self.clear_route();
        self.escort = Some(Escort {
            service: spot.service,
            column: spot.stand.x + 1,
            script: &GOING_IN,
            index: 0,
            frame: 0,
            gate_frame: 0,
            door_frame: 0,
            hidden: false,
        });
        self.begin_escort_stage();
    }

    /// The link screen closed: walk back out from the door, facing down. A walk-in cut short walks out too, so it does
    /// not open the screen again. Without an escort, nothing changes.
    pub fn come_out(&mut self) {
        let Some(mut escort) = self.escort.clone().filter(|e| e.script == GOING_IN) else {
            return;
        };
        self.clear_route();
        escort.script = &COMING_OUT;
        escort.index = 0;
        escort.frame = 0;
        self.place = Place {
            tile: Tile::new(escort.column, DOOR_ROW),
            facing: Facing::Down,
        };
        self.escort = Some(escort);
        self.begin_escort_stage();
    }

    pub fn gate_angle(&self) -> f64 {
        f64::from(self.escort.as_ref().map_or(0, |e| e.gate_frame)) * GATE_DEGREES_PER_FRAME
    }

    pub fn door_frame(&self) -> i32 {
        self.escort.as_ref().map_or(0, |e| e.door_frame)
    }

    pub fn is_player_visible(&self) -> bool {
        !self.escort.as_ref().is_some_and(|e| e.hidden)
    }

    /// Drops any click route, arrow plan or step under way, for the escort taking over.
    fn clear_route(&mut self) {
        self.plan.clear();
        self.goal = None;
        self.destination = None;
        self.run_requested = false;
        self.step_from = None;
        self.step_frame = 0;
    }

    /// One frame of the escort; `EnteredLink` once the fade out ends.
    pub(super) fn advance_escort(&mut self) -> Option<Event> {
        let mut escort = self.escort.clone()?;
        match escort.stage() {
            Stage::Step(_) | Stage::TurnOnSpot(_) => {
                if !self.finish_escort_step() {
                    return None;
                }
            }
            Stage::GateOpening | Stage::GateClosing | Stage::DoorOpening | Stage::DoorClosing => {
                escort.frame += 1;
                if escort.frame < DOOR_FRAMES {
                    escort.pose();
                    self.escort = Some(escort);
                    return None;
                }
                self.escort = Some(escort);
            }
            Stage::FadeOut | Stage::FadeIn => {
                escort.frame += 1;
                let done = escort.frame >= Walker::FADE_OUT.len() as i32;
                self.escort = Some(escort);
                if !done {
                    return None;
                }
            }
            Stage::Inside | Stage::Hide | Stage::Show => return None,
        }
        self.next_escort_stage()
    }

    fn next_escort_stage(&mut self) -> Option<Event> {
        let mut escort = self.escort.clone()?;
        escort.index += 1;
        escort.frame = 0;
        if escort.index >= escort.script.len() {
            self.escort = None;
            return None;
        }
        let service = escort.service;
        self.escort = Some(escort);
        self.begin_escort_stage();
        (self.escort.as_ref().map(Escort::stage) == Some(Stage::Inside))
            .then_some(Event::EnteredLink(service))
    }

    /// Starts the current stage; the instant ones pass straight on.
    fn begin_escort_stage(&mut self) {
        let Some(mut escort) = self.escort.clone() else {
            return;
        };
        match escort.stage() {
            Stage::Step(facing) => self.start_escort_step(facing, true),
            Stage::TurnOnSpot(facing) => self.start_escort_step(facing, false),
            Stage::GateOpening | Stage::GateClosing | Stage::DoorOpening | Stage::DoorClosing => {
                escort.pose();
                self.escort = Some(escort);
            }
            Stage::Hide | Stage::Show => {
                escort.hidden = escort.stage() == Stage::Hide;
                self.escort = Some(escort);
                self.next_escort_stage();
            }
            Stage::FadeOut | Stage::Inside | Stage::FadeIn => {}
        }
    }

    /// An escort step: through the counter gate and the door, so it ignores the floor grid. `moves` false walks on
    /// the spot for a step's frames (WalkOnSpotNormalNorth).
    fn start_escort_step(&mut self, facing: Facing, moves: bool) {
        self.place.facing = facing;
        self.step_from = Some(self.place.tile);
        if moves {
            self.place.tile = self.place.tile.moved(facing);
        }
        self.running = false;
        self.cycle &= !1;
        self.still_frames = 0;
    }

    /// One frame of an escort step; true on the frame it ends.
    fn finish_escort_step(&mut self) -> bool {
        self.step_frame += 1;
        if self.step_frame < Self::FRAMES_PER_STEP {
            return false;
        }
        self.step_from = None;
        self.step_frame = 0;
        self.cycle = (self.cycle + 2) % 4;
        true
    }
}
