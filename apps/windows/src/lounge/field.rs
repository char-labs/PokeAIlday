//! `LoungeField.swift` and `LoungeGuide.swift`: the Lounge's grid, its counters and guests, and the player walking
//! one 60 Hz frame at a time.

pub mod escort;
use std::collections::{HashMap, HashSet, VecDeque};
use std::path::Path;

use serde::Deserialize;

/// The walkable grid from `lounge-layout.json`: '.' floor, 'M' doormat, '#' blocked.
#[derive(Clone, Deserialize)]
pub struct Layout {
    floors: HashMap<String, Floor>,
    #[serde(default)]
    pub doors: HashMap<String, Doors>,
}

#[derive(Clone, Deserialize)]
struct Floor {
    rows: Vec<String>,
    heights: Vec<Vec<f32>>,
}

/// A link counter's gate and back door origins in scene units.
#[derive(Clone, Deserialize)]
pub struct Doors {
    pub gate: Vec<f32>,
    pub door: Vec<f32>,
}

impl Layout {
    pub fn load(folder: &Path) -> Option<Layout> {
        serde_json::from_slice(&crate::assets::read(folder.join("lounge-layout.json")).ok()?).ok()
    }

    fn floor(&self) -> Option<&Floor> {
        self.floors.get("1F")
    }

    fn cell(&self, tile: Tile) -> u8 {
        let Some(row) = self
            .floor()
            .and_then(|f| usize::try_from(tile.z).ok().and_then(|z| f.rows.get(z)))
        else {
            return b'#';
        };
        usize::try_from(tile.x)
            .ok()
            .and_then(|x| row.as_bytes().get(x))
            .copied()
            .unwrap_or(b'#')
    }

    pub fn is_floor(&self, tile: Tile) -> bool {
        self.cell(tile) == b'.' || self.is_mat(tile)
    }

    pub fn is_mat(&self, tile: Tile) -> bool {
        self.cell(tile) == b'M'
    }

    pub fn height(&self, tile: Tile) -> f32 {
        self.floor()
            .and_then(|f| {
                f.heights
                    .get(usize::try_from(tile.z).ok()?)?
                    .get(usize::try_from(tile.x).ok()?)
            })
            .copied()
            .unwrap_or(0.0)
    }

    /// Every row's width and the row count.
    pub fn rows(&self) -> &[String] {
        self.floor().map_or(&[][..], |f| &f.rows[..])
    }

    /// The gates' and doors' origins, trade first.
    pub fn door_origins(&self) -> Vec<([f32; 3], [f32; 3])> {
        ["trade", "battle"]
            .iter()
            .filter_map(|k| {
                let d = self.doors.get(*k)?;
                Some((
                    [*d.gate.first()?, *d.gate.get(1)?, *d.gate.get(2)?],
                    [*d.door.first()?, *d.door.get(1)?, *d.door.get(2)?],
                ))
            })
            .collect()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Tile {
    pub x: i32,
    pub z: i32,
}

impl Tile {
    pub const fn new(x: i32, z: i32) -> Tile {
        Tile { x, z }
    }
    pub fn moved(self, f: Facing) -> Tile {
        Tile::new(self.x + f.dx(), self.z + f.dz())
    }
}

/// Sheet rows of the field actors: back, front, left, right.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Facing {
    Up = 0,
    Down = 1,
    Left = 2,
    Right = 3,
}

impl Facing {
    pub const ALL: [Facing; 4] = [Facing::Up, Facing::Down, Facing::Left, Facing::Right];
    pub fn dx(self) -> i32 {
        match self {
            Facing::Left => -1,
            Facing::Right => 1,
            _ => 0,
        }
    }
    pub fn dz(self) -> i32 {
        match self {
            Facing::Up => -1,
            Facing::Down => 1,
            _ => 0,
        }
    }
    pub fn opposite(self) -> Facing {
        [Facing::Down, Facing::Up, Facing::Right, Facing::Left][self as usize]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Counter {
    Items,
    TechnicalMachines,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Service {
    Heal,
    Shop,
    Drinks,
    Pc,
    Tv,
    Trade,
    Battle,
    Exchange(Counter),
    Guide(Guide),
}

impl Service {
    /// `LoungeService.analyticsName` for `lounge_facility_used`.
    pub fn analytics_name(self) -> &'static str {
        match self {
            Service::Heal => "heal",
            Service::Shop => "shop",
            Service::Drinks => "drinks",
            Service::Pc => "pc",
            Service::Tv => "tv",
            Service::Trade => "trade",
            Service::Battle => "battle",
            Service::Exchange(_) => "exchange",
            Service::Guide(_) => "guide",
        }
    }
}

/// Someone or something used from one tile, facing one way.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Spot {
    /// The staff member's or PC's own tile.
    pub target: Tile,
    pub stand: Tile,
    pub facing: Facing,
    pub service: Service,
    /// Actor sheet, `None` for a PC, the drink cooler or the TV.
    pub sheet: Option<&'static str>,
    pub staff_facing: Facing,
}

const fn spot(
    target: Tile,
    stand: Tile,
    facing: Facing,
    service: Service,
    sheet: Option<&'static str>,
    staff: Facing,
) -> Spot {
    Spot {
        target,
        stand,
        facing,
        service,
        sheet,
        staff_facing: staff,
    }
}

/// `LoungeSpot.all`.
pub const SPOTS: [Spot; 10] = [
    spot(
        Tile::new(15, 4),
        Tile::new(15, 6),
        Facing::Up,
        Service::Heal,
        Some("lounge-actor-nurse"),
        Facing::Down,
    ),
    spot(
        Tile::new(17, 5),
        Tile::new(17, 6),
        Facing::Up,
        Service::Pc,
        None,
        Facing::Down,
    ),
    spot(
        Tile::new(7, 4),
        Tile::new(7, 6),
        Facing::Up,
        Service::Trade,
        Some("lounge-actor-link-reception"),
        Facing::Down,
    ),
    spot(
        Tile::new(11, 4),
        Tile::new(11, 6),
        Facing::Up,
        Service::Battle,
        Some("lounge-actor-link-reception"),
        Facing::Down,
    ),
    spot(
        Tile::new(1, 6),
        Tile::new(3, 6),
        Facing::Left,
        Service::Exchange(Counter::Items),
        Some("lounge-actor-bp-clerk"),
        Facing::Right,
    ),
    spot(
        Tile::new(1, 8),
        Tile::new(3, 8),
        Facing::Left,
        Service::Exchange(Counter::TechnicalMachines),
        Some("lounge-actor-bp-clerk"),
        Facing::Right,
    ),
    spot(
        Tile::new(18, 9),
        Tile::new(16, 9),
        Facing::Right,
        Service::Shop,
        Some("lounge-actor-mart-clerk"),
        Facing::Left,
    ),
    spot(
        Tile::new(2, 3),
        Tile::new(3, 4),
        Facing::Up,
        Service::Tv,
        None,
        Facing::Down,
    ),
    spot(
        Tile::new(3, 3),
        Tile::new(3, 4),
        Facing::Up,
        Service::Tv,
        None,
        Facing::Down,
    ),
    spot(
        Tile::new(18, 5),
        Tile::new(18, 6),
        Facing::Up,
        Service::Drinks,
        None,
        Facing::Down,
    ),
];

/// Where the player stands.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Place {
    pub tile: Tile,
    pub facing: Facing,
}

impl Place {
    /// On the doormat, facing the heal counter.
    pub const ENTRANCE: Place = Place {
        tile: Tile::new(15, 11),
        facing: Facing::Up,
    };
}

/// Lounge guests who pass on a tip (`LoungeGuide`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Guide {
    CenterStroll,
    CenterLead,
    CenterBox,
    MartSleep,
    MartHeartScale,
    FrontierSash,
    FrontierBp,
    TradeEvolve,
    TradeAlert,
    BattleFlat,
    BattleRecord,
    TvWatcher,
    PcHelper,
    /// The girl on a front-row seat who shows the pet's right-click menu, every visit
    /// (docs/specs/2026-12-17-pet-menu-discoverability.md).
    PetMenuHelper,
    /// The egg keeper by the entrance (Johto stage 6): his lines come from `View::egg_dialogue`.
    EggKeeper,
}

impl Guide {
    /// The eleven who take turns visiting, five at a time.
    pub const GUESTS: [Guide; 11] = [
        Guide::CenterStroll,
        Guide::CenterLead,
        Guide::CenterBox,
        Guide::MartSleep,
        Guide::MartHeartScale,
        Guide::FrontierSash,
        Guide::FrontierBp,
        Guide::TradeEvolve,
        Guide::TradeAlert,
        Guide::BattleFlat,
        Guide::BattleRecord,
    ];

    /// The Korean source pages, translated through `localization-en.json`.
    pub fn pages(self) -> &'static [&'static str] {
        match self {
            Guide::CenterStroll => &[
                "우리 애는 바탕화면에만 나가면\n그렇게 산책을 좋아한단다.",
                "펫을 우클릭해서 「펫 고정」을 풀었더니\nAI가 일할 때 창 위를 걷더구나.",
                "회사에선 나도 내 일에 집중해야지.\n산책은 그 녀석한테 맡기고 말이야.",
            ],
            Guide::CenterLead => &[
                "우리 애가 기절해서 쉬는 동안\n바탕화면엔 다른 아이가 나와 있었어요.",
                "파티 두 번째 칸 아이였죠.\n1번 칸 아이가 나으니까 다시 바뀌더라고요.",
            ],
            Guide::CenterBox => &[
                "여섯 마리를 데리고 다니다가\n또 한 마리를 잡았지 뭔가.",
                "어디 갔나 했더니\nPC 박스에 얌전히 들어가 있더구먼.",
            ],
            Guide::MartSleep => &[
                "몬스터볼을 이렇게나 샀는데\n또 뚫고 나오면 어쩌지?",
                "참, 지난번엔 잠든 사이에 던졌더니\n한결 잡기 쉬웠지!",
            ],
            Guide::MartHeartScale => &[
                "야생 포켓몬을 쓰러뜨렸더니\n하트비늘을 하나 떨어뜨리더구나.",
                "그걸 우리 아이한테 써 줬더니\n잊었던 기술을 떠올리지 뭐니.",
            ],
            Guide::FrontierSash => &[
                "친구랑 대전해서 딴 BP로\n왼쪽 위 BP 창구에서 기합의띠를 바꿨거든.",
                "피카츄한테 매어 줬지. 체력이 가득할 때\n큰 기술을 맞고도 HP가 1 남은 거야!",
                "그 한 번을 버틴 덕에\n마지막 전광석화로 이겼다니까!",
            ],
            Guide::FrontierBp => &[
                "BP가 어디서 나오냐고?\n안쪽 통신 카운터에서 친구랑 붙어 보라고.",
                "이기기만 하면 BP가 들어오지.\n난 아직 한 번도 못 받았지만 말이야!",
            ],
            Guide::TradeEvolve => &[
                "친구랑 같은 Wi-Fi에 접속해서\n둘이 왼쪽 교환 창구에 갔어요.",
                "분명 고우스트를 받았거든요?\n제게 오자마자 팬텀이 된 거예요!",
                "제가 보낸 윤겔라는 어떻게 됐냐고요?\n후딘이 됐다고 연락이 왔어요!",
            ],
            Guide::TradeAlert => &[
                "교환 창구에 가 놓고\n잠깐 패널을 닫았거든.",
                "그랬더니 친구 신청이\n알림으로 바로 오더라고!",
                "알림을 누르니까\n교환 화면이 그대로 열렸어.",
            ],
            Guide::BattleFlat => &[
                "오른쪽 창구에서 친구랑 붙을 땐\n같은 Wi-Fi에서 플랫배틀을 신청해.",
                "친구 망나뇽은 레벨 70인데\n싸울 때만 50이 되거든.",
                "내 꼬부기는? 레벨 30 그대로야.\n이런, 50까지 올려 주는 줄 알았지!",
            ],
            Guide::BattleRecord => &[
                "친구랑 붙은 대전 결과는\n트레이너 카드 뒷면에 남는다고.",
                "몇 번 이겼냐고? 그건 비밀이야.\n카드를 뒤집어 보면 들키겠지만!",
            ],
            Guide::TvWatcher => &[
                "TV에서 포켓몬 뉴스를 하고 있어!",
                "새로 바뀐 게 생기면\n여기서 제일 먼저 알려 준대!",
            ],
            Guide::EggKeeper => &[
                "나는 포켓몬 알을 맡아 두고 있단다.",
                "배지를 3개 모으면\n알을 하나 맡기마.",
            ],
            Guide::PcHelper => &[
                "포켓몬을 맡기거나 찾을 때는\n간호사 옆 PC를 쓰면 된다네.",
                "회복을 마치고 그 자리에서\n파티를 바꿀 수 있어 편하지!",
            ],
            Guide::PetMenuHelper => &[
                "바탕화면에 있는 펫을\n우클릭해 본 적 있어?",
                "「펫 고정」으로 한자리에 앉히고\n「미니 펫」으로 작게 만들 수도 있어!",
                "크기나 이름 표시도 거기서 바꿔.\n메뉴의 「펫」에서도 똑같이 되더라!",
            ],
        }
    }

    pub fn sheet(self) -> &'static str {
        match self {
            Guide::CenterStroll => "lounge-actor-gsmiddleman1",
            Guide::CenterLead => "lounge-actor-gswoman1",
            // The old man went to the egg keeper, the Day-Care Man's look; this guest is the plaza's unused fisherman.
            Guide::CenterBox => "lounge-actor-fishing-2",
            Guide::MartSleep => "lounge-actor-gsboy1",
            Guide::MartHeartScale => "lounge-actor-gsoldwoman1",
            Guide::FrontierSash => "lounge-actor-cowgirl",
            Guide::FrontierBp => "lounge-actor-gsfighter",
            Guide::TradeEvolve => "lounge-actor-picnicgirl-2",
            Guide::TradeAlert => "lounge-actor-gsman2",
            Guide::BattleFlat => "lounge-actor-gsman3",
            Guide::BattleRecord => "lounge-actor-gsbigman",
            Guide::TvWatcher => "lounge-actor-gsbabyboy1",
            Guide::PcHelper => "lounge-actor-gsgentleman",
            Guide::PetMenuHelper => "lounge-actor-gsbabygirl1",
            Guide::EggKeeper => "lounge-actor-gsoldman1",
        }
    }
}

/// LCRandom: the state times 1103515245 plus 24691, its upper 16 bits.
pub fn roll(state: &mut u32) -> usize {
    *state = state.wrapping_mul(1_103_515_245).wrapping_add(24_691);
    (*state >> 16) as usize
}

/// A guide walking about its start tile like an HGSS type-3 field object, at 60 Hz (`LoungeWanderer`).
#[derive(Clone, Debug, PartialEq)]
pub struct Wanderer {
    pub guide: Guide,
    pub home: Tile,
    pub tile: Tile,
    facing: Facing,
    pub wait: i64,
    wanders: bool,
    step_from: Option<Tile>,
    step_frame: i32,
    cycle: i32,
}

impl Wanderer {
    pub const FRAMES_PER_STEP: i32 = 16;
    pub const WAITS: [i64; 4] = [32, 64, 96, 128];
    pub const SLOTS: [Tile; 4] = [
        Tile::new(5, 7),
        Tile::new(6, 10),
        Tile::new(9, 9),
        Tile::new(13, 8),
    ];
    /// The fifth guest sits on the front row's seats facing up and stays there.
    pub const SEAT: Tile = Tile::new(9, 11);
    /// Front-row seats no guest's range reaches (`LoungeWanderer.helperSeats`): (6, 10)'s range ends at x 7 and
    /// (9, 9)'s at z 10; the seated guest keeps (9, 11).
    pub const HELPER_SEATS: [Tile; 3] = [Tile::new(8, 11), Tile::new(10, 11), Tile::new(11, 11)];

    fn new(guide: Guide, home: Tile) -> Wanderer {
        Wanderer {
            guide,
            home,
            tile: home,
            facing: Facing::Down,
            wait: 0,
            wanders: true,
            step_from: None,
            step_frame: 0,
            cycle: 0,
        }
    }

    pub fn homes() -> [Tile; 5] {
        [
            Self::SLOTS[0],
            Self::SLOTS[1],
            Self::SLOTS[2],
            Self::SLOTS[3],
            Self::SEAT,
        ]
    }

    /// One visit's guests: five from `round` × 5 on, wrapping round the eleven.
    pub fn visitors(round: i64) -> Vec<Wanderer> {
        let n = Guide::GUESTS.len() as i64;
        Self::homes()
            .iter()
            .enumerate()
            .map(|(i, &home)| {
                let guide = Guide::GUESTS[((round * 5 + i as i64) % n + n) as usize % n as usize];
                let mut guest = Wanderer::new(guide, home);
                if home == Self::SEAT {
                    guest.facing = Facing::Up;
                    guest.wanders = false;
                }
                guest
            })
            .collect()
    }

    /// The boy at the TV, still, the gentleman by the PC, and the egg keeper two tiles right of the entrance,
    /// facing it and staying there (`LoungeWanderer.eggKeeper`).
    pub fn residents() -> Vec<Wanderer> {
        let mut boy = Wanderer::new(Guide::TvWatcher, Tile::new(2, 4));
        boy.facing = Facing::Up;
        boy.wanders = false;
        let mut keeper = Wanderer::new(Guide::EggKeeper, Tile::new(17, 11));
        keeper.facing = Facing::Left;
        keeper.wanders = false;
        vec![
            boy,
            Wanderer::new(Guide::PcHelper, Tile::new(17, 7)),
            keeper,
        ]
    }

    /// The pet menu girl on `seat`, facing up and staying there like the seated guest.
    pub fn pet_menu_helper(seat: Tile) -> Wanderer {
        let mut girl = Wanderer::new(Guide::PetMenuHelper, seat);
        girl.facing = Facing::Up;
        girl.wanders = false;
        girl
    }

    pub fn facing(&self) -> Facing {
        self.facing
    }

    /// A turn starts the walking cycle again.
    pub fn set_facing(&mut self, facing: Facing) {
        if facing != self.facing {
            self.cycle = 0;
        }
        self.facing = facing;
    }

    pub fn is_walking(&self) -> bool {
        self.step_from.is_some()
    }

    pub fn position(&self) -> (f32, f32) {
        let Some(from) = self.step_from else {
            return (self.tile.x as f32, self.tile.z as f32);
        };
        let t = self.step_frame as f32 / Self::FRAMES_PER_STEP as f32;
        (
            from.x as f32 + (self.tile.x - from.x) as f32 * t,
            from.z as f32 + (self.tile.z - from.z) as f32 * t,
        )
    }

    pub fn frame_column(&self) -> i32 {
        if self.step_from.is_none() {
            0
        } else if self.step_frame * 2 < Self::FRAMES_PER_STEP {
            self.cycle
        } else {
            self.cycle + 1
        }
    }

    /// Talking from `place`: the guide's tile is the target and the player's tile the stand.
    pub fn spot(&self, place: Place) -> Spot {
        Spot {
            target: self.tile,
            stand: place.tile,
            facing: place.facing,
            service: Service::Guide(self.guide),
            sheet: Some(self.guide.sheet()),
            staff_facing: place.facing.opposite(),
        }
    }

    fn advance(&mut self, layout: &Layout, taken: &HashSet<Tile>, holds: bool, random: &mut u32) {
        if self.step_from.is_some() {
            self.step_frame += 1;
            if self.step_frame != Self::FRAMES_PER_STEP {
                return;
            }
            self.step_from = None;
            self.step_frame = 0;
            self.cycle = (self.cycle + 2) % 4;
            self.wait = Self::WAITS[roll(random) % 4];
            return;
        }
        if holds || !self.wanders {
            return;
        }
        self.wait -= 1;
        if self.wait > 0 {
            return;
        }
        self.set_facing(Facing::ALL[roll(random) % 4]);
        let next = self.tile.moved(self.facing);
        if (next.x - self.home.x).abs() <= 1
            && (next.z - self.home.z).abs() <= 1
            && layout.is_floor(next)
            && !layout.is_mat(next)
            && !taken.contains(&next)
            && !SPOTS.iter().any(|s| s.stand == next)
        {
            self.step_from = Some(self.tile);
            self.tile = next;
        } else {
            self.wait = Self::WAITS[roll(random) % 4];
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    Use(Spot),
    Left,
    /// The escort faded out behind a link counter's door.
    EnteredLink(Service),
    Heal(super::healing::HealEvent),
}

/// Walking state, advanced one 60 Hz frame at a time (`LoungeWalker`).
#[derive(Clone, Debug)]
pub struct Walker {
    place: Place,
    step_from: Option<Tile>,
    step_frame: i32,
    cycle: i32,
    running: bool,
    run_requested: bool,
    plan: Vec<Facing>,
    goal: Option<Spot>,
    destination: Option<Tile>,
    pub guides: Vec<Wanderer>,
    random: u32,
    leaving: Option<usize>,
    arriving: Option<usize>,
    has_left: bool,
    still_frames: i32,
    /// The nurse's heal while it plays; the field waits.
    pub healing: Option<super::healing::Healing>,
    /// The link counters' walk in or out (`escort.rs`); None in the field.
    pub escort: Option<escort::Escort>,
}

impl Walker {
    pub const FRAMES_PER_STEP: i32 = 16;
    pub const FRAMES_PER_RUN_STEP: i32 = 8;
    /// A warp's 6 one-frame master-brightness steps, in sixteenths.
    pub const FADE_OUT: [i32; 6] = [2, 5, 7, 10, 13, 16];
    pub const FADE_IN: [i32; 6] = [13, 10, 8, 5, 2, 0];

    pub fn new(place: Place, seed: u32, guides: Vec<Wanderer>) -> Walker {
        let mut walker = Walker {
            place,
            step_from: None,
            step_frame: 0,
            cycle: 0,
            running: false,
            run_requested: false,
            plan: Vec::new(),
            goal: None,
            destination: None,
            guides,
            random: seed,
            leaving: None,
            arriving: None,
            has_left: false,
            still_frames: 0,
            healing: None,
            escort: None,
        };
        for i in 0..walker.guides.len() {
            walker.guides[i].wait = Wanderer::WAITS[roll(&mut walker.random) % 4];
        }
        walker
    }

    /// Opening the Lounge: on the entrance mat while the field fades in; each visit brings the next five guests,
    /// the residents and the pet menu girl on a seat drawn from `seed`.
    pub fn entry(round: i64, seed: u32) -> Walker {
        let mut guides = Wanderer::visitors(round);
        guides.extend(Wanderer::residents());
        let mut draw = seed;
        let seat = Wanderer::HELPER_SEATS[roll(&mut draw) % Wanderer::HELPER_SEATS.len()];
        guides.push(Wanderer::pet_menu_helper(seat));
        let mut walker = Walker::new(Place::ENTRANCE, seed, guides);
        walker.arriving = Some(0);
        walker
    }

    pub fn place(&self) -> Place {
        self.place
    }

    fn set_facing(&mut self, facing: Facing) {
        if facing != self.place.facing {
            self.cycle = 0;
        }
        self.place.facing = facing;
    }

    pub fn is_warping(&self) -> bool {
        self.leaving.is_some() || self.arriving.is_some() || self.has_left || self.escort.is_some()
    }

    pub fn is_walking(&self) -> bool {
        self.step_from.is_some() || self.leaving.is_some()
    }

    fn step_frames(&self) -> i32 {
        if self.running {
            Self::FRAMES_PER_RUN_STEP
        } else {
            Self::FRAMES_PER_STEP
        }
    }

    pub fn progress(&self) -> f32 {
        if self.step_from.is_none() {
            0.0
        } else {
            self.step_frame as f32 / self.step_frames() as f32
        }
    }

    /// How dark the field is, 0…1.
    pub fn darkness(&self) -> f64 {
        if self.has_left {
            1.0
        } else if let Some(e) = &self.escort {
            e.darkness()
        } else if let Some(f) = self.leaving {
            f64::from(Self::FADE_OUT[f]) / 16.0
        } else if let Some(f) = self.arriving {
            f64::from(Self::FADE_IN[f]) / 16.0
        } else {
            0.0
        }
    }

    /// The arrow over the doorway while standing on a doormat facing out, and whether it is nudged this phase.
    pub fn exit_arrow(&self, layout: &Layout) -> Option<(Tile, bool)> {
        (!self.is_warping()
            && self.step_from.is_none()
            && self.place.facing == Facing::Down
            && layout.is_mat(self.place.tile))
        .then(|| {
            (
                self.place.tile.moved(Facing::Down),
                self.still_frames / 16 % 2 == 1,
            )
        })
    }

    /// Whether the view should keep ticking frames.
    /// YES to the nurse: the heal pose hands over `balls` Pokémon (`startHealing`).
    pub fn start_healing(&mut self, balls: usize) {
        self.plan.clear();
        self.goal = None;
        self.destination = None;
        self.run_requested = false;
        self.step_from = None;
        self.step_frame = 0;
        self.healing = Some(super::healing::Healing::new(balls));
    }

    /// The result line was read: the player takes the balls back and the nurse bows.
    pub fn hand_back(&mut self) {
        if let Some(h) = &mut self.healing {
            h.hand_back();
        }
    }

    pub fn needs_frames(&self, layout: &Layout) -> bool {
        // The result line waits for the player with no frames running.
        if let Some(h) = &self.healing {
            return h.is_running();
        }
        let inside = self
            .escort
            .as_ref()
            .is_some_and(|e| e.stage() == escort::Stage::Inside);
        self.step_from.is_some()
            || self.leaving.is_some()
            || self.arriving.is_some()
            || self.exit_arrow(layout).is_some()
            || self.escort.is_some() && !inside
            || !self.has_left && !inside && !self.guides.is_empty()
    }

    fn guide_tiles(&self) -> HashSet<Tile> {
        self.guides.iter().map(|g| g.tile).collect()
    }

    fn route_to(&self, end: Tile, layout: &Layout) -> Option<Vec<Facing>> {
        let mut blocked = self.guide_tiles();
        blocked.remove(&end);
        route(self.place.tile, end, layout, &blocked)
    }

    /// An arrow press: face it and step if the tile is open; a step under way finishes first.
    pub fn press(&mut self, facing: Facing, layout: &Layout, running: bool) {
        if self.is_warping() {
            return;
        }
        self.plan = vec![facing];
        self.goal = None;
        self.destination = None;
        self.run_requested = running;
        if !self.is_walking() {
            self.start_next(layout);
        }
    }

    /// A click: walk around obstacles to the tile, or to a spot's stand and use it there.
    pub fn walk(&mut self, tile: Tile, layout: &Layout) -> Option<Event> {
        if self.is_warping() {
            return None;
        }
        self.run_requested = false;
        if let Some(guide) = self.guides.iter().find(|g| g.tile == tile).cloned() {
            let mut route = self.route_to(tile, layout).filter(|r| !r.is_empty())?;
            route.pop();
            let end = route.iter().fold(self.place.tile, |t, &f| t.moved(f));
            self.plan = route;
            self.goal = Some(guide.spot(self.place));
            self.destination = Some(end);
            return if self.is_walking() {
                None
            } else {
                self.start_next(layout)
            };
        }
        let spot = SPOTS
            .iter()
            .filter(|s| s.target == tile)
            .filter_map(|s| self.route_to(s.stand, layout).map(|r| (*s, r.len())))
            .min_by_key(|(_, n)| *n)
            .map(|(s, _)| s);
        let route = self.route_to(spot.map_or(tile, |s| s.stand), layout)?;
        self.plan = route;
        self.goal = spot;
        self.destination = Some(spot.map_or(tile, |s| s.stand));
        if self.is_walking() {
            None
        } else {
            self.start_next(layout)
        }
    }

    /// One frame; returns what happened when a step ends. `held` says whether an arrow is still down.
    pub fn advance(
        &mut self,
        layout: &Layout,
        held: &dyn Fn(Facing) -> bool,
        running: bool,
    ) -> Option<Event> {
        // The heal is a conversation: the guides wait with the rest of the field.
        if let Some(h) = &mut self.healing {
            let event = h.advance();
            if event == Some(super::healing::HealEvent::Bowed) {
                self.healing = None;
            }
            return event.map(Event::Heal);
        }
        self.advance_guides(layout);
        if self.escort.is_some() {
            return self.advance_escort();
        }
        if let Some(frame) = self.leaving {
            if frame + 1 != Self::FADE_OUT.len() {
                self.leaving = Some(frame + 1);
                return None;
            }
            self.leaving = None;
            self.has_left = true;
            return Some(Event::Left);
        }
        // The last level is full brightness, so input returns on the frame that shows it.
        if let Some(frame) = self.arriving {
            self.arriving = (frame + 2 < Self::FADE_IN.len()).then_some(frame + 1);
        }
        if self.step_from.is_none() {
            self.still_frames += 1;
            return None;
        }
        self.step_frame += 1;
        if self.step_frame < self.step_frames() {
            return None;
        }
        self.step_from = None;
        self.step_frame = 0;
        self.cycle = (self.cycle + if self.running { 1 } else { 2 }) % 4;
        if self.plan.is_empty() && held(self.place.facing) {
            self.plan = vec![self.place.facing];
            self.run_requested = running;
        }
        let event = self.start_next(layout);
        // A stop rounds the cycle down to a standing picture.
        if self.step_from.is_none() {
            self.cycle &= !1;
        }
        event
    }

    fn start_next(&mut self, layout: &Layout) -> Option<Event> {
        if self.plan.is_empty() {
            self.destination = None;
            let spot = self.goal.take()?;
            if let Service::Guide(guide) = spot.service {
                let found = self.guides.iter().find(|g| g.guide == guide)?.clone();
                let facing = Facing::ALL
                    .into_iter()
                    .find(|&f| self.place.tile.moved(f) == found.tile)?;
                if facing != self.place.facing {
                    self.still_frames = 0;
                }
                self.set_facing(facing);
                return Some(Event::Use(found.spot(self.place)));
            }
            if self.place.tile != spot.stand {
                return None;
            }
            self.set_facing(spot.facing);
            return Some(Event::Use(spot));
        }
        let facing = self.plan.remove(0);
        if facing != self.place.facing {
            self.still_frames = 0;
        }
        self.set_facing(facing);
        // Any south press on a doormat leaves through it.
        if facing == Facing::Down && layout.is_mat(self.place.tile) {
            self.plan.clear();
            self.goal = None;
            self.destination = None;
            self.leaving = Some(0);
            return None;
        }
        let next = self.place.tile.moved(facing);
        let guides = self.guide_tiles();
        // A guide stepped into a click route: find a way around it from here.
        if guides.contains(&next)
            && let Some(end) = self.destination
            && let Some(around) = self.route_to(end, layout)
            && !around.is_empty()
            && self.place.tile.moved(around[0]) != next
        {
            self.plan = around;
            return self.start_next(layout);
        }
        if !layout.is_floor(next) || guides.contains(&next) {
            self.plan.clear();
            self.goal = None;
            self.destination = None;
            return None;
        }
        self.step_from = Some(self.place.tile);
        self.place.tile = next;
        self.running = self.run_requested;
        // A walk after a dash keeps the cycle at a whole step.
        if !self.run_requested {
            self.cycle &= !1;
        }
        self.still_frames = 0;
        None
    }

    /// The spot in front of the player when this is its stand, or a guide standing in front.
    pub fn facing_spot(&self) -> Option<Spot> {
        if let Some(s) = SPOTS
            .iter()
            .find(|s| s.stand == self.place.tile && s.facing == self.place.facing)
        {
            return Some(*s);
        }
        let ahead = self.place.tile.moved(self.place.facing);
        self.guides
            .iter()
            .find(|g| g.tile == ahead && !g.is_walking())
            .map(|g| g.spot(self.place))
    }

    /// The guide talked to from `spot` turns to the player.
    pub fn turn_guide(&mut self, spot: Spot) {
        if let Service::Guide(guide) = spot.service
            && let Some(g) = self.guides.iter_mut().find(|g| g.guide == guide)
        {
            g.set_facing(spot.staff_facing);
        }
    }

    fn advance_guides(&mut self, layout: &Layout) {
        let held = match self.goal.map(|g| g.service) {
            Some(Service::Guide(g)) => Some(g),
            _ => None,
        };
        for i in 0..self.guides.len() {
            let mut taken: HashSet<Tile> = self
                .guides
                .iter()
                .enumerate()
                .filter(|(j, _)| *j != i)
                .map(|(_, g)| g.tile)
                .collect();
            taken.insert(self.place.tile);
            let holds = Some(self.guides[i].guide) == held;
            let mut guide = self.guides[i].clone();
            guide.advance(layout, &taken, holds, &mut self.random);
            self.guides[i] = guide;
        }
    }

    /// Where the feet are, in tiles (fractional mid-step).
    pub fn position(&self) -> (f32, f32) {
        let Some(from) = self.step_from else {
            return (self.place.tile.x as f32, self.place.tile.z as f32);
        };
        let t = self.progress();
        (
            from.x as f32 + (self.place.tile.x - from.x) as f32 * t,
            from.z as f32 + (self.place.tile.z - from.z) as f32 * t,
        )
    }

    pub fn height(&self, layout: &Layout) -> f32 {
        let here = layout.height(self.place.tile);
        match self.step_from {
            Some(from) => {
                let there = layout.height(from);
                there + (here - there) * self.progress()
            }
            None => here,
        }
    }

    /// The facing's walking row, or its running row during a dash.
    pub fn frame_row(&self) -> i32 {
        self.place.facing as i32
            + if self.running && self.step_from.is_some() {
                4
            } else {
                0
            }
    }

    pub fn frame_column(&self) -> i32 {
        if self.step_from.is_none() {
            0
        } else if self.running || self.progress() < 0.5 {
            self.cycle
        } else {
            self.cycle + 1
        }
    }
}

/// Breadth-first over floor tiles.
pub fn route(
    start: Tile,
    end: Tile,
    layout: &Layout,
    blocked: &HashSet<Tile>,
) -> Option<Vec<Facing>> {
    if start == end {
        return Some(Vec::new());
    }
    if !layout.is_floor(end) {
        return None;
    }
    let mut previous: HashMap<Tile, (Tile, Facing)> = HashMap::new();
    let mut queue = VecDeque::from([start]);
    while let Some(tile) = queue.pop_front() {
        for facing in Facing::ALL {
            let next = tile.moved(facing);
            if next == start || previous.contains_key(&next) {
                continue;
            }
            if next != end && (!layout.is_floor(next) || blocked.contains(&next)) {
                continue;
            }
            previous.insert(next, (tile, facing));
            if next == end {
                let mut path = Vec::new();
                let mut cursor = end;
                while cursor != start {
                    let (back, step) = previous[&cursor];
                    path.push(step);
                    cursor = back;
                }
                path.reverse();
                return Some(path);
            }
            queue.push_back(next);
        }
    }
    None
}
