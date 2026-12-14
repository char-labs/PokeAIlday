//! macOS `HGSSPokemonEntry`: the finite pose and affine tracks of each species' entry animation (NARC 180/90).
//! A track runs on 60 Hz scene ticks; past its end the picture is at rest.

use serde::Deserialize;
use std::collections::HashMap;

#[derive(Clone, Debug, Default, Deserialize)]
pub struct Animation {
    pub poses: Vec<Vec<i64>>,
    /// x, y, rotation, x pivot, affine width, affine height, palette amount, palette colour (DS units).
    pub motion: Vec<Vec<i64>>,
}

#[derive(Deserialize)]
struct Record {
    front: Animation,
    back: Animation,
}

#[derive(Deserialize)]
pub struct Catalog {
    records: HashMap<String, Record>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Sample {
    pub pose: u32,
    pub x: f64,
    pub y: f64,
    /// Clockwise degrees.
    pub rotation: f64,
    pub pivot_x: f64,
    pub scale_x: f64,
    pub scale_y: f64,
    /// Palette blend amount 0…16 and its RGB555 colour.
    pub tint: i64,
    pub color: i64,
}

impl Default for Sample {
    fn default() -> Sample {
        Sample {
            pose: 0,
            x: 0.0,
            y: 0.0,
            rotation: 0.0,
            pivot_x: 0.0,
            scale_x: 1.0,
            scale_y: 1.0,
            tint: 0,
            color: 0,
        }
    }
}

impl Animation {
    pub fn duration(&self) -> i64 {
        self.poses.len().max(self.motion.len()) as i64
    }

    pub fn sample(&self, tick: Option<i64>) -> Sample {
        let Some(t) = tick.filter(|t| (0..self.duration()).contains(t)) else {
            return Sample::default();
        };
        let t = t as usize;
        let pose = self
            .poses
            .get(t)
            .filter(|p| p.len() == 2)
            .map_or([0, 0], |p| [p[0], p[1]]);
        let rest = [0, 0, 0, 0, 256, 256, 0, 0];
        let a = self
            .motion
            .get(t)
            .filter(|m| m.len() == 8)
            .map_or(&rest[..], |m| &m[..]);
        Sample {
            pose: pose[0].clamp(0, 1) as u32,
            x: (a[0] + pose[1]) as f64,
            y: a[1] as f64,
            rotation: a[2] as f64 * 360.0 / 65536.0,
            pivot_x: a[3] as f64,
            scale_x: a[4] as f64 / 256.0,
            scale_y: a[5] as f64 / 256.0,
            tint: a[6],
            color: a[7],
        }
    }
}

impl Catalog {
    pub fn parse(bytes: &[u8]) -> Option<Catalog> {
        serde_json::from_slice::<Catalog>(bytes)
            .ok()
            .filter(|c| c.records.len() == 151)
    }

    pub fn animation(&self, dex: u32, back: bool) -> Option<&Animation> {
        let record = self.records.get(&dex.to_string())?;
        Some(if back { &record.back } else { &record.front })
    }

    pub fn duration(&self, dex: u32, back: bool) -> i64 {
        self.animation(dex, back).map_or(0, Animation::duration)
    }

    pub fn sample(&self, dex: u32, back: bool, tick: Option<i64>) -> Sample {
        self.animation(dex, back)
            .map_or_else(Sample::default, |a| a.sample(tick))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Charizard's front entry (`HGSSPokemonEntry.json`): 24 frames, pose 1 shifted 2 px, then at rest.
    #[test]
    fn samples_follow_the_original_tracks_and_rest_after() {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources/HGSSPokemonEntry/HGSSPokemonEntry.json");
        let Ok(bytes) = std::fs::read(path) else {
            return;
        };
        let catalog = Catalog::parse(&bytes).expect("catalog");
        assert_eq!(catalog.duration(6, false), 24);
        let first = catalog.sample(6, false, Some(0));
        assert_eq!((first.pose, first.x, first.scale_x), (1, 2.0, 1.0));
        assert_eq!(catalog.sample(6, false, Some(24)), Sample::default());
        assert_eq!(catalog.sample(6, false, None), Sample::default());
        let longest = (1..=151)
            .map(|d| catalog.duration(d, false).max(catalog.duration(d, true)))
            .max();
        assert_eq!(longest, Some(67));
    }
}
