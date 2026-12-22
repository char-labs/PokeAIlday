//! macOS `accountContent` offline (`LocalSettingsRow`, `LanguageSettingRow`, `LoungeSettingRow`, `NearbyOption`,
//! `AppUpdateSettingsRow`) with Windows' own notification and update rows
//! (docs/specs/2026-12-13-windows-settings.md): a scrolling column of HGSS buttons over the aqua panel and the prompt
//! bar's 돌아가기. The value in use shows as a switch (on/off) or a lit lamp (one of several), never the cursor
//! (`HGSSOptionControls`).

use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::Key;
use super::options;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::save::LanguageChoice;

/// The content's scroll area inside the panel's 4-point padding, above the prompt bar.
const AREA: Rect = Rect::new(4.0, 4.0, 504.0, 324.0);
const BACK: Rect = Rect::new(408.0, 332.0, 96.0, 44.0);
const SECTION_GAP: f64 = 16.0;
const ROW_GAP: f64 = 6.0;
const BUTTON_GAP: f64 = 8.0;
const BUTTON_HEIGHT: f64 = 44.0;

/// What the update check last found (`AppUpdateSettingsRow` with Windows' own check).
#[derive(Clone, Debug, PartialEq, Eq, Default)]
pub enum Update {
    #[default]
    Idle,
    Checking,
    Latest,
    /// A newer Windows build: its version, the note in this language and the download page.
    Available {
        version: String,
        notes: String,
        page: String,
    },
    /// The feed has no Windows entry yet.
    NoWindows,
    Failed,
}

/// The values the rows show.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct State {
    pub notifications: bool,
    /// Whether Windows shows notifications now (`SHQueryUserNotificationState`).
    pub windows_accepts: bool,
    pub language: LanguageChoice,
    /// The language "시스템 언어" resolves to.
    pub system_korean: bool,
    pub lounge: bool,
    /// `NearbyPreferences`: the card shown nearby, trade requests and battle requests taken.
    pub nearby: [bool; 3],
    pub version: String,
    pub update: Update,
    /// The last reset failed: the save folder could not be changed.
    pub reset_failed: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Control {
    /// The notifications switch.
    Notifications,
    NotificationSettings,
    Language(LanguageChoice),
    /// The Lounge switch.
    Lounge,
    Nearby(Nearby),
    CheckUpdate,
    Download,
    /// 데이터 초기화, asked twice (spec 2026-12-21-local-data-reset).
    Reset,
}

/// macOS `NearbyOption`, one switch each, in screen order; on by default.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Nearby {
    Visible,
    Trades,
    Battles,
}

impl Nearby {
    pub const ALL: [Nearby; 3] = [Nearby::Visible, Nearby::Trades, Nearby::Battles];

    pub fn title(self) -> &'static str {
        match self {
            Nearby::Visible => "근처 트레이너에게 내 카드 표시",
            Nearby::Trades => "교환 신청 받기",
            Nearby::Battles => "대전 신청 받기",
        }
    }

    fn index(self) -> usize {
        self as usize
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Notifications(bool),
    OpenNotificationSettings,
    Language(LanguageChoice),
    Lounge(bool),
    Nearby(Nearby, bool),
    CheckUpdate,
    /// Opens the download page in the browser.
    Download(String),
    Reset,
    Back,
}

pub struct Settings {
    pub state: State,
    /// Index into `controls()`; the arrow keys walk it in screen order (`GameListNavigation.move`).
    pub cursor: usize,
    /// Points the content is scrolled up.
    scroll: f64,
}

/// One drawn item: text, a button with its control (a lamp before the label when it picks one of several), or
/// a switch line.
enum Item {
    Text {
        line: String,
        style: Style,
        opacity: f64,
    },
    Button {
        label: String,
        lamp: Option<bool>,
        control: Control,
    },
    Switch {
        title: String,
        on: bool,
        control: Control,
    },
}

/// A switch line's width (`LoungeSettingRow`'s `maxWidth: ds(120)`).
const SWITCH_WIDTH: f64 = 240.0;

impl Settings {
    pub fn new(state: State) -> Settings {
        Settings {
            state,
            cursor: 0,
            scroll: 0.0,
        }
    }

    /// `LocalSettingsRow.all` with the Windows rows: every button in screen order.
    pub fn controls(&self) -> Vec<Control> {
        let mut controls = vec![
            Control::Notifications,
            Control::NotificationSettings,
            Control::Language(LanguageChoice::System),
            Control::Language(LanguageChoice::Korean),
            Control::Language(LanguageChoice::English),
            Control::Lounge,
            Control::Nearby(Nearby::Visible),
            Control::Nearby(Nearby::Trades),
            Control::Nearby(Nearby::Battles),
            Control::CheckUpdate,
        ];
        if matches!(self.state.update, Update::Available { .. }) {
            controls.push(Control::Download);
        }
        controls.push(Control::Reset);
        controls
    }

    fn focused(&self) -> Option<Control> {
        self.controls().get(self.cursor).copied()
    }

    /// What pressing `control` does: a switch flips.
    fn act(&self, control: Control) -> Action {
        match control {
            Control::Notifications => Action::Notifications(!self.state.notifications),
            Control::NotificationSettings => Action::OpenNotificationSettings,
            Control::Language(choice) => Action::Language(choice),
            Control::Lounge => Action::Lounge(!self.state.lounge),
            Control::Nearby(option) => Action::Nearby(option, !self.state.nearby[option.index()]),
            Control::CheckUpdate => Action::CheckUpdate,
            Control::Reset => Action::Reset,
            Control::Download => match &self.state.update {
                Update::Available { page, .. } => Action::Download(page.clone()),
                _ => Action::CheckUpdate,
            },
        }
    }

    /// `handleSettingsKey`: arrows walk the controls (wrapping), a number jumps, Enter presses, Esc goes back.
    /// On a switch ← turns it off and → on.
    pub fn key(&mut self, key: Key, fonts: &Fonts, language: Language) -> Option<Action> {
        let count = self.controls().len();
        let on = key == Key::Right;
        match (key, self.focused()) {
            (Key::Left | Key::Right, Some(Control::Notifications)) => {
                return Some(Action::Notifications(on));
            }
            (Key::Left | Key::Right, Some(Control::Lounge)) => return Some(Action::Lounge(on)),
            (Key::Left | Key::Right, Some(Control::Nearby(option))) => {
                return Some(Action::Nearby(option, on));
            }
            _ => {}
        }
        match key {
            Key::Up | Key::Left => self.cursor = (self.cursor + count - 1) % count,
            Key::Down | Key::Right => self.cursor = (self.cursor + 1) % count,
            Key::Number(n) if (1..=count).contains(&(n as usize)) => self.cursor = n as usize - 1,
            Key::Confirm => return self.focused().map(|c| self.act(c)),
            Key::Cancel | Key::Back => return Some(Action::Back),
            _ => return None,
        }
        self.reveal(fonts, language);
        None
    }

    /// A click on a button or 돌아가기; a press also moves the cursor there.
    pub fn click(
        &mut self,
        point: (f64, f64),
        fonts: &Fonts,
        language: Language,
    ) -> Option<Action> {
        if BACK.contains(point) {
            return Some(Action::Back);
        }
        if !AREA.contains(point) {
            return None;
        }
        let inside = (point.0, point.1 + self.scroll);
        let (control, _) = self
            .layout(fonts, language)
            .into_iter()
            .filter_map(|(item, rect)| match item {
                Item::Button { control, .. } | Item::Switch { control, .. } => {
                    Some((control, rect))
                }
                Item::Text { .. } => None,
            })
            .find(|(_, rect)| rect.contains(inside))?;
        self.cursor = self.controls().iter().position(|&c| c == control)?;
        Some(self.act(control))
    }

    /// Scrolls by a wheel's points (positive is down), inside the content.
    pub fn wheel(&mut self, points: f64, fonts: &Fonts, language: Language) {
        let bottom = self.content_height(fonts, language);
        self.scroll = (self.scroll + points).clamp(0.0, (bottom - AREA.h).max(0.0));
    }

    /// Keeps the focused button inside the scroll area, as `ScrollViewReader` would.
    pub fn reveal(&mut self, fonts: &Fonts, language: Language) {
        let Some(focused) = self.focused() else {
            return;
        };
        let Some(rect) =
            self.layout(fonts, language)
                .into_iter()
                .find_map(|(item, rect)| match item {
                    Item::Button { control, .. } | Item::Switch { control, .. }
                        if control == focused =>
                    {
                        Some(rect)
                    }
                    _ => None,
                })
        else {
            return;
        };
        let (top, bottom) = (rect.y - AREA.y, rect.y + rect.h - AREA.y);
        // The last button brings the lines under it (what the check found) into view too.
        if self.cursor + 1 == self.controls().len() {
            let end = self.content_height(fonts, language);
            self.scroll = (end - AREA.h).max(0.0).max(top.min(self.scroll));
            return;
        }
        if top < self.scroll {
            self.scroll = top;
        } else if bottom > self.scroll + AREA.h {
            self.scroll = bottom - AREA.h;
        }
    }

    fn content_height(&self, fonts: &Fonts, language: Language) -> f64 {
        self.layout(fonts, language)
            .iter()
            .map(|(_, r)| r.y + r.h - AREA.y)
            .fold(0.0, f64::max)
    }

    /// The items in content coordinates (unscrolled).
    fn layout(&self, fonts: &Fonts, language: Language) -> Vec<(Item, Rect)> {
        let s = &self.state;
        let mut items = Vec::new();
        let mut y = AREA.y;
        let heading = Style::new(Face::Bold, 18.0, INK);
        let body = Style::new(Face::Regular, 14.0, INK);
        let text = |items: &mut Vec<(Item, Rect)>,
                    y: &mut f64,
                    line: String,
                    style: Style,
                    opacity: f64| {
            let h = fonts.line_height(style.face, style.size);
            let w = fonts.width(style, &line);
            items.push((
                Item::Text {
                    line,
                    style,
                    opacity,
                },
                Rect::new(AREA.x, *y, w, h),
            ));
            *y += h;
        };
        let buttons = |items: &mut Vec<(Item, Rect)>,
                       y: &mut f64,
                       row: Vec<(String, Option<bool>, Control)>| {
            let mut x = AREA.x;
            for (label, lamp, control) in row {
                let face = if lamp == Some(true) {
                    Face::Bold
                } else {
                    Face::Regular
                };
                // `HGSSChoiceButton`: the 10-point lamp and 6 points before the label.
                let lamp_width = if lamp.is_some() { 16.0 } else { 0.0 };
                let w = fonts.width(Style::new(face, 14.0, WHITE), &label) + 16.0 + lamp_width;
                items.push((
                    Item::Button {
                        label,
                        lamp,
                        control,
                    },
                    Rect::new(x, *y, w, BUTTON_HEIGHT),
                ));
                x += w + BUTTON_GAP;
            }
            *y += BUTTON_HEIGHT;
        };
        let switch = |items: &mut Vec<(Item, Rect)>,
                      y: &mut f64,
                      title: String,
                      on: bool,
                      control,
                      width: f64| {
            items.push((
                Item::Switch { title, on, control },
                Rect::new(AREA.x, *y, width, options::ROW_HEIGHT),
            ));
            *y += options::ROW_HEIGHT;
        };
        let t = |key: &str| language.s(key);

        text(&mut items, &mut y, t("이 PC의 모험"), heading, 1.0);
        y += SECTION_GAP;
        text(
            &mut items,
            &mut y,
            t("모험은 이 PC에 자동으로 저장됩니다."),
            body,
            1.0,
        );
        y += SECTION_GAP;

        // 알림: the switch, then Windows' notification settings.
        switch(
            &mut items,
            &mut y,
            t("알림"),
            s.notifications,
            Control::Notifications,
            SWITCH_WIDTH,
        );
        y += ROW_GAP;
        let row = vec![(t("알림 설정"), None, Control::NotificationSettings)];
        buttons(&mut items, &mut y, row);
        y += ROW_GAP;
        let status = if !s.notifications {
            "알림이 꺼져 있습니다"
        } else if s.windows_accepts {
            "알림이 켜져 있습니다"
        } else {
            "지금은 Windows가 알림을 잠시 보이지 않아요"
        };
        text(&mut items, &mut y, t(status), body, 0.6);
        y += SECTION_GAP;

        // 언어.
        text(&mut items, &mut y, t("언어"), heading, 1.0);
        y += ROW_GAP;
        let choices = [
            (LanguageChoice::System, t("시스템 언어")),
            (LanguageChoice::Korean, "한국어".to_owned()),
            (LanguageChoice::English, "English".to_owned()),
        ];
        let row = choices
            .into_iter()
            .map(|(c, label)| (label, Some(c == s.language), Control::Language(c)))
            .collect();
        buttons(&mut items, &mut y, row);
        if s.language == LanguageChoice::System {
            y += ROW_GAP;
            let name = if s.system_korean {
                "한국어"
            } else {
                "English"
            };
            text(
                &mut items,
                &mut y,
                language.t("현재 {language}", &[("language", name)]),
                body,
                0.6,
            );
        }
        y += SECTION_GAP;

        // 라운지: one switch line (`LoungeSettingRow`).
        switch(
            &mut items,
            &mut y,
            t("라운지"),
            s.lounge,
            Control::Lounge,
            SWITCH_WIDTH,
        );
        y += ROW_GAP;
        text(
            &mut items,
            &mut y,
            t("끄면 상점·PC·통신을 메뉴에서 바로 열어요."),
            body,
            0.6,
        );
        y += SECTION_GAP;

        // 근처 통신: the note, then a full-width switch line per option (`HGSSSwitchRow`).
        for line in text::wrap(
            fonts,
            body,
            &t("카드를 숨기면 신청을 받지 않고 직접 신청만 할 수 있어요."),
            AREA.w,
        ) {
            text(&mut items, &mut y, line, body, 1.0);
        }
        for option in Nearby::ALL {
            y += ROW_GAP;
            switch(
                &mut items,
                &mut y,
                t(option.title()),
                s.nearby[option.index()],
                Control::Nearby(option),
                AREA.w,
            );
        }
        y += SECTION_GAP;

        // 업데이트: the version over the check button (`AppUpdateSettingsRow`), then what the check found.
        text(
            &mut items,
            &mut y,
            language.t("버전 {version}", &[("version", &s.version)]),
            body,
            1.0,
        );
        y += BUTTON_GAP;
        let mut row = vec![(t("업데이트 확인"), None, Control::CheckUpdate)];
        if matches!(s.update, Update::Available { .. }) {
            row.push((t("받으러 가기"), None, Control::Download));
        }
        buttons(&mut items, &mut y, row);
        let found = match &s.update {
            Update::Idle => None,
            Update::Checking => Some(t("업데이트를 확인하고 있어요…")),
            Update::Latest => Some(t("최신 버전이에요")),
            Update::NoWindows => Some(t("아직 Windows 업데이트 정보가 없어요")),
            Update::Failed => Some(t(
                "업데이트 정보를 가져오지 못했어요. 잠시 뒤 다시 확인해 주세요.",
            )),
            Update::Available { version, notes, .. } => {
                let head = language.t("새 버전 {version}이 있어요", &[("version", version)]);
                Some(if notes.is_empty() {
                    head
                } else {
                    format!("{head}\n{notes}")
                })
            }
        };
        if let Some(found) = found {
            y += BUTTON_GAP;
            for line in found.split('\n') {
                for wrapped in text::wrap(fonts, body, line, AREA.w) {
                    text(&mut items, &mut y, wrapped, body, 0.6);
                }
            }
        }
        y += BUTTON_GAP;
        buttons(
            &mut items,
            &mut y,
            vec![(t("데이터 초기화"), None, Control::Reset)],
        );
        if s.reset_failed {
            y += BUTTON_GAP;
            let line = t("데이터를 초기화하지 못했어요. 저장 폴더 접근 권한을 확인해 주세요.");
            for wrapped in text::wrap(fonts, body, &line, AREA.w) {
                text(&mut items, &mut y, wrapped, body, 1.0);
            }
        }
        items
    }

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);
        // The content scrolls under its own clip: drawn on a layer the size of the area, then laid in.
        let (w, h) = ((AREA.w * k).round() as u32, (AREA.h * k).round() as u32);
        let mut layer = Canvas::new(w, h, 0);
        let focused = self.focused();
        for (item, rect) in self.layout(fonts, language) {
            let at = Rect::new(
                rect.x - AREA.x,
                rect.y - AREA.y - self.scroll,
                rect.w,
                rect.h,
            );
            if at.y + at.h < 0.0 || at.y > AREA.h {
                continue;
            }
            match item {
                Item::Text {
                    line,
                    style,
                    opacity,
                } => {
                    text::draw(fonts, &mut layer, style, &line, (at.x, at.y), k, opacity);
                }
                Item::Button {
                    label,
                    lamp,
                    control,
                } => {
                    let state = if focused == Some(control) {
                        ButtonState::Selected
                    } else {
                        ButtonState::Normal
                    };
                    hgss::button(&mut layer, fonts, "", at, state, false, k);
                    let mut x = at.x + 8.0;
                    if let Some(chosen) = lamp {
                        options::lamp(&mut layer, (x, at.y + (at.h - 10.0) / 2.0), chosen, k);
                        x += 16.0;
                    }
                    let face = if lamp == Some(true) {
                        Face::Bold
                    } else {
                        Face::Regular
                    };
                    let style = Style::new(face, 14.0, WHITE);
                    let y = at.y + (at.h - fonts.line_height(face, 14.0)) / 2.0;
                    text::draw(fonts, &mut layer, style, &label, (x, y), k, 1.0);
                }
                Item::Switch { title, on, control } => {
                    let line = Rect::new(at.x, at.y, at.w, at.h);
                    options::switch_row(
                        &mut layer,
                        fonts,
                        line,
                        &title,
                        on,
                        focused == Some(control),
                        k,
                    );
                }
            }
        }
        let image = Image {
            width: w,
            height: h,
            pixels: layer.pixels,
        };
        canvas.draw_picture(
            &image,
            (AREA.x * k, AREA.y * k),
            (f64::from(w), f64::from(h)),
            1.0,
        );
        // HGSSPromptBar with an empty prompt: only 돌아가기 on the right.
        hgss::button(
            canvas,
            fonts,
            &language.s("돌아가기"),
            BACK,
            ButtonState::Normal,
            false,
            k,
        );
        hgss::stroke_frame(
            canvas,
            panel,
            hgss::RADIUS_PANEL,
            1.0,
            2.0,
            hgss::SLATE,
            1.0,
            k,
        );
    }
}

#[cfg(test)]
mod tests;
