use super::*;

fn state() -> State {
    State {
        notifications: true,
        windows_accepts: true,
        language: LanguageChoice::System,
        system_korean: true,
        lounge: true,
        nearby: [true; 3],
        version: "0.1.0".into(),
        update: Update::Idle,
        reset_failed: false,
    }
}

/// `LocalSettingsRow.all`'s order with the Windows rows; 받으러 가기 only with a newer build.
#[test]
fn the_controls_follow_the_screen_order() {
    let mut settings = Settings::new(state());
    assert_eq!(settings.controls().len(), 11);
    assert_eq!(settings.controls()[0], Control::Notifications);
    assert_eq!(settings.controls()[5], Control::Lounge);
    assert_eq!(settings.controls()[6..9], Nearby::ALL.map(Control::Nearby));
    assert_eq!(settings.controls()[9], Control::CheckUpdate);
    assert_eq!(settings.controls()[10], Control::Reset);
    settings.state.update = Update::Available {
        version: "0.2.0".into(),
        notes: String::new(),
        page: "https://example.invalid".into(),
    };
    assert_eq!(
        settings.controls()[10..],
        [Control::Download, Control::Reset]
    );
}

#[test]
fn arrows_wrap_enter_presses_and_esc_goes_back() {
    let fonts = crate::ui::reference::fonts();
    let ko = Language::Korean;
    let mut settings = Settings::new(state());
    settings.key(Key::Up, &fonts, ko);
    assert_eq!(settings.cursor, 10);
    assert_eq!(settings.key(Key::Confirm, &fonts, ko), Some(Action::Reset));
    settings.key(Key::Up, &fonts, ko);
    assert_eq!(settings.cursor, 9);
    assert_eq!(
        settings.key(Key::Confirm, &fonts, ko),
        Some(Action::CheckUpdate)
    );
    settings.key(Key::Down, &fonts, ko);
    settings.key(Key::Down, &fonts, ko);
    assert_eq!(settings.cursor, 0);
    settings.key(Key::Number(6), &fonts, ko);
    assert_eq!(settings.focused(), Some(Control::Lounge));
    assert_eq!(
        settings.key(Key::Confirm, &fonts, ko),
        Some(Action::Lounge(false))
    );
    assert_eq!(settings.key(Key::Cancel, &fonts, ko), Some(Action::Back));
}

/// `d07f9427`: Enter flips a switch, ← turns it off and → on without moving the cursor; elsewhere ←/→ walk.
#[test]
fn switches_flip_and_take_left_and_right() {
    let fonts = crate::ui::reference::fonts();
    let ko = Language::Korean;
    let mut settings = Settings::new(state());
    assert_eq!(
        settings.key(Key::Confirm, &fonts, ko),
        Some(Action::Notifications(false))
    );
    settings.state.notifications = false;
    assert_eq!(
        settings.key(Key::Confirm, &fonts, ko),
        Some(Action::Notifications(true))
    );
    assert_eq!(
        settings.key(Key::Left, &fonts, ko),
        Some(Action::Notifications(false))
    );
    assert_eq!(settings.cursor, 0);
    settings.cursor = 5;
    settings.state.lounge = false;
    assert_eq!(
        settings.key(Key::Right, &fonts, ko),
        Some(Action::Lounge(true))
    );
    assert_eq!(settings.cursor, 5);
    settings.cursor = 2;
    assert_eq!(settings.key(Key::Right, &fonts, ko), None);
    assert_eq!(settings.cursor, 3);
}

/// The chosen language is marked by its lit lamp and bold label, not by "▶" in the label.
#[test]
fn the_chosen_language_is_lit_not_marked() {
    let fonts = crate::ui::reference::fonts();
    let mut state = state();
    state.language = LanguageChoice::Korean;
    let lamps: Vec<(String, Option<bool>)> = Settings::new(state)
        .layout(&fonts, Language::Korean)
        .into_iter()
        .filter_map(|(item, _)| match item {
            Item::Button {
                label,
                lamp,
                control: Control::Language(_),
            } => Some((label, lamp)),
            _ => None,
        })
        .collect();
    assert_eq!(
        lamps,
        vec![
            ("시스템 언어".to_owned(), Some(false)),
            ("한국어".to_owned(), Some(true)),
            ("English".to_owned(), Some(false)),
        ]
    );
    assert!(lamps.iter().all(|(label, _)| !label.contains('▶')));
}

/// The focused button stays inside the area as the cursor walks down; a click hits the scrolled button.
#[test]
fn the_column_scrolls_to_the_focused_button() {
    let fonts = crate::ui::reference::fonts();
    let ko = Language::Korean;
    let mut settings = Settings::new(state());
    assert_eq!(settings.scroll, 0.0);
    settings.key(Key::Number(10), &fonts, ko);
    assert!(settings.scroll > 0.0);
    let (_, check) = settings
        .layout(&fonts, ko)
        .into_iter()
        .find(|(item, _)| {
            matches!(
                item,
                Item::Button {
                    control: Control::CheckUpdate,
                    ..
                }
            )
        })
        .expect("check");
    assert!(check.y + check.h - settings.scroll <= AREA.y + AREA.h + 0.001);
    let point = (check.x + 4.0, check.y - settings.scroll + 4.0);
    settings.cursor = 0;
    assert_eq!(settings.click(point, &fonts, ko), Some(Action::CheckUpdate));
    assert_eq!(settings.cursor, 9);
    assert_eq!(
        settings.click((450.0, 350.0), &fonts, ko),
        Some(Action::Back)
    );
}

/// With `SETTINGS_PNG` set to a folder, writes the top and the bottom of the screen there to look at.
#[test]
fn renders_the_settings_for_review() {
    let Some(folder) = std::env::var_os("SETTINGS_PNG") else {
        return;
    };
    let fonts = crate::ui::reference::fonts();
    let ko = Language::Korean;
    let mut settings = Settings::new(state());
    settings.state.update = Update::Available {
        version: "0.2.0".into(),
        notes: "라운지 설정과 업데이트 확인을 더했어요.".into(),
        page: "https://example.invalid".into(),
    };
    let write = |settings: &Settings, name: &str| {
        let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
        settings.draw(&mut canvas, &fonts, ko, 1.0);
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
    write(&settings, "settings-top.png");
    settings.key(Key::Up, &fonts, ko);
    write(&settings, "settings-bottom.png");
}

/// Every line in English is English, whatever the rows show (only the 한국어 choice keeps its own name).
#[test]
fn the_english_screen_has_no_korean_left() {
    let fonts = crate::ui::reference::fonts();
    let updates = [
        Update::Checking,
        Update::Latest,
        Update::NoWindows,
        Update::Failed,
        Update::Available {
            version: "0.2.0".into(),
            notes: String::new(),
            page: "https://example.invalid".into(),
        },
    ];
    for (notifications, accepts, update) in updates
        .into_iter()
        .enumerate()
        .map(|(i, u)| (i % 2 == 0, i % 3 == 0, u))
    {
        let mut state = state();
        state.notifications = notifications;
        state.windows_accepts = accepts;
        state.update = update;
        state.reset_failed = true;
        for (item, _) in Settings::new(state).layout(&fonts, Language::English) {
            let line = match item {
                Item::Text { line, .. } => line,
                Item::Button { label, .. } => label,
                Item::Switch { title, .. } => title,
            };
            let hangul = line
                .replace("한국어", "")
                .chars()
                .any(|c| ('가'..='힣').contains(&c));
            assert!(!hangul, "{line}");
        }
    }
}

/// macOS `NearbyOption`: the three switches flip with Enter, take ←/→ and say what they change.
#[test]
fn nearby_switches_flip_and_take_left_and_right() {
    let fonts = crate::ui::reference::fonts();
    let ko = Language::Korean;
    let mut settings = Settings::new(state());
    settings.cursor = 6;
    assert_eq!(
        settings.key(Key::Confirm, &fonts, ko),
        Some(Action::Nearby(Nearby::Visible, false))
    );
    settings.state.nearby[1] = false;
    settings.key(Key::Down, &fonts, ko);
    assert_eq!(
        settings.key(Key::Confirm, &fonts, ko),
        Some(Action::Nearby(Nearby::Trades, true))
    );
    settings.key(Key::Down, &fonts, ko);
    assert_eq!(
        settings.key(Key::Left, &fonts, ko),
        Some(Action::Nearby(Nearby::Battles, false))
    );
    assert_eq!(settings.cursor, 8);
    let titles: Vec<String> = settings
        .layout(&fonts, ko)
        .into_iter()
        .filter_map(|(item, _)| match item {
            Item::Switch {
                title,
                control: Control::Nearby(_),
                ..
            } => Some(title),
            _ => None,
        })
        .collect();
    assert_eq!(
        titles,
        [
            "근처 트레이너에게 내 카드 표시",
            "교환 신청 받기",
            "대전 신청 받기"
        ]
    );
}
