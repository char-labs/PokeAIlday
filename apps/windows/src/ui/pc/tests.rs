//! `PCStoragePresentationTests`.

use super::*;

fn mon(id: &str, fainted: bool) -> Mon {
    Mon {
        id: id.into(),
        dex: 1,
        form: None,
        name: "이상해씨".into(),
        species_name: "이상해씨".into(),
        gender: Gender::Male,
        types: vec!["grass".into(), "poison".into()],
        level: 5,
        nature: "노력".into(),
        ability: "심록".into(),
        item: None,
        moves: vec!["몸통박치기".into()],
        fainted,
        shiny: false,
        holds_exp_share: false,
    }
}

fn snapshot(party: usize) -> Snapshot {
    let ko = Language::Korean;
    Snapshot {
        party: (0..party).map(|i| mon(&format!("p{i}"), false)).collect(),
        boxes: vec![vec![None; SLOTS_PER_BOX]; BOX_COUNT],
        names: (0..BOX_COUNT)
            .map(|i| crate::storage::PokemonStorage::default_name(i, ko))
            .collect(),
        wallpapers: (0..BOX_COUNT).map(|i| (i % 16) as u8).collect(),
        current: 0,
        custom_names: vec![String::new(); BOX_COUNT],
        egg: false,
    }
}

fn pc(party: usize) -> Pc {
    Pc::new(snapshot(party), crate::ui::Assets::preloaded(Vec::new()))
}

#[test]
fn arrows_walk_the_grid_party_header_and_buttons() {
    let browse = |f, k| move_focus(f, k, false).0;
    assert_eq!(browse(Focus::Slot(0), Key::Up), Focus::Header);
    assert_eq!(browse(Focus::Header, Key::Down), Focus::Slot(0));
    assert_eq!(browse(Focus::Slot(5), Key::Right), Focus::Slot(5));
    assert_eq!(browse(Focus::Slot(24), Key::Down), Focus::Bar(0));
    assert_eq!(browse(Focus::Slot(26), Key::Down), Focus::Bar(0));
    assert_eq!(browse(Focus::Slot(27), Key::Down), Focus::Bar(1));
    assert_eq!(browse(Focus::Bar(1), Key::Up), Focus::Slot(29));
    assert_eq!(browse(Focus::Bar(0), Key::Left), Focus::Bar(0));
    assert_eq!(browse(Focus::Bar(0), Key::Right), Focus::Bar(1));
    assert_eq!(browse(Focus::Slot(6), Key::Left), Focus::Slot(6));
    let tray = |f, k| move_focus(f, k, true).0;
    assert_eq!(tray(Focus::Slot(5), Key::Right), Focus::Party(0));
    assert_eq!(tray(Focus::Slot(29), Key::Right), Focus::Party(4));
    assert_eq!(tray(Focus::Party(0), Key::Right), Focus::Party(1));
    assert_eq!(tray(Focus::Party(1), Key::Down), Focus::Party(3));
    assert_eq!(tray(Focus::Party(2), Key::Left), Focus::Slot(11));
    assert_eq!(tray(Focus::Slot(24), Key::Down), Focus::Slot(24));
    assert_eq!(tray(Focus::Party(5), Key::Down), Focus::Close);
    assert_eq!(tray(Focus::Close, Key::Up), Focus::Party(4));
    assert_eq!(move_focus(Focus::Header, Key::Right, false).1, Some(1));
}

#[test]
fn a_click_finds_the_place_under_the_pointer() {
    let (x, y) = slot_center(7);
    assert_eq!(place_at((x, y), false), Some(Focus::Slot(7)));
    assert_eq!(place_at((x + 20.0, y - 20.0), false), Some(Focus::Slot(7)));
    assert_eq!(place_at(party_center(3), true), Some(Focus::Party(3)));
    assert_eq!(place_at(party_center(3), false), None);
    assert_eq!(place_at((400.0, 110.0), true), None); // Tray art between ovals.
    assert_eq!(place_at(CLOSE_CENTER, true), None);
    assert_eq!(place_at((160.0, 20.0), false), None);
}

#[test]
fn the_wallpaper_picker_wraps_inside_its_four_by_four_grid() {
    assert_eq!(move_wallpaper(0, Key::Left), 3);
    assert_eq!(move_wallpaper(3, Key::Right), 0);
    assert_eq!(move_wallpaper(1, Key::Up), 13);
    assert_eq!(move_wallpaper(13, Key::Down), 1);
}

#[test]
fn the_menu_offers_deposit_in_the_party_and_withdraw_in_a_box() {
    let mut view = pc(2);
    view.focus = Focus::Slot(0);
    assert_eq!(view.menu_items()[1], MenuItem::Withdraw);
    view.focus = Focus::Party(0);
    assert_eq!(view.menu_items()[1], MenuItem::Deposit);
}

#[test]
fn the_release_animation_shrinks_by_sixteenths() {
    assert_eq!(release_sixteenths(0.0), Some(16));
    assert_eq!(release_sixteenths(2.0 / 60.0), Some(15));
    assert_eq!(release_sixteenths(8.0 / 60.0), Some(14));
    assert_eq!(release_sixteenths(92.0 / 60.0), Some(0));
    assert_eq!(release_sixteenths(98.0 / 60.0), None);
}

/// `releasingAnExpShareHolderShowsTheRefusal`, and the party's last healthy member.
#[test]
fn a_release_the_save_would_refuse_is_refused_before_asking() {
    let ko = Language::Korean;
    let mut view = pc(2);
    view.snapshot.party[1].holds_exp_share = true;
    view.party_open = true;
    view.focus = Focus::Party(1);
    view.key(Key::Confirm, 0.0, false, ko); // The menu.
    for _ in 0..3 {
        view.key(Key::Down, 0.0, false, ko);
    }
    assert_eq!(view.key(Key::Confirm, 0.0, false, ko), None);
    assert_eq!(
        view.prompt(ko),
        "학습장치를 지니고 있어서 놓아줄 수 없어요."
    );
    let mut single = pc(1);
    single.party_open = true;
    single.focus = Focus::Party(0);
    single.key(Key::Confirm, 0.0, false, ko);
    for _ in 0..3 {
        single.key(Key::Down, 0.0, false, ko);
    }
    single.key(Key::Confirm, 0.0, false, ko);
    assert_eq!(single.prompt(ko), "마지막 포켓몬이에요!");
}

/// Move from a box opens the tray on the first free place; the drop applies the move and lets go once saved.
#[test]
fn moving_a_boxed_pokemon_opens_the_tray_and_drops_into_the_party() {
    let ko = Language::Korean;
    let mut view = pc(2);
    view.snapshot.boxes[0][3] = Some(mon("boxed", false));
    view.focus = Focus::Slot(3);
    view.key(Key::Confirm, 0.0, false, ko);
    assert_eq!(view.key(Key::Confirm, 0.0, false, ko), None); // 이동
    assert_eq!(view.focus, Focus::Party(2));
    let action = view.key(Key::Confirm, 0.0, false, ko);
    let drop = Op::Move(Location::Box(0, 3), Location::Party(2));
    assert_eq!(action, Some(Action::Apply(drop)));
    let mut after = view.snapshot.clone();
    after.party.push(after.boxes[0][3].take().expect("boxed"));
    view.applied(Ok(after), ko);
    assert!(view.held.is_none());
    assert_eq!(view.snapshot.party.len(), 3);
}

/// Release: YES, the shrink, then the save; two notices after.
#[test]
fn a_release_shrinks_then_says_goodbye() {
    let ko = Language::Korean;
    let mut view = pc(1);
    view.snapshot.boxes[0][0] = Some(mon("boxed", false));
    view.focus = Focus::Slot(0);
    view.key(Key::Confirm, 0.0, false, ko);
    for _ in 0..3 {
        view.key(Key::Down, 0.0, false, ko);
    }
    view.key(Key::Confirm, 0.0, true, ko); // 놓아주기
    view.key(Key::Up, 0.0, true, ko); // 예
    assert_eq!(view.key(Key::Confirm, 1.0, true, ko), None);
    assert!(view.is_releasing());
    assert_eq!(view.tick(1.5), None);
    let action = view.tick(1.0 + 98.0 / 60.0);
    assert_eq!(
        action,
        Some(Action::Apply(Op::Release(Location::Box(0, 0))))
    );
    let mut after = view.snapshot.clone();
    after.boxes[0][0] = None;
    view.applied(Ok(after), ko);
    assert_eq!(view.prompt(ko), "이상해씨를 놓아주었다.");
    view.key(Key::Confirm, 3.0, true, ko);
    assert_eq!(view.prompt(ko), "잘 가, 이상해씨!");
}

#[test]
fn the_box_name_takes_typed_text_and_applies_it() {
    let ko = Language::Korean;
    let mut view = pc(1);
    view.focus = Focus::Header;
    view.key(Key::Confirm, 0.0, false, ko);
    view.key(Key::Down, 0.0, false, ko);
    view.key(Key::Down, 0.0, false, ko);
    view.key(Key::Confirm, 0.0, false, ko);
    assert!(view.is_renaming());
    for c in "ㅍㅜㄹ".chars() {
        view.type_text(Some(c));
    }
    let action = view.key(Key::Confirm, 0.0, false, ko);
    assert_eq!(action, Some(Action::Apply(Op::RenameBox(0, "풀".into()))));
}

#[test]
fn party_icons_centre_the_drawn_pokemon() {
    let mut pixels = vec![0u32; 32 * 32];
    for y in 0..14 {
        for x in 8..24 {
            pixels[(18 + y) * 32 + x] = 0xFF00_0000;
        }
    }
    let image = Image {
        width: 32,
        height: 32,
        pixels,
    };
    assert_eq!(centring(&image, 64.0), (0.0, -18.0));
}

/// With `PC_PNG` set to a folder, writes the PC's two screens (browsing, the tray with a held Pokémon, the menu,
/// the wallpaper picker and the rename window) there to look at.
#[test]
fn renders_the_pc_for_review() {
    let Some(folder) = std::env::var_os("PC_PNG") else {
        return;
    };
    let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../private-assets/apps/macos/Projects/App/Resources");
    let ko = Language::Korean;
    let save = crate::save::GameSave {
        pet: Some(crate::growth::Pet::starter("Charmander")),
        party: vec![crate::pokemon::PartyPokemon::default()],
        ..crate::save::GameSave::default()
    };
    let mut snapshot = crate::adventure::pc_snapshot(&save, 0, ko);
    let lead = snapshot.party[0].clone();
    for (slot, dex) in [(0, 1), (1, 7), (7, 25), (14, 133)] {
        let mut m = lead.clone();
        m.dex = dex;
        m.id = format!("box{slot}");
        m.fainted = slot == 7;
        snapshot.boxes[0][slot] = Some(m);
    }
    snapshot.party.push(Mon {
        dex: 16,
        form: None,
        id: "second".into(),
        ..lead
    });
    let images = files(&snapshot)
        .into_iter()
        .map(|n| {
            let image = Image::load(&root.join(&n));
            (n, image)
        })
        .collect();
    let fonts = crate::ui::reference::fonts();
    let mut view = Pc::new(snapshot, crate::ui::Assets::preloaded(images));
    let write = |view: &Pc, name: &str| {
        let mut top = Canvas::new(512, 384, 0xFF00_0000);
        view.draw_top(&mut top, &fonts, ko, 1.0);
        let mut bottom = Canvas::new(512, 384, 0xFF00_0000);
        view.draw_bottom(&mut bottom, &fonts, ko, 0.0, 1.0);
        let file = std::fs::File::create(std::path::Path::new(&folder).join(name)).unwrap();
        let mut encoder = png::Encoder::new(file, 512, 768);
        encoder.set_color(png::ColorType::Rgb);
        let bytes: Vec<u8> = top
            .pixels
            .iter()
            .chain(&bottom.pixels)
            .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
            .collect();
        encoder
            .write_header()
            .unwrap()
            .write_image_data(&bytes)
            .unwrap();
    };
    write(&view, "pc-browse.png");
    view.key(Key::Confirm, 0.0, false, ko);
    write(&view, "pc-menu.png");
    view.key(Key::Confirm, 0.0, false, ko);
    write(&view, "pc-held.png");
    let mut picker = view;
    (picker.held, picker.party_open) = (None, false);
    picker.focus = Focus::Header;
    picker.key(Key::Confirm, 0.0, false, ko);
    write(&picker, "pc-box-menu.png");
    picker.key(Key::Down, 0.0, false, ko);
    picker.key(Key::Confirm, 0.0, false, ko);
    write(&picker, "pc-wallpaper.png");
    picker.key(Key::Cancel, 0.0, false, ko);
    picker.key(Key::Down, 0.0, false, ko);
    picker.key(Key::Confirm, 0.0, false, ko);
    picker.type_text(Some('ㅍ'));
    write(&picker, "pc-rename.png");
}
