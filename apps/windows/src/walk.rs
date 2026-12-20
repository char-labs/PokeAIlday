//! macOS `FloatingPetPanel` walking (`PetRoam`, `WindowEdgeWalk`, the fall and the hop), in screen pixels with y
//! growing down. Windows has no Dock, so the Dock climb is left out: the floor is the work area's bottom, above the
//! taskbar. Only window rectangles are read, never titles or pixels.

use crate::pokemon::Random;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rect {
    pub left: f64,
    pub top: f64,
    pub right: f64,
    pub bottom: f64,
}

impl Rect {
    pub fn width(&self) -> f64 {
        self.right - self.left
    }
    pub fn height(&self) -> f64 {
        self.bottom - self.top
    }
    fn mid_x(&self) -> f64 {
        (self.left + self.right) / 2.0
    }
}

/// Another app's window, front to back as `EnumWindows` lists them.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Target {
    pub id: isize,
    pub bounds: Rect,
}

/// `WindowEdgeWalk.minimumFootholdHeight` in points: lower windows are strips, not surfaces.
pub const MINIMUM_FOOTHOLD_HEIGHT: f64 = 60.0;

/// `PetRoam`: legs of 120–300 points at 30 points a second.
#[derive(Clone, Debug)]
struct Roam {
    x: f64,
    distance: f64,
    destination: Option<f64>,
    right: Option<bool>,
}

impl Roam {
    fn new(x: f64) -> Roam {
        Roam {
            x,
            distance: 0.0,
            destination: None,
            right: None,
        }
    }

    fn advance(
        &mut self,
        range: (f64, f64),
        step: f64,
        drop: Option<(f64, f64)>,
        k: f64,
        random: &mut Random,
    ) -> f64 {
        let movement = drop.unwrap_or(range);
        self.x = self.x.clamp(movement.0, movement.1);
        if let Some(d) = self.destination {
            self.destination = Some(d.clamp(movement.0, movement.1));
        }
        if self.destination.is_none_or(|d| d == self.x) {
            let minimum = 120.0 * k;
            let (left, right) = (self.x - range.0, range.1 - self.x);
            let go_left = if left >= minimum && right >= minimum {
                random.next(2) == 0
            } else {
                left > right
            };
            let available = if go_left { left } else { right };
            let length = (120.0 + random.next(181) as f64) * k;
            let edge = if go_left { range.0 } else { range.1 };
            let fall = if go_left { movement.0 } else { movement.1 };
            self.destination = Some(if length >= available {
                // `missesWindowEdge`: two times in five a leg that reaches the end steps off it.
                if edge != fall && random.next(5) < 2 {
                    fall
                } else {
                    edge
                }
            } else if go_left {
                self.x - length
            } else {
                self.x + length
            });
        }
        let Some(destination) = self.destination else {
            return self.x;
        };
        let delta = destination - self.x;
        let moved = delta.abs().min(step);
        if moved > 0.0 {
            self.right = Some(delta > 0.0);
        }
        self.x = if moved >= delta.abs() {
            destination
        } else {
            self.x + moved.copysign(delta)
        };
        self.distance += moved;
        self.x
    }
}

/// `WindowEdgeWalk.support`: the window origins whose body stands on the exposed part of `target`'s top edge.
fn support(
    target: &Target,
    foreground: &[Target],
    centre: f64,
    area: Rect,
    body: Rect,
) -> Option<(f64, f64)> {
    let edge = target.bounds.top;
    if edge > area.bottom || edge - body.bottom + body.top < area.top {
        return None;
    }
    let mut left = target.bounds.left.max(area.left);
    let mut right = target.bounds.right.min(area.right);
    for window in foreground
        .iter()
        .filter(|w| w.bounds.bottom > edge && w.bounds.top <= edge)
    {
        let b = window.bounds;
        if b.left < centre && centre < b.right {
            return None;
        }
        if b.right <= centre {
            left = left.max(b.right);
        }
        if b.left >= centre {
            right = right.min(b.left);
        }
    }
    let (first, last) = (left - body.left, right - body.right);
    (last - first >= 12.0).then_some((first, last))
}

/// `WindowEdgeWalk.dropRange`: at a real window end the pet may step past it, if it fits on the display.
fn drop_range(bounds: Rect, supported: (f64, f64), body: Rect, area: Rect) -> (f64, f64) {
    let left_drop = bounds.left - body.mid_x() - 1.0;
    let right_drop = bounds.right - body.mid_x() + 1.0;
    let left = if supported.0 == bounds.left - body.left && left_drop + body.left >= area.left {
        left_drop
    } else {
        supported.0
    };
    let right = if supported.1 == bounds.right - body.right && right_drop + body.right <= area.right
    {
        right_drop
    } else {
        supported.1
    };
    (left, right)
}

/// A hop (`DockJump` on level ground, 28 points high): its lift after `t` seconds, and whether it is over.
const CROUCH: f64 = 0.08;
const HOP_AIR: f64 = 0.4;

/// `FloatingPetPanel.leapSpeed`: take-off speed (points a second) of a leap off a window edge, rising a Dock jump's
/// 18 points above the edge at the fall's 900 points/s² gravity.
const LEAP_SPEED: f64 = 180.0;
/// `DockJump.takeOffAngle`, in degrees.
const TAKE_OFF_ANGLE: f64 = 60.0;

fn hop_lift(t: f64, k: f64) -> f64 {
    let air = ((t - CROUCH) / HOP_AIR).clamp(0.0, 1.0);
    // Level ground: the peak is halfway, 28 points up.
    28.0 * k * (1.0 - (1.0 - 2.0 * air.min(1.0 - air)).powi(2))
}

/// `hopPace(at:)`: the walking speed eases off while crouching and rises to π + 1 at the top.
fn hop_pace(t: f64) -> f64 {
    if t < CROUCH {
        1.0 - 0.6 * (std::f64::consts::PI * t / CROUCH).sin()
    } else {
        1.0 + std::f64::consts::PI
            * (std::f64::consts::PI * ((t - CROUCH) / HOP_AIR).min(1.0)).sin()
    }
}

#[derive(Clone, Debug)]
enum Motion {
    /// Falling at this many pixels a second.
    Fall(f64),
    Floor(Roam),
    Edge(isize, Roam),
}

/// What one step sees: the pet's work area, its visible body inside the window (feet `gap` above the bottom), the
/// window's origin, the other windows and the pixels per point.
pub struct Scene<'a> {
    pub area: Rect,
    pub body: Rect,
    pub origin: (f64, f64),
    pub windows: &'a [Target],
    pub k: f64,
    /// An agent is working: the pet walks only then, as on macOS (`isRoamingActive`).
    pub roaming: bool,
}

pub struct Walker {
    motion: Motion,
    hop: Option<f64>,
    next_hop: Option<f64>,
    /// When the last hop started, kept past landing for `PetJump`'s squash.
    jumped: Option<f64>,
    /// The edge the pet stood on when its size changed, which it may still land on.
    foothold: Option<f64>,
    /// Sideways speed (pixels a second) of a leap off a window edge, and when it leaves the ground after its crouch.
    drift: f64,
    take_off: Option<f64>,
    random: Random,
}

impl Walker {
    /// Walking was just allowed (or the pet let go of): it drops onto whatever is below.
    pub fn new(seed: u64) -> Walker {
        Walker {
            motion: Motion::Fall(0.0),
            hop: None,
            next_hop: None,
            jumped: None,
            foothold: None,
            drift: 0.0,
            take_off: None,
            random: Random(seed),
        }
    }

    /// The pet was dropped or resized: fall again, possibly onto `foothold`.
    pub fn fall(&mut self, foothold: Option<f64>) {
        self.foothold = foothold.or(self.foothold);
        self.motion = Motion::Fall(0.0);
        self.hop = None;
        self.drift = 0.0;
        self.take_off = None;
    }

    /// 2026-12-14 request (spec 2026-12-14-window-edge-leap): a pet walking off a window's edge leaps outward along a
    /// parabola instead of dropping straight down. It crouches, takes off at `TAKE_OFF_ANGLE`, and keeps moving
    /// outward until it lands on a window, the taskbar's edge or the floor.
    fn leap(&mut self, right: bool, now: f64, k: f64) {
        self.motion = Motion::Fall(-LEAP_SPEED * k);
        self.drift =
            if right { 1.0 } else { -1.0 } * LEAP_SPEED * k / TAKE_OFF_ANGLE.to_radians().tan();
        self.take_off = Some(now + CROUCH);
        self.jumped = Some(now);
        self.hop = None;
    }

    /// The window the pet stands on, if any.
    pub fn standing_on(&self) -> Option<isize> {
        match self.motion {
            Motion::Edge(id, _) => Some(id),
            _ => None,
        }
    }

    pub fn facing_right(&self) -> Option<bool> {
        match &self.motion {
            Motion::Floor(roam) | Motion::Edge(_, roam) => roam.right,
            _ => None,
        }
    }

    /// `PetJump.scale(at:)` while a hop and its landing play: width and height.
    pub fn squash(&self, now: f64) -> Option<(f64, f64)> {
        let t = now - self.jumped?;
        (t < CROUCH + HOP_AIR + 0.18).then(|| crate::pet_layout::jump_scale(t, CROUCH, HOP_AIR))
    }

    /// Whether a timer must keep stepping (`shouldStep`).
    pub fn moving(&self, roaming: bool) -> bool {
        match self.motion {
            Motion::Fall(_) => true,
            Motion::Floor(_) | Motion::Edge(..) => roaming,
        }
    }

    fn pace(&mut self, roam: &Roam, now: f64) -> f64 {
        if let Some(start) = self.hop {
            if now - start < CROUCH + HOP_AIR {
                return hop_pace(now - start);
            }
            self.hop = None;
        }
        let interval = |r: &mut Random| 8.0 + r.next(13) as f64;
        let Some(next) = self.next_hop else {
            self.next_hop = Some(now + interval(&mut self.random));
            return 1.0;
        };
        let room = roam.destination.map_or(0.0, |d| (d - roam.x).abs());
        if now < next || roam.right.is_none() || room < 30.0 * 3.0 * (CROUCH + HOP_AIR) {
            return 1.0;
        }
        self.hop = Some(now);
        self.jumped = Some(now);
        self.next_hop = Some(now + CROUCH + HOP_AIR + interval(&mut self.random));
        hop_pace(0.0)
    }

    fn lift(&self, roam: &Roam, now: f64, k: f64) -> f64 {
        let bob = (1.0 - (roam.distance / k * std::f64::consts::PI / 6.0).cos()) * 0.9 * k;
        bob + self.hop.map_or(0.0, |start| hop_lift(now - start, k))
    }

    /// One frame `elapsed` seconds after the last: the window's new origin.
    pub fn step(&mut self, now: f64, elapsed: f64, scene: &Scene) -> (f64, f64) {
        let elapsed = elapsed.clamp(0.0, 0.1);
        let (area, body, k) = (scene.area, scene.body, scene.k);
        let (x, y) = scene.origin;
        let floor = area.bottom - body.bottom;
        let speed = 30.0 * k;
        if !self.moving(scene.roaming) {
            return (x, y);
        }
        match std::mem::replace(&mut self.motion, Motion::Fall(0.0)) {
            Motion::Floor(mut roam) => {
                let left = area.left - body.left;
                let right = left.max(area.right - body.right);
                let pace = self.pace(&roam, now);
                let x = roam.advance(
                    (left, right),
                    speed * elapsed * pace,
                    None,
                    k,
                    &mut self.random,
                );
                let lifted = floor - self.lift(&roam, now, k);
                self.motion = Motion::Floor(roam);
                (x, lifted)
            }
            Motion::Edge(id, mut roam) => {
                if let Some(index) = scene.windows.iter().position(|w| w.id == id) {
                    let target = scene.windows[index];
                    let centre = target.bounds.left + roam.x + body.mid_x();
                    if let Some(range) =
                        support(&target, &scene.windows[..index], centre, area, body)
                    {
                        let top = target.bounds.top - body.bottom;
                        let fall = drop_range(target.bounds, range, body, area);
                        let base = target.bounds.left;
                        let pace = self.pace(&roam, now);
                        let relative = roam.advance(
                            (range.0 - base, range.1 - base),
                            speed * elapsed * pace,
                            Some((fall.0 - base, fall.1 - base)),
                            k,
                            &mut self.random,
                        );
                        let x = base + relative;
                        let y = top - self.lift(&roam, now, k);
                        let off = !(range.0..=range.1).contains(&x) && (x <= fall.0 || x >= fall.1);
                        if off {
                            self.leap(x >= fall.1, now, k);
                        } else {
                            self.motion = Motion::Edge(id, roam);
                        }
                        return (x, y.max(area.top - body.top));
                    }
                }
                // The window moved away, closed or was covered: drop.
                self.motion = Motion::Fall(0.0);
                self.hop = None;
                (x, y)
            }
            Motion::Fall(fall_speed) => {
                if let Some(take_off) = self.take_off {
                    if now < take_off {
                        self.motion = Motion::Fall(fall_speed);
                        return (x, y);
                    }
                    self.take_off = None;
                }
                let x = if self.drift == 0.0 {
                    x
                } else {
                    let left = area.left - body.left;
                    (x + self.drift * elapsed).clamp(left, left.max(area.right - body.right))
                };
                let next_speed = (fall_speed + 900.0 * k * elapsed).min(1_000.0 * k);
                let next_y = floor.min(y + (fall_speed + next_speed) * elapsed / 2.0);
                let feet = y + body.bottom;
                let mut landing: Option<Target> = None;
                for (index, target) in scene.windows.iter().enumerate() {
                    let edge = target.bounds.top;
                    let reach = if self.foothold.is_some_and(|f| (edge - f).abs() <= 0.5) {
                        edge
                    } else {
                        feet
                    };
                    let higher = landing.is_none_or(|l| edge < l.bounds.top);
                    if edge < reach
                        || edge > next_y + body.bottom
                        || !higher
                        || x < target.bounds.left - body.left
                        || x > target.bounds.right - body.right
                    {
                        continue;
                    }
                    let centre = x + body.mid_x();
                    let on = support(target, &scene.windows[..index], centre, area, body);
                    if on.is_some_and(|(a, b)| (a..=b).contains(&x)) {
                        landing = Some(*target);
                    }
                }
                if let Some(target) = landing {
                    self.motion = Motion::Edge(target.id, Roam::new(x - target.bounds.left));
                    self.foothold = None;
                    self.drift = 0.0;
                    return (x, target.bounds.top - body.bottom);
                }
                if next_y < floor {
                    self.motion = Motion::Fall(next_speed);
                } else {
                    self.foothold = None;
                    self.drift = 0.0;
                    self.motion = Motion::Floor(Roam::new(x));
                }
                (x, next_y)
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rect(left: f64, top: f64, right: f64, bottom: f64) -> Rect {
        Rect {
            left,
            top,
            right,
            bottom,
        }
    }

    fn scene<'a>(origin: (f64, f64), windows: &'a [Target], roaming: bool) -> Scene<'a> {
        Scene {
            area: rect(0.0, 0.0, 1920.0, 1040.0),
            body: rect(10.0, 20.0, 90.0, 98.0),
            origin,
            windows,
            k: 1.0,
            roaming,
        }
    }

    /// Run frames of 1/30 s until the motion settles or `frames` pass.
    fn run(
        walker: &mut Walker,
        mut origin: (f64, f64),
        windows: &[Target],
        roaming: bool,
        frames: usize,
    ) -> (f64, f64) {
        for i in 0..frames {
            origin = walker.step(
                i as f64 / 30.0,
                1.0 / 30.0,
                &scene(origin, windows, roaming),
            );
        }
        origin
    }

    /// macOS `walkingOffAWindowEdgeLeapsAlongAnArc` (spec 2026-12-14-window-edge-leap): a pet walking past a
    /// window's edge rises above the edge first, keeps moving outward, and lands on the window below, clear of the
    /// one it left. Normal and mini bodies alike.
    #[test]
    fn walking_off_a_window_edge_leaps_along_an_arc() {
        for body in [rect(12.0, 12.0, 92.0, 78.0), rect(30.0, 39.0, 58.0, 69.0)] {
            let upper = Target {
                id: 1,
                bounds: rect(850.0, 660.0, 1070.0, 740.0),
            };
            let lower = Target {
                id: 2,
                bounds: rect(550.0, 910.0, 1370.0, 990.0),
            };
            let windows = [upper, lower];
            let scene = |origin| Scene {
                area: rect(0.0, 0.0, 1920.0, 1040.0),
                body,
                origin,
                windows: &windows,
                k: 1.0,
                roaming: true,
            };
            let mut walker = Walker::new(5);
            let mut origin = (960.0 - (body.left + body.right) / 2.0, 500.0);
            let feet = |o: (f64, f64)| o.1 + body.bottom;
            let centre = |o: (f64, f64)| o.0 + (body.left + body.right) / 2.0;
            let mut tick = 1;
            while tick < 3_000 && walker.standing_on() != Some(1) {
                origin = walker.step(f64::from(tick) / 30.0, 1.0 / 30.0, &scene(origin));
                tick += 1;
            }
            assert_eq!(walker.standing_on(), Some(1));
            let (mut left_at, mut highest, mut outward) = (None, f64::INFINITY, true);
            let mut previous = centre(origin);
            while tick < 60_000 {
                origin = walker.step(f64::from(tick) / 30.0, 1.0 / 30.0, &scene(origin));
                tick += 1;
                let c = centre(origin);
                if left_at.is_none() && (c < upper.bounds.left || c > upper.bounds.right) {
                    left_at = Some(c);
                }
                let Some(start) = left_at else {
                    previous = c;
                    continue;
                };
                highest = highest.min(feet(origin));
                if (start > upper.bounds.mid_x()) != (c >= previous) && c != previous {
                    outward = false;
                }
                previous = c;
                if walker.standing_on() == Some(2) {
                    break;
                }
            }
            let start = left_at.expect("walked off the upper window");
            assert!(
                highest <= upper.bounds.top - 10.0,
                "rose above the edge: {highest}"
            );
            assert!(outward);
            assert_eq!(feet(origin), lower.bounds.top);
            let edge = if start > upper.bounds.mid_x() {
                upper.bounds.right
            } else {
                upper.bounds.left
            };
            // Came down clear of the window it left.
            assert!((centre(origin) - edge).abs() >= (body.right - body.left) / 2.0);
        }
    }

    #[test]
    fn an_idle_pet_falls_to_the_floor_and_stops() {
        let mut walker = Walker::new(1);
        let origin = run(&mut walker, (500.0, 100.0), &[], false, 120);
        assert_eq!(origin, (500.0, 1040.0 - 98.0));
        assert!(!walker.moving(false));
    }

    #[test]
    fn a_falling_pet_lands_on_a_window_below_and_walks_on_it_while_working() {
        let window = Target {
            id: 7,
            bounds: rect(300.0, 600.0, 1100.0, 1000.0),
        };
        let mut walker = Walker::new(2);
        let origin = run(&mut walker, (500.0, 100.0), &[window], false, 120);
        assert_eq!(origin, (500.0, 600.0 - 98.0));
        assert_eq!(walker.standing_on(), Some(7));
        let walked = run(&mut walker, origin, &[window], true, 60);
        assert!(walked.0 != origin.0 && walker.facing_right().is_some());
    }

    #[test]
    fn a_covered_edge_does_not_hold_the_pet() {
        // A window in front covers the edge under the pet's centre, so it falls past it to the floor.
        let back = Target {
            id: 1,
            bounds: rect(300.0, 600.0, 1100.0, 1000.0),
        };
        let front = Target {
            id: 2,
            bounds: rect(400.0, 500.0, 800.0, 900.0),
        };
        let mut walker = Walker::new(3);
        let origin = run(&mut walker, (500.0, 100.0), &[front, back], false, 120);
        assert_eq!(
            walker.standing_on(),
            Some(2),
            "lands on the front window's own top"
        );
        assert_eq!(origin.1, 500.0 - 98.0);
        assert!(
            support(
                &back,
                &[front],
                550.0,
                scene(origin, &[], false).area,
                scene(origin, &[], false).body
            )
            .is_none()
        );
    }

    #[test]
    fn a_pet_falls_when_its_window_closes() {
        let window = Target {
            id: 7,
            bounds: rect(300.0, 600.0, 1100.0, 1000.0),
        };
        let mut walker = Walker::new(4);
        let origin = run(&mut walker, (500.0, 100.0), &[window], true, 120);
        assert_eq!(walker.standing_on(), Some(7));
        let origin = run(&mut walker, origin, &[], true, 120);
        assert_eq!(origin.1, 1040.0 - 98.0 - walker_lift(&walker));
    }

    fn walker_lift(walker: &Walker) -> f64 {
        match &walker.motion {
            Motion::Floor(roam) => walker.lift(roam, 119.0 / 30.0, 1.0),
            _ => 0.0,
        }
    }

    #[test]
    fn the_hop_rises_28_points_and_lands() {
        assert_eq!(hop_lift(0.0, 1.0), 0.0);
        assert!((hop_lift(CROUCH + HOP_AIR / 2.0, 1.0) - 28.0).abs() < 1e-9);
        assert_eq!(hop_lift(CROUCH + HOP_AIR, 1.0), 0.0);
    }
}
