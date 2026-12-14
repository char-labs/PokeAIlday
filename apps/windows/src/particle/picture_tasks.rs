//! Original Pokepic swaps and BG2 picture copies (`HGSSMovePictureTracks`), and the native tasks that crop the
//! pictures or distort the copy: 67 Dig (`HGSSMoveCropTracks`), 79 Nightmare (`HGSSMoveNightmareTracks`),
//! 37 Extrasensory (`HGSSMoveExtrasensoryTracks`) and 20 Spite (`HGSSMoveSpiteTracks`).

use super::script::increment;
use super::sine;

/// Opcodes 31, 32, 61, 68 and 69.
#[derive(Clone, Debug, PartialEq)]
pub struct Event {
    pub frame: i64,
    pub opcode: i64,
    pub args: Vec<i64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Source {
    Actor,
    Target,
    Substitute,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Choice {
    pub source: Source,
    pub back: bool,
}

/// Opcode 31's BG2 copy of a picture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Copy {
    pub choice: Choice,
    /// Copies the actor's side (else the target's).
    pub actor: bool,
    pub snapshot_frame: i64,
    pub follows: bool,
    /// The frame whose picture pose places the copy.
    pub position_frame: i64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Frame {
    pub actor: Choice,
    pub copy: Option<Copy>,
}

/// `HGSSMovePictureTracks.frame`: the actor's shown picture and the BG2 copy on `tick`.
pub fn frame(events: &[Event], tick: i64, actor_is_player: bool, target_is_actor: bool) -> Frame {
    let initial = Choice {
        source: Source::Actor,
        back: actor_is_player,
    };
    let mut result = Frame {
        actor: initial,
        copy: None,
    };
    let mut stack = Vec::new();
    for event in events.iter().filter(|e| e.frame <= tick) {
        if let Some(copy) = result.copy.as_mut().filter(|c| c.follows) {
            copy.position_frame = event.frame;
        }
        let at = |i: usize| event.args.get(i).copied();
        match event.opcode {
            68 => {
                let Some(mode @ 0..=3) = at(0) else {
                    continue;
                };
                stack.push(result.actor);
                result.actor = match mode {
                    0 => Choice {
                        source: if target_is_actor {
                            Source::Actor
                        } else {
                            Source::Target
                        },
                        back: actor_is_player,
                    },
                    1 => initial,
                    2 => Choice {
                        source: Source::Substitute,
                        back: actor_is_player,
                    },
                    _ => Choice {
                        source: Source::Actor,
                        back: !actor_is_player,
                    },
                };
            }
            69 => {
                if let Some(previous) = stack.pop() {
                    result.actor = previous;
                }
            }
            31 if event.args.len() == 2 && matches!(at(0), Some(0 | 1)) => {
                let actor = at(0) == Some(0) || target_is_actor;
                result.copy = Some(Copy {
                    choice: if actor {
                        result.actor
                    } else {
                        Choice {
                            source: Source::Target,
                            back: !actor_is_player,
                        }
                    },
                    actor,
                    snapshot_frame: event.frame,
                    follows: at(1) == Some(1),
                    position_frame: event.frame,
                });
            }
            32 => result.copy = None,
            61 if at(0) == Some(4) => {
                if let Some(copy) = result.copy.as_mut() {
                    copy.follows = false;
                }
            }
            _ => {}
        }
    }
    if let Some(copy) = result.copy.as_mut().filter(|c| c.follows) {
        copy.position_frame = tick;
    }
    result
}

/// A rectangle of the 80 × 80 picture in DS pixels: (x, y, width, height).
pub type Rect = (i64, i64, i64, i64);

/// `HGSSMoveCropTracks.duration`: Dig's crop on the picture whose foot distance is `distance`.
pub fn crop_duration(args: &[i64], distance: f64) -> Option<i64> {
    if args.len() < 5 || ![2, 8].contains(&args[0]) || !distance.is_finite() {
        return None;
    }
    let h = 40 + distance as i64;
    let step = i64::from(args[3] as i16);
    let mode = args.len() > 5 && args[5] != 0;
    if h < 0 || step == 0 || (mode && step <= 0) {
        return None;
    }
    // Each callback waits the interval; the source finishes strictly beyond the endpoint.
    Some((h / step.abs() + 1) * args[4].max(1) + 1)
}

/// `HGSSMoveCropTracks.sample`: the shown rectangle and the body's drop (DS), or `None` once restored.
pub fn crop(args: &[i64], age: i64, distance: f64) -> Option<(Rect, i64)> {
    let duration = crop_duration(args, distance)?;
    if !(0..duration).contains(&age) {
        return None;
    }
    let h = 40 + distance as i64;
    let step = i64::from(args[3] as i16);
    let mode = args.len() > 5 && args[5] != 0;
    // The sink and rise captures (move 91) show every step one tick after the callback count gives.
    let updates = (age + i64::from(mode)) / args[4].max(1);
    Some(if mode {
        ((0, (h - updates * step).max(0), 80, updates * step), 0)
    } else if step > 0 {
        ((0, 0, 80, (h - updates * step).max(0)), updates * step)
    } else {
        ((0, 0, 80, h.min(-updates * step)), h + updates * step)
    })
}

/// `HGSSMoveNightmareTracks.Sample`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Nightmare {
    pub crop: Option<Rect>,
    /// The target's BLDALPHA EVA (of 31).
    pub alpha: i64,
    /// WIN0 (left, right, top, bottom) in DS pixels, wrapped to eight bits.
    pub window: Option<(i64, i64, i64, i64)>,
}

/// `HGSSMoveNightmareTracks.sample` about the target's corrected body centre (DS).
pub fn nightmare(age: i64, center: (f64, f64)) -> Option<Nightmare> {
    if !(0..158).contains(&age) {
        return None;
    }
    if age >= 157 {
        return Some(Nightmare {
            crop: None,
            alpha: 31,
            window: None,
        });
    }
    let (iterations, phase) = ((age / 4).min(39), age % 4);
    let expansion = (iterations * 2 + if phase >= 2 { phase - 1 } else { 0 }).min(78);
    let (bottom, left) = (center.1 as i64 + 40, center.0 as i64 - 40);
    // Each cycle's first callback changes the texture; the creation frame still shows the whole picture.
    let strip = ((age - 1).max(0) / 4).min(38);
    Some(Nightmare {
        crop: (age > 0 && age < 156).then_some((strip % 2, 76 - strip * 2, 79, 2)),
        alpha: 8,
        window: Some((
            left & 255,
            (left + 80) & 255,
            (bottom - expansion) & 255,
            (bottom + expansion) & 255,
        )),
    })
}

/// `HGSSMoveExtrasensoryTracks.sample`: the copy's line shifts (DS) and whether the target is hidden.
pub fn extrasensory(age: i64, center: (f64, f64), substitute: bool) -> Option<(Vec<i64>, bool)> {
    // The constructor tick is not displayed.
    if age < 1 || !center.1.is_finite() {
        return None;
    }
    let age = age - 1;
    let mut rows = vec![0; 192];
    if age < 53 {
        let stage = (age / 18) as usize;
        let baseline = center.1 as i64;
        let top = baseline - 40;
        let (first, end) = ((top - 8).max(0), (top + 88).min(192));
        let amplitude = [65536, -65536, 81920][stage];
        let shear = [5, -5, 10][stage];
        let alternate = if age % 2 == 0 { -1 } else { 1 };
        for row in first..end {
            let band = amplitude + if row & 2 != 0 { alternate } else { -alternate } * 4096;
            let angle = (32767 + 0x199 * (row - first)) & 65535;
            let wave = (sine(angle) as i64 * band + 2048) >> 24;
            rows[row as usize] = wave + ((row - baseline) * shear) / 10;
        }
    }
    Some((rows, age < 54 && !substitute))
}

/// `HGSSMoveSpiteTracks.Sample`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Spite {
    pub rows: Vec<i64>,
    pub blend: (i64, i64),
    pub active: bool,
    pub completed: bool,
}

/// `HGSSMoveSpiteTracks.sample` about the target's corrected body centre (DS).
pub fn spite(age: i64, center: (f64, f64)) -> Option<Spite> {
    if age < 0 || !center.1.is_finite() {
        return None;
    }
    let coefficient =
        |from: i64, to: i64, steps: i64| (from * 4096 + increment(to - from, 24) * steps) >> 12;
    let blend = if age < 58 {
        let steps = (age + 1).min(24);
        (coefficient(0, 8, steps), coefficient(16, 8, steps))
    } else {
        let steps = (age - 57).min(24);
        (coefficient(8, 0, steps), coefficient(8, 16, steps))
    };
    // The creation frame shows the blend but not yet the line shift (move 180 capture, tick 17).
    let active = age < 82;
    let mut rows = vec![0; 192];
    if active && age > 0 {
        let first = (center.1 as i64 - 40).max(0);
        let last = (center.1 as i64 + 40).min(191);
        for row in first..=last {
            let index = (row - first + age + 190) % 192;
            rows[row as usize] = (sine((0x38e * index) & 65535) as i64 * (5 << 12) + 2048) >> 24;
        }
    }
    Some(Spite {
        rows,
        blend,
        active,
        completed: age >= 84,
    })
}

/// Acid Armor's line source offsets, blend and whether the actor is hidden.
pub type AcidArmor = (Vec<(i64, i64)>, (i64, i64), bool);

/// `HGSSMoveAcidArmorTracks.frame` about the raw picture `point` (points): each line's absolute BG2 source
/// offsets (DS), the blend, and whether the actor's picture is hidden.
pub fn acid_armor(
    age: i64,
    point: (f64, f64),
    shadow: i64,
    attacker_is_player: bool,
) -> Option<AcidArmor> {
    if !(0..69).contains(&age) {
        return None;
    }
    let left = (point.0 / 2.0) as i64 - 40;
    let top = (point.1 / 2.0) as i64 - shadow - 40;
    let (first, last) = ((top - 8).max(0), (top + 88).min(191));
    let mut lines = vec![(-left, -top); 192];
    let side = if attacker_is_player { 1 } else { -1 };
    // The constructor's own line writes already reach the display (move 151 capture).
    if (0..=40).contains(&age) && first <= last {
        let updates = (age + 1).min(24);
        let x = (increment(80 * side, 24) * updates) >> 12;
        let y = (increment(40, 24) * updates) >> 12;
        for row in first..=last {
            lines[row as usize] = (
                -left - ((first + 40 - row) * x) / 100,
                -top - ((last - row) * y) / 100,
            );
        }
        // sub_02014CBC adds its sine table one line down, from one frame after the constructor.
        if age >= 1 {
            let phase = (((age - 1) * 80) % 19200) / 100;
            for row in first..=last.min(190) {
                let index = (phase + row - first) % 192;
                let wave = ((sine((index * 910) & 65535) * (side * 32768) as f64 + 2048.0)
                    / 4096.0
                    / 4096.0)
                    .floor() as i64;
                lines[row as usize + 1].0 += wave;
            }
        }
    }
    // BLDALPHA is a direct write: it leads the latched line buffer by one frame.
    let n = age + 1;
    let fade = |steps: i64| {
        (
            ((31 * 4096 + increment(-31, 16) * steps) >> 12).max(0),
            (increment(31, 16) * steps) >> 12,
        )
    };
    let blend = if n <= 24 {
        (31, 0)
    } else if n <= 41 {
        fade((n - 24).min(16))
    } else if n <= 50 {
        (0, 31)
    } else {
        let (b, a) = fade((n - 50).min(16));
        (a, b)
    };
    Some((lines, blend, age < 67))
}

/// `HGSSMoveBatonPassTracks.duration`.
pub fn baton_pass_duration(args: &[i64]) -> Option<i64> {
    (args.len() >= 3 && [2, 4, 8, 16].contains(&args[1]) && args[2] & 65535 > 0)
        .then(|| (args[2] & 65535) + 2)
}

/// `HGSSMoveBatonPassTracks.frame`: the selected picture's x offset in points; `current` is its x (DS).
pub fn baton_pass(
    args: &[i64],
    age: i64,
    selected_is_player: bool,
    current: Option<i64>,
) -> Option<f64> {
    let duration = baton_pass_duration(args)?;
    if !(0..duration).contains(&age) {
        return None;
    }
    let count = duration - 2;
    let canonical = if selected_is_player { 64 } else { 192 };
    let current = current.unwrap_or(canonical);
    let offscreen = if selected_is_player { -80 } else { 336 };
    let (start, end) = if args[0] == 0 {
        (current, offscreen)
    } else {
        (offscreen, canonical)
    };
    let x = (start * 4096 + increment(end - start, count) * (age + 1).min(count)) >> 12;
    Some(((x - current) * 2) as f64)
}

/// Native 71's first callback runs the tick after its constructor.
const SNATCH_DELAY: i64 = 1;

/// `HGSSMoveSnatchTracks.duration` for mask 2.
pub fn snatch_duration(args: &[i64]) -> Option<i64> {
    (args.first() == Some(&2)).then_some(49 + SNATCH_DELAY)
}

/// `HGSSMoveSnatchTracks.frame`: the actor's offset in points through three fifteen-update passes;
/// `initial` is its x (DS).
// ponytail: the passes' depth changes (which picture covers the other) and the picture turned the other
// way between passes are not drawn.
pub fn snatch(
    age: i64,
    actor_is_player: bool,
    target_is_actor: bool,
    initial: Option<i64>,
) -> Option<(f64, f64)> {
    if !(SNATCH_DELAY..49 + SNATCH_DELAY).contains(&age) {
        return None;
    }
    let tick = age - SNATCH_DELAY;
    let reference = if actor_is_player { 64 } else { 192 };
    let initial = initial.unwrap_or(reference);
    let destinations = if actor_is_player {
        [335, -80, reference]
    } else {
        [-80, 335, reference]
    };
    let phase = (tick / 16).min(2);
    let mut x = initial;
    for (stage, destination) in destinations.iter().enumerate().take(phase as usize + 1) {
        let stage = stage as i64;
        // Fixed12 steps from the current x; the last pixel is not snapped to the goal.
        let updates = if stage < phase {
            15
        } else {
            (tick - stage * 16 + 1).min(15)
        };
        x = (x * 4096 + increment(destination - x, 15) * updates) >> 12;
    }
    let y = if phase == 1 && !target_is_actor {
        if actor_is_player { -128 } else { 128 }
    } else {
        0
    };
    Some((((x - initial) * 2) as f64, y as f64))
}

/// Native 61: the selected picture slides from `from` to off screen over `args[1]` updates (DS x).
pub fn slide_out(args: &[i64], age: i64, from: i64, player: bool) -> i64 {
    let to = if player { -80 } else { 336 };
    let count = (args[1] & 65535).max(1);
    // Pokepic attribute writes are drawn by the next 3D frame.
    (from * 4096 + increment(to - from, count) * count.min(age)) >> 12
}

#[cfg(test)]
mod tests {
    use super::*;

    fn event(frame: i64, opcode: i64, args: &[i64]) -> Event {
        Event {
            frame,
            opcode,
            args: args.to_vec(),
        }
    }

    /// `HGSSMovePictureTracksTests`.
    #[test]
    fn picture_swaps_and_copies() {
        let events = [event(4, 68, &[0]), event(8, 69, &[0])];
        let actor = |events: &[Event], tick, player| frame(events, tick, player, false).actor;
        assert_eq!(
            actor(&events, 4, true),
            Choice {
                source: Source::Target,
                back: true
            }
        );
        assert_eq!(actor(&events, 8, true).source, Source::Actor);
        let events = [event(0, 68, &[2]), event(2, 68, &[3]), event(4, 69, &[3])];
        assert_eq!(
            actor(&events, 0, false),
            Choice {
                source: Source::Substitute,
                back: false
            }
        );
        assert_eq!(
            actor(&events, 2, false),
            Choice {
                source: Source::Actor,
                back: true
            }
        );
        assert_eq!(actor(&events, 4, false).source, Source::Substitute);
        let events = [
            event(2, 31, &[0, 1]),
            event(5, 61, &[4]),
            event(9, 32, &[0]),
        ];
        let frozen = frame(&events, 8, true, false).copy.expect("copy");
        assert_eq!(
            (frozen.snapshot_frame, frozen.position_frame, frozen.follows),
            (2, 5, false)
        );
        assert!(frame(&events, 9, true, false).copy.is_none());
    }

    /// `HGSSMoveCropTracksTests`.
    #[test]
    fn dig_sinks_and_rises() {
        let args = [2, 0, 0, 8, 10];
        assert_eq!(crop_duration(&args, 22.0), Some(81));
        assert_eq!(crop(&args, 9, 22.0), Some(((0, 0, 80, 62), 0)));
        assert_eq!(crop(&args, 10, 22.0), Some(((0, 0, 80, 54), 8)));
        assert_eq!(crop(&args, 79, 22.0), Some(((0, 0, 80, 6), 56)));
        assert_eq!(crop(&args, 81, 22.0), None);
        let args = [2, 0, 0, -8, 2];
        assert_eq!(crop(&args, 0, 22.0), Some(((0, 0, 80, 0), 62)));
        assert_eq!(crop(&args, 1, 22.0), Some(((0, 0, 80, 0), 62)));
        assert_eq!(crop(&args, 2, 22.0), Some(((0, 0, 80, 8), 54)));
        assert_eq!(crop_duration(&args, 22.0), Some(17));
        assert_eq!(
            crop(&[8, 0, 0, 8, 1, 1], 0, 22.0),
            Some(((0, 54, 80, 8), 0))
        );
    }

    /// `HGSSMoveNightmareTracksTests`.
    #[test]
    fn nightmare_strips_and_window() {
        let at = |age| nightmare(age, (192.0, 48.0)).expect("sample");
        assert_eq!(at(0).crop, None);
        assert_eq!(at(1).crop, Some((0, 76, 79, 2)));
        assert_eq!(at(4).crop, at(1).crop);
        let rows = |age| at(age).window.map(|w| (w.2, w.3));
        assert_eq!(rows(2), Some((87, 89)));
        assert_eq!(rows(3), Some((86, 90)));
        assert_eq!(at(5).crop, Some((1, 74, 79, 2)));
        assert_eq!(at(153).crop, Some((0, 0, 79, 2)));
        assert_eq!(rows(155), Some((10, 166)));
        assert_eq!((at(156).crop, at(156).alpha), (None, 8));
        assert_eq!((at(157).alpha, at(157).window), (31, None));
        assert!(nightmare(158, (192.0, 48.0)).is_none());
        let wrapped = nightmare(0, (24.0, 16.0))
            .and_then(|n| n.window)
            .expect("window");
        assert_eq!((wrapped.0, wrapped.1), (240, 64));
        assert_eq!(wrapped.2, wrapped.3);
    }

    /// `HGSSMoveExtrasensoryTracksTests`.
    #[test]
    fn extrasensory_warps_in_three_phases() {
        let at = |age| extrasensory(age, (192.0, 64.0), false).expect("sample");
        assert!(extrasensory(0, (192.0, 64.0), false).is_none());
        let first = at(1);
        assert!(first.1);
        assert!(first.0[..15].iter().all(|&r| r == 0) && first.0[112..].iter().all(|&r| r == 0));
        assert_ne!(at(1).0, at(19).0);
        assert_ne!(at(19).0, at(37).0);
        assert!(!at(55).1 && at(55).0.iter().all(|&r| r == 0));
        let clipped = extrasensory(1, (192.0, 32.0), true).expect("sample");
        assert!(!clipped.1);
        assert!(clipped.0[0] != 0 && clipped.0[79] != 0);
        assert!(clipped.0[80..].iter().all(|&r| r == 0));
    }

    /// `HGSSMoveAcidArmorTracksTests`.
    #[test]
    fn acid_armor_melts_and_returns() {
        let (lines, blend, hidden) = acid_armor(0, (128.0, 224.0), 18, true).expect("frame");
        assert_eq!(lines[0].0, -24);
        assert_eq!(lines[45].1, -54);
        assert!(hidden && blend == (31, 0));
        let (lines, blend, _) = acid_armor(42, (128.0, 224.0), 18, true).expect("frame");
        assert!(lines.iter().all(|&l| l == (-24, -54)));
        assert_eq!(blend, (0, 31));
        let (_, blend, hidden) = acid_armor(67, (128.0, 224.0), 18, true).expect("frame");
        assert!(!hidden && blend == (31, 0));
        assert!(acid_armor(69, (128.0, 224.0), 18, true).is_none());
    }

    /// `HGSSMoveBatonPassTracksTests`.
    #[test]
    fn baton_pass_leaves_and_enters() {
        assert_eq!(baton_pass(&[0, 2, 10], 9, true, None), Some(-288.0));
        assert_eq!(baton_pass(&[0, 8, 10], 9, false, None), Some(286.0));
        assert_eq!(baton_pass(&[1, 2, 10], 0, true, None), Some(-260.0));
        assert_eq!(
            baton_pass(&[1, 2, 10], 10, true, None),
            baton_pass(&[1, 2, 10], 9, true, None)
        );
        assert_eq!(baton_pass(&[1, 2, 10], 12, true, None), None);
    }

    /// `HGSSMoveSnatchTracksTests`.
    #[test]
    fn snatch_passes_and_jumps_rows() {
        assert_eq!(snatch(1, true, false, None).map(|o| o.1), Some(0.0));
        assert_eq!(snatch(17, true, false, None).map(|o| o.1), Some(-128.0));
        assert_eq!(snatch(33, true, false, None).map(|o| o.1), Some(0.0));
        assert_eq!(snatch(17, false, false, None).map(|o| o.1), Some(128.0));
        assert!(snatch(1, false, false, None).is_some_and(|o| o.0 < 0.0));
        // Native 334, not 335.
        assert_eq!(snatch(15, true, false, None).map(|o| o.0), Some(540.0));
        assert_eq!(snatch(16, true, false, None), snatch(15, true, false, None));
        assert_eq!(snatch(49, true, false, None), Some((0.0, 0.0)));
        assert_eq!(snatch(32, true, false, None).map(|o| o.0), Some(-290.0));
        assert_eq!(snatch(49, false, false, None).map(|o| o.0), Some(-2.0));
        assert_eq!(snatch(21, true, true, None).map(|o| o.1), Some(0.0));
        assert_eq!(snatch(1, true, false, Some(80)).map(|o| o.0), Some(34.0));
        assert_eq!(snatch_duration(&[8]), None);
        assert!(snatch(0, true, false, None).is_none() && snatch(50, true, false, None).is_none());
    }

    /// `HGSSMoveSpiteTracksTests`.
    #[test]
    fn spite_distorts_and_blends() {
        let at = |age| spite(age, (192.0, 48.0)).expect("sample");
        assert!(at(0).active && at(0).rows.iter().all(|&r| r == 0));
        let rows = at(1).rows;
        assert!(rows[..8].iter().all(|&r| r == 0) && rows[89..].iter().all(|&r| r == 0));
        assert!(rows[8..=88].iter().any(|&r| r != 0) && rows.iter().all(|r| r.abs() <= 5));
        assert_eq!(at(0).blend, (0, 15));
        assert_eq!(at(23).blend, (7, 8));
        assert_eq!(at(57).blend, (7, 8));
        assert_eq!(at(81).blend, (0, 15));
        assert!(at(81).active && !at(82).active && at(84).completed);
    }
}
