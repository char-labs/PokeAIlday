//! The shareable award deliberately excludes names, identifiers and activity data.
use crate::battle::johto::{JohtoBoss, JohtoGymBadge, SpecialTrainer};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::pokemon::Catalog;
use crate::save::GameSave;
use crate::ui::text::{self, Face, Fonts, Style};
use std::path::Path;

const PAPER: u32 = 0xfffff9e3;
const INK: u32 = 0xff143d40;
const GOLD: u32 = 0xffc78c33;
const RED: u32 = 0xffa6301c;

#[derive(Clone, Copy, PartialEq, Debug)]
enum ResultMark {
    Unseen,
    Met,
    Won,
}

pub struct Award {
    species: String,
    sprite: String,
    level: u32,
    registered: usize,
    johto: [bool; 8],
    kanto: [bool; 8],
    elite: usize,
    bosses: [ResultMark; 4],
    lang: Language,
}

impl Award {
    pub fn new(game: &GameSave, lang: Language) -> Option<Self> {
        let pet = game.lead_growth()?;
        let lead = game.lead()?;
        let catalog = Catalog::load();
        let species = catalog.species(&pet.species)?;
        let key = crate::battle::unown::entry_key(species.dex, lead.unown_form.as_deref());
        let shiny = if lead.shiny { "-shiny" } else { "" };
        let e = &game.encounter;
        let mut dex: std::collections::HashSet<_> = e.caught.iter().copied().collect();
        let owned = game
            .pet
            .iter()
            .chain(game.party.iter().skip(1).filter_map(|p| p.growth.as_ref()))
            .map(|p| &p.species);
        let stored = e
            .storage
            .boxes
            .iter()
            .flat_map(|b| b.slots.iter().flatten())
            .map(|p| &p.species);
        dex.extend(
            owned
                .chain(stored)
                .filter_map(|name| catalog.species(name).map(|s| s.dex)),
        );
        let won = |id: &str| e.defeated_special_trainers.iter().any(|s| s == id);
        Some(Self {
            species: if lang == Language::Korean {
                species.korean.clone()
            } else {
                species.name.to_uppercase()
            },
            sprite: format!("HGSSPokemonEntry/{key}-front-male{shiny}.png"),
            level: pet.level,
            registered: dex.len(),
            johto: JohtoGymBadge::ALL
                .map(|b| e.earned_johto_badges.iter().any(|(id, _)| id == b.raw())),
            kanto: std::array::from_fn(|i| (i as i64) < e.badges),
            elite: JohtoBoss::LEAGUE
                .iter()
                .filter(|b| **b != JohtoBoss::Lance && won(b.raw()))
                .count(),
            bosses: ["lance", "silver", "green", "red"].map(|id| {
                if won(id) {
                    ResultMark::Won
                } else if e.met_special_trainers.iter().any(|s| s == id) {
                    ResultMark::Met
                } else {
                    ResultMark::Unseen
                }
            }),
            lang,
        })
    }

    pub fn png(&self, root: &Path, font_folder: &Path) -> Option<Vec<u8>> {
        let fonts = Fonts::load(font_folder)?;
        self.render(root, &fonts)
    }

    fn render(&self, root: &Path, fonts: &Fonts) -> Option<Vec<u8>> {
        let mut c = Canvas::new(1200, 630, INK);
        frame(&mut c);
        let l = self.lang;
        let label = |c: &mut Canvas, t: &str, x: f64, y: f64, size: f64, width: f64, color: u32| {
            let face = Face::Bold;
            let mut style = Style::new(face, size, color);
            style.size *= (width / fonts.width(style, t)).min(1.);
            let left = x - fonts.width(style, t) / 2.;
            let top = y - fonts.line_height(face, style.size) / 2.;
            text::draw(fonts, c, style, t, (left, top), 2., 1.);
        };
        label(&mut c, &l.s("모험 표창장"), 300., 38., 24., 194., INK);
        let dedication = l.s("소중한 파트너와 함께 걸어온 모험을 기립니다.");
        let body = Style::new(Face::Regular, 12., INK);
        text::draw(
            fonts,
            &mut c,
            body,
            &dedication,
            (300. - fonts.width(body, &dedication) / 2., 56.),
            2.,
            1.,
        );
        let sprite = crate::sprite::load_region(&root.join(&self.sprite), 0, 0, 80, 80)?;
        c.draw_picture(&Image::from_bitmap(sprite), (110., 138.), (240., 240.), 1.);
        label(
            &mut c,
            &format!("{}  Lv.{}", self.species, self.level),
            115.,
            191.,
            14.,
            170.,
            INK,
        );
        let count = |row: &[bool; 8]| row.iter().filter(|b| **b).count();
        label(
            &mut c,
            &format!(
                "{}  {} / 16      {}  {}",
                l.s("배지"),
                count(&self.kanto) + count(&self.johto),
                l.s("포켓몬 도감"),
                self.registered
            ),
            387.,
            93.,
            14.,
            348.,
            RED,
        );
        for (y, title, row, ids) in [
            (
                133.,
                "성도 배지",
                self.johto,
                JohtoGymBadge::ALL.map(|b| b.raw()),
            ),
            (177., "관동 배지", self.kanto, crate::ui::badges::IDS),
        ] {
            label(&mut c, &l.s(title), 243., y - 8., 11., 58., INK);
            label(
                &mut c,
                &format!("{} / 8", count(&row)),
                243.,
                y + 8.,
                12.,
                60.,
                INK,
            );
            for (i, id) in ids.iter().enumerate() {
                let x = 608. + 72. * i as f64;
                if row[i] {
                    let badge = Image::load(&root.join(format!("MenuUIIcons/gym-badge-{id}.png")))?;
                    let k = 56. / badge.width.max(badge.height) as f64;
                    let (w, h) = (badge.width as f64 * k, badge.height as f64 * k);
                    c.draw_picture(&badge, (x - w / 2., y * 2. - h / 2.), (w, h), 1.);
                } else {
                    c.fill_circle(x, y * 2., 30., 0xffe9bd77);
                    c.fill_circle(x, y * 2., 28., 0xfffaeccb);
                }
            }
        }
        label(&mut c, &l.s("사천왕"), 76., 232., 12., 76., INK);
        label(
            &mut c,
            &format!("{} / 4", self.elite),
            76.,
            252.,
            16.,
            76.,
            RED,
        );
        let names = [
            JohtoBoss::Lance.name(l),
            JohtoBoss::Silver.name(l),
            SpecialTrainer::Green.name(l),
            SpecialTrainer::Red.name(l),
        ];
        for (i, id) in ["lance", "silver", "green", "red"].iter().enumerate() {
            let x = 206. + 112. * i as f64;
            let (name, status) = match self.bosses[i] {
                ResultMark::Unseen => {
                    let ball = Image::load(&root.join("CaptureBalls/capture-pokeBall-00.png"))?;
                    c.draw_picture(&ball, (2. * x - 134., 464.), (44., 44.), 0.5);
                    (l.s("미조우"), "—".into())
                }
                result => {
                    let portrait = Image::load(
                        &root.join(format!("HGSSGymLeaderArtwork/gym-front-{id}-0.png")),
                    )?;
                    c.draw_picture(&portrait, (2. * x - 168., 430.), (112., 112.), 1.);
                    (
                        names[i].clone(),
                        l.s(if result == ResultMark::Won {
                            "격파"
                        } else {
                            "도전 중"
                        }),
                    )
                }
            };
            label(&mut c, &name, x, 233., 12., 56., INK);
            let won = self.bosses[i] == ResultMark::Won;
            if won {
                let w = fonts.width(Style::new(Face::Bold, 11., PAPER), &status) + 8.;
                c.fill_rect(x * 2. - w, 489., x * 2. + w, 520., RED);
            }
            label(
                &mut c,
                &status,
                x,
                252.,
                11.,
                54.,
                if won { PAPER } else { INK },
            );
        }
        label(
            &mut c,
            "PokeAIlday   ·   pokeailday.com",
            300.,
            288.,
            11.,
            240.,
            INK,
        );
        let mut buf = Vec::new();
        let mut encoder = png::Encoder::new(&mut buf, c.width, c.height);
        encoder.set_color(png::ColorType::Rgb);
        let mut writer = encoder.write_header().ok()?;
        let rgb: Vec<_> = c
            .pixels
            .into_iter()
            .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, p as u8])
            .collect();
        writer.write_image_data(&rgb).ok()?;
        writer.finish().ok()?;
        Some(buf)
    }
}

fn frame(c: &mut Canvas) {
    for (d, color) in [
        (8., GOLD),
        (12., INK),
        (20., PAPER),
        (26., GOLD),
        (28., PAPER),
    ] {
        c.fill_rect(d, d, 1200. - d, 630. - d, color);
    }
    let diamond = |c: &mut Canvas, x: f64, y: f64, r: f64, color| {
        c.fill_polygon(&[(x - r, y), (x, y - r), (x + r, y), (x, y + r)], color)
    };
    for x in [32., 1168.] {
        for y in [32., 598.] {
            for (r, color) in [(28., INK), (20., GOLD), (14., PAPER), (8., RED)] {
                diamond(c, x, y, r, color);
            }
        }
    }
    for x in [104., 840.] {
        c.fill_rect(x, 74., x + 256., 76., GOLD);
        c.fill_rect(x + 44., 80., x + 212., 82., GOLD);
        diamond(c, x, 75., 6., GOLD);
        diamond(c, x + 256., 75., 6., GOLD);
    }
    for x in [384., 816.] {
        diamond(c, x, 76., 14., GOLD);
        diamond(c, x, 76., 8., RED);
    }
    for y in [422., 550.] {
        c.fill_rect(64., y, 1136., y + 2., GOLD);
        for x in [64., 1136.] {
            diamond(c, x, y + 1., 8., GOLD);
        }
    }
    c.fill_rect(236., 448., 238., 526., GOLD);
    c.fill_rect(416., 184., 418., 376., GOLD);
    for side in [-1., 1.] {
        for i in 0..9 {
            let angle = (i as f64 * 9. - 23.).to_radians();
            let (x, y) = (230. + side * 130. * angle.cos(), 242. + 130. * angle.sin());
            for direction in [-1., 1.] {
                let a = angle + direction * 32_f64.to_radians();
                let points = [(0., 0.), (4., 11.), (0., 23.), (-4., 11.)].map(|(u, v)| {
                    (
                        x + side * (u * a.cos() + v * a.sin()),
                        y + u * a.sin() - v * a.cos(),
                    )
                });
                c.fill_polygon(&points, GOLD);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{growth::Pet, pokemon::PartyPokemon};

    #[test]
    fn award_uses_public_progress_only() {
        let mut save = GameSave::default();
        assert!(Award::new(&save, Language::English).is_none());
        let mut pet = Pet::starter("Gengar");
        pet.level = 59;
        save.pet = Some(pet);
        let mut member =
            PartyPokemon::new(&Catalog::load(), "Gengar", 59, "test".into(), 1).unwrap();
        member.nickname = Some("PRIVATE".into());
        save.party.push(member);
        let start = Award::new(&save, Language::English).unwrap();
        assert_eq!(start.registered, 1);
        assert_eq!(start.species, "GENGAR");
        assert_eq!(start.bosses, [ResultMark::Unseen; 4]);
        save.encounter.caught = vec![94, 1, 1];
        save.encounter.badges = 1;
        save.encounter.earned_johto_badges = vec![("fog".into(), 1), ("fog".into(), 2)];
        save.encounter.defeated_special_trainers = ["will", "will", "lance", "green"]
            .map(String::from)
            .to_vec();
        save.encounter.met_special_trainers = vec!["silver".into()];
        let partial = Award::new(&save, Language::English).unwrap();
        assert_eq!(partial.registered, 2);
        assert_eq!(partial.elite, 1);
        assert_eq!(
            partial.bosses,
            [
                ResultMark::Won,
                ResultMark::Met,
                ResultMark::Won,
                ResultMark::Unseen
            ]
        );
        assert_eq!(partial.johto.iter().filter(|b| **b).count(), 1);
        assert!(partial.kanto[0] && !partial.kanto[1]);
        save.encounter.badges = 8;
        save.encounter.earned_johto_badges =
            JohtoGymBadge::ALL.map(|b| (b.raw().to_owned(), 1)).to_vec();
        save.encounter
            .defeated_special_trainers
            .extend(["koga", "bruno", "karen", "silver", "red"].map(String::from));
        save.trainer = Some(crate::save::Trainer {
            name: "First".into(),
            appearance: "male".into(),
            id: "trainer-a".into(),
        });
        let full = Award::new(&save, Language::Korean).unwrap();
        assert_eq!(full.elite, 4);
        assert_eq!(full.bosses, [ResultMark::Won; 4]);
        assert_eq!(full.johto, [true; 8]);
        assert_eq!(full.kanto, [true; 8]);
        let assets = crate::ui::reference::assets();
        let root = assets.root();
        if !root.join("HGSSPokemonEntry/094-front-male.png").exists() {
            return;
        }
        let fonts =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../macos/Projects/App/Resources/Fonts");
        for card in [start, partial] {
            let png = card.png(root, &fonts).unwrap();
            assert_eq!(&png[16..24], &[0, 0, 4, 176, 0, 0, 2, 118]);
        }
        let original = full.png(root, &fonts).unwrap();
        save.party[0].nickname = Some("Another".into());
        let trainer = save.trainer.as_mut().unwrap();
        trainer.name = "Second".into();
        trainer.id = "trainer-b".into();
        let changed = Award::new(&save, Language::Korean).unwrap();
        assert_eq!(original, changed.png(root, &fonts).unwrap());
    }
}
