//! macOS `HGSSKeyboardHelp`, with the ⌘ shortcuts written as their Windows Ctrl keys.

use super::hgss::{self, ButtonState, INK, PAPER, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::Canvas;
use crate::l10n::Language;

/// (keys, action) rows. `mac` keeps the macOS key names, for comparing with macOS renders.
pub fn rows(language: Language, mac: bool) -> Vec<(String, String)> {
    let (jump, zoom) = if mac {
        ("M · ⌘1–9", "⌘+ · ⌘− · ⌘0")
    } else {
        // "Ctrl++ · Ctrl+− · Ctrl+0" would run into the action column.
        ("M · Ctrl+1–9", "Ctrl + / − / 0")
    };
    vec![
        (language.s("방향키 · 1–6"), language.s("항목 선택")),
        ("Enter · Space".into(), language.s("선택한 항목 실행")),
        (
            "Esc · B".into(),
            language.s("취소 / 뒤로 · 메뉴에서는 닫기"),
        ),
        (jump.into(), language.s("메뉴 / 화면 바로 이동")),
        (
            "[ ] · Tab".into(),
            language.s("도구 페이지 / 가방 포켓 전환"),
        ),
        (
            "← → · A · H".into(),
            language.s("상세 탭 / 대표 펫 / 회복 도구"),
        ),
        (zoom.into(), language.s("화면 확대 / 축소 / 원래 크기")),
        ("? · F1".into(), language.s("키보드 안내 열기 / 닫기")),
    ]
}

/// Draws the help over the 512×384 canvas; returns the 돌아가기 button.
pub fn draw(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    mac: bool,
    back_selected: bool,
    k: f64,
) -> Rect {
    hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), INK, 0.84, k);
    let rows = rows(language, mac);
    let footer = language.s("도구는 Enter로 설명을 연 뒤 다시 Enter로 사용합니다.\n기술 배우기에서 Esc는 포기 대신 나중에 배우기입니다.");
    let title_h = fonts.line_height(Face::Bold, 20.0);
    let row_h = fonts
        .line_height(Face::Bold, 14.0)
        .max(fonts.line_height(Face::Regular, 14.0));
    let footer_lines = footer.split('\n').count() as f64;
    let footer_h = footer_lines * fonts.line_height(Face::Regular, 12.0);
    let children = 2 + rows.len() + 1;
    let height =
        24.0 + title_h + rows.len() as f64 * row_h + footer_h + 44.0 + 4.0 * (children - 1) as f64;
    let panel = Rect::new(18.0, ((384.0 - height) / 2.0).round(), 476.0, height);
    hgss::fill_frame(canvas, panel, hgss::RADIUS_CONTROL, 1.0, PAPER, 1.0, k);
    hgss::stroke_frame(canvas, panel, hgss::RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
    let x = panel.x + 12.0;
    let mut y = panel.y + 12.0;
    text::draw(
        fonts,
        canvas,
        Style::new(Face::Bold, 20.0, INK),
        &language.s("키보드 조작"),
        (x, y),
        k,
        1.0,
    );
    y += title_h + 4.0;
    for (keys, action) in &rows {
        let row_top = |face| y + (row_h - fonts.line_height(face, 14.0)) / 2.0;
        text::draw(
            fonts,
            canvas,
            Style::new(Face::Bold, 14.0, INK),
            keys,
            (x, row_top(Face::Bold)),
            k,
            1.0,
        );
        text::draw(
            fonts,
            canvas,
            Style::new(Face::Regular, 14.0, INK),
            action,
            (x + 164.0, row_top(Face::Regular)),
            k,
            1.0,
        );
        y += row_h + 4.0;
    }
    for (i, line) in footer.split('\n').enumerate() {
        let line_y = y + i as f64 * fonts.line_height(Face::Regular, 12.0);
        text::draw(
            fonts,
            canvas,
            Style::new(Face::Regular, 12.0, INK),
            line,
            (x, line_y),
            k,
            1.0,
        );
    }
    y += footer_h + 4.0;
    let label = language.s("돌아가기");
    let back = Rect::new(x, y, hgss::button_width(fonts, &label), 44.0);
    let state = if back_selected {
        ButtonState::Selected
    } else {
        ButtonState::Normal
    };
    // Measured against macOS (2026-12-12): this button sits 0.8 points above the grid it is drawn on.
    hgss::button_shifted(canvas, fonts, &label, back, state, false, k, -0.8);
    back
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 6c8b2e63: the zoom row names Ctrl with +, − or 0 for the panel, in Korean and English, and every key
    /// column still ends before the action column (164 points in).
    #[test]
    fn the_zoom_row_names_the_panel_keys_and_fits() {
        let fonts = crate::ui::reference::fonts();
        for (language, action) in [
            (Language::Korean, "화면 확대 / 축소 / 원래 크기"),
            (Language::English, "Zoom in / out / reset"),
        ] {
            let rows = rows(language, false);
            assert!(
                rows.contains(&("Ctrl + / − / 0".into(), action.into())),
                "{rows:?}"
            );
            for (keys, _) in &rows {
                let width = fonts.width(Style::new(Face::Bold, 14.0, INK), keys);
                assert!(width < 160.0, "{keys}: {width}");
            }
        }
    }
}
