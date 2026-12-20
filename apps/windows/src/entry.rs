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
            .filter(|c| c.records.len() == 251)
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

/// The sheets to try for one side, in the order macOS falls back: the female sheet (when `female`), then the male
/// one; a shiny Pokémon's carry `-shiny`. Unown's form has its own sheets (`201-k-front-male.png`); the zero padding
/// leaves `201-k` alone.
pub fn sheet_names(
    dex: u32,
    unown_form: Option<&str>,
    female: bool,
    shiny: bool,
    back: bool,
) -> Vec<String> {
    if dex == 0 {
        return Vec::new();
    }
    let face = if back { "back" } else { "front" };
    let shiny = if shiny { "-shiny" } else { "" };
    let key = format!("{:0>3}", crate::battle::unown::file_key(dex, unown_form));
    let mut names = Vec::new();
    if female {
        names.push(format!("HGSSPokemonEntry/{key}-{face}-female{shiny}.png"));
    }
    names.push(format!("HGSSPokemonEntry/{key}-{face}-male{shiny}.png"));
    names
}

/// The front sprite a game panel screen draws in place of the desktop pet's frame (macOS `PetView.frontSprite`,
/// 219d5df6): the shiny sheet for a shiny Pokémon (79778d13), then the regular one as `HGSSBattleSpriteStore`
/// falls back.
pub fn front_sheets(dex: u32, unown_form: Option<&str>, shiny: bool) -> Vec<String> {
    let mut names = sheet_names(dex, unown_form, false, shiny, false);
    if shiny {
        names.extend(sheet_names(dex, unown_form, false, false, false));
    }
    names
}

/// A sheet's first 80 × 80 pose, the still front sprite (`HGSSBattleSpriteStore`).
pub fn first_pose(sheet: &crate::canvas::Image) -> crate::canvas::Image {
    sheet.crop(0, 0, sheet.width.min(80), sheet.height.min(80))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 219d5df6 and 79778d13: panel screens read the HGSS front sheet, shiny first for a shiny Pokémon and Unown by
    /// its form; battle's female sheet comes first only when asked.
    #[test]
    fn panel_screens_read_the_hgss_front_sheet() {
        assert_eq!(
            front_sheets(6, None, false),
            ["HGSSPokemonEntry/006-front-male.png"]
        );
        assert_eq!(
            front_sheets(6, None, true),
            [
                "HGSSPokemonEntry/006-front-male-shiny.png",
                "HGSSPokemonEntry/006-front-male.png"
            ]
        );
        assert_eq!(
            front_sheets(201, Some("k"), true)[0],
            "HGSSPokemonEntry/201-k-front-male-shiny.png"
        );
        assert_eq!(
            sheet_names(6, None, true, false, true),
            [
                "HGSSPokemonEntry/006-back-female.png",
                "HGSSPokemonEntry/006-back-male.png"
            ]
        );
        assert!(front_sheets(0, None, true).is_empty());
    }

    /// Draw smoke: the nickname question draws Charizard's first front pose at 2× DS pixels (160 × 160) around
    /// (256, 144), nothing above it, and the shiny sheet in other colours.
    #[test]
    fn the_nickname_question_draws_the_front_pose_at_twice_ds_size() {
        use crate::canvas::Canvas;
        let (fonts, assets) = (
            crate::ui::reference::fonts(),
            crate::ui::reference::assets(),
        );
        let draw = |shiny| {
            let sheet = front_sheets(6, None, shiny)
                .iter()
                .find_map(|name| assets.image(name))?;
            let pose = first_pose(&sheet);
            assert_eq!((pose.width, pose.height), (80, 80));
            let mut canvas = Canvas::new(512, 768, 0);
            crate::ui::battle::nickname_question(
                &mut canvas,
                &fonts,
                crate::l10n::Language::Korean,
                "리자몽",
                None,
                Some((&pose, 160.0, 160.0)),
                None,
                0,
                1.0,
            );
            Some(canvas.pixels)
        };
        let (Some(plain), Some(shiny)) = (draw(false), draw(true)) else {
            return;
        };
        let black = plain[0];
        let at = |x: usize, y: usize| y * 512 + x;
        let inside = |p: &[u32]| {
            (64..224)
                .flat_map(|y| (176..336).map(move |x| (x, y)))
                .filter(|&(x, y)| p[at(x, y)] != black)
                .count()
        };
        assert!(inside(&plain) > 2_000, "{}", inside(&plain));
        assert!((0..60).all(|y| (0..512).all(|x| plain[at(x, y)] == black)));
        let differs = (64..224)
            .flat_map(|y| (176..336).map(move |x| at(x, y)))
            .filter(|&i| plain[i] != shiny[i])
            .count();
        assert!(differs > 500, "{differs}");
    }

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
