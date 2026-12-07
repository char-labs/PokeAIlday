//! The working dance, ported from macOS `desktopPetSprite`: a 0.36 s rise and fall.
//! The tilt is left out: rotating would mean resampling the picture on every frame.

pub const DANCE_CYCLE_MS: u64 = 360;

/// How far the pet stands above its resting place `elapsed_ms` into the dance, in whole pixels.
pub fn dance_lift(elapsed_ms: u64, height: u32) -> i32 {
    let phase = (elapsed_ms % DANCE_CYCLE_MS) as f64 / DANCE_CYCLE_MS as f64;
    ((1.0 - (phase * std::f64::consts::TAU).cos()) / 2.0 * f64::from(height)).round() as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_dance_starts_and_ends_on_the_ground_and_peaks_halfway() {
        assert_eq!(dance_lift(0, 6), 0);
        assert_eq!(dance_lift(180, 6), 6);
        assert_eq!(dance_lift(360, 6), 0);
        assert!((0..2_000).all(|t| (0..=6).contains(&dance_lift(t, 6))));
    }
}
