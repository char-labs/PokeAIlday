//! The macOS game panel's screens, drawn in software. Each module names the macOS view it ports; the macOS
//! code is the reference and the tests compare renders with macOS `ImageRenderer` output (scale 1) when
//! `POKEAILDAY_MACOS_REFERENCE` points at a folder of them.

pub mod badge_award;
pub mod badges;
pub mod bag;
pub mod battle;
pub mod battle_party;
pub mod communication;
pub mod confirm;
pub mod egg_hatch;
pub mod entrance;
pub mod evolution;
pub mod feedback;
pub mod field;
pub mod field_wait;
pub mod github;
pub mod gym_cut_in;
pub mod hangul;
pub mod held;
pub mod hgss;
pub mod invitation;
pub mod keyboard_help;
pub mod keys;
pub mod learn;
pub mod link_battle;
pub mod machine;
pub mod main_menu;
pub mod naming;
pub mod nearby_blocks;
pub mod options;
pub mod party;
pub mod pc;
pub mod pet_page;
pub mod recovery;
pub mod red_reward;
pub mod relearner;
pub mod settings;
pub mod shell;
pub mod shop;
pub mod starter;
pub mod summary;
pub mod text;
pub mod trade;
pub mod trade_sequence;
pub mod trainer_card;
pub mod trainer_setup;
pub mod transition;

use crate::canvas::Image;
use std::cell::RefCell;
use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;

/// The macOS app's resource folder (`App/Resources`, the same layout as `private-assets`), read on demand.
/// Pictures stay cached while the panel is open and go with it.
pub struct Assets {
    root: PathBuf,
    /// False for `preloaded`: a picture that was not read on the worker stays missing.
    read: bool,
    cache: RefCell<HashMap<String, Option<Rc<Image>>>>,
}

impl Assets {
    pub fn new(root: PathBuf) -> Assets {
        Assets {
            root,
            read: true,
            cache: RefCell::new(HashMap::new()),
        }
    }

    /// Pictures a worker already read, so the UI thread opens no files.
    pub fn preloaded(images: Vec<(String, Option<Image>)>) -> Assets {
        let cache = images
            .into_iter()
            .map(|(name, image)| (name, image.map(Rc::new)))
            .collect();
        Assets {
            root: PathBuf::new(),
            read: false,
            cache: RefCell::new(cache),
        }
    }

    /// Adds pictures a worker read later.
    pub fn extend(&self, images: Vec<(String, Option<Image>)>) {
        let mut cache = self.cache.borrow_mut();
        for (name, image) in images {
            cache.insert(name, image.map(Rc::new));
        }
    }

    /// `relative` such as `HGSSTrainerCardArtwork/intro-male.png`; None when it is missing or unreadable.
    pub fn root(&self) -> &std::path::Path {
        &self.root
    }

    pub fn image(&self, relative: &str) -> Option<Rc<Image>> {
        if let Some(cached) = self.cache.borrow().get(relative) {
            return cached.clone();
        }
        if !self.read {
            return None;
        }
        let loaded = Image::load(&self.root.join(relative)).map(Rc::new);
        self.cache
            .borrow_mut()
            .insert(relative.to_owned(), loaded.clone());
        loaded
    }
}

#[cfg(test)]
pub(crate) mod reference {
    use crate::canvas::Canvas;
    use std::path::PathBuf;

    /// Galmuri from the macOS app's resources in this checkout.
    pub fn fonts() -> super::text::Fonts {
        let folder =
            PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../macos/Projects/App/Resources/Fonts");
        super::text::Fonts::load(&folder).expect("Galmuri fonts in apps/macos")
    }

    pub fn assets() -> super::Assets {
        super::Assets::new(
            PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .join("../../private-assets/apps/macos/Projects/App/Resources"),
        )
    }

    /// The macOS render `name`.png as premultiplied 0xAARRGGBB, or None when no reference folder is set.
    pub fn load(name: &str) -> Option<Canvas> {
        let folder = PathBuf::from(std::env::var_os("POKEAILDAY_MACOS_REFERENCE")?);
        let bytes = std::fs::read(folder.join(format!("{name}.png"))).ok()?;
        let mut decoder = png::Decoder::new(std::io::Cursor::new(bytes));
        decoder.set_transformations(png::Transformations::EXPAND);
        let mut reader = decoder.read_info().ok()?;
        let mut buffer = vec![0; reader.output_buffer_size()?];
        let info = reader.next_frame(&mut buffer).ok()?;
        let channels = info.color_type.samples();
        let pixels = buffer
            .chunks_exact(channels)
            .take((info.width * info.height) as usize)
            .map(|p| {
                let a = if channels == 4 { u32::from(p[3]) } else { 255 };
                // ImageRenderer PNGs are straight alpha.
                let c = |v: u8| (u32::from(v) * a + 127) / 255;
                a << 24 | c(p[0]) << 16 | c(p[1]) << 8 | c(p[2])
            })
            .collect();
        Some(Canvas {
            width: info.width,
            height: info.height,
            pixels,
        })
    }

    /// Pixels whose channels differ by more than `tolerance`, and the bounding box of them.
    pub fn differing(
        ours: &Canvas,
        theirs: &Canvas,
        tolerance: u32,
    ) -> (usize, Option<(u32, u32, u32, u32)>) {
        assert_eq!((ours.width, ours.height), (theirs.width, theirs.height));
        let mut count = 0;
        let mut bounds: Option<(u32, u32, u32, u32)> = None;
        for (i, (a, b)) in ours.pixels.iter().zip(&theirs.pixels).enumerate() {
            let far =
                (0..4).any(|c| ((a >> (8 * c)) & 255).abs_diff((b >> (8 * c)) & 255) > tolerance);
            if far {
                count += 1;
                let (x, y) = (i as u32 % ours.width, i as u32 / ours.width);
                bounds = Some(match bounds {
                    None => (x, y, x, y),
                    Some((l, t, r, b)) => (l.min(x), t.min(y), r.max(x), b.max(y)),
                });
            }
        }
        (count, bounds)
    }

    /// Core Text darkens glyph edges more than our rasterizer (see `text::EDGE_GAMMA`): inside the given text
    /// boxes only a misplaced or missing glyph counts (channel difference over 160; a shifted glyph stroke gives ~200); elsewhere the usual 8.
    pub fn differing_outside_text(
        ours: &Canvas,
        theirs: &Canvas,
        text: &[(u32, u32, u32, u32)],
    ) -> (usize, Option<(u32, u32, u32, u32)>) {
        differing_outside_text_within(ours, theirs, text, 8)
    }

    pub fn differing_outside_text_within(
        ours: &Canvas,
        theirs: &Canvas,
        text: &[(u32, u32, u32, u32)],
        tolerance: u32,
    ) -> (usize, Option<(u32, u32, u32, u32)>) {
        let mut loose = Canvas {
            width: ours.width,
            height: ours.height,
            pixels: ours.pixels.clone(),
        };
        for (i, p) in loose.pixels.iter_mut().enumerate() {
            let (x, y) = (i as u32 % ours.width, i as u32 / ours.width);
            let inside = text
                .iter()
                .any(|&(l, t, r, b)| x >= l && x < r && y >= t && y < b);
            // Core Text strokes glyphs a little heavier: up to 165 apart on an edge pixel (2026-12-12). A
            // misplaced glyph differs by ~200 over whole strokes.
            let far = (0..4).any(|c| {
                ((*p >> (8 * c)) & 255).abs_diff((theirs.pixels[i] >> (8 * c)) & 255) > 170
            });
            if inside && !far {
                *p = theirs.pixels[i];
            }
        }
        differing(&loose, theirs, tolerance)
    }

    /// `differing_outside_text_within` that also lets a pixel through when every channel lies within the range of
    /// our 3×3 neighbourhood: the live macOS panel at backing scale 1 blends the edges of 2× pixel art with
    /// their neighbours (2026-12-12), which a Retina screen does not show.
    pub fn differing_resampled(
        ours: &Canvas,
        theirs: &Canvas,
        text: &[(u32, u32, u32, u32)],
        tolerance: u32,
    ) -> (usize, Option<(u32, u32, u32, u32)>) {
        let (w, h) = (ours.width as i64, ours.height as i64);
        let mut blended = Canvas {
            width: theirs.width,
            height: theirs.height,
            pixels: theirs.pixels.clone(),
        };
        for (i, p) in blended.pixels.iter_mut().enumerate() {
            let (x, y) = (i as i64 % w, i as i64 / w);
            let within = (0..4).all(|c| {
                let channel = |q: u32| (q >> (8 * c)) & 255;
                let (mut low, mut high) = (255, 0);
                for (nx, ny) in (-1..=1).flat_map(|dy| (-1..=1).map(move |dx| (x + dx, y + dy))) {
                    if (0..w).contains(&nx) && (0..h).contains(&ny) {
                        let v = channel(ours.pixels[(ny * w + nx) as usize]);
                        (low, high) = (low.min(v), high.max(v));
                    }
                }
                let v = channel(*p);
                v + tolerance >= low && v <= high + tolerance
            });
            if within {
                *p = ours.pixels[i];
            }
        }
        differing_outside_text_within(ours, &blended, text, tolerance)
    }

    /// Writes our render next to the references as `<name>.windows.png` for a side-by-side look.
    pub fn save(name: &str, canvas: &Canvas) {
        let Some(folder) = std::env::var_os("POKEAILDAY_MACOS_REFERENCE") else {
            return;
        };
        let path = PathBuf::from(folder).join(format!("{name}.windows.png"));
        let Ok(file) = std::fs::File::create(path) else {
            return;
        };
        let mut encoder = png::Encoder::new(file, canvas.width, canvas.height);
        encoder.set_color(png::ColorType::Rgba);
        let Ok(mut writer) = encoder.write_header() else {
            return;
        };
        let data: Vec<u8> = canvas
            .pixels
            .iter()
            .flat_map(|p| {
                let a = p >> 24;
                let c =
                    |s: u32| ((((p >> s) & 255) * 255 + a / 2).checked_div(a).unwrap_or(0)) as u8;
                [c(16), c(8), c(0), a as u8]
            })
            .collect();
        let _ = writer.write_image_data(&data);
    }
}

#[cfg(test)]
mod tests {
    use super::reference;
    use super::*;
    use crate::canvas::Canvas;

    #[test]
    fn shell_matches_the_macos_render() {
        let Some(theirs) = reference::load("shell") else {
            return;
        };
        let fonts = reference::fonts();
        // ImageRenderer paints the area around the shell with an opaque backdrop; start from the same one.
        let mut ours = Canvas::new(532, 432, theirs.pixels[0]);
        shell::draw(
            &mut ours,
            &fonts,
            "방향키 이동 · Enter 선택",
            false,
            shell::Button::None,
            shell::Button::None,
            1.0,
        );
        let content = Canvas::new(512, 384, 0xFFFF_FFFF);
        shell::place_content(&mut ours, &content, &shell::content_mask(false, 1.0), 1.0);
        reference::save("shell", &ours);
        // The title, the hint and the ? glyph.
        let text = [(34, 10, 150, 34), (280, 10, 436, 34), (444, 10, 464, 34)];
        let (count, bounds) = reference::differing_outside_text(&ours, &theirs, &text);
        assert_eq!(count, 0, "{count} pixels differ in {bounds:?}");
    }

    fn compare(name: &str, ours: &Canvas, text: &[(u32, u32, u32, u32)]) {
        reference::save(name, ours);
        let Some(theirs) = reference::load(name) else {
            return;
        };
        let (count, bounds) = reference::differing_outside_text(ours, &theirs, text);
        assert_eq!(count, 0, "{name}: {count} pixels differ in {bounds:?}");
    }

    fn main_menu_panel(cursor: usize) -> Canvas {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let mut menu = main_menu::MainMenu::load(&assets);
        menu.cursor = cursor;
        let mut ours = Canvas::new(532, 432, 0);
        shell::draw(
            &mut ours,
            &fonts,
            "방향키 이동 · Enter 선택",
            false,
            shell::Button::None,
            shell::Button::None,
            1.0,
        );
        let mut content = Canvas::new(512, 384, 0);
        menu.draw(
            &mut content,
            &fonts,
            crate::l10n::Language::Korean,
            Some("골드"),
            1.0,
        );
        shell::place_content(&mut ours, &content, &shell::content_mask(false, 1.0), 1.0);
        ours
    }

    /// The keeper's egg takes the slot after the members; Enter on it opens its memo, and it draws.
    #[test]
    fn the_egg_takes_the_next_party_slot() {
        let plain = party_panel(|_| {});
        let with_egg = party_panel(|p| p.egg = true);
        assert!(plain.pixels != with_egg.pixels);
        let mut screen = party::Party::load(&reference::assets(), Vec::new());
        screen.egg = true;
        assert_eq!(screen.key(keys::Key::Confirm), Some(party::Action::Egg));
        reference::save("party-egg", &with_egg);
    }

    fn party_panel(setup: impl Fn(&mut party::Party)) -> Canvas {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let member = party::Member {
            name: "파이리".into(),
            dex: 4,
            form: None,
            level: 5,
            hp: 20,
            max_hp: 20,
            gender: crate::pokemon::Gender::Male,
            holds_item: false,
            has_pending_moves: false,
            badge: None,
        };
        let mut screen = party::Party::load(&assets, vec![member]);
        setup(&mut screen);
        let mut ours = Canvas::new(532, 432, 0);
        shell::draw(
            &mut ours,
            &fonts,
            "방향키 이동 · Enter 선택",
            false,
            shell::Button::None,
            shell::Button::None,
            1.0,
        );
        let mut content = Canvas::new(512, 384, 0);
        screen.draw(&mut content, &fonts, crate::l10n::Language::Korean, 1.0);
        shell::place_content(&mut ours, &content, &shell::content_mask(false, 1.0), 1.0);
        ours
    }

    /// The reference is the live macOS panel (`cacheDisplay`), not `ImageRenderer`: its shell title and text
    /// are drawn a little heavier, so only the content is compared (the shell is checked by
    /// `shell_matches_the_macos_render`), chamfer joints may differ by 24 (the live renderer's own sampling),
    /// and up to 32 text pixels may differ beyond the glyph-edge allowance.
    #[test]
    fn main_menu_matches_the_macos_render() {
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        let mut text = vec![(62, 4, 192, 34), (16, 330, 292, 374)];
        for i in 0..7 {
            let r = main_menu::button_rect(i);
            let (x, y) = (r.x as u32 + 64, r.y as u32 + 6);
            text.push((x, y, x + 150, y + 38));
        }
        for (name, cursor) in [("main-menu", 0), ("main-menu-down", 2)] {
            let ours = main_menu_panel(cursor);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) = reference::differing_outside_text_within(
                &content(&ours),
                &content(&theirs),
                &text,
                24,
            );
            assert!(count <= 32, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    /// `HGSSPartyGrid`: a fainted or statused member shows `HGSSStatusBadge` at (10, 66) in place of the level.
    #[test]
    fn a_statused_member_shows_its_plate_instead_of_the_level() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let draw = |badge: Option<(String, Option<String>)>| {
            let member = party::Member {
                name: "파이리".into(),
                dex: 4,
                form: None,
                level: 5,
                hp: 20,
                max_hp: 20,
                gender: crate::pokemon::Gender::Male,
                holds_item: false,
                has_pending_moves: false,
                badge,
            };
            let mut content = Canvas::new(512, 384, 0);
            party::Party::load(&assets, vec![member]).draw(
                &mut content,
                &fonts,
                crate::l10n::Language::Korean,
                1.0,
            );
            content
        };
        let burn = draw(Some(("화상".into(), Some("burn".into()))));
        let fainted = draw(Some(("기절".into(), None)));
        let has = |c: &Canvas, rgb: u32| c.pixels.iter().any(|p| p & 0xFF_FFFF == rgb);
        assert!(has(&burn, 0xBF3B21) && !has(&draw(None), 0xBF3B21));
        assert!(has(&fainted, 0x993D33));
    }

    #[test]
    fn party_matches_the_macos_render() {
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        let text = vec![
            (88, 14, 250, 50),
            (8, 338, 300, 380),
            (316, 56, 500, 320),
            (412, 338, 508, 380),
        ];
        for (name, menu) in [("party", None), ("party-menu", Some((0, 0)))] {
            let ours = party_panel(|p| p.menu = menu);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&content(&ours), &content(&theirs), &text, 24);
            assert!(count <= 32, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    #[test]
    fn held_items_match_the_macos_render() {
        use held::Held;
        let ko = crate::l10n::Language::Korean;
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        let none = vec![("파이리".to_owned(), None)];
        let holding = vec![("파이리".to_owned(), Some("상처약".to_owned()))];
        type Setup = Box<dyn Fn(&mut party::Party)>;
        let held_screen = |item: &str,
                           names: Vec<(String, Option<String>)>,
                           keys: Vec<keys::Key>,
                           given: Option<Option<String>>|
         -> Setup {
            let item = item.to_owned();
            Box::new(move |p: &mut party::Party| {
                p.members[0].holds_item = names[0].1.is_some() || given.is_some();
                let mut h = Held::new(String::new(), item.clone());
                for &k in &keys {
                    h.key(k, p, &names, ko);
                }
                if let Some(old) = &given {
                    h.given(Ok(old.clone()), "파이리", ko);
                }
                h.overlay(p, ko);
            })
        };
        use keys::Key::{Confirm, Down};
        let cases: Vec<(&str, Setup)> = vec![
            (
                "held-party",
                held_screen("상처약", none.clone(), vec![], None),
            ),
            (
                "held-given",
                held_screen("상처약", none.clone(), vec![], Some(None)),
            ),
            (
                "held-holding",
                held_screen("PP에이드", holding.clone(), vec![Confirm], None),
            ),
            (
                "held-asking",
                held_screen("PP에이드", holding.clone(), vec![Confirm, Confirm], None),
            ),
            (
                "held-swapped",
                held_screen(
                    "PP에이드",
                    holding.clone(),
                    vec![],
                    Some(Some("상처약".into())),
                ),
            ),
            (
                "held-item-menu",
                Box::new(|p: &mut party::Party| {
                    p.members[0].holds_item = true;
                    p.key(Confirm);
                    p.key(Down);
                    p.key(Confirm);
                }),
            ),
            (
                "held-taken",
                Box::new(|p: &mut party::Party| {
                    p.notice = Some("파이리에게서 PP에이드를 맡았다.".into())
                }),
            ),
        ];
        for (name, setup) in cases {
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let draw = |up: bool| {
                party_panel(|p| {
                    p.bounce_up = up;
                    setup(p);
                })
            };
            let diff = |ours: &Canvas| {
                reference::differing_resampled(
                    &content(ours),
                    &content(&theirs),
                    &[(0, 0, 512, 384)],
                    24,
                )
            };
            let (up, down) = (draw(true), draw(false));
            let ours = if diff(&up).0 <= diff(&down).0 {
                up
            } else {
                down
            };
            reference::save(name, &ours);
            let (count, bounds) = diff(&ours);
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    #[test]
    fn recovery_matches_the_macos_render() {
        type Case<'a> = (
            &'a str,
            &'a str,
            &'a crate::pokemon::PartyPokemon,
            Option<&'a crate::pokemon::PartyPokemon>,
            &'a [keys::Key],
        );
        use recovery::{Recovery, Target};
        let language = crate::l10n::Language::Korean;
        let catalog = crate::pokemon::Catalog::load();
        let id = "00000000-0000-0000-0000-0000000000FF".to_owned();
        let mut pokemon =
            crate::pokemon::PartyPokemon::new(&catalog, "Charmander", 5, id, 8).unwrap();
        let names = summary::Data::new(&catalog, "Charmander", 5, 500, &pokemon, language).moves;
        pokemon.hp = 9;
        pokemon.moves[0].pp = 30;
        let target = |p: &crate::pokemon::PartyPokemon| Target {
            pokemon: p.clone(),
            name: "파이리".into(),
            max_hp: 20,
            move_names: names.iter().map(|m| m.name.clone()).collect(),
        };
        let items = crate::items::catalog();
        let item = |id: &str| items.iter().find(|i| i.id == id).unwrap().clone();
        let healed = crate::pokemon::PartyPokemon {
            hp: 20,
            ..pokemon.clone()
        };
        let mut restored = healed.clone();
        restored.moves[0].pp = 35;
        let key = |r: &mut Recovery, t: &[Target], keys: &[keys::Key]| {
            let mut party = party::Party::load(&reference::assets(), Vec::new());
            for &k in keys {
                r.key(k, &mut party, t);
            }
        };
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        use keys::Key::{Confirm, Down};
        let cases: [Case; 6] = [
            ("recover-party", "potion", &pokemon, None, &[]),
            ("recover-confirm", "potion", &pokemon, None, &[Confirm]),
            (
                "recover-result",
                "potion",
                &pokemon,
                Some(&healed),
                &[Confirm],
            ),
            ("ether-moves", "ether", &healed, None, &[Confirm]),
            ("ether-confirm", "ether", &healed, None, &[Confirm, Confirm]),
            (
                "ether-result",
                "ether",
                &healed,
                Some(&restored),
                &[Confirm, Confirm],
            ),
        ];
        let _ = Down;
        for (name, id, before, after, keys) in cases {
            let mut r = Recovery::new(item(id));
            let mut shown = target(before);
            key(&mut r, std::slice::from_ref(&shown), keys);
            if let Some(after) = after {
                let slot = (id == "ether").then_some(0);
                r.used(
                    before,
                    slot,
                    if slot.is_some() {
                        "PP가 회복되었다.".into()
                    } else {
                        "파이리의 HP가 11 회복되었다.".into()
                    },
                    0.0,
                );
                r.frame(&mut shown, after, 10.0);
            }
            // The macOS capture lands on either half of the icon's bounce.
            let draw = |up: bool| {
                party_panel(|p| {
                    p.bounce_up = up;
                    p.members[0].hp = shown.pokemon.hp;
                    r.overlay(p, std::slice::from_ref(&shown), language);
                })
            };
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let diff = |ours: &Canvas| {
                reference::differing_resampled(
                    &content(ours),
                    &content(&theirs),
                    &[(0, 0, 512, 384)],
                    24,
                )
            };
            let (up, down) = (draw(true), draw(false));
            let ours = if diff(&up).0 <= diff(&down).0 {
                up
            } else {
                down
            };
            reference::save(name, &ours);
            let (count, bounds) = reference::differing_resampled(
                &content(&ours),
                &content(&theirs),
                &[(0, 0, 512, 384)],
                24,
            );
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    #[test]
    fn summary_matches_the_macos_render() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let catalog = crate::pokemon::Catalog::load();
        let id = "00000000-0000-0000-0000-0000000000FF".to_owned();
        let pokemon = crate::pokemon::PartyPokemon::new(&catalog, "Charmander", 5, id, 8).unwrap();
        let data = summary::Data::new(&catalog, "Charmander", 5, 500, &pokemon, language);
        let data = [data];
        let icons = vec![assets.image("PokemonMenuIcons/menu-4.png")];
        let mut screen = summary::Summary::load(&assets, &data, language, true);
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        for (name, page) in [
            ("summary-1", summary::Page::Condition),
            ("summary-2", summary::Page::Stats),
            ("summary-3", summary::Page::Moves),
        ] {
            screen.page = page;
            let mut ours = Canvas::new(532, 432, 0);
            shell::draw(
                &mut ours,
                &fonts,
                "방향키 이동 · Enter 선택",
                false,
                shell::Button::None,
                shell::Button::None,
                1.0,
            );
            let mut inner = Canvas::new(512, 384, 0);
            screen.draw(&mut inner, &fonts, language, &data[0], &icons, 0, 1.0);
            shell::place_content(&mut ours, &inner, &shell::content_mask(false, 1.0), 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            // Every label has a 2-point shadow, which the live capture draws 2 points up instead of down
            // (`shadow(y: 2)` falls down on screen): text is compared for misplaced glyphs only and the shadow
            // pixels that land on the other side of a stroke are allowed for.
            let text = [(0, 0, 512, 384)];
            let (count, bounds) =
                reference::differing_resampled(&content(&ours), &content(&theirs), &text, 24);
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    #[test]
    fn bag_matches_the_macos_render() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let catalog = crate::items::catalog();
        let pockets = bag::pockets(&crate::items::Inventory::default(), &catalog, language);
        let mut bag = bag::Bag::load(&assets, &pockets);
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        for (name, pocket, menu) in [
            ("bag-1", 0, None),
            ("bag-2", 1, None),
            ("bag-3", 2, None),
            ("bag-item-menu", 0, Some(0)),
        ] {
            (bag.pocket, bag.menu) = (pocket, menu);
            let mut ours = Canvas::new(532, 432, 0);
            shell::draw(
                &mut ours,
                &fonts,
                "방향키 이동 · Enter 선택",
                false,
                shell::Button::None,
                shell::Button::None,
                1.0,
            );
            let mut inner = Canvas::new(512, 384, 0);
            bag.draw(&mut inner, &fonts, language, &pockets, 1.0);
            shell::place_content(&mut ours, &inner, &shell::content_mask(false, 1.0), 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) = reference::differing_resampled(
                &content(&ours),
                &content(&theirs),
                &[(0, 0, 512, 384)],
                24,
            );
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    #[test]
    fn bag_toss_and_move_match_the_macos_render() {
        use keys::Key::{Back, Confirm, Down, Right, Up};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let pockets = bag::pockets(
            &crate::items::Inventory::default(),
            &crate::items::catalog(),
            language,
        );
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        let mut bag = bag::Bag::load(&assets, &pockets);
        let mut steps: Vec<(&str, Vec<keys::Key>)> = vec![
            ("move-start", vec![Confirm, Right, Down, Confirm]),
            ("move-target", vec![Right]),
            ("toss-quantity", vec![Back, Confirm, Right, Confirm]),
            ("toss-quantity-2", vec![Up]),
            ("toss-confirm", vec![Confirm]),
            ("toss-done", vec![Confirm]),
        ];
        for (name, keys) in steps.drain(..) {
            for key in keys {
                bag.key(key, &pockets, language);
            }
            let mut ours = Canvas::new(532, 432, 0);
            shell::draw(
                &mut ours,
                &fonts,
                "방향키 이동 · Enter 선택",
                false,
                shell::Button::None,
                shell::Button::None,
                1.0,
            );
            let mut inner = Canvas::new(512, 384, 0);
            bag.draw(&mut inner, &fonts, language, &pockets, 1.0);
            shell::place_content(&mut ours, &inner, &shell::content_mask(false, 1.0), 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) = reference::differing_resampled(
                &content(&ours),
                &content(&theirs),
                &[(0, 0, 512, 384)],
                24,
            );
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    /// The panel hands the meadow the whole entry sheet (two poses side by side); only the first pose shows.
    #[test]
    fn the_meadow_draws_one_pose_of_the_lead() {
        use field_wait::{Field, Lead};
        let fonts = reference::fonts();
        let mark = 0xFF00_FF00;
        let mut sheet = crate::canvas::Image {
            width: 160,
            height: 80,
            pixels: vec![0; 160 * 80],
        };
        for y in 40..80 {
            sheet.pixels[y * 160 + 10] = 0xFF11_2233;
            for x in 100..140 {
                sheet.pixels[y * 160 + x] = mark;
            }
        }
        let field = Field {
            progress: 0.0,
            working: false,
            question: None,
            members: Vec::new(),
            lead: Lead {
                sprite: Some(&sheet),
                female: None,
                status: None,
                held: None,
            },
            cursor: 0,
            trainer_next: false,
            t: 0.0,
            hour: 12.0,
            gains: Vec::new(),
        };
        let mut canvas = Canvas::new(512, 384, 0);
        field.draw(&mut canvas, &fonts, crate::l10n::Language::Korean, 1.0);
        assert!(
            !canvas
                .pixels
                .iter()
                .any(|&p| p & 0xFF_FFFF == mark & 0xFF_FFFF),
            "the second pose was drawn"
        );
    }

    /// `cargo test --release --lib field_frame_cost -- --ignored --nocapture`: where one meadow frame goes.
    #[test]
    #[ignore]
    fn field_frame_cost() {
        use field_wait::{Field, Lead, Member};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let icon = assets.image("PokemonMenuIcons/menu-4.png");
        let sheet = assets.image("HGSSPokemonEntry/004-front-male.png");
        let sprite = sheet.as_ref().map(|s| s.crop(0, 0, 80, 80));
        let k = 1.0;
        let field = |t: f64| Field {
            progress: 0.4,
            working: true,
            question: None,
            members: vec![Member {
                name: "파이리".into(),
                level: 5,
                hp: 13,
                max_hp: 20,
                active: true,
                icon: icon.as_deref(),
            }],
            lead: Lead {
                sprite: sprite.as_ref(),
                female: Some(false),
                status: None,
                held: None,
            },
            cursor: 0,
            trainer_next: false,
            t,
            hour: 12.0,
            gains: Vec::new(),
        };
        let (w, h) = shell::size(false);
        let n = 60;
        let time = |label: &str, f: &mut dyn FnMut(usize)| {
            let start = std::time::Instant::now();
            for i in 0..n {
                f(i);
            }
            println!(
                "{label}: {:.2} ms",
                start.elapsed().as_secs_f64() * 1000.0 / n as f64
            );
        };
        time("field", &mut |i| {
            let mut c = Canvas::new(512, 384, 0);
            field(i as f64 / 15.0).draw(&mut c, &fonts, language, k);
        });
        time("shell", &mut |_| {
            let mut c = Canvas::new((w * k) as u32, (h * k) as u32, 0);
            shell::draw(
                &mut c,
                &fonts,
                "방향키 이동 · Enter 선택",
                false,
                shell::Button::None,
                shell::Button::None,
                k,
            );
        });
        time("mask", &mut |_| {
            shell::content_mask(false, k);
        });
        let mask = shell::content_mask(false, k);
        let content = Canvas::new(512, 384, 0);
        time("place", &mut |_| {
            let mut c = Canvas::new((w * k) as u32, (h * k) as u32, 0);
            shell::place_content(&mut c, &content, &mask, k);
        });
    }

    #[test]
    fn the_waiting_field_matches_the_macos_render() {
        use field_wait::{Field, Lead, Member, Question};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let icon = assets.image("PokemonMenuIcons/menu-4.png");
        let sheet = assets.image("HGSSPokemonEntry/004-front-male.png");
        let sprite = sheet.as_ref().map(|s| s.crop(0, 0, 80, 80));
        let field =
            |progress: f64, working: bool, cursor: usize, hour: f64, question: Option<Question>| {
                Field {
                    progress,
                    working,
                    question,
                    members: vec![Member {
                        name: "파이리".into(),
                        level: 5,
                        hp: 13,
                        max_hp: 20,
                        active: true,
                        icon: icon.as_deref(),
                    }],
                    lead: Lead {
                        sprite: sprite.as_ref(),
                        female: Some(false),
                        status: None,
                        held: None,
                    },
                    cursor,
                    trainer_next: false,
                    t: 0.0,
                    hour,
                    gains: Vec::new(),
                }
            };
        let cases = [
            ("field-noon", field(0.4, false, 0, 12.0, None)),
            ("field-night", field(0.8, true, 1, 22.0, None)),
            ("field-dusk", field(0.0, false, 0, 18.0, None)),
            (
                "field-question",
                field(
                    1.0,
                    false,
                    0,
                    12.0,
                    Some(Question {
                        cursor: 0,
                        can_battle: true,
                        trainer: None,
                    }),
                ),
            ),
        ];
        for (name, field) in cases {
            let mut ours = Canvas::new(512, 384, 0);
            field.draw(&mut ours, &fonts, language, 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            // The question card's ♂ comes from a Core Text fallback font on macOS (Galmuri11 Bold has none); the ★
            // after it moves with its advance.
            if name == "field-question" {
                for y in 210..232 {
                    for x in 106..172 {
                        ours.pixels[y * 512 + x] = theirs.pixels[y * 512 + x];
                    }
                }
            }
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    /// Writes battle-start frames to `POKEAILDAY_MACOS_REFERENCE` for a look; nothing without it.
    #[test]
    fn render_entrance_previews() {
        use battle::{Fighter, Intro, Numbers, Scene};
        if std::env::var_os("POKEAILDAY_MACOS_REFERENCE").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let Some(manifest) =
            std::fs::read(root.join("HGSSGymLeaderArtwork/gym-leader-artwork-manifest.json"))
                .ok()
                .and_then(|b| entrance::Manifest::parse(&b))
        else {
            return;
        };
        let mut names: Vec<String> = vec![
            "HGSSBattlefieldArtwork/battlefield-general-0-intro.png".into(),
            "HGSSBattlefieldArtwork/platform-grass-player-0.png".into(),
            "HGSSBattlefieldArtwork/platform-grass-opponent-0.png".into(),
        ];
        names.extend((0..8).map(|c| format!("HGSSTrainerBackArtwork/trainer-back-male-{c}.png")));
        names.extend((0..10).map(|c| format!("CaptureBalls/capture-pokeBall-{c:02}.png")));
        let (cells, intro) = manifest.leader("boulder").expect("boulder");
        names.extend(
            cells
                .iter()
                .chain(&manifest.party_gauge.cells)
                .map(|c| format!("HGSSGymLeaderArtwork/{}.png", c.image)),
        );
        let images: std::collections::HashMap<String, Image> = names
            .iter()
            .filter_map(|n| Some((n.clone(), Image::load(&root.join(n))?)))
            .collect();
        let pose = |file: &str| assets.image(file).map(|s| s.crop(0, 0, 80, 80));
        let (back, front) = (
            pose("HGSSPokemonEntry/004-back-male.png"),
            pose("HGSSPokemonEntry/016-front-male.png"),
        );
        let backdrop = assets.image("HGSSBattlefieldArtwork/battlefield-general-0.png");
        let digits: Vec<_> = (0..10)
            .map(|d| assets.image(&format!("PartyUI/party-number-{d}.png")))
            .collect();
        let fighter = |name: &str, picture| Fighter {
            name: name.into(),
            level: 5,
            hp: 20,
            dx: 0.0,
            max_hp: 20,
            female: Some(false),
            status: None,
            picture,
            metrics: None,
            entry: Default::default(),
            task: Default::default(),
            doll: false,
        };
        let wild = entrance::Timeline::new(false, true, false, None);
        let gym = entrance::Timeline::new(
            false,
            true,
            false,
            Some(entrance::Gym {
                intro: intro.to_vec(),
                opponent_balls: entrance::balls([entrance::Ball::Healthy; 2]),
                player_balls: entrance::balls([entrance::Ball::Healthy]),
            }),
        );
        for (label, t, leader, ticks) in [
            ("wild", &wild, &[][..], &[10i64, 70, 100, 180, 210, 240][..]),
            ("gym", &gym, cells, &[10, 90, 150, 200, 240, 300][..]),
        ] {
            for &tick in ticks {
                let frame = t.frame(tick);
                let art = |n: &str| images.get(n);
                let mut opponent = fighter("구구", front.as_ref());
                opponent.dx = frame.opponent_dx;
                let scene = Scene {
                    intro: Some(Intro {
                        frame: &frame,
                        art: &art,
                        female: false,
                        leader,
                        gauge: &manifest.party_gauge.cells,
                        ball: "pokeBall",
                        sparkle: None,
                    }),
                    player: fighter("파이리", back.as_ref()),
                    opponent,
                    message: format!("{:?}", frame.message),
                    experience: 0.0,
                    backdrop: backdrop.as_deref(),
                    shadow: None,
                    numbers: Numbers {
                        digits: digits.iter().map(|d| d.as_deref()).collect(),
                        level: None,
                        slash: None,
                    },
                    effect: None,
                    particles: None,
                    move_background: None,
                    sprites: &[],
                    clones: &[],
                    window: None,
                    brightness: (0.0, 0),
                    picture_copy: None,
                    raster: None,
                    background: Default::default(),
                    look: Default::default(),
                    balls: &|_, _| None,
                    caught_in: ["pokeBall"; 2],
                    hides_hud: false,
                    hides_shadow: false,
                };
                let mut canvas = Canvas::new(512, 384, 0);
                scene.draw(&mut canvas, &fonts, crate::l10n::Language::Korean, 1.0);
                reference::save(&format!("entrance-{label}-{tick:03}"), &canvas);
            }
        }
    }

    /// The feedback pages over the original pictures: PNGs to look at, and what must have moved.
    #[test]
    fn feedback_pages_draw_balls_arrows_and_the_doll() {
        use crate::battle::{Transition, WeatherPhase};
        use battle::{Fighter, Numbers, Scene};
        use feedback::{Feedback, Kind};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let pose = |file: &str| assets.image(file).map(|s| s.crop(0, 0, 80, 80));
        let (Some(back), Some(front), Some(doll)) = (
            pose("HGSSPokemonEntry/004-back-male.png"),
            pose("HGSSPokemonEntry/016-front-male.png"),
            pose("HGSSPictureEffects/substitute-front.png"),
        ) else {
            return;
        };
        let keys = [(-19, true, 0), (-6, false, 0), (-32, false, 0)];
        let effects =
            crate::particle::moves::Effects::read(&root.join("HGSSMoveEffects"), &keys).unwrap();
        for key in keys {
            assert!(effects.duration(key).is_some_and(|d| d > 10), "{key:?}");
            assert!(
                !effects.hides_hud(key),
                "common animations keep the HP bars"
            );
        }
        // Pound keeps the HP bars; Mega Punch hides them, Fly's shadow goes.
        assert!(!effects.hides_hud((1, true, 0)) && effects.hides_hud((5, true, 0)));
        assert!(effects.hides_shadow((19, true, 0)) && !effects.hides_shadow((1, true, 0)));
        let load = |name: &str| crate::canvas::Image::load(&root.join(name));
        let balls: std::collections::HashMap<(String, usize), _> = ["pokeBall", "greatBall"]
            .into_iter()
            .flat_map(|b| (0..10).map(move |c| (b.to_owned(), c)))
            .filter_map(|(b, c)| {
                let image = load(&format!("CaptureBalls/capture-{b}-{c:02}.png"))?;
                Some(((b, c), image))
            })
            .collect();
        assert_eq!(balls.len(), 20);
        let arrows = [0, 1].map(|g| {
            load(&format!("HGSSNativeWindowArtwork/native-window-{g}.png")).expect("arrows")
        });
        let backdrop = assets.image("HGSSBattlefieldArtwork/battlefield-general-0.png");
        let shadow = assets.image("HGSSPictureEffects/shadow.png");
        let ball = |success, shakes| Kind::Capture {
            ball: "greatBall".into(),
            success,
            shakes,
            deflected: false,
        };
        let render = |label: &str, kind: Kind, tick: i64, doll_stands: bool| {
            let page = Feedback {
                animation: matches!(kind, Kind::Weather(_)).then_some((19, true)),
                frames: effects.duration((-19, true, 0)),
                kind,
            };
            let look = page.look(tick, false, 0);
            let particles = look.animation.and_then(|frame| {
                Some(crate::canvas::Image {
                    width: 256,
                    height: 192,
                    pixels: effects.plane((-19, true, 0), frame)?,
                })
            });
            let stat = look.stat.and_then(|(player, up, frame)| {
                let center = if player {
                    (128.0, 224.0)
                } else {
                    (384.0, 120.0)
                };
                let art = &arrows[usize::from(!up)];
                crate::particle::moves::stat_window(player, up, frame, center, art)
            });
            let (window, clones) = stat.map_or((None, Vec::new()), |(w, c)| (Some(w), vec![c]));
            let fighter = |name: &str, picture, doll| Fighter {
                name: name.into(),
                level: 5,
                hp: 20,
                dx: 0.0,
                max_hp: 20,
                female: Some(false),
                status: None,
                picture: Some(picture),
                metrics: None,
                entry: Default::default(),
                task: Default::default(),
                doll,
            };
            let mut canvas = Canvas::new(512, 384, 0);
            Scene {
                look,
                balls: &|item, cell| balls.get(&(item.to_owned(), cell)),
                caught_in: ["greatBall", "pokeBall"],
                hides_hud: false,
                hides_shadow: false,
                intro: None,
                player: fighter("파이리", &back, false),
                opponent: fighter(
                    "구구",
                    if doll_stands { &doll } else { &front },
                    doll_stands,
                ),
                message: label.into(),
                experience: 0.0,
                backdrop: backdrop.as_deref(),
                shadow: shadow.as_deref(),
                numbers: Numbers {
                    digits: vec![None; 10],
                    level: None,
                    slash: None,
                },
                effect: None,
                particles: particles.as_ref(),
                move_background: None,
                sprites: &[],
                clones: &clones,
                window: window.as_ref(),
                brightness: (0.0, 0),
                picture_copy: None,
                raster: None,
                background: Default::default(),
            }
            .draw(&mut canvas, &fonts, crate::l10n::Language::Korean, 1.0);
            reference::save(&format!("feedback-{label}-{tick:03}"), &canvas);
            canvas
        };
        let rest = render("rest", Kind::Exit, 0, false);
        for (label, kind, ticks) in [
            (
                "recall",
                Kind::Switch(Transition::Recall(true)),
                &[14i64, 24, 42][..],
            ),
            (
                "sendout",
                Kind::Switch(Transition::SendOut(false)),
                &[12, 38, 52, 80][..],
            ),
            ("catch", ball(true, 4), &[12, 40, 60, 100, 123, 246][..]),
            ("escape", ball(false, 1), &[175][..]),
            ("faint", Kind::Faint(false), &[15, 40][..]),
            ("rises", Kind::Stat(true, true), &[18][..]),
            ("falls", Kind::Stat(false, false), &[18][..]),
            ("rain", Kind::Weather(WeatherPhase::Continues), &[45][..]),
        ] {
            for &tick in ticks {
                let shown = render(label, kind.clone(), tick, false);
                assert!(shown.pixels != rest.pixels, "{label} {tick}");
            }
        }
        render("doll", Kind::Exit, 0, true);
    }

    #[test]
    fn the_wild_battle_matches_the_macos_render() {
        use battle::{Commands, Fighter, Mode, MoveButton, Numbers, Picture, Scene};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let Ok(json) =
            std::fs::read(root.join("HGSSPokemonPictureMetadata/HGSSPokemonPictureMetadata.json"))
        else {
            return;
        };
        #[derive(serde::Deserialize)]
        struct Catalog {
            records: std::collections::HashMap<String, Picture>,
        }
        let catalog: Catalog = serde_json::from_slice(&json).expect("picture metadata");
        let pose = |file: &str| assets.image(file).map(|s| s.crop(0, 0, 80, 80));
        let (back, front) = (
            pose("HGSSPokemonEntry/004-back-male.png"),
            pose("HGSSPokemonEntry/016-front-male.png"),
        );
        let (backdrop, shadow) = (
            assets.image("HGSSBattlefieldArtwork/battlefield-general-0.png"),
            assets.image("HGSSPictureEffects/shadow.png"),
        );
        let digits: Vec<_> = (0..10)
            .map(|d| assets.image(&format!("PartyUI/party-number-{d}.png")))
            .collect();
        let (level, slash) = (
            assets.image("PartyUI/party-number-level.png"),
            assets.image("PartyUI/party-number-slash.png"),
        );
        let scene = |hp: u32, status: Option<&str>, message: &str| Scene {
            look: Default::default(),
            balls: &|_, _| None,
            caught_in: ["pokeBall"; 2],
            hides_hud: false,
            hides_shadow: false,
            intro: None,
            player: Fighter {
                name: "파이리".into(),
                level: 5,
                hp: 13,
                dx: 0.0,
                max_hp: 20,
                female: Some(false),
                status: None,
                picture: back.as_ref(),
                metrics: catalog.records.get("4").copied(),
                entry: Default::default(),
                task: Default::default(),
                doll: false,
            },
            opponent: Fighter {
                name: "구구".into(),
                level: 3,
                hp,
                dx: 0.0,
                max_hp: 26,
                female: Some(false),
                status: status.map(str::to_owned),
                picture: front.as_ref(),
                metrics: catalog.records.get("16").copied(),
                entry: Default::default(),
                task: Default::default(),
                doll: false,
            },
            message: message.into(),
            experience: 0.0,
            backdrop: backdrop.as_deref(),
            shadow: shadow.as_deref(),
            numbers: Numbers {
                digits: digits.iter().map(|d| d.as_deref()).collect(),
                level: level.as_deref(),
                slash: slash.as_deref(),
            },
            effect: None,
            particles: None,
            move_background: None,
            sprites: &[],
            clones: &[],
            window: None,
            brightness: (0.0, 0),
            picture_copy: None,
            raster: None,
            background: Default::default(),
        };
        let moves = [
            MoveButton {
                name: "할퀴기".into(),
                type_id: "normal".into(),
                type_name: "노말".into(),
                pp: 35,
                max_pp: 35,
            },
            MoveButton {
                name: "울음소리".into(),
                type_id: "normal".into(),
                type_name: "노말".into(),
                pp: 40,
                max_pp: 40,
            },
        ];
        let command_backdrop = assets.image("HGSSBattlePartyArtwork/command-backdrop.png");
        let commands = |mode: Mode, selected: usize| Commands {
            mode,
            selected,
            party_count: 1,
            moves: &moves,
            can_run: true,
            gym: false,
            backdrop: command_backdrop.as_deref(),
        };
        let mut cases: Vec<(&str, Canvas)> = Vec::new();
        for (name, s) in [
            ("battle-idle", scene(26, None, "")),
            (
                "battle-hurt",
                scene(5, Some("poison"), "야생 구구는 독에 의한 데미지를 입었다!"),
            ),
        ] {
            let mut c = Canvas::new(512, 384, 0);
            s.draw(&mut c, &fonts, language, 1.0);
            cases.push((name, c));
        }
        for (name, mode, selected) in [
            ("battle-command", Mode::Main, 0),
            ("battle-command-run", Mode::Main, 2),
            ("battle-moves", Mode::Moves, 0),
            ("battle-waiting", Mode::Waiting, 0),
        ] {
            let mut c = Canvas::new(512, 384, 0);
            commands(mode, selected).draw(&mut c, &fonts, language, 1.0);
            cases.push((name, c));
        }
        let mut failures = Vec::new();
        for (name, ours) in cases {
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn the_battle_party_matches_the_macos_render() {
        use battle_party::{Picker, Select, SelectArt};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let member = |name: &str, dex: u32, level: u32, hp: u32, max_hp: u32| party::Member {
            name: name.into(),
            dex,
            form: None,
            level,
            hp,
            max_hp,
            gender: crate::pokemon::Gender::Male,
            holds_item: false,
            has_pending_moves: false,
            badge: None,
        };
        let mut party = party::Party::load(
            &assets,
            vec![
                member("파이리", 4, 5, 13, 20),
                member("구구", 16, 3, 26, 26),
            ],
        );
        // The capture caught `HGSSPartyBounce` and the cursor pulse in one phase; both animate on screen.
        party.bounce_up = false;
        let images: Vec<_> = battle_party::files()
            .iter()
            .map(|f| assets.image(f))
            .collect();
        let art = SelectArt {
            background: images[0].as_deref(),
            cursor: [
                images[1].as_deref(),
                images[2].as_deref(),
                images[3].as_deref(),
                images[4].as_deref(),
            ],
        };
        let icon = assets.image("PokemonMenuIcons/menu-16.png");
        let mut cases: Vec<(&str, Canvas)> = Vec::new();
        for (name, selected, forced) in [
            ("battle-party", 1, false),
            ("battle-party-cancel", 2, false),
            ("battle-party-forced", 0, true),
        ] {
            let mut c = Canvas::new(512, 384, 0);
            Picker {
                selected,
                forced,
                gym: false,
            }
            .draw(&mut c, &party, &fonts, language, 1.0);
            cases.push((name, c));
        }
        for (name, message) in [
            ("battle-select", None),
            (
                "battle-select-refused",
                battle_party::refusal("구구", 0, false, language),
            ),
        ] {
            let mut c = Canvas::new(512, 384, 0);
            let select = Select {
                message,
                step: 1.0,
                ..Select::new()
            };
            select.draw(
                &mut c,
                &fonts,
                language,
                "구구",
                Some(false),
                icon.as_deref(),
                &art,
                1.0,
            );
            cases.push((name, c));
        }
        let mut failures = Vec::new();
        for (name, ours) in cases {
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn the_level_up_window_matches_the_macos_render() {
        let fonts = reference::fonts();
        let language = crate::l10n::Language::Korean;
        let mut failures = Vec::new();
        for (name, values, totals) in [
            ("levelup-gains", [2, 1, 1, 1, 1, 1], false),
            ("levelup-totals", [22, 11, 10, 13, 11, 13], true),
        ] {
            let mut ours = Canvas::new(512, 384, 0xFFFF_FFFF);
            battle::level_up_window(&mut ours, &fonts, language, &values, totals, 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn the_defeat_scene_matches_the_macos_render() {
        let fonts = reference::fonts();
        let mut failures = Vec::new();
        for (name, message) in [
            (
                "defeat-rescue",
                "상처 입고 쓰러진\n포켓몬을 보호하며\n포켓몬센터로\n서둘러 돌아왔다…",
            ),
            ("defeat-recovered", "포켓몬의 체력이\n모두 회복되었다!"),
        ] {
            let mut ours = Canvas::new(512, 768, 0);
            battle::defeat_scene(&mut ours, &fonts, message, 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 768)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn move_learning_matches_the_macos_render() {
        use learn::{Flow, Learn, Phase, Row};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let catalog = crate::pokemon::Catalog::load();
        let infos = crate::pokemon::move_infos();
        let row = |id: u16| {
            let pp = catalog.move_by_id(id).map_or(0, |m| m.pp);
            Row::new(&catalog, &infos, id, pp, pp, language).expect("a catalog move")
        };
        let moves = [10, 45, 52, 108].map(row).to_vec();
        let mut failures = Vec::new();
        for (name, phase, selected, yes) in [
            ("learn-invitation", Phase::Invitation, 0, false),
            ("learn-capacity", Phase::Capacity, 0, false),
            ("learn-offer", Phase::Offer, 0, true),
            ("learn-replace", Phase::Replacement, 1, false),
            ("learn-replace-new", Phase::Replacement, 4, false),
            ("learn-forget", Phase::ConfirmForget(1), 0, false),
            ("learn-giveup", Phase::ConfirmGiveUp, 0, false),
        ] {
            let pictures = Learn::pictures(&assets);
            let mut panel = Learn::new(pictures, "파이리".into(), moves.clone(), row(44), false);
            panel.flow = Flow {
                in_battle: false,
                phase,
                selected,
                yes,
            };
            let mut ours = Canvas::new(512, 384, 0);
            panel.draw(&mut ours, &fonts, language, 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            // ImageRenderer cannot draw the key handler (a placeholder behind the dialogue) or the details'
            // ScrollView: those pixels are taken from the reference.
            for (i, p) in ours.pixels.iter_mut().enumerate() {
                let (x, y) = (i % 512, i / 512);
                let details = phase == Phase::Replacement
                    && (280..496).contains(&x)
                    && (168..312).contains(&y);
                if *p >> 24 == 0 || details {
                    *p = theirs.pixels[i];
                }
            }
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn move_learning_in_battle_matches_the_macos_render() {
        use learn::{Flow, Info, Learn, Phase, Row};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let catalog = crate::pokemon::Catalog::load();
        let infos = crate::pokemon::move_infos();
        let row = |id: u16| {
            let pp = catalog.move_by_id(id).map_or(0, |m| m.pp);
            Row::new(&catalog, &infos, id, pp, pp, language).expect("a catalog move")
        };
        let moves = [10, 45, 52, 108].map(row).to_vec();
        let mut panel = Learn::new(
            Learn::pictures(&assets),
            "파이리".into(),
            moves,
            row(44),
            true,
        );
        panel.flow = Flow {
            in_battle: true,
            phase: Phase::Replacement,
            selected: 2,
            yes: false,
        };
        let info = Info {
            name: "파이리".into(),
            level: 5,
            hp: 20,
            max_hp: 20,
            stats: [10, 9, 12, 10, 12],
            ability: "맹화".into(),
            held: "지닌 도구 없음".into(),
        };
        let sprite = assets.image("HGSSPokemonEntry/004-front-male.png");
        let mut ours = Canvas::new(512, 768, 0);
        panel.draw_info(&mut ours, &fonts, language, &info, sprite.as_deref(), 1.0);
        let mut lower = Canvas::new(512, 384, 0);
        panel.draw(&mut lower, &fonts, language, 1.0);
        ours.pixels[512 * 384..].copy_from_slice(&lower.pixels);
        reference::save("learn-battle", &ours);
        let Some(theirs) = reference::load("learn-battle") else {
            return;
        };
        for (i, p) in ours.pixels.iter_mut().enumerate() {
            let (x, y) = (i % 512, i / 512);
            if (280..496).contains(&x) && (384 + 168..384 + 312).contains(&y) {
                *p = theirs.pixels[i];
            }
        }
        let (count, bounds) =
            reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 768)], 24);
        assert!(count <= 64, "{count} pixels differ in {bounds:?}");
    }

    #[test]
    fn the_evolution_scene_matches_the_macos_render() {
        use super::evolution::{self, Frame, Message, Messages};
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let front = |dex: u32| {
            assets
                .image(&format!("HGSSPokemonEntry/{dex:03}-front-male.png"))
                .map(|i| crop(&i, 80))
        };
        let (source, target) = (front(4), front(5));
        let messages = Messages {
            evolving: "오잉..? 파이리의 상태가...!".into(),
            congratulations: "축하합니다! 리자드로 진화했습니다!".into(),
            stopped: "어라…? 파이리의 변화가 멈췄다!".into(),
        };
        let frames = [
            (
                "evolution-intro",
                Frame {
                    message: Some(Message::Evolving),
                    message_elapsed: 6,
                    ..Frame::default()
                },
                false,
            ),
            (
                "evolution-wait",
                Frame {
                    message: Some(Message::Evolving),
                    message_elapsed: 99,
                    ..Frame::default()
                },
                true,
            ),
            (
                "evolution-restore",
                Frame {
                    source_scale: 0,
                    target_scale: 0x100,
                    sprite_white: 8,
                    background_white: 6,
                    message: Some(Message::Congratulations),
                    message_elapsed: 4,
                    ..Frame::default()
                },
                false,
            ),
            (
                "evolution-stopped",
                Frame {
                    black: 6,
                    message: Some(Message::Stopped),
                    message_elapsed: 99,
                    ..Frame::default()
                },
                false,
            ),
        ];
        let mut failures = Vec::new();
        for (name, frame, prompt) in frames {
            let mut ours = Canvas::new(512, 384, 0);
            evolution::draw(
                &mut ours,
                &fonts,
                &assets,
                &frame,
                &messages,
                (source.as_ref(), Default::default()),
                (target.as_ref(), Default::default()),
                0x52525A,
                None,
                false,
                prompt,
                1.0,
            );
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn the_nickname_question_matches_the_macos_render() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let backdrop = assets.image("HGSSBattlefieldArtwork/battlefield-general-0-intro.png");
        let commands = assets.image("HGSSBattlePartyArtwork/command-backdrop.png");
        let mut failures = Vec::new();
        for cursor in [0, 1] {
            let name = format!("nickname-{cursor}");
            let mut ours = Canvas::new(512, 768, 0);
            battle::nickname_question(
                &mut ours,
                &fonts,
                crate::l10n::Language::Korean,
                "꼬렛",
                backdrop.as_deref(),
                None,
                commands.as_deref(),
                cursor,
                1.0,
            );
            reference::save(&name, &ours);
            let Some(theirs) = reference::load(&name) else {
                return;
            };
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 768)], 24);
            if count > 64 {
                failures.push(format!("{name}: {count} pixels differ in {bounds:?}"));
            }
        }
        assert!(failures.is_empty(), "{failures:#?}");
    }

    #[test]
    fn the_nickname_naming_matches_the_macos_render() {
        if reference::load("nickname-naming").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let artwork = naming::Artwork::load(&assets);
        let screen = naming::Naming::new(
            "꼬렛의 이름은?".into(),
            "",
            naming::Gender::Female,
            10,
            None,
            true,
            false,
            0.0,
        );
        let mut ours = Canvas::new(512, 768, 0xFF00_0000);
        screen.draw_top(&mut ours, &fonts, &assets, &artwork, 0.0, 1.0);
        let mut lower = Canvas::new(512, 384, 0xFF00_0000);
        screen.draw(&mut lower, &fonts, &assets, &artwork, None, 0.0, 1.0);
        ours.pixels[512 * 384..].copy_from_slice(&lower.pixels);
        reference::save("nickname-naming", &ours);
        let theirs = reference::load("nickname-naming").expect("checked above");
        let (count, bounds) =
            reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 768)], 24);
        assert!(count <= 64, "{count} pixels differ in {bounds:?}");
    }

    #[test]
    fn the_move_relearner_matches_the_macos_render() {
        if reference::load("relearner-party").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let catalog = crate::pokemon::Catalog::load();
        let infos = crate::pokemon::move_infos();
        let row = |id: u16| {
            let pp = catalog.move_by_id(id).unwrap().pp;
            learn::Row::new(&catalog, &infos, id, pp, pp, language).unwrap()
        };
        // `WindowsReferenceExport.w5relearner`: Charmander Lv. 30, 63/63 HP, no menu icon.
        let member = relearner::Member {
            name: "파이리".into(),
            level: 30,
            known: [10, 45, 52, 108].map(row).to_vec(),
            relearnable: [82, 184, 424, 163].map(row).to_vec(),
        };
        let card = party::Member {
            name: "파이리".into(),
            dex: 0,
            form: None,
            level: 30,
            hp: 63,
            max_hp: 63,
            gender: crate::pokemon::Gender::Male,
            holds_item: false,
            has_pending_moves: false,
            badge: None,
        };
        let mut screen = relearner::Relearner::new(vec![member]);
        for name in ["relearner-party", "relearner-moves"] {
            if name == "relearner-moves" {
                screen.key(keys::Key::Confirm, language);
            }
            let mut ours = Canvas::new(512, 768, 0xFF00_0000);
            screen.draw_top(&mut ours, &fonts, &assets, language, 1.0);
            let mut lower = Canvas::new(512, 384, 0xFF00_0000);
            if screen.on_party() {
                let mut party = party::Party::load(&assets, vec![card.clone()]);
                screen.overlay(&mut party, language);
                party.draw(&mut lower, &fonts, language, 1.0);
            } else {
                screen.draw_moves(&mut lower, &fonts, &assets, language, 1.0);
            }
            ours.pixels[512 * 384..].copy_from_slice(&lower.pixels);
            reference::save(name, &ours);
            let mut theirs = reference::load(name).expect("exported together");
            if screen.on_party() {
                // The macOS render fills the strip round the prompt bar (y 712 on) with an opaque yellow that its
                // live panel does not show; the bar itself was compared side by side (2026-12-13).
                let cut = 512 * 712;
                theirs.pixels[cut..].copy_from_slice(&ours.pixels[cut..]);
            }
            let (count, bounds) =
                reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 768)], 24);
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    #[test]
    fn the_machine_party_matches_the_macos_render() {
        let Some(mut theirs) = reference::load("machine-party") else {
            return;
        };
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        // `WindowsReferenceExport.w3machine`: TM35 Flamethrower, Charmander Lv. 30 and Bulbasaur Lv. 12, no icons.
        let card = |name: &str, level: u32| party::Member {
            name: name.into(),
            dex: 0,
            form: None,
            level,
            hp: 1,
            max_hp: 1,
            gender: crate::pokemon::Gender::Male,
            holds_item: false,
            has_pending_moves: false,
            badge: None,
        };
        let member = |name: &str, status| machine::Member {
            name: name.into(),
            moves: 3,
            status,
        };
        let screen = machine::Machine::new(
            "tm35".into(),
            "화염방사".into(),
            vec![
                member("파이리", crate::adventure::MachineStatus::Compatible),
                member("이상해씨", crate::adventure::MachineStatus::Incompatible),
            ],
        );
        let mut party = party::Party::load(&assets, vec![card("파이리", 30), card("이상해씨", 12)]);
        screen.overlay(&mut party, language);
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        party.draw(&mut ours, &fonts, language, 1.0);
        reference::save("machine-party", &ours);
        // As for the relearner: the render's opaque yellow strip round the prompt bar (y 328 on) is not compared.
        let cut = 512 * 328;
        theirs.pixels[cut..].copy_from_slice(&ours.pixels[cut..]);
        let (count, bounds) =
            reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
        assert!(count <= 64, "{count} pixels differ in {bounds:?}");
    }

    #[test]
    fn the_stone_party_matches_the_macos_render() {
        let Some(mut theirs) = reference::load("stone-party") else {
            return;
        };
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        // `WindowsReferenceExport.w3stone`: a Moon Stone, Charmander Lv. 30 and Clefairy Lv. 20, no icons.
        let card = |name: &str, level: u32| party::Member {
            name: name.into(),
            dex: 0,
            form: None,
            level,
            hp: 1,
            max_hp: 1,
            gender: crate::pokemon::Gender::Male,
            holds_item: false,
            has_pending_moves: false,
            badge: None,
        };
        let screen = machine::Stone::new("moonStone".into(), vec![false, true]);
        let mut party = party::Party::load(&assets, vec![card("파이리", 30), card("삐삐", 20)]);
        screen.overlay(&mut party, language);
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        party.draw(&mut ours, &fonts, language, 1.0);
        reference::save("stone-party", &ours);
        // As for the TM party: the render's yellow strip round the prompt bar (y 328 on) is not compared.
        let cut = 512 * 328;
        theirs.pixels[cut..].copy_from_slice(&ours.pixels[cut..]);
        let (count, bounds) =
            reference::differing_resampled(&ours, &theirs, &[(0, 0, 512, 384)], 24);
        assert!(count <= 64, "{count} pixels differ in {bounds:?}");
    }

    /// The case for `t` on a Saturday at `hour`, with Korean species names.
    fn reference_badges(t: crate::battle::Trainer, hour: u32) -> badges::Model {
        let data = crate::battle::Data::load();
        let cx = crate::battle::Cx {
            d: &data,
            lang: crate::l10n::Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let name = |s: &str| {
            data.catalog
                .species(s)
                .map_or_else(|| s.to_owned(), |x| x.korean.clone())
        };
        let clock = badges::Clock {
            now: 1_766_174_400,
            weekday: 7,
            hour,
            second_of_day: hour * 3_600,
            date: (2026, 12, 19),
        };
        badges::Model::of(&t, &cx, &name, clock)
    }

    #[test]
    fn badge_case_matches_the_macos_render() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        // `WindowsReferenceExport.w6badges`: no badges, Charmander Lv. 5 leads, so Brock's ace is in coral.
        let mut case = badges::Badges::load(&assets);
        case.model = reference_badges(crate::battle::Trainer::new(Vec::new()), 20);
        case.model.lead_level = 5;
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        for (name, focus) in [
            ("badges", badges::Focus::Badges),
            ("badges-challenge", badges::Focus::Challenge),
            ("badges-back", badges::Focus::Back),
        ] {
            case.focus = focus;
            let mut ours = Canvas::new(532, 432, 0);
            shell::draw(
                &mut ours,
                &fonts,
                "방향키 이동 · Enter 선택",
                false,
                shell::Button::None,
                shell::Button::None,
                1.0,
            );
            let mut inner = Canvas::new(512, 384, 0);
            case.draw(&mut inner, &fonts, language, "배지를 모아 보세요.", 1.0);
            shell::place_content(&mut ours, &inner, &shell::content_mask(false, 1.0), 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let text = [(0, 0, 512, 384)];
            let (count, bounds) =
                reference::differing_resampled(&content(&ours), &content(&theirs), &text, 24);
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    /// Spec 2026-11-24-gym-leader-rematch: the beaten leader's rematch card, closed and in its slot.
    /// `BADGES_PNG=<folder>` writes both for review.
    #[test]
    fn the_rematch_card_shows_the_schedule_or_the_button() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let mut case = badges::Badges::load(&assets);
        let mut beaten = crate::battle::Trainer::new(Vec::new());
        beaten.badges = 8;
        case.selection = Some(0);
        // Brock's slot is Saturday 18–24.
        for (name, hour) in [("rematch-closed", 13), ("rematch-open", 20)] {
            case.model = reference_badges(beaten.clone(), hour);
            case.model.lead_level = 70;
            let mut canvas = Canvas::new(512, 384, 0xFFFF_FFFF);
            case.draw(&mut canvas, &fonts, language, "", 1.0);
            let Some(folder) = std::env::var_os("BADGES_PNG") else {
                continue;
            };
            let file =
                std::fs::File::create(std::path::Path::new(&folder).join(format!("{name}.png")))
                    .unwrap();
            let mut encoder = png::Encoder::new(file, 512, 384);
            encoder.set_color(png::ColorType::Rgb);
            let bytes: Vec<u8> = canvas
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

    #[test]
    fn trainer_card_matches_the_macos_render() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let language = crate::l10n::Language::Korean;
        let data = trainer_card::CardData {
            id_text: trainer_card::id_text("12345678-9ABC-4DEF-8123-456789ABCDEF"),
            name: "골드".into(),
            male: true,
            money: 5_000,
            dex_count: 1,
            badges: 0,
            johto: None,
            started: Some((2026, 12, 3)),
            link: (0, 0),
        };
        let mut card = trainer_card::TrainerCard::load(&assets);
        let content = |c: &Canvas| Canvas {
            width: 512,
            height: 384,
            pixels: (36..420)
                .flat_map(|y| (8..520).map(move |x| (x, y)))
                .map(|(x, y)| c.pixels[y * c.width as usize + x])
                .collect(),
        };
        let cases: [(&str, bool, bool, usize); 4] = [
            ("card-front", false, false, 0),
            ("card-back", true, false, 0),
            ("card-cursor", true, false, 1),
            ("card-badges", true, true, 1),
        ];
        for (name, back, badges, cursor) in cases {
            (card.shows_back, card.shows_badges, card.cursor) = (back, badges, cursor);
            let mut ours = Canvas::new(532, 432, 0);
            shell::draw(
                &mut ours,
                &fonts,
                "방향키 이동 · Enter 선택",
                false,
                shell::Button::None,
                shell::Button::None,
                1.0,
            );
            let mut inner = Canvas::new(512, 384, 0);
            card.draw(&mut inner, &fonts, language, &data, 1.0, 1.0);
            shell::place_content(&mut ours, &inner, &shell::content_mask(false, 1.0), 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                return;
            };
            let text = [(0, 0, 512, 384)];
            let (count, bounds) =
                reference::differing_resampled(&content(&ours), &content(&theirs), &text, 24);
            assert!(count <= 64, "{name}: {count} pixels differ in {bounds:?}");
        }
    }

    /// `HGSSTrainerCardScreen.badgeSlot`: an earned badge sits 48 × 48 on the lower right of its leader's cell.
    #[test]
    fn the_badge_case_shows_the_earned_badges_in_their_cells() {
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let mut card = trainer_card::TrainerCard::load(&assets);
        card.shows_badges = true;
        let draw = |badges: usize, johto: Option<usize>| {
            let data = trainer_card::CardData {
                id_text: String::new(),
                name: String::new(),
                male: true,
                money: 0,
                dex_count: 0,
                badges,
                johto,
                started: None,
                link: (0, 0),
            };
            let mut inner = Canvas::new(512, 384, 0);
            card.draw(
                &mut inner,
                &fonts,
                crate::l10n::Language::Korean,
                &data,
                1.0,
                1.0,
            );
            inner
        };
        let (none, three) = (draw(0, None), draw(3, None));
        // The cell's 48 × 48 corner: (144 + 96·column, top + 80·row).
        let differs = |a: &Canvas, b: &Canvas, column: usize, y: usize| {
            let (x0, y0) = (144 + 96 * column, y);
            (y0..y0 + 48)
                .any(|y| (x0..x0 + 48).any(|x| a.pixels[y * 512 + x] != b.pixels[y * 512 + x]))
        };
        assert!(differs(&none, &three, 0, 68) && differs(&none, &three, 2, 68));
        assert!(!differs(&none, &three, 3, 68) && !differs(&none, &three, 0, 148));

        // `HGSSTrainerCardScreen`'s Johto row: two Johto badges on the top strip (y 36), the Kanto row at y 212.
        let (open, two) = (draw(8, Some(0)), draw(8, Some(2)));
        assert!(differs(&open, &two, 0, 36) && differs(&open, &two, 1, 36));
        assert!(!differs(&open, &two, 2, 36));
        assert!(!differs(&open, &two, 0, 212), "the Kanto row is unchanged");
        assert!(
            differs(&draw(0, Some(0)), &open, 0, 212),
            "Kanto badges sit below"
        );
    }

    #[test]
    fn dialogue_and_choices_match_the_macos_render() {
        if reference::load("dialogue").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        field::dialogue_panel(
            &mut ours,
            &fonts,
            "너는 남자니?\n아니면 여자니?",
            288.0,
            512.0,
            1.0,
        );
        compare("dialogue", &ours, &[(20, 300, 300, 372)]);
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        let frame = assets.image("HGSSFieldWindowArtwork/field-window.png");
        field::choices(
            &mut ours,
            &fonts,
            frame.as_deref(),
            &["예", "아니요"],
            0,
            (0.0, 0.0),
            1.0,
        );
        compare("field-choices", &ours, &[(14, 14, 120, 82)]);
    }

    #[test]
    fn keyboard_help_matches_the_macos_render() {
        let Some(theirs) = reference::load("keyboard-help") else {
            return;
        };
        let fonts = reference::fonts();
        let mut ours = Canvas::new(512, 384, 0);
        keyboard_help::draw(
            &mut ours,
            &fonts,
            crate::l10n::Language::Korean,
            true,
            false,
            1.0,
        );
        // The ⌘ rows: Galmuri has no ⌘ in Bold, so macOS draws it from a system font (Windows shows Ctrl).
        let theirs_rows = [(28, 150, 140, 168), (28, 206, 140, 226)];
        let mut ours_masked = Canvas {
            width: 512,
            height: 384,
            pixels: ours.pixels.clone(),
        };
        for (i, p) in ours_masked.pixels.iter_mut().enumerate() {
            let (x, y) = (i as u32 % 512, i as u32 / 512);
            if theirs_rows
                .iter()
                .any(|&(l, t, r, b)| x >= l && x < r && y >= t && y < b)
            {
                *p = theirs.pixels[i];
            }
        }
        compare("keyboard-help", &ours_masked, &[(28, 40, 490, 330)]);
    }

    #[test]
    fn trainer_appearance_matches_the_macos_render() {
        if reference::load("trainer-appearance").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        let setup = trainer_setup::TrainerSetup::new(None);
        setup.draw(
            &mut ours,
            &fonts,
            &assets,
            crate::l10n::Language::Korean,
            1.0,
        );
        compare("trainer-appearance", &ours, &[(20, 300, 300, 372)]);
    }

    #[test]
    fn naming_matches_the_macos_render() {
        if reference::load("naming").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let artwork = naming::Artwork::load(&assets);
        let screen = naming::Naming::new(
            String::new(),
            "골드",
            naming::Gender::Male,
            7,
            Some(150),
            true,
            false,
            0.0,
        );
        let icon = assets.image("HGSSTrainerCardArtwork/intro-male.png");
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        screen.draw(
            &mut ours,
            &fonts,
            &assets,
            &artwork,
            icon.as_deref(),
            0.0,
            1.0,
        );
        // Hangul cells are Galmuri (Core Text strokes); the rest are the original pixels.
        compare("naming", &ours, &[(150, 40, 230, 80), (40, 170, 500, 384)]);
    }
    fn crop(image: &crate::canvas::Image, size: u32) -> crate::canvas::Image {
        let pixels = (0..size)
            .flat_map(|y| (0..size).map(move |x| (x, y)))
            .map(|(x, y)| {
                image
                    .pixels
                    .get((y * image.width + x) as usize)
                    .copied()
                    .unwrap_or(0)
            })
            .collect();
        crate::canvas::Image {
            width: size,
            height: size,
            pixels,
        }
    }

    #[test]
    fn briefcase_matches_the_macos_render() {
        if reference::load("briefcase-choosing").is_none() {
            return;
        }
        let (fonts, assets) = (reference::fonts(), reference::assets());
        let sprites: Vec<_> = [1, 4, 7]
            .iter()
            .map(|dex| {
                assets
                    .image(&format!("HGSSPokemonEntry/{dex:03}-front-male.png"))
                    .map(|i| crop(&i, 80))
            })
            .collect();
        let refs = [
            sprites[0].as_ref(),
            sprites[1].as_ref(),
            sprites[2].as_ref(),
        ];
        let language = crate::l10n::Language::Korean;
        let mut screen = starter::StarterScreen::new(true, 0.0);
        let mut ours = Canvas::new(512, 384, 0xFF00_0000);
        screen.draw(&mut ours, &fonts, &refs, language, 0.0, 1.0);
        let text = [(20, 300, 500, 372)];
        compare("briefcase-choosing", &ours, &text);
        screen.key(keys::Key::Right, 0.0);
        screen.key(keys::Key::Confirm, 0.0);
        let text = [(20, 270, 500, 380)];
        for (now, name) in [(0.0, "briefcase-wait"), (1.0, "briefcase-ready")] {
            let mut ours = Canvas::new(512, 384, 0xFF00_0000);
            screen.draw(&mut ours, &fonts, &refs, language, now, 1.0);
            reference::save(name, &ours);
            let Some(theirs) = reference::load(name) else {
                continue;
            };
            // `scaleEffect(1.18)` resamples the briefcase layer: its edges shade up to ~33 levels apart from
            // ours. Everything else (circle, picture, dialogue, buttons) is held to the usual 8.
            let (count, bounds) =
                reference::differing_outside_text_within(&ours, &theirs, &text, 40);
            assert_eq!(count, 0, "{name}: {count} pixels differ in {bounds:?}");
            let scene = [(0, 0, 512, 264)];
            let (count, bounds) =
                reference::differing_outside_text(&ours, &theirs, &[text[0], scene[0]]);
            assert_eq!(
                count, 0,
                "{name} below the scene: {count} pixels differ in {bounds:?}"
            );
        }
    }
    #[test]
    fn invitation_matches_the_macos_render() {
        if reference::load("invitation-0.0").is_none() {
            return;
        }
        let fonts = reference::fonts();
        for elapsed in ["0.0", "0.5", "1.0", "2.0"] {
            let name = format!("invitation-{elapsed}");
            let ours = invitation::draw(
                &fonts,
                crate::l10n::Language::Korean,
                elapsed.parse().unwrap_or(0.0),
                false,
                1.0,
            );
            reference::save(&name, &ours);
            let Some(theirs) = reference::load(&name) else {
                continue;
            };
            // SwiftUI resamples the 0.3125× briefcase and composites the stacked text shadows its own way; that is
            // not reproduced pixel for pixel. Held instead: the average channel difference over the briefcase
            // (rows above 104) and over the label, measured at 4.0 and 7.6 on 2026-12-12.
            let average = |rows: std::ops::Range<u32>| {
                let mut sum = 0u64;
                for y in rows.clone() {
                    for x in 0..ours.width {
                        let i = (y * ours.width + x) as usize;
                        sum += (0..4)
                            .map(|c| {
                                u64::from(
                                    ((ours.pixels[i] >> (8 * c)) & 255)
                                        .abs_diff((theirs.pixels[i] >> (8 * c)) & 255),
                                )
                            })
                            .sum::<u64>();
                    }
                }
                sum as f64 / 4.0 / f64::from(ours.width * (rows.end - rows.start))
            };
            let (art, label) = (average(0..104), average(104..ours.height));
            assert!(
                art <= 5.0 && label <= 9.0,
                "{name}: average difference {art:.2} / {label:.2}"
            );
        }
    }
}

#[cfg(test)]
mod text_samples {
    use super::reference;
    use super::text::{self, Face, Style};
    use crate::canvas::Canvas;

    #[test]
    fn writes_text_samples() {
        if reference::load("text-secondary18").is_none() {
            return;
        }
        let fonts = reference::fonts();
        for (name, style, line) in [
            (
                "text-secondary18",
                Style::new(Face::Secondary, 18.0, super::hgss::INK),
                "← → 선택   Enter 확인 1 / 3",
            ),
            (
                "text-medium20",
                Style::medium(20.0, super::hgss::INK),
                "너의 이름을 가르쳐 다오. Ag",
            ),
        ] {
            let mut ours = Canvas::new(400, 40, 0xFFFF_FFFF);
            text::draw(&fonts, &mut ours, style, line, (0.0, 0.0), 1.0, 1.0);
            reference::save(name, &ours);
        }
    }
}
