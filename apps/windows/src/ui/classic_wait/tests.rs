use super::*;

/// `WildBattleOffer`'s keys: left/right pick, Enter answers, Esc is 아니요; a fainted lead can only say no.
#[test]
fn the_offer_answers_like_the_field_window() {
    let mut offer = Offer::new(true);
    assert_eq!(offer.key(Key::Confirm), Some(Answer::Yes));
    offer.key(Key::Right);
    assert_eq!(offer.key(Key::Confirm), Some(Answer::No));
    offer.key(Key::Number(1));
    assert_eq!(offer.key(Key::Cancel), Some(Answer::No));
    let mut fainted = Offer::new(false);
    fainted.key(Key::Left);
    assert_eq!(fainted.key(Key::Confirm), Some(Answer::No));
}

#[test]
fn clicks_pick_an_answer() {
    let fonts = crate::ui::reference::fonts();
    let ko = Language::Korean;
    let rows = Offer::choice_rects(&fonts, ko);
    assert_eq!(rows.len(), 2);
    let centre = |r: Rect| (r.x + r.w / 2.0, r.y + r.h / 2.0);
    assert_eq!(
        Offer::new(true).click(centre(rows[0]), &fonts, ko),
        Some(Answer::Yes)
    );
    assert_eq!(
        Offer::new(true).click(centre(rows[1]), &fonts, ko),
        Some(Answer::No)
    );
    assert_eq!(Offer::new(false).click(centre(rows[0]), &fonts, ko), None);
    assert!(
        rows.iter()
            .all(|r| r.x + r.w <= 504.0 + 0.001 && r.y + r.h <= 380.0 + 0.001)
    );
}

/// With `CLASSIC_PNG` set to a folder, writes both waiting screens and the offer there to look at.
#[test]
fn renders_the_classic_waiting_screens_for_review() {
    let Some(folder) = std::env::var_os("CLASSIC_PNG") else {
        return;
    };
    let (fonts, assets) = (
        crate::ui::reference::fonts(),
        crate::ui::reference::assets(),
    );
    let ko = Language::Korean;
    let sprites = crate::ui::reference::assets().root().join("PokemonSprites");
    let chain: Vec<(f64, f64, f64)> = [4, 5, 6]
        .iter()
        .map_while(|&d| {
            let image = Image::first_frame(&sprites, d)?;
            Some((
                f64::from(image.width),
                f64::from(image.height),
                image.opaque_pixels() as f64,
            ))
        })
        .collect();
    let art = Image::first_frame(&sprites, 4).map(|s| Art::new(s, &chain));
    let backdrop = assets.image("HGSSBattlefieldArtwork/battlefield-general-0.png");
    let commands = assets.image("HGSSBattlePartyArtwork/command-backdrop.png");
    let alert = assets.image("MenuUIIcons/hgss-field-exclamation.png");
    let frame = assets.image(crate::ui::confirm::FRAME);
    let waiting = Waiting {
        progress: 0.42,
        party_count: 2,
        art: art.as_ref(),
        backdrop: backdrop.as_deref(),
        commands: commands.as_deref(),
    };
    let write = |name: &str, draw: &dyn Fn(&mut Canvas)| {
        let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
        draw(&mut canvas);
        let file = std::fs::File::create(std::path::Path::new(&folder).join(name)).unwrap();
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
    };
    write("classic-top.png", &|c| waiting.draw_top(c, &fonts, ko, 1.0));
    write("classic-bottom.png", &|c| {
        waiting.draw_bottom(c, &fonts, ko, 1.0)
    });
    write("classic-offer.png", &|c| {
        Offer::new(true).draw(
            c,
            &fonts,
            ko,
            (art.as_ref(), alert.as_deref(), frame.as_deref()),
            1.0,
        )
    });
}

/// `HGSSFieldExclamation.origin`: 15 points over the silhouette below it, centred on the right edge of the body's
/// upper columns.
#[test]
fn the_alert_sits_over_the_upper_right_of_the_body() {
    // A 20 × 20 block in the middle of a 40 × 40 picture, fitted 2.8× into the 112-point box.
    let mut sprite = Image {
        width: 40,
        height: 40,
        pixels: vec![0; 1600],
    };
    for y in 10..30 {
        for x in 10..30 {
            sprite.pixels[y * 40 + x] = 0xFF00_0000;
        }
    }
    let (x, y) = panel_origin(&sprite, 1.0);
    // The body is the middle half of the coverage, columns 14...25: column 25 starts at 56 + 5 × 2.8 = 70 and is
    // 2.8 wide, so the 24-point alert centres on its right edge. The block's top row is 39 + 56 − 10 × 2.8 = 67.
    assert!((x - (70.0 + 2.8 - 12.0)).abs() < 1e-9, "{x}");
    assert_eq!(y, (67.0 - 15.0 - 22.5_f64).floor());
    // An empty picture falls back to the box's right limit at the top.
    let empty = Image {
        width: 4,
        height: 4,
        pixels: vec![0; 16],
    };
    assert_eq!(panel_origin(&empty, 1.0), (112.0 - 10.0 - 24.0, 1.0));
}
