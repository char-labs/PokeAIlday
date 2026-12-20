//! The first-launch starter briefcase, ported from macOS `StarterBriefcaseArtwork`, `StarterBallMotion`,
//! `StarterSceneReveal` and `StarterSelectionState`. The macOS code is the reference: the shapes, colours,
//! timings and rules below are copied from it, and the drawing is checked against its renders.
//! Everything here is plain computation so it runs and is tested on any OS.

pub use crate::canvas::{Canvas, Mask, over};

/// Maps the artwork's 256×142 grid onto the canvas: device = art × scale + offset.
#[derive(Clone, Copy)]
pub struct Place {
    pub scale: f64,
    pub x: f64,
    pub y: f64,
}

pub const ART_WIDTH: f64 = 256.0;
pub const ART_HEIGHT: f64 = 142.0;
/// macOS `StarterBriefcaseArtwork.ballCenters`, in art pixels.
pub const BALL_CENTERS: [(f64, f64); 3] = [(78.0, 96.0), (128.0, 118.0), (180.0, 94.0)];

/// macOS `StarterBallMotion.frame`: a soft lift and damped wobble, then a pause between invitations.
pub fn ball_motion(elapsed: f64, selected: bool, reduced_motion: bool) -> (f64, f64) {
    if !selected || reduced_motion || !elapsed.is_finite() || elapsed < 0.0 {
        return (0.0, 0.0);
    }
    let phase = (elapsed % 2.4) / 2.4;
    if phase >= 0.65 {
        return (0.0, 0.0);
    }
    let progress = phase / 0.65;
    let envelope = (progress * std::f64::consts::PI).sin().powi(2);
    let tilt = (progress * std::f64::consts::PI * 4.0).sin() * 9.0 * envelope;
    (tilt, 4.0 * envelope)
}

/// macOS `StarterSceneReveal.visibleHeight`: the open briefcase appears from the bottom in four 75 ms steps.
/// Returns the visible fraction of the artwork's height.
pub fn reveal_fraction(elapsed: f64, reduced_motion: bool) -> f64 {
    if reduced_motion || !elapsed.is_finite() {
        return 1.0;
    }
    let step = ((elapsed.clamp(0.0, 0.3) / 0.075) as i32).clamp(0, 4);
    f64::from(step) / 4.0
}

/// Draws the briefcase. `selected` is the ball under the cursor (or -1 for none).
pub fn draw_artwork(
    canvas: &mut Canvas,
    at: Place,
    selected: i32,
    elapsed: f64,
    reduced_motion: bool,
    backdrop: bool,
) {
    let point = |x: f64, y: f64| (x * at.scale + at.x, y * at.scale + at.y);
    let boxed = |canvas: &mut Canvas, x: f64, y: f64, w: f64, h: f64, color: u32| {
        let (l, t) = point(x, y);
        let (r, b) = point(x + w, y + h);
        canvas.fill_rect(l, t, r, b, color);
    };
    let polygon = |canvas: &mut Canvas, points: &[(i32, i32)], color: u32| {
        let device: Vec<(f64, f64)> = points
            .iter()
            .map(|&(x, y)| point(f64::from(x), f64::from(y)))
            .collect();
        canvas.fill_polygon(&device, color);
    };
    if backdrop {
        boxed(canvas, 0.0, 0.0, 256.0, 142.0, 0x193B30);
        boxed(canvas, 0.0, 0.0, 256.0, 37.0, 0x173D16);
        polygon(
            canvas,
            &[
                (27, 112),
                (39, 101),
                (43, 108),
                (53, 93),
                (66, 111),
                (194, 108),
                (208, 96),
                (214, 110),
                (228, 105),
                (239, 142),
                (17, 142),
            ],
            0x76985D,
        );
    }
    // Upright leather-lined lid: a deep inset, warm brass bevel and silver clasps.
    polygon(
        canvas,
        &[(48, 8), (208, 8), (216, 16), (203, 78), (54, 78), (40, 16)],
        0x514125,
    );
    polygon(
        canvas,
        &[(49, 9), (207, 9), (213, 16), (201, 76), (56, 76), (43, 16)],
        0xB29545,
    );
    polygon(
        canvas,
        &[(49, 10), (207, 10), (210, 14), (46, 14)],
        0xF3D98A,
    );
    polygon(
        canvas,
        &[(46, 16), (209, 16), (198, 72), (59, 72)],
        0x352420,
    );
    polygon(
        canvas,
        &[(51, 18), (204, 18), (195, 68), (62, 68)],
        0x59332C,
    );
    polygon(
        canvas,
        &[(55, 20), (201, 20), (193, 65), (64, 65)],
        0x693D33,
    );
    polygon(
        canvas,
        &[(58, 23), (198, 23), (191, 62), (66, 62)],
        0x714438,
    );
    polygon(canvas, &[(47, 16), (52, 20), (62, 68), (59, 72)], 0x42261F);
    polygon(
        canvas,
        &[(62, 68), (195, 68), (198, 72), (59, 72)],
        0x97624C,
    );
    boxed(canvas, 89.0, 39.0, 78.0, 23.0, 0x4C2A24);
    boxed(canvas, 92.0, 41.0, 72.0, 18.0, 0x62382E);
    for x in (94..=158).step_by(9) {
        let x = f64::from(x);
        boxed(canvas, x, 43.0, 5.0, 14.0, 0x774B3B);
        boxed(canvas, x, 43.0, 2.0, 12.0, 0x8A5944);
        boxed(canvas, x + 5.0, 44.0, 2.0, 14.0, 0x512E26);
        boxed(canvas, x, 42.0, 4.0, 2.0, 0x9E7052);
    }
    for x in [54, 190] {
        polygon(
            canvas,
            &[(x, 9), (x + 2, 5), (x + 10, 4), (x + 15, 8), (x + 15, 10)],
            0x68716A,
        );
        let x = f64::from(x);
        boxed(canvas, x + 3.0, 6.0, 8.0, 2.0, 0xE8EBDC);
        boxed(canvas, x + 1.0, 9.0, 13.0, 2.0, 0x919C8D);
    }
    // Open lower shell, with taller rear walls and a foreshortened floor.
    polygon(
        canvas,
        &[
            (54, 77),
            (203, 77),
            (230, 132),
            (224, 141),
            (28, 141),
            (24, 132),
        ],
        0x59472B,
    );
    polygon(
        canvas,
        &[(55, 78), (201, 78), (226, 131), (28, 131)],
        0xD1B463,
    );
    polygon(
        canvas,
        &[(57, 81), (199, 81), (219, 127), (35, 127)],
        0x774438,
    );
    polygon(
        canvas,
        &[(60, 83), (196, 83), (211, 119), (43, 119)],
        0x4C302B,
    );
    polygon(
        canvas,
        &[(64, 93), (192, 93), (207, 125), (47, 125)],
        0x857D79,
    );
    polygon(
        canvas,
        &[(60, 83), (64, 93), (47, 125), (35, 127)],
        0x61382D,
    );
    polygon(
        canvas,
        &[(196, 83), (192, 93), (207, 125), (219, 127)],
        0x59332B,
    );
    // Packed cloth, folded map, and teal field notebook.
    polygon(
        canvas,
        &[(62, 96), (118, 96), (111, 109), (55, 109)],
        0xA3B9B7,
    );
    for x in [70, 89, 108] {
        polygon(
            canvas,
            &[(x, 97), (x + 9, 97), (x + 5, 108), (x - 4, 108)],
            0x478AA8,
        );
    }
    polygon(
        canvas,
        &[(59, 111), (116, 110), (126, 127), (47, 127)],
        0x676082,
    );
    polygon(
        canvas,
        &[(61, 112), (112, 112), (119, 124), (53, 124)],
        0x8A81A2,
    );
    polygon(
        canvas,
        &[(122, 95), (175, 96), (186, 122), (116, 122)],
        0xC0C5B7,
    );
    for y in [99.0, 103.0, 107.0, 111.0] {
        boxed(canvas, 128.0, y, 31.0, 1.0, 0x909E97);
    }
    polygon(
        canvas,
        &[(170, 99), (202, 108), (211, 126), (157, 127)],
        0x315978,
    );
    polygon(
        canvas,
        &[(166, 98), (200, 106), (181, 128), (144, 120)],
        0x28565C,
    );
    polygon(
        canvas,
        &[(165, 96), (199, 104), (180, 124), (144, 116)],
        0x468084,
    );
    polygon(
        canvas,
        &[(163, 98), (195, 105), (179, 120), (148, 114)],
        0x548F91,
    );
    polygon(
        canvas,
        &[(172, 102), (184, 105), (181, 108), (169, 105)],
        0xC3D6CC,
    );
    polygon(
        canvas,
        &[(151, 112), (180, 119), (179, 121), (149, 114)],
        0x30646A,
    );
    boxed(canvas, 31.0, 130.0, 191.0, 3.0, 0xF2DA8B);
    polygon(
        canvas,
        &[(30, 134), (224, 134), (221, 139), (33, 139)],
        0xA98B45,
    );
    boxed(canvas, 34.0, 134.0, 185.0, 2.0, 0xD2B566);
    // Back-row balls precede the foreground ball for correct depth ordering.
    for index in [0usize, 2, 1] {
        let (center, baseline) = BALL_CENTERS[index];
        let (tilt, lift) = ball_motion(elapsed, selected == index as i32, reduced_motion);
        let inset = (lift / 2.0).trunc();
        boxed(
            canvas,
            center - 10.0 + inset,
            baseline + 10.0,
            23.0 - inset * 2.0,
            4.0,
            0x42504A,
        );
        boxed(
            canvas,
            center - 6.0 + inset,
            baseline + 9.0,
            16.0 - inset * 2.0,
            6.0,
            0x31433D,
        );
        draw_ball(canvas, at, center, baseline - lift, tilt);
        if selected == index as i32 {
            let (c, tip) = (center as i32, baseline as i32 - 19);
            polygon(
                canvas,
                &[
                    (c - 5, tip - 5),
                    (c + 5, tip - 5),
                    (c + 5, tip - 2),
                    (c + 1, tip + 2),
                    (c - 1, tip + 2),
                    (c - 5, tip - 2),
                ],
                0x352420,
            );
            boxed(
                canvas,
                center - 4.0,
                f64::from(tip) - 4.0,
                8.0,
                2.0,
                0xFFE59B,
            );
            boxed(
                canvas,
                center - 2.0,
                f64::from(tip) - 2.0,
                4.0,
                2.0,
                0xF4C765,
            );
        }
    }
}

/// macOS `drawBall`: a 25-pixel sphere with quantised Lambert light, rotated by `tilt` degrees.
pub fn draw_ball(canvas: &mut Canvas, at: Place, x: f64, y: f64, tilt: f64) {
    const REDS: [u32; 5] = [0x762E38, 0xAE3540, 0xDA4245, 0xF66058, 0xFF9180];
    const WHITES: [u32; 5] = [0x657C80, 0x98ACA5, 0xC8D5BF, 0xEDF0D6, 0xFFFFEC];
    let angle = tilt * std::f64::consts::PI / 180.0;
    for row in -12i32..=12 {
        for column in -12i32..=12 {
            let distance = f64::from(column * column + row * row) * 225.0 / 144.0;
            if distance > 225.0 {
                continue;
            }
            let (c, r) = (f64::from(column), f64::from(row));
            let u = (c * angle.cos() + r * angle.sin()) * 1.25;
            let v = (-c * angle.sin() + r * angle.cos()) * 1.25;
            let z = (1.0 - distance / 225.0).max(0.0).sqrt();
            let light = (-0.45 * c / 12.0 - 0.55 * r / 12.0 + 0.7 * z).max(0.0);
            let band = v - 3.5 * z;
            let button = u * u + (v - 3.5) * (v - 3.5);
            let shade = if distance > 200.0 {
                if column < 0 && row < 0 {
                    0x63726A
                } else {
                    0x263C3D
                }
            } else if button < 25.0 {
                if button > 14.0 {
                    0x293E40
                } else if button > 7.0 {
                    if v < 3.5 { 0xFFFFFF } else { 0x91AAA7 }
                } else {
                    0xE8F6E7
                }
            } else if band.abs() < 1.7 {
                if light > 0.7 { 0x536A69 } else { 0x293E40 }
            } else if (column + 4) * (column + 4) + (row + 6) * (row + 6) < 5 {
                0xFFF1D7
            } else {
                let level = ((light * 5.0) as usize).min(4);
                if band < 0.0 {
                    REDS[level]
                } else {
                    WHITES[level]
                }
            };
            let (left, top) = ((x + c) * at.scale + at.x, (y + r) * at.scale + at.y);
            canvas.fill_rect(left, top, left + at.scale, top + at.scale, shade);
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Region {
    Kanto,
    Johto,
}

impl Region {
    /// `StarterRegion.rawValue`.
    pub fn name(self) -> &'static str {
        match self {
            Region::Kanto => "kanto",
            Region::Johto => "johto",
        }
    }
    pub fn from_name(name: &str) -> Option<Region> {
        match name {
            "kanto" => Some(Region::Kanto),
            "johto" => Some(Region::Johto),
            _ => None,
        }
    }
    /// `StarterRegionLabel.title`.
    pub fn title(self) -> &'static str {
        match self {
            Region::Kanto => "관동",
            Region::Johto => "성도",
        }
    }
}

/// `StarterRegion.choosable(johto: true)`: the Kanto case first.
pub const REGIONS: [Region; 2] = [Region::Kanto, Region::Johto];

/// `StarterSelectionState.Candidate`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Candidate {
    pub species: &'static str,
    pub types: &'static [&'static str],
    pub dex: u32,
}

impl Candidate {
    /// The Korean key of its classification (`L10n.t` source).
    pub fn classification(self) -> &'static str {
        match self.species {
            "Bulbasaur" => "씨앗포켓몬",
            "Charmander" => "도롱뇽포켓몬",
            "Squirtle" => "꼬마거북포켓몬",
            "Chikorita" => "잎사귀포켓몬",
            "Cyndaquil" => "불쥐포켓몬",
            "Totodile" => "큰턱포켓몬",
            _ => "포켓몬",
        }
    }
}

pub const KANTO: [Candidate; 3] = [
    Candidate {
        species: "Bulbasaur",
        types: &["grass", "poison"],
        dex: 1,
    },
    Candidate {
        species: "Charmander",
        types: &["fire"],
        dex: 4,
    },
    Candidate {
        species: "Squirtle",
        types: &["water"],
        dex: 7,
    },
];
pub const JOHTO: [Candidate; 3] = [
    Candidate {
        species: "Chikorita",
        types: &["grass"],
        dex: 152,
    },
    Candidate {
        species: "Cyndaquil",
        types: &["fire"],
        dex: 155,
    },
    Candidate {
        species: "Totodile",
        types: &["water"],
        dex: 158,
    },
];

pub fn candidates(region: Region) -> &'static [Candidate; 3] {
    match region {
        Region::Kanto => &KANTO,
        Region::Johto => &JOHTO,
    }
}

/// `StarterDexEntry` (PokeAPI, pinned revision e5b79b2e): height in decimetres, weight in hectograms and the
/// Korean entry (the `L10n.t` key).
pub fn dex_entry(species: &str) -> Option<(u32, u32, &'static str)> {
    Some(match species {
        "Bulbasaur" => (
            7,
            69,
            "태어났을 때부터 등에 이상한 씨앗이 심어져 있으며 몸과 함께 자란다고 한다.",
        ),
        "Charmander" => (
            6,
            85,
            "꼬리의 불꽃은 파이리의 생명력의 상징이다. 건강할 때 왕성하게 불타오른다.",
        ),
        "Squirtle" => (
            5,
            90,
            "등껍질에 숨어 몸을 보호한다. 상대의 빈틈을 놓치지 않고 물을 뿜어내어 반격한다.",
        ),
        "Chikorita" => (
            9,
            64,
            "머리의 잎사귀에서 살짝 달콤한 향기가 감돈다. 얌전하며 햇볕을 쬐는 것을 매우 좋아한다.",
        ),
        "Cyndaquil" => (
            5,
            79,
            "겁이 많아서 늘 몸을 웅크리고 있다. 습격당하면 등의 불꽃을 타오르게 해서 몸을 보호한다.",
        ),
        "Totodile" => (
            6,
            95,
            "작아도 성격은 아주 거칠다. 눈앞에서 움직이는 것이 있으면 무조건 물어버린다.",
        ),
        _ => return None,
    })
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    ChoosingCase,
    Opening,
    Choosing,
    Closing,
    Preview,
    Submitting,
}

/// macOS `StarterSelectionState` with Johto on (two cases). No Pokémon exists until `confirm` returns one.
#[derive(Clone, Debug, PartialEq)]
pub struct Selection {
    pub region_index: usize,
    pub index: usize,
    pub phase: Phase,
    pub previewed_at: f64,
    pub confirmation: usize,
    /// When the case began opening or closing; the scene plays from here.
    pub transition_started_at: f64,
}

impl Default for Selection {
    fn default() -> Self {
        Selection {
            region_index: 0,
            index: 0,
            phase: Phase::ChoosingCase,
            previewed_at: 0.0,
            confirmation: 0,
            transition_started_at: 0.0,
        }
    }
}

impl Selection {
    pub fn region(&self) -> Region {
        REGIONS[self.region_index.min(REGIONS.len() - 1)]
    }
    pub fn candidate(&self) -> Candidate {
        candidates(self.region())[self.index.min(2)]
    }
    pub fn move_case(&mut self, index: i32) {
        if self.phase != Phase::ChoosingCase {
            return;
        }
        let next = index.clamp(0, REGIONS.len() as i32 - 1) as usize;
        if next != self.region_index {
            self.index = 0;
        }
        self.region_index = next;
    }
    pub fn open_case(&mut self, time: f64) {
        if self.phase == Phase::ChoosingCase {
            self.phase = Phase::Opening;
            self.transition_started_at = time;
        }
    }
    /// Esc, the mouse 돌아가기 and the menu key inside the case: the lid closes back to the case choice.
    pub fn close_case(&mut self, time: f64) {
        if self.phase == Phase::Choosing {
            self.phase = Phase::Closing;
            self.transition_started_at = time;
        }
    }
    /// Enter during the opening or closing (or its end): straight to its last frame.
    pub fn skip_transition(&mut self) {
        match self.phase {
            Phase::Opening => self.phase = Phase::Choosing,
            Phase::Closing => self.phase = Phase::ChoosingCase,
            _ => {}
        }
    }
    pub fn move_to(&mut self, index: i32) {
        if self.phase == Phase::Choosing {
            self.index = index.clamp(0, 2) as usize;
        }
    }
    pub fn preview(&mut self, time: f64) {
        if self.phase == Phase::Choosing {
            self.phase = Phase::Preview;
            self.confirmation = 0;
            self.previewed_at = time;
        }
    }
    pub fn back(&mut self) {
        if self.phase == Phase::Preview {
            self.phase = Phase::Choosing;
        }
    }
    pub fn move_confirmation(&mut self, index: i32) {
        if self.phase == Phase::Preview {
            self.confirmation = index.clamp(0, 1) as usize;
        }
    }
    /// A deliberate confirmation: half a second after the preview opens, so a double click or second
    /// Enter does not choose by accident.
    pub fn can_confirm(&self, time: f64) -> bool {
        self.phase == Phase::Preview && time.is_finite() && time - self.previewed_at >= 0.5
    }
    /// The panel closed: it opens again on the case choice with the same case and ball under the cursor.
    pub fn reopen(&mut self) {
        self.phase = Phase::ChoosingCase;
        self.confirmation = 0;
        self.previewed_at = 0.0;
    }
    /// Keeps only the cursor of another selection.
    pub fn remember(&mut self, other: &Selection) {
        self.region_index = other.region_index;
        self.index = other.index;
    }
    pub fn confirm(&mut self, time: f64) -> Option<&'static str> {
        if !self.can_confirm(time) {
            return None;
        }
        self.phase = Phase::Submitting;
        Some(self.candidate().species)
    }
    pub fn rejected(&mut self) {
        if self.phase == Phase::Submitting {
            self.phase = Phase::Preview;
        }
    }
}

/// `StarterCasePlates.Kind`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Plate {
    Choose,
    Opening,
    Open,
    Reward,
}

/// The plate's resource path: lossless WebP, as macOS ships them.
pub fn plate_path(kind: Plate, region: Region) -> String {
    let name = match kind {
        Plate::Choose => "starter-case-choose".to_owned(),
        Plate::Opening => format!("starter-case-opening-{}", region.name()),
        Plate::Open => format!("starter-case-open-{}", region.name()),
        Plate::Reward => format!("starter-case-reward-{}", region.name()),
    };
    format!("StarterBriefcaseArtwork/{name}.webp")
}
pub const INVITATION_PATH: &str = "StarterBriefcaseArtwork/starter-case-invitation.webp";
pub const BALL_PATH: &str = "CaptureBalls/capture-pokeBall-00.png";
pub const HAND_PATH: &str = "HGSSBoxArtwork/pc-hand-open.png";

/// `StarterCasePlates.fallback`: without private-assets the scene draws a flat ground.
pub fn plate_fallback(kind: Plate) -> u32 {
    if kind == Plate::Reward {
        0x6B5CA8
    } else {
        0x458533
    }
}

/// Centre of each closed case on the choose plate, in panel points.
pub fn case_center(region: Region) -> (f64, f64) {
    match region {
        Region::Kanto => (139.0, 155.0),
        Region::Johto => (375.0, 151.0),
    }
}
/// Centre of the selection ring on the grass.
pub fn case_base(region: Region) -> (f64, f64) {
    match region {
        Region::Kanto => (152.0, 202.0),
        Region::Johto => (368.0, 196.0),
    }
}
/// The middle of each case's top edge, where the hand's fingertip touches.
pub fn case_top(region: Region) -> (f64, f64) {
    match region {
        Region::Kanto => (139.0, 92.0),
        Region::Johto => (375.0, 93.0),
    }
}
/// The closed case's body (x, y, w, h): the ring mask and click target.
pub fn case_footprint(region: Region) -> (f64, f64, f64, f64) {
    match region {
        Region::Kanto => (30.0, 82.0, 218.0, 144.0),
        Region::Johto => (269.0, 80.0, 212.0, 140.0),
    }
}
/// Centres of the three leather loops on the open and the reward plates.
pub const OPEN_LOOPS: [(f64, f64); 3] = [(141.0, 163.0), (226.0, 216.0), (354.0, 175.0)];
pub const REWARD_LOOPS: [(f64, f64); 3] = [(179.0, 222.0), (252.0, 252.0), (328.0, 222.0)];
/// `StarterBallRow`: ball centre above its loop, the selected ball's lift and the ball's size, in points.
pub const BALL_SEAT: f64 = 12.0;
pub const BALL_LIFT: f64 = 4.0;
pub const BALL_SIZE: f64 = 64.0;

/// macOS `StarterCaseOpening`: one frame of the opening (closing plays it backwards).
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Opening {
    pub zoom: f64,
    pub pan: f64,
    pub shake: f64,
    pub plate: Plate,
    pub bloom: f64,
    pub balls: [f64; 3],
}

impl Opening {
    pub const CLASPS: f64 = 0.25;
    pub const DURATION: f64 = 1.6;
    pub const REDUCED_DURATION: f64 = 0.25;
    pub const CUTS: [f64; 2] = [0.85, 1.15];
    pub const BLOOM_HOLD: f64 = 0.07;
    pub const BLOOM_RISE: f64 = 0.08;
    pub const MAX_ZOOM: f64 = 1.75;
    pub const REST: Opening = Opening {
        zoom: 1.0,
        pan: 0.0,
        shake: 0.0,
        plate: Plate::Choose,
        bloom: 0.0,
        balls: [0.0; 3],
    };
    pub const FINISHED: Opening = Opening {
        zoom: 1.75,
        pan: 1.0,
        shake: 0.0,
        plate: Plate::Open,
        bloom: 0.0,
        balls: [1.0; 3],
    };

    pub fn duration(reduced_motion: bool) -> f64 {
        if reduced_motion {
            Self::REDUCED_DURATION
        } else {
            Self::DURATION
        }
    }

    pub fn frame(elapsed: f64, reduced_motion: bool) -> Opening {
        if !elapsed.is_finite() {
            return Self::FINISHED;
        }
        let t = elapsed.max(0.0);
        if reduced_motion {
            // The open plate at once; only the balls fade in.
            let fade = (t / Self::REDUCED_DURATION).min(1.0);
            return Opening {
                plate: Plate::Open,
                balls: [fade; 3],
                ..Self::REST
            };
        }
        let progress = |start: f64, length: f64| ((t - start) / length).clamp(0.0, 1.0);
        let camera = 1.0 - (1.0 - progress(Self::CLASPS, 0.7)).powi(2);
        Opening {
            shake: if t < Self::CLASPS && (t / 0.05) as i64 % 2 == 1 {
                1.0
            } else {
                0.0
            },
            zoom: 1.0 + (Self::MAX_ZOOM - 1.0) * camera,
            pan: camera,
            plate: if t < Self::CUTS[0] {
                Plate::Choose
            } else if t < Self::CUTS[1] {
                Plate::Opening
            } else {
                Plate::Open
            },
            bloom: Self::CUTS
                .iter()
                .map(|cut| {
                    1.0 - (((t - cut).abs() - Self::BLOOM_HOLD).max(0.0) / Self::BLOOM_RISE)
                        .min(1.0)
                })
                .fold(0.0, f64::max),
            balls: [0, 1, 2].map(|i| progress(1.3 + 0.1 * f64::from(i), 0.1)),
        }
    }

    /// Where the camera brings the chosen case's centre (the handle on each half-open plate).
    pub fn case_target(region: Region) -> (f64, f64) {
        match region {
            Region::Kanto => (255.0, 221.0),
            Region::Johto => (261.0, 235.0),
        }
    }

    /// The shake also scales the plate by 2%, so its 2-point offset never shows an edge.
    pub fn plate_scale(&self) -> f64 {
        self.zoom.max(if self.shake > 0.0 { 1.02 } else { 1.0 })
    }

    /// The choose plate's offset, kept so the scaled 512×384 plate always covers the panel.
    pub fn offset(&self, region: Region) -> (f64, f64) {
        let (w, h) = (512.0, 384.0);
        let (cx, cy) = case_center(region);
        let (tx, ty) = Self::case_target(region);
        let s = self.plate_scale();
        let x = (tx - cx) * self.pan + self.shake * 2.0 * if cx < w / 2.0 { -1.0 } else { 1.0 };
        let y = (ty - cy) * self.pan;
        (
            x.clamp(-(w - cx) * (s - 1.0), cx * (s - 1.0)),
            y.clamp(-(h - cy) * (s - 1.0), cy * (s - 1.0)),
        )
    }

    /// The choose plate's rectangle (x, y, w, h) in points: scaled about the case centre, then offset.
    pub fn choose_plate_rect(&self, region: Region) -> (f64, f64, f64, f64) {
        let (cx, cy) = case_center(region);
        let s = self.plate_scale();
        let (ox, oy) = self.offset(region);
        (
            cx * (1.0 - s) + ox,
            cy * (1.0 - s) + oy,
            512.0 * s,
            384.0 * s,
        )
    }
}

/// `StarterRing` centred at `centre` (points) in a `size` frame: a 7-point ink keyline, a 3-point coloured line
/// and a soft glow of the colour. Pixels inside `cut` (x, y, w, h) are left alone (the ring passes behind a case).
pub fn ring(
    canvas: &mut Canvas,
    (cx, cy): (f64, f64),
    (w, h): (f64, f64),
    color: u32,
    cut: Option<(f64, f64, f64, f64)>,
    k: f64,
) {
    let (a, b) = (w / 2.0, h / 2.0);
    let reach = 12.0;
    let (x0, x1) = (
        ((cx - a - reach) * k).floor().max(0.0) as i64,
        (((cx + a + reach) * k).ceil() as i64).min(i64::from(canvas.width)),
    );
    let (y0, y1) = (
        ((cy - b - reach) * k).floor().max(0.0) as i64,
        (((cy + b + reach) * k).ceil() as i64).min(i64::from(canvas.height)),
    );
    for y in y0..y1 {
        for x in x0..x1 {
            let (px, py) = ((x as f64 + 0.5) / k, (y as f64 + 0.5) / k);
            if cut.is_some_and(|(l, t, cw, ch)| px >= l && px < l + cw && py >= t && py < t + ch) {
                continue;
            }
            let (dx, dy) = (px - cx, py - cy);
            let f = ((dx / a).powi(2) + (dy / b).powi(2)).sqrt();
            let g = ((dx / (a * a)).powi(2) + (dy / (b * b)).powi(2)).sqrt();
            if g == 0.0 {
                continue;
            }
            // Distance to the ellipse in points (first-order).
            let d = ((f - 1.0) * f / g).abs();
            let target = &mut canvas.pixels[y as usize * canvas.width as usize + x as usize];
            let glow = 0.8 * (-((d - 3.5).max(0.0)).powi(2) / 8.0).exp();
            *target = crate::canvas::blend(color, *target, glow * 0.6);
            let cover = |half: f64| ((half - d) * k + 0.5).clamp(0.0, 1.0);
            *target = crate::canvas::blend(0x333D40, *target, cover(3.5));
            *target = crate::canvas::blend(color, *target, cover(1.5));
        }
    }
}

/// `StarterCaseBloom`: the warm light hiding each plate cut, opaque over the whole panel at 1.
pub fn bloom(canvas: &mut Canvas, amount: f64, k: f64) {
    const LIGHT: u32 = 0xFFF2D6;
    if amount <= 0.0 {
        return;
    }
    if amount >= 1.0 {
        canvas.fill_rect(0.0, 0.0, 512.0 * k, 384.0 * k, LIGHT);
        return;
    }
    let (cx, cy) = (256.0, 384.0 * 0.52);
    let (start, end) = (40.0 * amount, 40.0 + 360.0 * amount);
    let opacity = (amount * 2.0).min(1.0);
    let (w, h) = (canvas.width as usize, canvas.height as usize);
    for y in 0..h {
        for x in 0..w {
            let r = ((x as f64 + 0.5) / k - cx).hypot((y as f64 + 0.5) / k - cy);
            let t = ((r - start) / (end - start)).clamp(0.0, 1.0);
            let a = (1.0 - t) * opacity;
            if a > 0.0 {
                let target = &mut canvas.pixels[y * w + x];
                *target = crate::canvas::blend(LIGHT, *target, a);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// macOS `StarterSelectionTests` (readiness, re-entry, one deliberate confirmation, edges) with the cases.
    #[test]
    fn selection_follows_the_macos_rules() {
        let mut s = Selection::default();
        assert_eq!(
            s.phase,
            Phase::ChoosingCase,
            "Johto on starts on the case choice"
        );
        assert_eq!(s.confirm(10.0), None);
        s.move_to(2);
        assert_eq!(s.index, 0, "no ball moves before a case is open");
        s.open_case(0.0);
        s.skip_transition();
        assert_eq!(s.phase, Phase::Choosing);
        s.move_to(-1);
        assert_eq!(s.index, 0);
        s.move_to(99);
        assert_eq!(s.index, 2);
        s.preview(10.0);
        s.move_to(0);
        assert_eq!(
            s.candidate().species,
            "Squirtle",
            "the choice is fixed while previewing"
        );
        assert!(!s.can_confirm(10.499));
        assert!(!s.can_confirm(f64::INFINITY));
        assert!(s.can_confirm(10.5));
        assert_eq!(s.confirm(10.1), None, "too soon after the preview opened");
        s.move_confirmation(1);
        assert_eq!(s.confirmation, 1);
        s.reopen();
        assert_eq!(
            (s.phase, s.index, s.confirmation),
            (Phase::ChoosingCase, 2, 0)
        );
        assert!(!s.can_confirm(11.0));
        s.open_case(20.0);
        s.skip_transition();
        s.preview(20.0);
        assert_eq!(s.confirm(20.5), Some("Squirtle"));
        assert_eq!(s.confirm(21.0), None);
        s.rejected();
        assert_eq!(s.phase, Phase::Preview);
        s.back();
        assert_eq!((s.phase, s.index), (Phase::Choosing, 2));
    }

    /// `StarterCaseTests.theMousePathReachesEveryStep`'s clamping and `eachOfTheSixStartersCanBeChosen` at the
    /// state level: every starter of both cases, after closing the case once.
    #[test]
    fn each_of_the_six_starters_can_be_chosen() {
        let mut clamped = Selection::default();
        clamped.move_case(5);
        assert_eq!(clamped.region_index, 1);
        clamped.move_case(-3);
        assert_eq!(clamped.region_index, 0);
        for (case, ball, species) in [
            (0, 0, "Bulbasaur"),
            (0, 1, "Charmander"),
            (0, 2, "Squirtle"),
            (1, 0, "Chikorita"),
            (1, 1, "Cyndaquil"),
            (1, 2, "Totodile"),
        ] {
            let mut s = Selection::default();
            s.move_case(case);
            s.open_case(0.0);
            s.skip_transition();
            s.move_to(2);
            s.close_case(1.0);
            assert_eq!(s.phase, Phase::Closing);
            s.skip_transition();
            assert_eq!(s.phase, Phase::ChoosingCase);
            s.open_case(2.0);
            s.skip_transition();
            assert_eq!(s.index, 2, "the cursor stayed on the third ball");
            s.move_to(ball);
            s.preview(3.0);
            assert_eq!(s.confirm(3.5), Some(species));
        }
        let mut other = Selection::default();
        other.move_case(1);
        other.open_case(0.0);
        other.skip_transition();
        other.move_to(1);
        let mut fresh = Selection::default();
        fresh.remember(&other);
        assert_eq!(
            (fresh.phase, fresh.region(), fresh.index),
            (Phase::ChoosingCase, Region::Johto, 1)
        );
        fresh.move_case(0);
        assert_eq!(fresh.index, 0, "another case starts on its first ball");
    }

    /// `StarterCaseTests.openingTimeAndEnterSkip`.
    #[test]
    fn opening_time_and_enter_skip() {
        assert!((1.4..=1.8).contains(&Opening::duration(false)));
        assert!(Opening::duration(true) <= 0.3);
        for reduced in [false, true] {
            let end = Opening::frame(Opening::duration(reduced), reduced);
            assert!(end.plate == Plate::Open && end.bloom == 0.0 && end.balls == [1.0; 3]);
            assert_eq!(Opening::frame(0.0, reduced).balls, [0.0; 3]);
        }
        for cut in Opening::CUTS {
            for time in [cut - 0.05, cut, cut + 0.05] {
                assert_eq!(Opening::frame(time, false).bloom, 1.0, "{time}");
            }
        }
        // The scaled choose plate always covers the panel.
        for region in REGIONS {
            for t in [0.0, 0.1, 0.4, 0.8] {
                let (x, y, w, h) = Opening::frame(t, false).choose_plate_rect(region);
                assert!(
                    x <= 1e-9 && y <= 1e-9 && x + w >= 512.0 - 1e-9 && y + h >= 384.0 - 1e-9,
                    "{t}"
                );
            }
        }
        let mut s = Selection::default();
        s.open_case(10.0);
        assert_eq!(s.phase, Phase::Opening);
        s.skip_transition();
        assert_eq!(s.phase, Phase::Choosing);
        assert_eq!(
            plate_path(Plate::Open, Region::Johto),
            "StarterBriefcaseArtwork/starter-case-open-johto.webp"
        );
        assert!(
            KANTO
                .iter()
                .chain(&JOHTO)
                .all(|c| dex_entry(c.species).is_some())
        );
    }

    #[test]
    fn motion_and_reveal_match_macos() {
        assert_eq!(ball_motion(0.5, false, false), (0.0, 0.0));
        assert_eq!(ball_motion(0.5, true, true), (0.0, 0.0));
        assert_eq!(
            ball_motion(2.0, true, false),
            (0.0, 0.0),
            "pause after 65% of the 2.4 s cycle"
        );
        let (_, lift) = ball_motion(0.78, true, false);
        assert!((lift - 4.0).abs() < 1e-9, "the lift peaks mid-wobble");
        assert_eq!(reveal_fraction(0.0, false), 0.0);
        assert_eq!(reveal_fraction(0.15, false), 0.5);
        assert_eq!(reveal_fraction(1.0, false), 1.0);
        assert_eq!(reveal_fraction(0.0, true), 1.0);
    }

    #[test]
    fn fills_sample_pixel_centres() {
        let mut c = Canvas::new(4, 4, 0);
        c.fill_rect(1.0, 0.0, 3.0, 1.0, 0xFF0000);
        assert_eq!(
            c.pixels[0..4],
            [0, 0xFFFF_0000, 0xFFFF_0000, 0],
            "whole-pixel edges cover fully"
        );
        c.fill_rect(0.0, 1.5, 1.0, 3.0, 0xFFFFFF);
        assert_eq!(
            c.pixels[4], 0x8080_8080,
            "half a pixel is blended at half coverage"
        );
        assert_eq!(c.pixels[8], 0xFFFF_FFFF);
        let mut c = Canvas::new(4, 4, 0);
        c.fill_polygon(&[(0.0, 0.0), (4.0, 0.0), (0.0, 4.0)], 0xABCDEF);
        assert_eq!(
            c.pixels.iter().filter(|&&p| p != 0).count(),
            6,
            "the lower-left triangle of a 4×4 square"
        );
    }

    /// Compares the artwork with the macOS render of the same state (`StarterBriefcaseVisualTests`
    /// `starter-choice-<n>.png`, 512×384 at 1×). Set POKEAILDAY_STARTER_REFERENCE to the folder of those PNGs;
    /// without it this check is skipped.
    #[test]
    fn artwork_matches_the_macos_render() {
        let Some(folder) = std::env::var_os("POKEAILDAY_STARTER_REFERENCE") else {
            return;
        };
        for index in 0..3 {
            let path = std::path::Path::new(&folder).join(format!("starter-choice-{index}.png"));
            let reference = read_png(&path);
            let mut canvas = Canvas::new(512, 284, 0);
            draw_artwork(
                &mut canvas,
                Place {
                    scale: 2.0,
                    x: 0.0,
                    y: 0.0,
                },
                index,
                0.5,
                false,
                true,
            );
            let differing = canvas
                .pixels
                .iter()
                .zip(&reference)
                .filter(|(a, b)| {
                    let channel = |p: u32, s: u32| ((p >> s) & 255) as i32;
                    (0..3).any(|k| (channel(**a, k * 8) - channel(**b, k * 8)).abs() > 8)
                })
                .count();
            eprintln!("choice {index}: {differing} pixels differ from the macOS render");
            assert_eq!(differing, 0, "choice {index}");
        }
    }

    fn read_png(path: &std::path::Path) -> Vec<u32> {
        let mut decoder = png::Decoder::new(std::io::Cursor::new(std::fs::read(path).unwrap()));
        decoder.set_transformations(png::Transformations::normalize_to_color8());
        let mut reader = decoder.read_info().unwrap();
        let mut buffer = vec![0; reader.output_buffer_size().unwrap()];
        let info = reader.next_frame(&mut buffer).unwrap();
        let channels = info.line_size / info.width as usize;
        (0..284usize)
            .flat_map(|y| (0..512usize).map(move |x| (y, x)))
            .map(|(y, x)| {
                let p = &buffer[y * info.line_size + x * channels..];
                0xFF00_0000 | u32::from(p[0]) << 16 | u32::from(p[1]) << 8 | u32::from(p[2])
            })
            .collect()
    }
}
