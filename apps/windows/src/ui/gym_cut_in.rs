//! macOS `HGSSGymCutInTimeline` and `HGSSGymCutInOverlay`: the HGSS Gym Leader cut-in before a gym battle (overlay
//! 115, `ov115_0225F220`). Ticks run at 60 Hz, two per original frame. Cell positions are DS pixels at 2×; the
//! cell data is `HGSSGymLeaderArtwork/gym-leader-artwork-manifest.json` (pokeheartgold e1d5a46).

use super::hgss::{self, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::battle::johto::{JohtoBoss, SpecialTrainer};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

/// Original frames in the cut-in; it runs twice as many 60 Hz ticks.
const LENGTH: u32 = 113;
pub const TOTAL_TICKS: u32 = LENGTH * 2;
const MUGSHOT_END_X: f64 = 214.0;
/// `banners[slot]`: 256 × 58 from line 43.
const BANNER_TOP: f64 = 43.0;
const BANNER_HEIGHT: f64 = 58.0;

/// The manifest's leaders with a mugshot: id, `bannerSlot` and the mugshot cell's `originX` (all 96 × 64,
/// `originY` −32).
const LEADERS: [(&str, usize, f64); 17] = [
    ("boulder", 0, -48.0),
    ("cascade", 1, -56.0),
    ("thunder", 2, -52.0),
    ("rainbow", 3, -48.0),
    ("soul", 4, -48.0),
    ("marsh", 5, -54.0),
    ("volcano", 6, -48.0),
    ("earth", 7, -48.0),
    ("green", 7, -56.0),
    ("zephyr", 0, -52.0),
    ("hive", 1, -48.0),
    ("plain", 2, -48.0),
    ("fog", 3, -48.0),
    ("storm", 5, -48.0),
    ("mineral", 4, -48.0),
    ("glacier", 6, -52.0),
    ("rising", 7, -48.0),
];

/// A leader whose battle opens with the VS cut-in, or Red with his tile wipe.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Leader {
    pub id: &'static str,
    pub banner: usize,
    pub origin_x: f64,
    /// Red: the seed of the wipe's tile order (`HGSSGymCutInTimeline(red:seed:)`).
    pub red: Option<u32>,
}

/// `hasCutIn`: the Kanto and Johto leaders and Green, and Red's wipe. Silver, the Elite Four and Lance have no
/// HGSS mugshot and start like any trainer (user decision 2026-12-19).
pub fn leader(id: &str) -> Option<Leader> {
    if id == "red" {
        let seed = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.subsec_nanos());
        return Some(Leader {
            id: "red",
            banner: 0,
            origin_x: 0.0,
            red: Some(seed),
        });
    }
    LEADERS
        .iter()
        .find(|l| l.0 == id)
        .map(|&(id, banner, origin_x)| Leader {
            id,
            banner,
            origin_x,
            red: None,
        })
}

/// `HGSSGymCutInTimeline.totalFrames` in 60 Hz ticks.
pub fn total_ticks(leader: Leader, reduced: bool) -> u32 {
    match (reduced, leader.red) {
        (true, _) => 60,
        (false, Some(_)) => RED_LENGTH * 2,
        (false, None) => TOTAL_TICKS,
    }
}

/// Red's wipe runs 68 original frames.
const RED_LENGTH: u32 = 68;
/// `redTransition`'s one 128 × 128 cell, origin (−64, −64), at DS (128, 96).
const RED_TRANSITION: &str = "HGSSGymLeaderArtwork/red-transition-0.png";
const RED_BACKDROP: &str = "HGSSBattlefieldArtwork/battlefield-general-0.png";

/// `HGSSGymCutInTimeline(red: true)`: ov120_0225F1E8 swaps each of the first 47 of 48 tiles with any tile.
pub fn red_tile_order(seed: u32) -> [usize; 48] {
    let mut order: [usize; 48] = std::array::from_fn(|i| i);
    let mut state = seed;
    for index in 0..47 {
        state = state.wrapping_mul(1_103_515_245).wrapping_add(24_691);
        order.swap(index, (state >> 16) as usize % 48);
    }
    order
}

/// Red's frame: the black 32 × 32 tiles so far and the dark brightness pulse.
#[derive(Clone, Debug, PartialEq)]
pub struct RedFrame {
    pub tiles: Vec<usize>,
    pub black: f64,
}

/// ov120_0225F714: two dark brightness pulses, then one tile per field frame.
pub fn red_frame(tick: u32, reduced: bool, seed: u32) -> RedFrame {
    const PULSE: [f64; 10] = [0.0, 0.0, 0.0, 0.3125, 0.625, 1.0, 1.0, 0.6875, 0.375, 0.0];
    let f = tick / 2;
    let count = if reduced {
        48
    } else {
        (f.saturating_sub(19) as usize).min(48)
    };
    RedFrame {
        tiles: red_tile_order(seed)[..count].to_vec(),
        black: if !reduced && f < 20 {
            PULSE[(f % 10) as usize]
        } else {
            0.0
        },
    }
}

/// Red's wipe over the 512 × 288 stage: the battlefield, the black tiles, the emblem, the pulse.
/// `images` are `files(red)` in order.
pub fn draw_red(canvas: &mut Canvas, frame: &RedFrame, images: &[Option<&Image>], k: f64) {
    let stage = Rect::new(0.0, 0.0, 512.0, 288.0);
    hgss::fill_rect(canvas, stage, 0, 1.0, k);
    let image = |i: usize| images.get(i).copied().flatten();
    if let Some(backdrop) = image(1) {
        canvas.draw_picture(backdrop, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
    }
    for &tile in &frame.tiles {
        let (x, y) = ((tile % 8) as f64 * 64.0, (tile / 8) as f64 * 64.0);
        if y < 288.0 {
            let height = (288.0 - y).min(64.0);
            hgss::fill_rect(canvas, Rect::new(x, y, 64.0, height), 0, 1.0, k);
        }
    }
    if let Some(emblem) = image(0) {
        draw_cell(canvas, emblem, (128.0, 96.0), (-64.0, -64.0), 1.0, 1.0, k);
    }
    if frame.black > 0.0 {
        hgss::fill_rect(canvas, stage, 0, frame.black, k);
    }
}

/// The pictures for `leader`'s cut-in.
pub fn files(leader: Leader) -> Vec<String> {
    if leader.red.is_some() {
        return vec![RED_TRANSITION.into(), RED_BACKDROP.into()];
    }
    vec![
        format!("HGSSGymLeaderArtwork/gym-banner-{}.png", leader.banner),
        "HGSSGymLeaderArtwork/gym-vs-0.png".into(),
        "HGSSGymLeaderArtwork/gym-vs-1.png".into(),
        format!("HGSSGymLeaderArtwork/gym-mugshot-{}-0.png", leader.id),
    ]
}

/// A gym battle's named opponent by `gymId`: the id as a static string and the name the entrance and cut-in say.
pub fn named(id: &str, language: Language) -> Option<(&'static str, String)> {
    use crate::battle::{gym::GymBadge, johto::JohtoGymBadge};
    if let Some(b) = GymBadge::ALL.into_iter().find(|b| b.raw() == id) {
        return Some((b.raw(), b.leader_name(language)));
    }
    if let Some(b) = JohtoGymBadge::from_raw(id) {
        return Some((b.raw(), b.leader_name(language)));
    }
    if let Some(t) = SpecialTrainer::from_raw(id) {
        return Some((t.raw(), t.name(language)));
    }
    JohtoBoss::from_raw(id).map(|b| (b.raw(), b.name(language)))
}

/// `challengeMessage`: Green and Red are Pokémon Trainers, the Johto bosses use their HGSS class, the rest are
/// Gym Leaders.
pub fn challenge_line(id: &str, name: &str, language: Language) -> String {
    if SpecialTrainer::from_raw(id).is_some() {
        return language.t(
            "포켓몬 트레이너 {leaderName|이/가} 승부를 걸어왔다!",
            &[("leaderName", name)],
        );
    }
    if let Some(boss) = JohtoBoss::from_raw(id) {
        return language.t(
            "{trainerClass} {leaderName|이/가} 승부를 걸어왔다!",
            &[
                ("trainerClass", &boss.class_name(language)),
                ("leaderName", name),
            ],
        );
    }
    language.t(
        "체육관 관장 {leaderName|이/가} 승부를 걸어왔다!",
        &[("leaderName", name)],
    )
}

/// The entrance's "sent out" line for the same opponents.
pub fn sent_out_line(id: &str, name: &str, pokemon: &str, language: Language) -> String {
    if SpecialTrainer::from_raw(id).is_some() {
        return language.t(
            "포켓몬 트레이너 {leaderName|은/는}\n{pokemon|을/를} 내보냈다!",
            &[("leaderName", name), ("pokemon", pokemon)],
        );
    }
    if let Some(boss) = JohtoBoss::from_raw(id) {
        return language.t(
            "{trainerClass} {leaderName|은/는}\n{pokemon|을/를} 내보냈다!",
            &[
                ("trainerClass", &boss.class_name(language)),
                ("leaderName", name),
                ("pokemon", pokemon),
            ],
        );
    }
    language.t(
        "체육관 관장 {leaderName|은/는}\n{pokemon|을/를} 내보냈다!",
        &[("leaderName", name), ("pokemon", pokemon)],
    )
}

#[derive(Clone, Debug, PartialEq)]
pub struct Frame {
    /// Toward white, 0…1.
    pub white: f64,
    /// The banner window's left edge (256 hides it) and its scroll, in DS pixels.
    pub banner_edge: f64,
    pub banner_scroll: f64,
    /// VS sprites: cell 1 plain, cell 0 with the spark, and the scale.
    pub vs: Vec<(usize, f64)>,
    pub mugshot_x: Option<f64>,
    pub mugshot_dark: bool,
    pub name_visible: bool,
}

/// `HGSSGymCutInTimeline.frame(at:)` without Red's tiles.
pub fn frame(tick: u32, reduced: bool) -> Frame {
    if reduced {
        return Frame {
            white: 0.0,
            banner_edge: 0.0,
            banner_scroll: 0.0,
            vs: vec![(0, 1.0)],
            mugshot_x: Some(MUGSHOT_END_X),
            mugshot_dark: false,
            name_visible: true,
        };
    }
    let f = (tick / 2).min(LENGTH);
    let mut r = Frame {
        white: 0.0,
        banner_edge: 256.0,
        banner_scroll: 0.0,
        vs: Vec::new(),
        mugshot_x: None,
        mugshot_dark: true,
        name_visible: false,
    };
    // States 1–2: one white flash, three steps up and three down.
    if f < 6 {
        r.white = [1.0, 2.0, 3.0, 2.0, 1.0, 0.0][f as usize] / 3.0;
    }
    // States 3–4: the banner opens right to left in six steps, then scrolls 30 px a frame.
    if f >= 14 {
        r.banner_edge = (256.0 - 256.0 * f64::from(f - 13) / 6.0).max(0.0);
        r.banner_scroll = f64::from((30 * (f - 14)) % 256);
    }
    // State 5: four VS sprites three frames apart shrink from 2× to 1× in six steps; only the last stays.
    for index in 0..4u32 {
        let Some(step) = f.checked_sub(33 + 3 * index) else {
            continue;
        };
        if index == 3 || step <= 6 {
            let cell = if index == 3 { 0 } else { 1 };
            r.vs.push((cell, 2.0 - f64::from(step.min(6)) / 6.0));
        }
    }
    // States 6–7: the dark mugshot slides in with an overshoot.
    const SLIDE: [f64; 4] = [272.0, 220.4, 193.5, 191.4];
    if f >= 49 {
        r.mugshot_x = Some(
            SLIDE
                .get((f - 49) as usize)
                .copied()
                .unwrap_or(MUGSHOT_END_X),
        );
    }
    // States 8–11: a white flash reveals the colours and the name.
    if (65..=70).contains(&f) {
        r.white = f64::from(3 - (f as i32 - 67).abs()) / 3.0;
    }
    if f >= 67 {
        r.mugshot_dark = false;
        r.name_visible = true;
    }
    // States 13–14: fade to white before the battle screen.
    if f >= 98 {
        r.white = (f64::from(f - 97) / 15.0).min(1.0);
    }
    r
}

/// The cut-in over the 512 × 288 stage. `images` are `files(cut_in)` in order.
pub fn draw(
    canvas: &mut Canvas,
    fonts: &Fonts,
    frame: &Frame,
    cut_in: Leader,
    leader: &str,
    images: &[Option<&Image>],
    k: f64,
) {
    let stage = Rect::new(0.0, 0.0, 512.0, 288.0);
    hgss::fill_rect(canvas, stage, 0, 1.0, k);
    let image = |i: usize| images.get(i).copied().flatten();
    if frame.banner_edge < 256.0
        && let Some(banner) = image(0)
    {
        draw_banner(canvas, banner, frame, k);
    }
    for &(cell, scale) in &frame.vs {
        if let Some(vs) = image(1 + cell) {
            draw_cell(canvas, vs, (72.0, 74.0), (-32.0, -32.0), scale, 1.0, k);
        }
    }
    if let (Some(x), Some(mugshot)) = (frame.mugshot_x, image(3)) {
        let origin = (cut_in.origin_x, -32.0);
        // `HGSSSilhouette`: a 14/16 palette blend toward black on the sprite's pixels.
        let shade = if frame.mugshot_dark { 2.0 / 16.0 } else { 1.0 };
        draw_cell(canvas, mugshot, (x, 66.0), origin, 1.0, shade, k);
    }
    if frame.name_visible {
        let style = Style::new(Face::Regular, 20.0, hgss::WHITE);
        let top = 176.0 - fonts.line_height(style.face, style.size) / 2.0;
        let shadow = Style {
            color: 0x4A5252,
            ..style
        };
        text::draw(
            fonts,
            canvas,
            shadow,
            leader,
            (244.0 + 2.0, top + 2.0),
            k,
            1.0,
        );
        text::draw(fonts, canvas, style, leader, (244.0, top), k, 1.0);
    }
    if frame.white > 0.0 {
        hgss::fill_rect(canvas, stage, hgss::WHITE, frame.white, k);
    }
}

/// `HGSSGymLeaderOverlay` in its result phase, after a gym battle: the leader (`TrainerSprites/<id>.png`) at
/// 2× on baseline 236 around x 382, and the line on paper centred at (256, 32).
pub fn draw_result(canvas: &mut Canvas, fonts: &Fonts, leader: Option<&Image>, line: &str, k: f64) {
    if let Some(image) = leader {
        let (w, h) = (f64::from(image.width) * 2.0, f64::from(image.height) * 2.0);
        // `.position(x: 382, y: 236 − height)` centres the 2× picture there.
        let (x, y) = (382.0 - w / 2.0, 236.0 - h);
        canvas.draw_picture(image, (x * k, y * k), (w * k, h * k), 1.0);
    }
    let style = Style::new(Face::Regular, 22.0, hgss::INK);
    let (w, h) = (
        fonts.width(style, line),
        fonts.line_height(style.face, style.size),
    );
    let paper = Rect::new(
        256.0 - w / 2.0 - 12.0,
        32.0 - h / 2.0 - 6.0,
        w + 24.0,
        h + 12.0,
    );
    hgss::fill_rect(canvas, paper, hgss::PAPER, 1.0, k);
    text::draw(
        fonts,
        canvas,
        style,
        line,
        (paper.x + 12.0, paper.y + 6.0),
        k,
        1.0,
    );
}

/// `HGSSArtworkCell`: the cell's origin at DS (`x`, `y`), scaled about that point; `shade` multiplies its colours.
fn draw_cell(
    canvas: &mut Canvas,
    image: &Image,
    (x, y): (f64, f64),
    (ox, oy): (f64, f64),
    scale: f64,
    shade: f64,
    k: f64,
) {
    let (w, h) = (
        f64::from(image.width) * 2.0 * scale,
        f64::from(image.height) * 2.0 * scale,
    );
    let left = (x + ox * scale) * 2.0;
    let top = (y + oy * scale) * 2.0;
    if shade < 1.0 {
        let s =
            |p: u32, shift: u32| ((f64::from((p >> shift) & 255) * shade).round() as u32) << shift;
        let dark = Image {
            width: image.width,
            height: image.height,
            pixels: image
                .pixels
                .iter()
                .map(|&p| (p & 0xFF00_0000) | s(p, 16) | s(p, 8) | s(p, 0))
                .collect(),
        };
        canvas.draw_picture(&dark, (left * k, top * k), (w * k, h * k), 1.0);
    } else {
        canvas.draw_picture(image, (left * k, top * k), (w * k, h * k), 1.0);
    }
}

/// The banner tiled three times and scrolled, shown right of the window edge with its 8-line zigzag.
fn draw_banner(canvas: &mut Canvas, banner: &Image, frame: &Frame, k: f64) {
    let (w, h) = (f64::from(banner.width) * 2.0, BANNER_HEIGHT * 2.0);
    let mut strip = Canvas::new(canvas.width, (h * k).ceil() as u32, 0);
    for i in 0..3 {
        let x = f64::from(i) * w - frame.banner_scroll * 2.0;
        strip.draw_picture(banner, (x * k, 0.0), (w * k, h * k), 1.0);
    }
    let edge = frame.banner_edge * 2.0;
    let top = (BANNER_TOP * 2.0 * k).round() as usize;
    let width = canvas.width as usize;
    for row in 0..strip.height as usize {
        let y = row as f64 / k;
        let zig = if edge == 0.0 {
            0.0
        } else {
            f64::from(((((BANNER_TOP * 2.0 + y) / 2.0) as i32) % 8 - 4).abs()) * 8.0
        };
        let left = (((edge + zig) * k).round().max(0.0) as usize).min(width);
        let target = (top + row) * width;
        if target + width > canvas.pixels.len() {
            break;
        }
        for x in left..width {
            let source = strip.pixels[row * width + x];
            canvas.pixels[target + x] = crate::canvas::over(source, canvas.pixels[target + x]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_cut_in_follows_the_hgss_states() {
        assert_eq!(TOTAL_TICKS, 226);
        assert_eq!(
            frame(4, false).white,
            1.0,
            "the first flash peaks on frame 2"
        );
        assert_eq!(frame(28, false).banner_edge, 256.0 - 256.0 / 6.0);
        assert_eq!(
            frame(92, false).vs,
            vec![(0, 2.0 - 4.0 / 6.0)],
            "only the last VS stays"
        );
        let slid = frame(98, false);
        assert_eq!((slid.mugshot_x, slid.mugshot_dark), (Some(272.0), true));
        let shown = frame(134, false);
        assert!(!shown.mugshot_dark && shown.name_visible);
        assert_eq!(frame(TOTAL_TICKS, false).white, 1.0);
    }

    /// `HGSSGymCutInTimeline(red:)`: 68 frames, two pulses, then one tile a frame from a seeded shuffle.
    #[test]
    fn red_wipes_the_field_tile_by_tile() {
        let red = leader("red").expect("red");
        assert_eq!(total_ticks(red, false), 136);
        assert_eq!(total_ticks(red, true), 60);
        let order = red_tile_order(7);
        let mut sorted = order;
        sorted.sort_unstable();
        assert_eq!(sorted, std::array::from_fn(|i| i), "every tile once");
        assert_ne!(order, sorted, "shuffled");
        assert_eq!(
            red_frame(8, false, 7),
            RedFrame {
                tiles: Vec::new(),
                black: 0.625
            }
        );
        assert_eq!(red_frame(42, false, 7).tiles, order[..2].to_vec());
        assert_eq!(red_frame(136, false, 7).tiles.len(), 48);
        assert_eq!(red_frame(0, true, 7).tiles.len(), 48);
        assert_eq!(files(red)[0], RED_TRANSITION);
    }

    /// `hasCutIn` and `challengeMessage` for the Johto opponents (GymLeaderVisualTests, BattleEntranceTimeline).
    #[test]
    fn johto_leaders_cut_in_and_bosses_walk_in() {
        let storm = leader("storm").map(|l| (l.banner, l.origin_x));
        assert_eq!(storm, Some((5, -48.0)), "Chuck's banner is slot 5");
        assert!(leader("green").is_some());
        assert!(
            leader("red").is_some_and(|l| l.red.is_some()),
            "Red has his wipe"
        );
        for boss in ["will", "koga", "bruno", "karen", "lance", "silver"] {
            assert!(leader(boss).is_none(), "{boss}");
        }
        let k = Language::Korean;
        assert_eq!(named("silver", k), Some(("silver", "실버".to_owned())));
        assert_eq!(named("trainer-lass", k), None);
        assert_eq!(
            challenge_line("lance", "목호", k),
            "챔피언 목호가 승부를 걸어왔다!"
        );
        assert_eq!(
            challenge_line("red", "레드", k),
            "포켓몬 트레이너 레드가 승부를 걸어왔다!"
        );
        assert_eq!(
            challenge_line("zephyr", "비상", k),
            "체육관 관장 비상이 승부를 걸어왔다!"
        );
        assert_eq!(
            sent_out_line("will", "일목", "네이티오", k),
            "사천왕 일목은\n네이티오를 내보냈다!"
        );
        for id in ["lance", "red", "zephyr"] {
            let english = challenge_line(id, "X", Language::English);
            assert!(
                !english.chars().any(|c| ('가'..='힣').contains(&c)),
                "{english}"
            );
        }
    }
}
