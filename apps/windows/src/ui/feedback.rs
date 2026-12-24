//! The battle pages that play something other than a move: switches (`HGSSSwitchTimeline`), balls
//! (`HGSSCaptureTimeline`), faints (`LocalFaintFeedback`), stat stages (`HGSSStatStageEffects`), weather, residual
//! damage and confusion (`LocalWeatherTimeline`, `LocalResidualTimeline`, `LocalConfusionTimeline`) and the fade
//! that ends a battle (`LocalBattleExitTimeline`).

use crate::battle::{ConfusionPhase, ResidualOrder, Step, Transition, WeatherPhase};
use crate::canvas::Point;
use std::f64::consts::PI;

/// `HGSSBattleLayout.playerTarget` and `opponentTarget`.
pub const PLAYER_TARGET: Point = (128.0, 220.0);
pub const OPPONENT_TARGET: Point = (384.0, 120.0);

/// `WaitButtonABTime 30` on the 30 Hz queue, and `UpdateHp`'s flicker and scroll.
const LEAD_IN: i64 = 15;
const BLINK: i64 = 17;
const HP: i64 = 18;

#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Switch(Transition),
    Capture {
        ball: String,
        success: bool,
        shakes: i64,
        /// A trainer knocked the ball away.
        deflected: bool,
    },
    /// The side that fainted (true: the player's).
    Faint(bool),
    /// The side and whether its stage rose.
    Stat(bool, bool),
    Weather(WeatherPhase),
    Residual(ResidualOrder),
    Confusion(bool, ConfusionPhase),
    /// `fadesBattleOut`.
    Exit,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Feedback {
    pub kind: Kind,
    /// The common battle animation this page plays and whether the player's side acts.
    pub animation: Option<(i64, bool)>,
    /// Its length once a worker simulated it.
    pub frames: Option<i64>,
}

/// A ball on the stage.
#[derive(Clone, Debug, PartialEq)]
pub struct Ball {
    /// Item id; `None` is the ball the switching Pokémon was caught in.
    pub item: Option<String>,
    pub cell: usize,
    pub point: Point,
    /// Clockwise degrees about the ball's bottom.
    pub angle: f64,
    pub opacity: f64,
    /// The catch locked it (darkened).
    pub locked: bool,
    /// Thrown balls have a shadow on the ground.
    pub shadow: bool,
}

/// What one tick shows over the page's sides. Pairs are (player, opponent) by `side(player)`.
#[derive(Clone, Debug, PartialEq)]
pub struct Look {
    pub opacity: [f64; 2],
    pub hud_x: [f64; 2],
    pub dy: [f64; 2],
    pub scale: [f64; 2],
    /// RGB555 and the amount it covers the picture.
    pub tint: [Option<(u16, f64)>; 2],
    /// The `HGSSPokemonEntry` tick.
    pub entry: [Option<i64>; 2],
    pub ball: Option<(bool, Ball)>,
    /// The recall beam's side and opacity.
    pub beam: Option<(bool, f64)>,
    /// The ring of sparks: its side, count, distance and opacity.
    pub flash: Option<(bool, u32, f64, f64)>,
    pub sparkle: f64,
    /// 0…1 of the way from the page's first HP to its last.
    pub hp: f64,
    /// The common animation's frame.
    pub animation: Option<i64>,
    /// The line is not up yet.
    pub blank: bool,
    /// The whole battle under black.
    pub black: f64,
    /// `HGSSStatStageEffects`: the side, whether it rises and the frame.
    pub stat: Option<(bool, bool, i64)>,
}

impl Default for Look {
    fn default() -> Look {
        Look {
            opacity: [1.0; 2],
            hud_x: [0.0; 2],
            dy: [0.0; 2],
            scale: [1.0; 2],
            tint: [None; 2],
            entry: [None; 2],
            ball: None,
            beam: None,
            flash: None,
            sparkle: 0.0,
            hp: 1.0,
            animation: None,
            blank: false,
            black: 0.0,
            stat: None,
        }
    }
}

/// The index of a side in `Look`'s pairs.
pub fn side(player: bool) -> usize {
    usize::from(!player)
}

/// A HUD fully off its edge of the screen.
pub fn hud_out(player: bool) -> f64 {
    if player { 256.0 } else { -256.0 }
}

impl Look {
    /// The side has left the field.
    pub fn leave(&mut self, player: bool) {
        self.opacity[side(player)] = 0.0;
        self.hud_x[side(player)] = hud_out(player);
    }
}

fn pixel(v: f64) -> f64 {
    (v / 2.0).floor() * 2.0
}

/// The thrown ball's spin: eight cells over 24 ticks.
fn spin(tick: i64) -> usize {
    let mut local = tick.rem_euclid(24);
    for (cell, frames) in [2, 2, 6, 2, 2, 2, 6, 2].into_iter().enumerate() {
        if local < frames {
            return cell;
        }
        local -= frames;
    }
    0
}

fn weather_animation(kind: &str) -> Option<i64> {
    match kind {
        "rain" => Some(19),
        "hail" => Some(20),
        "sandstorm" => Some(21),
        "sun" => Some(22),
        _ => None,
    }
}

/// The capture's phase lengths.
struct Throw {
    throw: i64,
    open: i64,
    absorb: i64,
    close: i64,
    fall: i64,
    shake: i64,
    shakes: i64,
    outcome: i64,
}

impl Throw {
    fn new(ball: &str, success: bool, shakes: i64, reduced: bool) -> Throw {
        Throw {
            throw: if reduced { 6 } else { 24 },
            // The Master Ball's NANR sequence holds its open cells longer.
            open: match (reduced, ball) {
                (true, _) => 4,
                (false, "masterBall") => 46,
                _ => 23,
            },
            absorb: if reduced { 6 } else { 24 },
            close: if reduced { 4 } else { 10 },
            fall: if reduced { 4 } else { 36 },
            shake: if reduced { 6 } else { 36 },
            shakes: if success { 3 } else { shakes.clamp(0, 3) },
            outcome: if reduced { 12 } else { 40 },
        }
    }
    fn shake_start(&self) -> i64 {
        self.throw + self.open + self.absorb + self.close + self.fall
    }
    fn outcome_start(&self) -> i64 {
        self.shake_start() + self.shakes * self.shake
    }
}

impl Feedback {
    /// The feedback of an engine step in `playLocalDamageStep`'s order; `None` for a move, experience, defeat or
    /// plain page.
    pub fn of(step: &Step) -> Option<Feedback> {
        let new = |kind, animation| {
            Some(Feedback {
                kind,
                animation,
                frames: None,
            })
        };
        if let Some((kind, phase)) = &step.weather {
            return match phase {
                WeatherPhase::Ends => None,
                // The player's battler is both actor and target.
                WeatherPhase::Continues | WeatherPhase::Starts => new(
                    Kind::Weather(phase.clone()),
                    weather_animation(kind).map(|a| (a, true)),
                ),
                _ => new(Kind::Weather(phase.clone()), None),
            };
        }
        if let Some((player, phase)) = step.confusion {
            let animation = (phase != ConfusionPhase::SelfHit).then_some((6, player));
            return new(Kind::Confusion(player, phase), animation);
        }
        if let Some((animation, player, order)) = step.residual {
            // Leech Seed animates from the seeder to the seeded side.
            let actor = player != (order == ResidualOrder::DrainBeforeMessage);
            return new(Kind::Residual(order), Some((animation, actor)));
        }
        if step.defeat_stage.is_some() {
            return None;
        }
        if let Some(transition) = step.transition {
            return new(Kind::Switch(transition), None);
        }
        if let Some(ball) = &step.deflected_ball {
            let kind = Kind::Capture {
                ball: ball.clone(),
                success: false,
                shakes: 0,
                deflected: true,
            };
            return new(kind, None);
        }
        if let Some(c) = &step.capture {
            let kind = Kind::Capture {
                ball: c.ball.clone(),
                success: c.success,
                shakes: c.shakes as i64,
                deflected: false,
            };
            return new(kind, None);
        }
        if let Some(player) = step.fainted_side_is_player {
            return new(Kind::Faint(player), None);
        }
        if let Some(c) = step.stat_change.as_ref().filter(|c| c.amount != 0) {
            return new(Kind::Stat(c.is_player, c.amount > 0), None);
        }
        None
    }

    /// The page moves on by itself once it has played.
    pub fn flows(&self) -> bool {
        matches!(
            self.kind,
            Kind::Switch(_) | Kind::Capture { .. } | Kind::Exit
        )
    }

    /// Ticks per second.
    pub fn rate(&self) -> f64 {
        match self.kind {
            Kind::Weather(_) | Kind::Residual(_) | Kind::Confusion(..) => 30.0,
            _ => 60.0,
        }
    }

    /// The animation's frames: one while a worker still simulates it, so its first frame holds.
    fn length(&self) -> i64 {
        self.frames.unwrap_or(i64::from(self.animation.is_some()))
    }

    /// Ticks; `entry` is the sent-out Pokémon's entry animation length.
    pub fn duration(&self, reduced: bool, entry: i64) -> i64 {
        let frames = self.length();
        match &self.kind {
            Kind::Switch(Transition::SendOut(_)) => {
                if reduced {
                    18
                } else {
                    (64 + entry).max(90)
                }
            }
            Kind::Switch(_) if reduced => 12,
            Kind::Switch(Transition::Recall(_)) => 48,
            Kind::Switch(Transition::ForcedExit(_)) => 24,
            Kind::Capture {
                ball,
                success,
                shakes,
                deflected,
            } => {
                let t = Throw::new(ball, *success, *shakes, reduced);
                if *deflected {
                    t.throw + if reduced { 4 } else { 10 }
                } else {
                    t.outcome_start() + t.outcome
                }
            }
            Kind::Faint(_) => {
                if reduced {
                    1
                } else {
                    48
                }
            }
            Kind::Stat(..) => 37,
            Kind::Exit => {
                if reduced {
                    1
                } else {
                    24
                }
            }
            _ if reduced => 8,
            Kind::Weather(WeatherPhase::Damage(_)) => LEAD_IN + BLINK + HP,
            Kind::Weather(WeatherPhase::Heal(_)) => HP + LEAD_IN,
            // The first page of weather waits after its animation like the others wait before it.
            Kind::Weather(_) => LEAD_IN + frames,
            // Every order plays the animation, one message wait and the scroll.
            Kind::Residual(_) => LEAD_IN + frames + HP,
            Kind::Confusion(_, ConfusionPhase::SelfHit) => LEAD_IN + BLINK + HP,
            Kind::Confusion(_, ConfusionPhase::Active) => LEAD_IN + frames,
            Kind::Confusion(_, ConfusionPhase::Inflicted) => frames,
        }
    }

    /// The page at `tick`; at or past `duration` it is settled.
    pub fn look(&self, requested: i64, reduced: bool, entry: i64) -> Look {
        let duration = self.duration(reduced, entry);
        let tick = requested.clamp(0, duration);
        let mut look = Look::default();
        // The HP moves evenly over a reduced page.
        let even = tick as f64 / duration.max(1) as f64;
        let scroll = |start: i64| {
            if reduced {
                even
            } else {
                ((tick - start) as f64 / HP as f64).clamp(0.0, 1.0)
            }
        };
        // ov12_0225FF80: six toggles with a two-tick delay.
        let flicker = |look: &mut Look, player: bool| {
            let age = tick - LEAD_IN;
            if !reduced && (0..BLINK - 1).contains(&age) && (age / 3) % 2 == 0 {
                look.opacity[side(player)] = 0.0;
            }
        };
        let plays = |start: i64| {
            let age = tick - start;
            (!reduced && (0..self.length()).contains(&age)).then_some(age)
        };
        match &self.kind {
            Kind::Switch(transition) => switch(&mut look, *transition, tick, duration, reduced),
            Kind::Capture {
                ball,
                success,
                shakes,
                deflected,
            } => {
                let t = Throw::new(ball, *success, *shakes, reduced);
                capture(
                    &mut look, &t, ball, *success, *deflected, tick, duration, reduced,
                );
            }
            Kind::Faint(player) => {
                let i = side(*player);
                let gone = if reduced {
                    1.0
                } else {
                    (tick as f64 / 30.0).min(1.0)
                };
                let hud = if reduced {
                    1.0
                } else {
                    ((tick - 30) as f64 / 18.0).clamp(0.0, 1.0)
                };
                look.opacity[i] = 1.0 - gone;
                look.dy[i] = (12.0 * gone).floor() * 2.0;
                look.hud_x[i] = pixel(256.0 * hud) * hud_out(*player).signum();
            }
            Kind::Stat(player, up) => {
                look.blank = tick < duration;
                look.stat =
                    (tick < duration).then_some((*player, *up, if reduced { 18 } else { tick }));
            }
            Kind::Weather(WeatherPhase::Damage(player)) => {
                look.hp = scroll(LEAD_IN + BLINK);
                flicker(&mut look, *player);
            }
            Kind::Weather(WeatherPhase::Heal(_)) => {
                look.hp = scroll(0);
                look.blank = !reduced && tick < HP;
            }
            Kind::Weather(phase) => {
                let first = *phase == WeatherPhase::Starts;
                look.animation = plays(if first { 0 } else { LEAD_IN });
                look.blank = first && look.animation.is_some();
            }
            Kind::Residual(order) => {
                let frames = self.length();
                let (animation, hp, message) = match order {
                    ResidualOrder::MessageFirst => (LEAD_IN, LEAD_IN + frames, 0),
                    ResidualOrder::AnimationFirst => (0, frames + LEAD_IN, frames),
                    ResidualOrder::DrainBeforeMessage => (0, frames, frames + HP),
                };
                look.hp = scroll(hp);
                look.blank = !reduced && tick < message;
                look.animation = plays(animation);
            }
            Kind::Confusion(player, ConfusionPhase::SelfHit) => {
                look.hp = scroll(LEAD_IN + BLINK);
                flicker(&mut look, *player);
            }
            Kind::Confusion(_, phase) => {
                let inflicted = *phase == ConfusionPhase::Inflicted;
                look.blank = inflicted && tick < duration;
                look.animation = if reduced {
                    // Reduced motion holds the middle frame.
                    self.frames.filter(|_| tick < duration).map(|f| f / 2)
                } else {
                    plays(if inflicted { 0 } else { LEAD_IN })
                };
            }
            Kind::Exit => look.black = even,
        }
        look
    }
}

/// `HGSSSwitchTimeline.frame`.
fn switch(look: &mut Look, transition: Transition, tick: i64, duration: i64, reduced: bool) {
    let (Transition::Recall(player) | Transition::ForcedExit(player) | Transition::SendOut(player)) =
        transition;
    let i = side(player);
    let center = if player {
        PLAYER_TARGET
    } else {
        OPPONENT_TARGET
    };
    let t = tick as f64;
    let last = if tick == duration { 1.0 } else { 0.0 };
    let progress = t / duration as f64;
    let hud = match transition {
        Transition::Recall(_) => {
            let shrink = if reduced {
                progress
            } else {
                ((t - 8.0) / 24.0).clamp(0.0, 1.0)
            };
            look.opacity[i] = if tick >= duration { 0.0 } else { 1.0 - shrink };
            if reduced {
                last
            } else {
                look.scale[i] = (1.0 - shrink).max(0.02);
                look.tint[i] = Some((31, (t / 12.0).min(1.0)));
                look.beam = Some((player, (shrink * PI).sin())).filter(|b| b.1 > 1e-9);
                ((t - 36.0) / 12.0).clamp(0.0, 1.0)
            }
        }
        // subscript_0091_ForceSwitchOrFlee deletes the picture first, then slides the HUD out.
        Transition::ForcedExit(_) => {
            look.opacity[i] = 0.0;
            if reduced { last } else { progress }
        }
        Transition::SendOut(_) => {
            let release = if reduced {
                (t - 6.0) / 6.0
            } else {
                (t - 40.0) / 24.0
            }
            .clamp(0.0, 1.0);
            look.opacity[i] = release;
            let (flown, opens, gone) = if reduced { (0, 6, 12) } else { (24, 34, 56) };
            if tick < gone {
                let flight = if reduced { 1.0 } else { (t / 24.0).min(1.0) };
                let start = if player {
                    (-24.0, 268.0)
                } else {
                    (536.0, 40.0)
                };
                let arc = if reduced {
                    0.0
                } else {
                    (flight * PI).sin() * 64.0
                };
                let shut = if reduced { 6 } else { 40 };
                let ball = Ball {
                    item: None,
                    cell: if tick < flown {
                        spin(tick)
                    } else if tick < opens {
                        8
                    } else {
                        9
                    },
                    point: (
                        start.0 + (center.0 - start.0) * flight,
                        start.1 + (center.1 - start.1) * flight - arc,
                    ),
                    angle: 0.0,
                    opacity: if tick < shut { 1.0 } else { 1.0 - release },
                    locked: false,
                    shadow: false,
                };
                look.ball = Some((player, ball));
            }
            if reduced {
                f64::from(tick < 12)
            } else {
                look.scale[i] = release.max(0.02);
                look.tint[i] = Some((0x7FFF, 1.0 - release));
                let flash = (release * PI).sin() * 0.8;
                look.flash =
                    Some((player, 10, 16.0 + (1.0 - flash) * 28.0, flash)).filter(|f| f.3 > 1e-9);
                look.entry[i] = (tick >= 64).then_some(tick - 64);
                1.0 - ((t - 72.0) / 18.0).clamp(0.0, 1.0)
            }
        }
    };
    look.hud_x[i] = pixel(hud * hud_out(player));
}

/// `HGSSCaptureTimeline.visual`.
#[allow(clippy::too_many_arguments)]
fn capture(
    look: &mut Look,
    t: &Throw,
    item: &str,
    success: bool,
    deflected: bool,
    tick: i64,
    duration: i64,
    reduced: bool,
) {
    let foe = side(false);
    let mut ball = Ball {
        item: Some(item.to_owned()),
        cell: 0,
        point: (384.0, 168.0),
        angle: 0.0,
        opacity: 1.0,
        locked: false,
        shadow: true,
    };
    let share = |local: i64, frames: i64| local as f64 / frames as f64;
    let ring = |amount: f64| Some((false, 8, 18.0 + 26.0 * amount, amount));
    let mut local = tick - t.throw;
    let opened = t.throw + t.open;
    let absorbed = opened + t.absorb;
    if local < 0 {
        let p = share(tick, t.throw);
        ball.point = if reduced {
            OPPONENT_TARGET
        } else {
            (32.0 + 352.0 * p, 242.0 - 122.0 * p - (p * PI).sin() * 100.0)
        };
        ball.cell = if reduced { 0 } else { spin(tick) };
    } else if deflected {
        // ov07_0223308C targets DS (60, 180) over ten ticks with a 12-pixel arc.
        let p = share(local, duration - t.throw).min(1.0);
        ball.point = OPPONENT_TARGET;
        if !reduced {
            ball.point.0 += (120.0 - 384.0) * p;
            ball.point.1 += (360.0 - 120.0) * p - 24.0 * (PI * p).sin();
            ball.cell = ((local / 2) % 8) as usize;
        }
        ball.opacity = if tick >= duration { 0.0 } else { 1.0 };
    } else if tick < opened {
        ball.point.1 = 120.0;
        ball.cell = match local {
            _ if reduced => 9,
            0..10 => 0,
            10..20 => 8,
            _ => 9,
        };
        if !reduced {
            look.flash = ring((share(local, t.open) * PI).sin() * 0.5).filter(|f| f.3 > 1e-9);
        }
    } else if tick < absorbed {
        let p = share(tick - opened, t.absorb);
        ball.point.1 = 120.0;
        ball.cell = 9;
        if !reduced {
            look.scale[foe] = (1.0 - p).max(0.02);
        }
        look.opacity[foe] = 1.0 - p;
        look.tint[foe] = Some((0x7FFF, (p * 3.0).min(1.0)));
    } else {
        look.opacity[foe] = 0.0;
        local = tick - absorbed;
        if local < t.close {
            ball.point.1 = 120.0;
            ball.cell = if local < t.close / 2 { 8 } else { 0 };
        } else if tick < t.shake_start() {
            // Drop, contact and two diminishing bounces.
            let p = share(local - t.close, t.fall);
            if !reduced && p < 0.5 {
                ball.point.1 = 120.0 + 48.0 * (p * 2.0).powi(2);
            } else if !reduced {
                ball.point.1 = 168.0 - ((p - 0.5) * 4.0 * PI).sin().abs() * 28.0 * (1.0 - p);
            }
        } else if tick < t.outcome_start() {
            let offset = (tick - t.shake_start()) % t.shake;
            if !reduced && offset < 24 {
                let swing = (share(offset, 24) * 2.0 * PI).sin();
                ball.angle = swing * 24.0;
                ball.point.0 += (swing * 3.0).floor() * 2.0;
            }
        } else {
            let p = share(tick - t.outcome_start(), t.outcome).min(1.0);
            if success {
                ball.locked = p >= 0.3;
                if !reduced {
                    look.sparkle = (1.0 - (p - 0.55).abs() * 3.0).max(0.0);
                }
                ball.opacity = if tick >= duration { 0.0 } else { 1.0 };
            } else {
                ball.cell = if p < 0.5 { 9 } else { 0 };
                ball.opacity = (1.0 - p * 2.0).max(0.0);
                look.opacity[foe] = (p * 2.0).min(1.0);
                look.tint[foe] = Some((0x7FFF, (1.0 - p * 2.0).max(0.0)));
                if !reduced {
                    look.scale[foe] = p.max(0.02);
                    look.flash = ring((p * PI).sin() * 0.65).filter(|f| f.3 > 1e-9);
                }
            }
        }
    }
    look.ball = (ball.opacity > 0.0).then_some((false, ball));
}

#[cfg(test)]
mod tests {
    use super::*;

    fn feedback(kind: Kind) -> Feedback {
        Feedback {
            kind,
            animation: None,
            frames: None,
        }
    }

    fn ball(look: &Look) -> &Ball {
        &look.ball.as_ref().expect("a ball").1
    }

    #[test]
    fn a_switch_recalls_then_sends_out() {
        let recall = feedback(Kind::Switch(Transition::Recall(true)));
        assert_eq!(recall.duration(false, 0), 48);
        let middle = recall.look(20, false, 0);
        assert_eq!((middle.opacity[0], middle.scale[0]), (0.5, 0.5));
        assert_eq!(middle.beam.map(|b| b.0), Some(true));
        let end = recall.look(48, false, 0);
        assert_eq!((end.opacity[0], end.hud_x[0]), (0.0, 256.0));
        assert_eq!((end.opacity[1], end.hud_x[1]), (1.0, 0.0));
        let out = feedback(Kind::Switch(Transition::SendOut(false)));
        assert_eq!(out.duration(false, 0), 90);
        assert_eq!(out.duration(false, 40), 104);
        let start = out.look(0, false, 0);
        assert_eq!((start.opacity[1], start.hud_x[1]), (0.0, -256.0));
        assert_eq!(ball(&start).point, (536.0, 40.0));
        assert_eq!(ball(&out.look(30, false, 0)).cell, 8);
        assert_eq!(out.look(70, false, 0).entry[1], Some(6));
        let end = out.look(90, false, 0);
        assert_eq!(
            (end.opacity[1], end.hud_x[1], end.scale[1]),
            (1.0, 0.0, 1.0)
        );
        assert!(end.ball.is_none());
        let forced = feedback(Kind::Switch(Transition::ForcedExit(true)));
        assert_eq!(forced.look(12, false, 0).opacity[0], 0.0);
        assert_eq!(forced.look(12, false, 0).hud_x[0], 128.0);
        assert_eq!(out.duration(true, 40), 18);
        assert_eq!(out.look(18, true, 0).opacity[1], 1.0);
    }

    #[test]
    fn a_ball_catches_breaks_open_or_is_knocked_away() {
        let throw = |item: &str, success, shakes, deflected| {
            feedback(Kind::Capture {
                ball: item.into(),
                success,
                shakes,
                deflected,
            })
        };
        let caught = throw("pokeBall", true, 4, false);
        // 24 + 23 + 24 + 10 + 36, three shakes of 36 and the 40-tick outcome.
        assert_eq!(caught.duration(false, 0), 265);
        assert_eq!(
            throw("masterBall", true, 4, false).duration(false, 0),
            265 + 23
        );
        assert_eq!(ball(&caught.look(24, false, 0)).point, (384.0, 120.0));
        assert_eq!(caught.look(71, false, 0).opacity[1], 0.0);
        assert_eq!(ball(&caught.look(117, false, 0)).point.1, 168.0);
        assert!(ball(&caught.look(123, false, 0)).angle > 23.0);
        assert!(ball(&caught.look(250, false, 0)).locked);
        let end = caught.look(265, false, 0);
        assert_eq!((end.opacity[1], end.ball), (0.0, None));
        let failed = throw("pokeBall", false, 1, false);
        assert_eq!(failed.duration(false, 0), 117 + 36 + 40);
        let end = failed.look(193, false, 0);
        assert_eq!((end.opacity[1], end.scale[1], end.ball), (1.0, 1.0, None));
        let knocked = throw("pokeBall", false, 0, true);
        assert_eq!(knocked.duration(false, 0), 34);
        assert_eq!(knocked.look(30, false, 0).opacity[1], 1.0);
        assert!(knocked.look(34, false, 0).ball.is_none());
    }

    #[test]
    fn a_faint_sinks_then_the_hud_leaves() {
        let faint = feedback(Kind::Faint(false));
        let sinking = faint.look(15, false, 0);
        assert_eq!((sinking.opacity[1], sinking.dy[1]), (0.5, 12.0));
        assert_eq!(sinking.hud_x[1], 0.0);
        let end = faint.look(48, false, 0);
        assert_eq!((end.opacity[1], end.hud_x[1]), (0.0, -256.0));
        assert_eq!(faint.look(1, true, 0).opacity[1], 0.0);
    }

    #[test]
    fn residual_pages_follow_their_subscript_order() {
        let page = |order| Feedback {
            frames: Some(40),
            ..feedback(Kind::Residual(order))
        };
        for (order, message, animation, hp) in [
            (ResidualOrder::MessageFirst, 0, 15, 55),
            (ResidualOrder::AnimationFirst, 40, 0, 55),
            (ResidualOrder::DrainBeforeMessage, 58, 0, 40),
        ] {
            let p = page(order);
            assert_eq!(p.duration(false, 0), 73, "{order:?}");
            assert!(!p.look(message, false, 0).blank);
            assert!(message == 0 || p.look(message - 1, false, 0).blank);
            assert_eq!(p.look(animation, false, 0).animation, Some(0));
            assert_eq!(p.look(hp, false, 0).hp, 0.0);
            assert_eq!(p.look(hp + 9, false, 0).hp, 0.5);
        }
        assert_eq!(page(ResidualOrder::MessageFirst).look(4, true, 0).hp, 0.5);
    }

    #[test]
    fn weather_and_confusion_hits_flicker_before_the_hp_scrolls() {
        for kind in [
            Kind::Weather(WeatherPhase::Damage(true)),
            Kind::Confusion(true, ConfusionPhase::SelfHit),
        ] {
            let f = feedback(kind);
            assert_eq!(f.duration(false, 0), 50);
            assert_eq!(f.look(15, false, 0).opacity[0], 0.0);
            assert_eq!(f.look(18, false, 0).opacity[0], 1.0);
            assert_eq!(f.look(32, false, 0).hp, 0.0);
            assert_eq!(f.look(50, false, 0).hp, 1.0);
        }
        let start = Feedback {
            frames: Some(30),
            ..feedback(Kind::Weather(WeatherPhase::Starts))
        };
        assert!(start.look(0, false, 0).blank && !start.look(30, false, 0).blank);
    }
}
