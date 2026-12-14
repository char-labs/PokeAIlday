//! macOS `accountContent` offline (`LocalSettingsRow`, `LanguageSettingRow`, `EncounterThemeSettingRow`,
//! `LoungeSettingRow`, `AppUpdateSettingsRow`) with Windows' own notification and update rows
//! (docs/specs/2026-12-13-windows-settings.md): a scrolling column of HGSS buttons over the aqua panel and the prompt
//! bar's 돌아가기.

use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::Key;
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
    pub classic: bool,
    pub lounge: bool,
    pub version: String,
    pub update: Update,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Control {
    Notifications(bool),
    NotificationSettings,
    Language(LanguageChoice),
    /// True for 기존 (classic), false for 들판.
    Theme(bool),
    Lounge(bool),
    CheckUpdate,
    Download,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Notifications(bool),
    OpenNotificationSettings,
    Language(LanguageChoice),
    Theme(bool),
    Lounge(bool),
    CheckUpdate,
    /// Opens the download page in the browser.
    Download(String),
    Back,
}

pub struct Settings {
    pub state: State,
    /// Index into `controls()`; the arrow keys walk it in screen order (`GameListNavigation.move`).
    pub cursor: usize,
    /// Points the content is scrolled up.
    scroll: f64,
}

/// One drawn item: text, or a button with its control.
enum Item {
    Text {
        line: String,
        style: Style,
        opacity: f64,
    },
    Button {
        label: String,
        bold: bool,
        control: Control,
    },
}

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
            Control::Notifications(true),
            Control::Notifications(false),
            Control::NotificationSettings,
            Control::Language(LanguageChoice::System),
            Control::Language(LanguageChoice::Korean),
            Control::Language(LanguageChoice::English),
            Control::Theme(true),
            Control::Theme(false),
            Control::Lounge(true),
            Control::Lounge(false),
            Control::CheckUpdate,
        ];
        if matches!(self.state.update, Update::Available { .. }) {
            controls.push(Control::Download);
        }
        controls
    }

    fn focused(&self) -> Option<Control> {
        self.controls().get(self.cursor).copied()
    }

    fn act(&self, control: Control) -> Action {
        match control {
            Control::Notifications(on) => Action::Notifications(on),
            Control::NotificationSettings => Action::OpenNotificationSettings,
            Control::Language(choice) => Action::Language(choice),
            Control::Theme(classic) => Action::Theme(classic),
            Control::Lounge(on) => Action::Lounge(on),
            Control::CheckUpdate => Action::CheckUpdate,
            Control::Download => match &self.state.update {
                Update::Available { page, .. } => Action::Download(page.clone()),
                _ => Action::CheckUpdate,
            },
        }
    }

    /// `handleSettingsKey`: arrows walk the controls (wrapping), a number jumps, Enter presses, Esc goes back.
    pub fn key(&mut self, key: Key, fonts: &Fonts, language: Language) -> Option<Action> {
        let count = self.controls().len();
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
                Item::Button { control, .. } => Some((control, rect)),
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
                    Item::Button { control, .. } if control == focused => Some(rect),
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
        let buttons =
            |items: &mut Vec<(Item, Rect)>, y: &mut f64, row: Vec<(String, bool, Control)>| {
                let mut x = AREA.x;
                for (label, bold, control) in row {
                    let face = if bold { Face::Bold } else { Face::Regular };
                    let w = fonts.width(Style::new(face, 14.0, WHITE), &label) + 16.0;
                    items.push((
                        Item::Button {
                            label,
                            bold,
                            control,
                        },
                        Rect::new(x, *y, w, BUTTON_HEIGHT),
                    ));
                    x += w + BUTTON_GAP;
                }
                *y += BUTTON_HEIGHT;
            };
        let mark = |chosen: bool, label: String| {
            if chosen {
                format!("▶ {label}")
            } else {
                label
            }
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

        // 알림: on/off, then Windows' notification settings.
        text(&mut items, &mut y, t("알림"), heading, 1.0);
        y += ROW_GAP;
        let row = vec![
            (
                mark(s.notifications, t("켜기")),
                s.notifications,
                Control::Notifications(true),
            ),
            (
                mark(!s.notifications, t("끄기")),
                !s.notifications,
                Control::Notifications(false),
            ),
            (t("알림 설정"), false, Control::NotificationSettings),
        ];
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
            .map(|(c, label)| {
                (
                    mark(c == s.language, label),
                    c == s.language,
                    Control::Language(c),
                )
            })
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

        // 배틀 대기 화면: 기존 first (2026-12-03 user request), 들판 by default.
        text(&mut items, &mut y, t("배틀 대기 화면"), heading, 1.0);
        y += ROW_GAP;
        let row = [(true, t("기존")), (false, t("들판"))]
            .into_iter()
            .map(|(classic, label)| {
                (
                    mark(classic == s.classic, label),
                    classic == s.classic,
                    Control::Theme(classic),
                )
            })
            .collect();
        buttons(&mut items, &mut y, row);
        y += ROW_GAP;
        let theme = t(if s.classic { "기존" } else { "들판" });
        text(
            &mut items,
            &mut y,
            language.t("지금 {theme} 화면을 쓰고 있어요", &[("theme", &theme)]),
            body,
            0.6,
        );
        y += SECTION_GAP;

        // 라운지.
        text(&mut items, &mut y, t("라운지"), heading, 1.0);
        y += ROW_GAP;
        let row = [(true, t("켜기")), (false, t("끄기"))]
            .into_iter()
            .map(|(on, label)| {
                (
                    mark(on == s.lounge, label),
                    on == s.lounge,
                    Control::Lounge(on),
                )
            })
            .collect();
        buttons(&mut items, &mut y, row);
        y += ROW_GAP;
        text(
            &mut items,
            &mut y,
            t("끄면 상점·PC·통신을 메뉴에서 바로 열어요."),
            body,
            0.6,
        );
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
        let mut row = vec![(t("업데이트 확인"), false, Control::CheckUpdate)];
        if matches!(s.update, Update::Available { .. }) {
            row.push((t("받으러 가기"), false, Control::Download));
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
                    bold,
                    control,
                } => {
                    let state = if focused == Some(control) {
                        ButtonState::Selected
                    } else {
                        ButtonState::Normal
                    };
                    hgss::button(&mut layer, fonts, "", at, state, false, k);
                    let face = if bold { Face::Bold } else { Face::Regular };
                    let style = Style::new(face, 14.0, WHITE);
                    let y = at.y + (at.h - fonts.line_height(face, 14.0)) / 2.0;
                    text::draw(fonts, &mut layer, style, &label, (at.x + 8.0, y), k, 1.0);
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
