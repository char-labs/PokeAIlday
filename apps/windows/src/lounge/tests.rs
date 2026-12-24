use super::render::{Card, SPRITE_SOUTH, Scene, Screens, Shot, feet, shadow_spot};

fn scenes() -> std::path::PathBuf {
    if let Ok(folder) = std::env::var("LOUNGE_SCENES") {
        return folder.into();
    }
    std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../private-assets/apps/macos/Projects/App/Resources/HGSSLoungeArtwork/scenes")
}

/// The staff cards of `LoungeSpot.all` (target tile, sheet, facing row).
const STAFF: [((f32, f32), &str, usize); 6] = [
    ((15.0, 4.0), "lounge-actor-nurse", 1),
    ((7.0, 4.0), "lounge-actor-link-reception", 1),
    ((11.0, 4.0), "lounge-actor-link-reception", 1),
    ((1.0, 6.0), "lounge-actor-bp-clerk", 3),
    ((1.0, 8.0), "lounge-actor-bp-clerk", 3),
    ((18.0, 9.0), "lounge-actor-mart-clerk", 2),
];

/// `theHealMachineScreenBrightensWithTheCharge`'s first frame: the player before the nurse, facing her.
pub fn heal_machine_shot() -> Shot<'static> {
    let (x, z) = (15.0, 6.0);
    let mut cards: Vec<Card> = STAFF
        .iter()
        .map(|&((x, z), sheet, row)| Card {
            sheet,
            row,
            column: 0,
            feet: feet(x, z + SPRITE_SOUTH, 0.0),
        })
        .collect();
    cards.push(Card {
        sheet: "lounge-actor-hero",
        row: 0,
        column: 0,
        feet: feet(x, z + SPRITE_SOUTH, 0.0),
    });
    let shadows = STAFF
        .iter()
        .map(|&((x, z), _, _)| shadow_spot(x, z, 0.0))
        .chain([shadow_spot(x, z, 0.0)])
        .collect();
    Shot {
        target: feet(x, z, 0.0),
        cards,
        shadows,
        screens: Screens {
            heal: 1,
            pc_on: false,
            balls: 0,
            ball: 0,
        },
        arrow: None,
        doors: [(0.0, 0.0); 2],
    }
}

fn doors() -> Vec<([f32; 3], [f32; 3])> {
    vec![
        ([126.0, 5.0, 88.0], [136.0, 0.0, 40.0]),
        ([190.0, 5.0, 88.0], [200.0, 0.0, 40.0]),
    ]
}

/// `theHealMachineScreenBrightensWithTheCharge`'s first frame against the macOS render.
#[test]
fn the_room_renders_with_its_staff_like_macos() {
    let scene = Scene::load(&scenes(), &doors()).expect("scene");
    let t = std::time::Instant::now();
    let image = scene.render(&heal_machine_shot());
    eprintln!("render {:?}", t.elapsed());
    if let Ok(path) = std::env::var("LOUNGE_PNG") {
        let file = std::fs::File::create(path).unwrap();
        let mut encoder = png::Encoder::new(file, 256, 192);
        encoder.set_color(png::ColorType::Rgb);
        let bytes: Vec<u8> = image
            .pixels
            .iter()
            .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
            .collect();
        encoder
            .write_header()
            .unwrap()
            .write_image_data(&bytes)
            .unwrap();
    }
    // Pixels of macOS's `lounge-heal-machine-0.png`: outside the room, the floor, the player's cap and back, the
    // link counter's sign and the left shelf. The whole frame differs from it in 1.3 % (one-pixel seams).
    let at = |x: usize, y: usize| image.pixels[y * 256 + x] & 0xFF_FFFF;
    assert_eq!(
        [
            at(250, 185),
            at(40, 140),
            at(128, 80),
            at(128, 90),
            at(62, 55),
            at(10, 30)
        ],
        [0x000000, 0xB5E7FF, 0xFFB521, 0xBDB5D6, 0xEFEFFF, 0xE78400]
    );
}

use super::field::escort::{DOOR_FRAMES, Stage};
use super::field::{
    Event, Facing, Guide, Layout, Place, SPOTS, Service, Tile, Walker, Wanderer, route,
};
use std::collections::HashSet;

fn layout() -> Layout {
    Layout::load(&scenes()).expect("layout")
}

const INSIDE: Place = Place {
    tile: Tile::new(15, 10),
    facing: Facing::Up,
};

fn settle(walker: &mut Walker, layout: &Layout) -> Vec<Event> {
    let mut events = Vec::new();
    for _ in 0..10_000 {
        if !walker.is_walking() {
            break;
        }
        events.extend(walker.advance(layout, &|_| false, false));
    }
    events
}

/// `aStepTakesSixteenFramesAndMovesOneTile`.
#[test]
fn a_step_takes_sixteen_frames_and_moves_one_tile() {
    let layout = layout();
    let mut walker = Walker::new(INSIDE, 0, Wanderer::visitors(0));
    walker.press(Facing::Right, &layout, false);
    assert_eq!(walker.place().tile, Tile::new(16, 10));
    for frame in 1..16 {
        walker.advance(&layout, &|_| false, false);
        assert!((walker.position().0 - (15.0 + frame as f32 / 16.0)).abs() < 0.0001);
    }
    walker.advance(&layout, &|_| false, false);
    assert!(!walker.is_walking() && walker.position().0 == 16.0);
}

/// `wallsDoorsAndTheOutsideStayClosed`.
#[test]
fn walls_doors_and_the_outside_stay_closed() {
    let layout = layout();
    let none = HashSet::new();
    for tile in
        [(15, 12), (0, 0), (19, 8), (8, 5), (12, 5), (8, 3), (12, 3)].map(|(x, z)| Tile::new(x, z))
    {
        assert!(!layout.is_floor(tile));
        assert_eq!(route(Place::ENTRANCE.tile, tile, &layout, &none), None);
    }
    assert!(layout.is_mat(Place::ENTRANCE.tile));
    for (z, row) in layout.rows().iter().enumerate() {
        for x in 0..row.len() {
            let tile = Tile::new(x as i32, z as i32);
            if layout.is_floor(tile) {
                assert!(
                    route(Place::ENTRANCE.tile, tile, &layout, &none).is_some(),
                    "{tile:?}"
                );
            }
        }
    }
}

/// `guidesAreReachableAndBlockTheirOwnTile`.
#[test]
fn guides_are_reachable_and_block_their_own_tile() {
    let layout = layout();
    let all: HashSet<Guide> = (0..3)
        .flat_map(|r| Wanderer::visitors(r).into_iter().map(|w| w.guide))
        .collect();
    assert_eq!(all, Guide::GUESTS.into_iter().collect());
    for round in 0..3 {
        let guests = Wanderer::visitors(round);
        for home in &guests {
            let mut walker = Walker::new(Place::ENTRANCE, 0, guests.clone());
            walker.walk(home.home, &layout);
            let events = settle(&mut walker, &layout);
            let guide = walker
                .guides
                .iter()
                .find(|g| g.guide == home.guide)
                .unwrap()
                .clone();
            assert_eq!(guide.tile, home.home);
            assert_eq!(walker.place().tile.moved(walker.place().facing), home.home);
            assert_eq!(events, vec![Event::Use(guide.spot(walker.place()))]);
            assert_eq!(
                walker.facing_spot().map(|s| s.service),
                Some(Service::Guide(home.guide))
            );
            assert!(!home.guide.pages().is_empty());
        }
    }
}

/// `guidesWanderWithinOneTileOfTheirStartLikeHGSS`.
#[test]
fn guides_wander_within_one_tile_of_their_start() {
    let layout = layout();
    let start = Place {
        tile: Tile::new(9, 8),
        facing: Facing::Up,
    };
    let mut walker = Walker::new(start, 7, Wanderer::visitors(0));
    let mut moved = HashSet::new();
    for _ in 0..3_600 {
        walker.advance(&layout, &|_| false, false);
        for g in &walker.guides {
            assert!((g.tile.x - g.home.x).abs() <= 1 && (g.tile.z - g.home.z).abs() <= 1);
            assert!(layout.is_floor(g.tile) && !layout.is_mat(g.tile));
            assert_ne!(g.tile, walker.place().tile);
            assert_eq!(walker.guides.iter().filter(|o| o.tile == g.tile).count(), 1);
            if g.tile != g.home {
                moved.insert(g.guide);
            }
        }
    }
    let expected: HashSet<Guide> = walker
        .guides
        .iter()
        .filter(|g| g.home != Wanderer::SEAT)
        .map(|g| g.guide)
        .collect();
    assert_eq!(moved, expected);
}

/// `aWalkStepShowsStandingThenAFootLikeHGSS` (the player half).
#[test]
fn a_walk_step_shows_standing_then_a_foot() {
    let layout = layout();
    let mut walker = Walker::new(
        Place {
            tile: Tile::new(12, 7),
            facing: Facing::Left,
        },
        0,
        Vec::new(),
    );
    let mut pictures = |facing| {
        walker.press(facing, &layout, false);
        let mut shown: Vec<i32> = Vec::new();
        while walker.is_walking() {
            if shown.last() != Some(&walker.frame_column()) {
                shown.push(walker.frame_column());
            }
            walker.advance(&layout, &|_| false, false);
        }
        shown
    };
    assert_eq!(pictures(Facing::Left), [0, 1]);
    assert_eq!(pictures(Facing::Left), [2, 3]);
    assert_eq!(pictures(Facing::Left), [0, 1]);
    assert_eq!(pictures(Facing::Down), [0, 1]);
}

/// `aDoormatFadesOutWithoutAStepAndLeavesTheLounge` and `theEntryFadesInOnTheMat`.
#[test]
fn the_doormat_fades_out_and_the_entry_fades_in() {
    let layout = layout();
    for place in [
        Place::ENTRANCE,
        Place {
            tile: Tile::new(15, 11),
            facing: Facing::Left,
        },
    ] {
        let mut walker = Walker::new(place, 0, Wanderer::visitors(0));
        walker.press(Facing::Down, &layout, false);
        assert!(
            walker.place().tile == place.tile
                && walker.place().facing == Facing::Down
                && walker.is_warping()
        );
        let mut levels = vec![(walker.darkness() * 16.0) as i32];
        let mut event = None;
        while event.is_none() {
            event = walker.advance(&layout, &|_| false, false);
            if event.is_none() {
                levels.push((walker.darkness() * 16.0) as i32);
            }
            walker.press(Facing::Up, &layout, false);
        }
        assert_eq!(event, Some(Event::Left));
        assert_eq!(levels, Walker::FADE_OUT);
        assert!(walker.darkness() == 1.0 && !walker.needs_frames(&layout));
    }
    let mut walker = Walker::entry(0, 1);
    assert!(walker.place() == Place::ENTRANCE && walker.darkness() == 13.0 / 16.0);
    let mut levels = Vec::new();
    while walker.is_warping() {
        walker.press(Facing::Down, &layout, false);
        walker.advance(&layout, &|_| false, false);
        levels.push((walker.darkness() * 16.0) as i32);
    }
    assert_eq!(levels, Walker::FADE_IN[1..]);
    assert_eq!(walker.place(), Place::ENTRANCE);
}

/// `clickingStaffWalksAroundTheCounterAndUsesItOnce` in short: a click on the nurse walks to her stand.
#[test]
fn clicking_the_nurse_walks_to_her_stand_and_uses_it_once() {
    let layout = layout();
    let mut walker = Walker::new(INSIDE, 0, Vec::new());
    walker.walk(Tile::new(15, 4), &layout);
    let events = settle(&mut walker, &layout);
    assert_eq!(walker.place().tile, Tile::new(15, 6));
    assert_eq!(events.len(), 1);
    assert!(matches!(events[0], Event::Use(s) if s.service == Service::Heal));
}

use super::view::{Action, Assets, View};
use crate::l10n::Language;
use crate::ui::keys::Key;

fn view(place: Place, guides: Vec<Wanderer>) -> View {
    charged_view(place, guides, 1.0)
}

fn charged_view(place: Place, guides: Vec<Wanderer>, charge: f64) -> View {
    let assets = Assets::load(&scenes()).expect("assets");
    View::new(
        assets,
        Walker::new(place, 0, guides),
        false,
        "골드".into(),
        Language::Korean,
        charge,
        1,
    )
}

fn before_nurse(charge: f64) -> View {
    charged_view(
        Place {
            tile: Tile::new(15, 6),
            facing: Facing::Up,
        },
        Vec::new(),
        charge,
    )
}

/// Runs frames until the view asks for something or stops, as the panel's timer does.
fn play(v: &mut View) -> Option<Action> {
    for _ in 0..1_000 {
        if !v.needs_frames() {
            return None;
        }
        if let (_, Some(action)) = v.advance(1, &|_| false, false) {
            return Some(action);
        }
    }
    panic!("the field never rested");
}

/// The heal machine's wall screen shows the charge; a running heal shows its own balls and screen
/// (`theHealMachineScreenBrightensWithTheCharge`).
#[test]
fn the_heal_machine_screen_brightens_with_the_charge() {
    let pixels = |v: &View| v.frame().pixels.clone();
    let frames: Vec<_> = [0.0, 0.5, 1.0].map(|c| pixels(&before_nurse(c))).into();
    assert!(frames[0] != frames[1] && frames[1] != frames[2] && frames[0] != frames[2]);
    let changed =
        |a: &[u32], b: &[u32]| -> Vec<usize> { (0..a.len()).filter(|&i| a[i] != b[i]).collect() };
    assert_eq!(
        changed(&frames[0], &frames[2]),
        changed(&frames[0], &frames[1])
    );
}

/// `theNurseHealsAfterHerAnimation` with one ball: NO says goodbye; YES plays the heal with every key ignored,
/// the machine's stop asks the save, the result line hands the balls back and the nurse bows.
#[test]
fn the_nurse_heals_after_her_animation() {
    let mut v = before_nurse(1.0);
    v.key(Key::Confirm, false);
    v.key(Key::Confirm, false);
    v.key(Key::Down, false); // NO.
    assert_eq!(v.key(Key::Confirm, false), None);
    assert!(v.talking() && v.walker.healing.is_none());
    v.key(Key::Confirm, false);
    assert!(!v.talking());
    v.key(Key::Confirm, false);
    v.key(Key::Confirm, false);
    let idle = v.frame().pixels.clone();
    v.key(Key::Confirm, false); // YES.
    assert!(v.walker.healing.is_some() && v.needs_frames());
    v.key(Key::Down, false);
    assert_eq!(v.key(Key::Cancel, false), None);
    assert_eq!(v.walker.position(), (15.0, 6.0));
    let mut frames = 0;
    let mut balls = false;
    while v.needs_frames() {
        frames += 1;
        assert_eq!(
            v.advance(1, &|_| false, false).1.is_some(),
            frames == 2 * (21 + 14 + 73)
        );
        balls |= v.frame().pixels != idle;
    }
    assert!(balls);
    v.healed(crate::adventure::CenterHeal::Healed);
    assert!(!v.needs_frames());
    v.key(Key::Confirm, false); // Takes the balls back.
    assert_eq!(play(&mut v), None);
    assert!(v.walker.healing.is_none() && v.talking());
    v.key(Key::Confirm, false); // "또 오십시오!"
    assert!(!v.talking());
    v.key(Key::Down, false);
    assert!(v.walker.is_walking());
}

/// Before the charge is full the nurse explains the wait and heals nothing.
#[test]
fn an_uncharged_machine_only_explains_the_wait() {
    let mut v = before_nurse(0.4);
    for _ in 0..4 {
        assert_eq!(v.key(Key::Confirm, false), None);
        assert!(v.talking());
    }
    v.key(Key::Confirm, false);
    assert!(!v.talking() && v.walker.healing.is_none());
}

/// macOS d83133a0: the nurse says how far the charge is, with an English line for each step.
#[test]
fn the_nurse_says_how_far_the_machine_is_charged() {
    use super::healing::charge_line;
    use crate::l10n::Language;
    let steps = [(0.0, 0.19), (0.2, 0.49), (0.5, 0.79), (0.8, 0.99)];
    let lines = steps.map(|(from, to)| {
        assert_eq!(charge_line(from), charge_line(to));
        charge_line(from)
    });
    for (i, line) in lines.iter().enumerate() {
        assert!(!lines[..i].contains(line));
        assert_ne!(Language::English.s(line), *line);
    }
}

/// `aClickMapsToTheTileDrawnUnderIt` and the nurse half of `spritesStandSixUnitsSouthOfTheirTileLikeTheOriginal`.
#[test]
fn a_click_maps_to_the_tile_drawn_under_it() {
    let v = view(
        Place {
            tile: Tile::new(10, 8),
            facing: Facing::Down,
        },
        Vec::new(),
    );
    for point in [(121.0, 91.0), (135.0, 101.0), (128.0, 96.0)] {
        assert_eq!(v.tile_at(point), Some(Tile::new(10, 8)), "{point:?}");
    }
    assert_eq!(v.tile_at((138.0, 96.0)), Some(Tile::new(11, 8)));
    assert_eq!(v.tile_at((118.0, 96.0)), Some(Tile::new(9, 8)));
    assert_eq!(v.tile_at((128.0, 105.0)), Some(Tile::new(10, 9)));
    let before_nurse = view(
        Place {
            tile: Tile::new(15, 6),
            facing: Facing::Up,
        },
        Vec::new(),
    );
    assert_ne!(before_nurse.tile_at((128.0, 42.0)), Some(Tile::new(15, 4)));
}

/// `aClickOnTheTVBehindTheWatcherReachesTheTV` (report 2026-12-13): the boy's card took his whole 32 × 32 cell and
/// covered most of the TV's screen. A card takes the clicks on its drawn pixels only.
#[test]
fn a_click_on_the_tv_behind_the_watcher_reaches_the_tv() {
    let v = view(
        Place {
            tile: Tile::new(4, 6),
            facing: Facing::Up,
        },
        Wanderer::residents(),
    );
    let tv = [Tile::new(2, 3), Tile::new(3, 3)];
    // The middle of the TV's screen, above the boy's head.
    for point in [(104.0, 49.0), (98.0, 50.0)] {
        assert!(
            v.tile_at(point).is_some_and(|t| tv.contains(&t)),
            "{point:?} {:?}",
            v.tile_at(point)
        );
    }
    // His drawn head still talks to him.
    assert_eq!(v.tile_at((94.0, 61.0)), Some(Tile::new(2, 4)));
}

/// Enter before the TV reads the news; the link counter asks, and YES leads in; Esc in the field goes back to the menu.
#[test]
fn talking_pages_through_and_opens_the_counter() {
    let mut v = view(
        Place {
            tile: Tile::new(3, 4),
            facing: Facing::Up,
        },
        Vec::new(),
    );
    assert_eq!(v.key(Key::Confirm, false), None);
    assert!(v.talking() && !v.needs_frames());
    // The TV reads this version's news, a page each Enter.
    for _ in 0..crate::update::news(env!("CARGO_PKG_VERSION")).map_or(1, |n| n.len()) {
        assert!(v.talking());
        assert_eq!(v.key(Key::Confirm, false), None);
    }
    assert!(!v.talking());
    let mut v = view(
        Place {
            tile: Tile::new(7, 6),
            facing: Facing::Up,
        },
        Vec::new(),
    );
    v.key(Key::Confirm, false);
    v.key(Key::Confirm, false);
    assert_eq!(v.key(Key::Confirm, false), None); // YES.
    // "이쪽으로 들어오세요.": the escort walks in and the screen opens behind the door, once.
    assert_eq!(v.key(Key::Confirm, false), None);
    assert_eq!(v.key(Key::Cancel, false), None);
    assert_eq!(play(&mut v), Some(Action::Open(Service::Trade)));
    assert_eq!(play(&mut v), None);
    v.come_out();
    assert_eq!(play(&mut v), None);
    assert_eq!(v.key(Key::Cancel, false), Some(Action::Back));
}

/// NO at the question gets "또 이용해 주십시오." and the player stays on the field (`answeringNoStaysOutside`).
#[test]
fn answering_no_stays_outside() {
    for stand in [Tile::new(7, 6), Tile::new(11, 6)] {
        let mut v = view(
            Place {
                tile: stand,
                facing: Facing::Up,
            },
            Vec::new(),
        );
        for key in [
            Key::Confirm,
            Key::Confirm,
            Key::Down,
            Key::Confirm,
            Key::Confirm,
        ] {
            assert_eq!(v.key(key, false), None);
        }
        assert!(v.walker.escort.is_none() && !v.talking());
    }
}

/// A step redraws only while it moves, and the field stops ticking once it rests with nobody about.
#[test]
fn the_field_ticks_only_while_something_moves() {
    let mut v = view(INSIDE, Vec::new());
    assert!(!v.needs_frames());
    v.key(Key::Left, false);
    assert!(v.needs_frames());
    let (changed, _) = v.advance(1, &|_| false, false);
    assert!(changed);
    v.advance(20, &|_| false, false);
    assert!(!v.needs_frames());
    assert_eq!(v.advance(1, &|_| false, false), (false, None));
}

/// The vending machine's menu: ↓ and Enter ask for a Soda Pop, the drop lines lead back to the menu, Esc on the
/// menu walks away (`choose`, HGSS scr_seq_0794_T07R0106 script 3).
#[test]
fn the_vending_machine_sells_from_its_menu() {
    let mut v = view(
        Place {
            tile: Tile::new(18, 6),
            facing: Facing::Up,
        },
        Vec::new(),
    );
    v.money = 1_000;
    assert_eq!(v.key(Key::Confirm, false), None);
    assert!(v.talking());
    v.key(Key::Down, false);
    assert_eq!(v.key(Key::Confirm, false), Some(Action::Vend("sodaPop")));
    v.vended("sodaPop", crate::adventure::Vending::Dropped(None), 700);
    assert_eq!(v.key(Key::Confirm, false), None); // 덜컹!
    assert_eq!(v.key(Key::Confirm, false), None); // The can, then the menu again.
    assert!(v.talking() && v.money == 700);
    // A click on the third row buys Lemonade.
    assert_eq!(
        v.click((60.0, 8.0 + 2.5 * 16.0)),
        Some(Action::Vend("lemonade"))
    );
    v.vended("lemonade", crate::adventure::Vending::NotEnoughMoney, 700);
    v.key(Key::Confirm, false);
    assert!(!v.talking());
    v.key(Key::Confirm, false);
    assert_eq!(v.key(Key::Cancel, false), None); // 그만둔다.
    assert!(v.talking());
    v.key(Key::Confirm, false);
    assert!(!v.talking());
}

/// `showIntroIfDue`: the first visit's five pages show once, not over another conversation.
#[test]
fn the_first_visit_note_shows_once() {
    let mut v = before_nurse(1.0);
    assert!(!v.show_intro_if_due());
    v.intro_pending = true;
    assert!(v.show_intro_if_due());
    assert!(v.talking());
    assert!(!v.show_intro_if_due());
    for _ in 0..5 {
        v.key(Key::Confirm, false);
    }
    assert!(!v.talking());
}

// MARK: `LoungeEscortTests`

fn escorted(service: Service) -> Walker {
    let spot = *SPOTS
        .iter()
        .find(|s| s.service == service)
        .expect("counter");
    let mut walker = Walker::new(
        Place {
            tile: spot.stand,
            facing: spot.facing,
        },
        0,
        Vec::new(),
    );
    walker.start_escort(spot);
    walker
}

/// Frames until the walker reports an event (None after `limit`).
fn frames(walker: &mut Walker, layout: &Layout, limit: usize) -> Option<(usize, Event)> {
    (1..=limit).find_map(|frame| {
        walker
            .advance(layout, &|_| false, false)
            .map(|e| (frame, e))
    })
}

#[test]
fn entering_takes_the_original_steps_and_opens_the_screen_once() {
    let layout = layout();
    let mut walker = escorted(Service::Battle);
    let (step, door, fade) = (
        Walker::FRAMES_PER_STEP as usize,
        DOOR_FRAMES as usize,
        Walker::FADE_OUT.len(),
    );
    // Sidestep, turn on the spot, gate, two steps, gate, a step, door, a step in, door, fade.
    let expected = step + step + door + 2 * step + door + step + door + step + door + fade;
    assert_eq!(
        frames(&mut walker, &layout, 1_000),
        Some((expected, Event::EnteredLink(Service::Battle)))
    );
    assert_eq!(walker.place().tile, Tile::new(12, 2));
    assert!(!walker.is_player_visible() && walker.darkness() == 1.0);
    // Nothing more happens until the screen closes.
    assert_eq!(frames(&mut walker, &layout, 200), None);
    assert_eq!(
        walker.escort.as_ref().map(|e| e.stage()),
        Some(Stage::Inside)
    );
}

#[test]
fn the_trade_counter_uses_its_own_column() {
    let layout = layout();
    let mut walker = escorted(Service::Trade);
    let event = frames(&mut walker, &layout, 1_000).map(|f| f.1);
    assert_eq!(event, Some(Event::EnteredLink(Service::Trade)));
    assert_eq!(walker.place().tile, Tile::new(8, 2));
    assert_eq!(walker.escort.as_ref().map(|e| e.column), Some(8));
}

#[test]
fn the_gate_turns_ten_degrees_a_frame_and_the_door_slides() {
    let layout = layout();
    let mut walker = escorted(Service::Battle);
    let run_until = |walker: &mut Walker, stage: Stage| {
        for _ in 0..1_000 {
            if walker.escort.as_ref().map(|e| e.stage()) == Some(stage) {
                return;
            }
            walker.advance(&layout, &|_| false, false);
        }
    };
    let advance = |walker: &mut Walker, n: usize| {
        for _ in 0..n {
            walker.advance(&layout, &|_| false, false);
        }
    };
    run_until(&mut walker, Stage::GateOpening);
    assert_eq!(walker.gate_angle(), 0.0);
    advance(&mut walker, 4);
    assert_eq!(walker.gate_angle(), 40.0);
    advance(&mut walker, 5);
    assert_eq!(walker.gate_angle(), 90.0);
    run_until(&mut walker, Stage::GateClosing);
    assert_eq!(walker.gate_angle(), 90.0);
    advance(&mut walker, 9);
    assert_eq!(walker.gate_angle(), 0.0);
    run_until(&mut walker, Stage::DoorOpening);
    advance(&mut walker, 4);
    assert_eq!((walker.door_frame(), walker.gate_angle()), (4, 0.0));
}

#[test]
fn input_during_the_escort_is_ignored() {
    let layout = layout();
    let mut walker = escorted(Service::Trade);
    for _ in 0..40 {
        walker.advance(&layout, &|_| false, false);
    }
    let before = (walker.place(), walker.position(), walker.escort.clone());
    walker.press(Facing::Left, &layout, false);
    assert_eq!(walker.walk(Tile::new(3, 9), &layout), None);
    assert_eq!(
        (walker.place(), walker.position(), walker.escort.clone()),
        before
    );
    assert!(walker.is_warping());
}

#[test]
fn coming_out_walks_back_through_both_doors() {
    let layout = layout();
    let mut walker = escorted(Service::Battle);
    frames(&mut walker, &layout, 1_000);
    walker.come_out();
    assert_eq!(
        walker.place(),
        Place {
            tile: Tile::new(12, 2),
            facing: Facing::Down
        }
    );
    let (mut gate_opened, mut door_opened) = (false, false);
    for _ in 0..1_000 {
        if walker.escort.is_none() {
            break;
        }
        walker.advance(&layout, &|_| false, false);
        gate_opened |= walker.gate_angle() == 90.0;
        door_opened |= walker.door_frame() == DOOR_FRAMES - 1;
    }
    assert!(gate_opened && door_opened);
    assert_eq!(
        walker.place(),
        Place {
            tile: Tile::new(12, 6),
            facing: Facing::Down
        }
    );
    assert!(walker.is_player_visible() && walker.darkness() == 0.0 && !walker.is_warping());
    assert_eq!((walker.gate_angle(), walker.door_frame()), (0.0, 0));
}

#[test]
fn coming_out_without_going_in_does_nothing() {
    let mut walker = Walker::new(Place::ENTRANCE, 0, Vec::new());
    walker.come_out();
    assert!(walker.escort.is_none() && walker.place() == Place::ENTRANCE);
}

/// A screen opened mid walk-in still walks out when it closes, instead of opening the screen a second time.
#[test]
fn coming_out_mid_walk_in_walks_back_out() {
    let layout = layout();
    let mut walker = escorted(Service::Trade);
    for _ in 0..40 {
        walker.advance(&layout, &|_| false, false);
    }
    walker.come_out();
    let mut events = Vec::new();
    for _ in 0..1_000 {
        if walker.escort.is_none() {
            break;
        }
        events.extend(walker.advance(&layout, &|_| false, false));
    }
    assert!(events.is_empty());
    assert_eq!(
        walker.place(),
        Place {
            tile: Tile::new(8, 6),
            facing: Facing::Down
        }
    );
    assert!(walker.is_player_visible() && !walker.is_warping() && !walker.is_walking());
}

#[test]
fn the_entry_starts_visible_on_the_mat() {
    let walker = Walker::entry(0, 0);
    assert!(
        walker.escort.is_none() && walker.place() == Place::ENTRANCE && walker.is_player_visible()
    );
}

/// The battle counter's door slides open on the drawn room (`theBackDoorOpens`): pixels change around it.
#[test]
fn the_open_door_changes_the_room() {
    let assets = Assets::load(&scenes()).expect("assets");
    let mut shot = heal_machine_shot();
    shot.target = feet(12.0, 4.0, 0.0);
    let shut = assets.scene.render(&shot);
    shot.doors = [(0.0, 0.0), (90.0, 9.0)];
    let open = assets.scene.render(&shot);
    let changed = shut
        .pixels
        .iter()
        .zip(&open.pixels)
        .filter(|(a, b)| a != b)
        .count();
    assert!(changed > 100, "{changed}");
}

/// With `ESCORT_PNG` set to a folder, writes the battle counter shut, with its gate open and with its door open.
#[test]
fn renders_the_escort_doors_for_review() {
    let Some(folder) = std::env::var_os("ESCORT_PNG") else {
        return;
    };
    let assets = Assets::load(&scenes()).expect("assets");
    let mut shot = heal_machine_shot();
    shot.target = feet(12.0, 5.0, 0.0);
    for (name, doors) in [
        ("escort-shut.png", [(0.0, 0.0); 2]),
        ("escort-gate-open.png", [(0.0, 0.0), (90.0, 0.0)]),
        ("escort-door-open.png", [(0.0, 0.0), (0.0, 9.0)]),
    ] {
        shot.doors = doors;
        let image = assets.scene.render(&shot);
        let file = std::fs::File::create(std::path::Path::new(&folder).join(name)).unwrap();
        let mut encoder = png::Encoder::new(file, image.width, image.height);
        encoder.set_color(png::ColorType::Rgb);
        let bytes: Vec<u8> = image
            .pixels
            .iter()
            .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
            .collect();
        encoder
            .write_header()
            .unwrap()
            .write_image_data(&bytes)
            .unwrap();
    }
}

/// The egg keeper two tiles right of the entrance: talking asks the panel what he offers (`eggDialogue`); the
/// ready offer asks YES/NO, YES asks the save and its answer is read out, NO and the other offers just talk.
#[test]
fn the_egg_keeper_offers_an_egg_by_what_the_save_allows() {
    use crate::battle::egg::Offer;
    let keeper = || {
        let mut v = view(
            Place {
                tile: Tile::new(16, 11),
                facing: Facing::Right,
            },
            Wanderer::residents(),
        );
        assert_eq!(v.key(Key::Confirm, false), Some(Action::EggKeeper));
        v
    };
    let mut v = keeper();
    v.egg_dialogue(Offer::Ready);
    assert_eq!(v.line(), Some("나는 포켓몬 알을 맡아 두고 있단다."));
    assert_eq!(v.key(Key::Confirm, false), None);
    assert_eq!(v.key(Key::Confirm, false), Some(Action::ReceiveEgg));
    v.egg_received(true);
    assert_eq!(v.line(), Some("골드는 알을 받았다!"));
    v.key(Key::Confirm, false);
    assert_eq!(v.line(), Some("소중히 품어 주렴."));
    v.key(Key::Confirm, false);
    assert!(!v.talking());

    let mut v = keeper();
    v.egg_dialogue(Offer::Ready);
    v.key(Key::Confirm, false);
    v.key(Key::Down, false); // NO.
    assert_eq!(v.key(Key::Confirm, false), None);
    assert_eq!(v.line(), Some("그래, 마음이 바뀌면 다시 오렴."));

    for (offer, first, pages) in [
        (Offer::Holding, "알은 잘 품고 있니?", 2),
        (Offer::PartyFull, "나는 포켓몬 알을 맡아 두고 있단다.", 2),
        (Offer::NeedsBadges, "나는 포켓몬 알을 맡아 두고 있단다.", 2),
    ] {
        let mut v = keeper();
        v.egg_dialogue(offer);
        assert_eq!(v.line(), Some(first));
        for _ in 0..pages {
            assert_eq!(v.key(Key::Confirm, false), None, "{offer:?}");
        }
        assert!(!v.talking(), "{offer:?}");
    }
}

/// `thePetMenuGirlSitsOnAFreeSeatEachVisit`: a front-row seat no walker reaches, drawn per visit, facing up and
/// staying there; talked to from beside, she turns to the player and explains the pet's right-click menu.
#[test]
fn the_pet_menu_girl_sits_on_a_free_seat_each_visit() {
    let layout = layout();
    let ranges: HashSet<Tile> = Wanderer::SLOTS
        .iter()
        .flat_map(|s| {
            (-1..=1).flat_map(move |dx| (-1..=1).map(move |dz| Tile::new(s.x + dx, s.z + dz)))
        })
        .collect();
    for seat in Wanderer::HELPER_SEATS {
        assert!(layout.is_floor(seat) && seat.z == 11, "{seat:?}");
        assert!(
            !ranges.contains(&seat) && seat != Wanderer::SEAT,
            "{seat:?}"
        );
    }
    let mut seats = HashSet::new();
    for seed in 0..60 {
        let walker = Walker::entry(0, seed);
        let girl = walker
            .guides
            .iter()
            .find(|g| g.guide == Guide::PetMenuHelper)
            .expect("she comes every visit");
        assert!(Wanderer::HELPER_SEATS.contains(&girl.home));
        assert_eq!(girl.facing(), Facing::Up);
        assert_eq!(girl.guide.sheet(), "lounge-actor-gsbabygirl1");
        // The egg keeper keeps his own tile beside the entrance row.
        let keeper = walker.guides.iter().find(|g| g.guide == Guide::EggKeeper);
        assert_eq!(keeper.map(|k| k.home), Some(Tile::new(17, 11)));
        seats.insert(girl.home);
    }
    assert!(seats.len() > 1);

    let seat = Tile::new(10, 11);
    let place = |tile, facing| Place { tile, facing };
    let mut walker = Walker::new(
        place(Tile::new(10, 10), Facing::Down),
        3,
        vec![Wanderer::pet_menu_helper(seat)],
    );
    for _ in 0..2_000 {
        walker.advance(&layout, &|_| false, false);
    }
    assert_eq!(walker.guides[0].tile, seat);
    assert_eq!(walker.guides[0].facing(), Facing::Up);
    let mut walker = Walker::new(
        place(Tile::new(11, 11), Facing::Left),
        3,
        vec![Wanderer::pet_menu_helper(seat)],
    );
    let spot = walker.facing_spot().expect("she is in front");
    assert_eq!(spot.service, Service::Guide(Guide::PetMenuHelper));
    walker.turn_guide(spot);
    assert_eq!(walker.guides[0].facing(), Facing::Right);
    assert_eq!(
        Guide::PetMenuHelper.pages().first(),
        Some(&"바탕화면에 있는 펫을\n우클릭해 본 적 있어?")
    );
}
