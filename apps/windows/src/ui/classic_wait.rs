//! macOS `HGSSClassicEncounterWaiting.swift`, the "기존" waiting theme (spec 2026-12-03-encounter-waiting-theme):
//! `HGSSEncounterWaitingScreen` (both DS screens while the grass fills) and `HGSSEncounterWaitingPanel` with its
//! wild-battle offer (the pet, `HGSSGrassGauge` and the YES/NO field window).

use super::battle;
use super::field;
use super::hgss::{self, INK, PAPER, Rect};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

/// `HGSSBattleLayout.playerBaseline` and `opponentHUD.minY`.
const PLAYER_BASELINE: f64 = 284.0;
const OPPONENT_HUD_Y: f64 = 40.0;
/// The lower screen's 메뉴 button (`mainCommands` in `.idle`).
pub const MENU: Rect = Rect::new(68.0, 120.0, 376.0, 144.0);
/// `HGSSFieldExclamation.panelPetSide` and `panelHeadroom` (side 24 + gap 15).
const PET_SIDE: f64 = 112.0;
const HEADROOM: f64 = 39.0;
/// `HGSSGrassGauge.barWidth`.
const BAR: f64 = 192.0;

/// The lead as `spriteView` draws it: the desktop pet's first frame, with the scale `EvolutionSpriteSizing` gives
/// it on each screen, and where the field "!" goes over it in the offer (`HGSSFieldExclamation.panelOrigin`).
pub struct Art {
    pub sprite: Image,
    /// For the waiting screen's 128-point box and the offer's 112-point box.
    pub screen_scale: f64,
    pub panel_scale: f64,
    /// The "!"'s top-left in the offer's pet area (the box with its headroom above).
    pub alert: (f64, f64),
}

impl Art {
    /// `chain`: (width, height, opaque pixels) of the lead's picture, then of its level evolutions.
    pub fn new(sprite: Image, chain: &[(f64, f64, f64)]) -> Art {
        let screen_scale = crate::sprite::evolution_scale(chain, (128.0, 128.0));
        let panel_scale = crate::sprite::evolution_scale(chain, (PET_SIDE, PET_SIDE));
        let alert = panel_origin(&sprite, panel_scale);
        Art {
            sprite,
            screen_scale,
            panel_scale,
            alert,
        }
    }
}

/// `spriteView`: fitted into `rect`, then scaled by `scale` about its centre.
fn pet(canvas: &mut Canvas, sprite: Option<&Image>, rect: Rect, scale: f64, k: f64) {
    let Some(image) = sprite else {
        return;
    };
    let (w, h) = (f64::from(image.width), f64::from(image.height));
    if w == 0.0 || h == 0.0 {
        return;
    }
    let fit = (rect.w / w).min(rect.h / h) * scale;
    let (dw, dh) = (w * fit, h * fit);
    let (x, y) = (rect.x + (rect.w - dw) / 2.0, rect.y + (rect.h - dh) / 2.0);
    canvas.draw_picture(image, (x * k, y * k), (dw * k, dh * k), 1.0);
}

/// A point in the offer's pet area.
type Point = (f64, f64);

/// `HGSSBattleSpriteStore.columnProfile`: each column's top opaque pixel, and the columns of the denser middle
/// half of the sprite (`encounterBodyColumns`).
fn column_profile(image: &Image) -> (Vec<Point>, Vec<Point>) {
    let (w, h) = (image.width as usize, image.height as usize);
    let mut columns = Vec::new();
    for x in 0..w {
        let opaque = (0..h).filter(|&y| f64::from(image.pixels[y * w + x] >> 24) / 255.0 > 0.1);
        let (mut top, mut coverage) = (None, 0usize);
        for y in opaque {
            top.get_or_insert(y);
            coverage += 1;
        }
        if let Some(top) = top {
            columns.push(((x as f64, top as f64), coverage));
        }
    }
    let peak = columns.iter().map(|c| c.1).max().unwrap_or(0);
    let total: usize = columns.iter().map(|c| c.1).sum();
    let mut covered = 0;
    let body = columns
        .iter()
        .filter(|&&(_, coverage)| {
            let before = covered;
            covered += coverage;
            covered * 4 >= total && before * 4 <= 3 * total && coverage * 5 >= peak * 2
        })
        .map(|c| c.0)
        .collect();
    (columns.into_iter().map(|c| c.0).collect(), body)
}

/// `HGSSFieldExclamation.origin`: over the upper right of the body, 15 points above the silhouette below it.
fn origin(silhouette: &[(f64, f64)], body: &[(f64, f64)], column: f64, surface: f64) -> (f64, f64) {
    const SIDE: f64 = 24.0;
    const MARGIN: f64 = 1.5;
    const GAP: f64 = 15.0;
    let right_limit = (surface - 10.0 - SIDE).max(0.0);
    let anchor = if body.is_empty() { silhouette } else { body };
    let Some(top) = anchor.iter().map(|p| p.1).reduce(f64::min) else {
        return (right_limit, 1.0);
    };
    let Some(upper_right) = anchor
        .iter()
        .filter(|p| p.1 <= top + SIDE / 3.0)
        .map(|p| p.0)
        .reduce(f64::max)
    else {
        return (right_limit, 1.0);
    };
    let x = (upper_right + column - SIDE / 2.0)
        .max(0.0)
        .min(right_limit);
    let under = silhouette
        .iter()
        .filter(|p| p.0 + column > x + MARGIN && p.0 < x + SIDE - MARGIN)
        .map(|p| p.1)
        .reduce(f64::min)
        .unwrap_or(top);
    let y = (top.min(under) - GAP - (SIDE - MARGIN)).floor();
    (x, y.max(1.0))
}

/// `HGSSFieldExclamation.panelOrigin`: the alert over a pet fitted into the offer's box and scaled about its centre.
pub fn panel_origin(image: &Image, scale: f64) -> (f64, f64) {
    let (w, h) = (f64::from(image.width), f64::from(image.height));
    let (tops, body) = column_profile(image);
    if w == 0.0 || h == 0.0 || tops.is_empty() {
        return origin(&[], &[], 1.0, PET_SIDE);
    }
    let unit = (PET_SIDE / w).min(PET_SIDE / h) * scale;
    let place = |&(px, py): &(f64, f64)| {
        (
            PET_SIDE / 2.0 + (px - w / 2.0) * unit,
            HEADROOM + PET_SIDE / 2.0 + (py - h / 2.0) * unit,
        )
    };
    let pixel = if tops.len() > 1 {
        tops[1].0 - tops[0].0
    } else {
        1.0
    };
    let tops: Vec<_> = tops.iter().map(place).collect();
    let body: Vec<_> = body.iter().map(place).collect();
    origin(&tops, &body, pixel.max(1.0) * unit, PET_SIDE)
}

/// `HGSSEncounterWaitingScreen`: the battle backdrop with the pet on the player's side and the cell gauge where
/// the opponent's status box would be; the lower screen is one 메뉴 button.
pub struct Waiting<'a> {
    pub progress: f64,
    pub party_count: usize,
    pub art: Option<&'a Art>,
    pub backdrop: Option<&'a Image>,
    pub commands: Option<&'a Image>,
}

impl Waiting<'_> {
    pub fn draw_top(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        match self.backdrop {
            Some(b) => canvas.draw_picture(b, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0),
            None => hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), PAPER, 1.0, k),
        }
        // `frame(width: 224, height: 128, alignment: .bottom)` around the 128-point sprite view.
        pet(
            canvas,
            self.art.map(|a| &a.sprite),
            Rect::new(48.0, PLAYER_BASELINE - 128.0, 128.0, 128.0),
            self.art.map_or(1.0, |a| a.screen_scale),
            k,
        );
        cell_gauge(
            canvas,
            fonts,
            language,
            self.progress,
            (16.0, OPPONENT_HUD_Y),
            k,
        );
        let line = format!(
            "{}\n{}",
            language.s("다음 배틀을 기다리고 있어요"),
            language.s("AI 작업을 하면 야생 포켓몬을 만날 수 있어요.")
        );
        field::dialogue_panel(canvas, fonts, &line, 288.0, 512.0, k);
    }

    /// `HGSSBattleCommandScreen(mode: .idle)`: the party balls, 메뉴, and its key hint.
    pub fn draw_bottom(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        if let Some(b) = self.commands {
            canvas.draw_picture(b, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        for i in 0..6 {
            let x = 16.0 + i as f64 * 24.0;
            if i < self.party_count.min(6) {
                hgss::ball_mark(canvas, (x, 16.0), 2.0, k);
            } else {
                hgss::fill_rect(
                    canvas,
                    Rect::new(x + 4.0, 24.0, 12.0, 4.0),
                    0xADB5AD,
                    1.0,
                    k,
                );
            }
        }
        battle::command_button(canvas, MENU, 0xD62933, true, true, k);
        let title = language.s("메뉴");
        let style = Style::new(Face::Bold, 32.0, 0xFFFFFF);
        let tw = fonts.width(style, &title);
        let x = MENU.x + (MENU.w - (30.0 + 12.0 + tw)) / 2.0;
        hgss::ball_mark(canvas, (x, MENU.y + (MENU.h - 30.0) / 2.0), 3.0, k);
        let ty = MENU.y + (MENU.h - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(fonts, canvas, style, &title, (x + 42.0, ty), k, 1.0);
        let hint = language.s("Enter · Esc 메뉴");
        let style = Style::new(Face::Secondary, 18.0, INK);
        let w = fonts.width(style, &hint);
        text::draw(
            fonts,
            canvas,
            style,
            &hint,
            (16.0 + (480.0 - w) / 2.0, 354.0),
            k,
            1.0,
        );
    }
}

/// `HGSSEncounterGauge`: "풀숲" over twenty grass cells, in a paper box. The last pixel stays empty until ready.
fn cell_gauge(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    progress: f64,
    (x, y): (f64, f64),
    k: f64,
) {
    const CELLS: usize = 20;
    let (cw, ch, gap) = (8.0, 12.0, 2.0);
    let width = CELLS as f64 * cw;
    let filled = (width - 1.0).min((progress.clamp(0.0, 1.0) * width).floor());
    let label = Style::new(Face::Regular, 22.0, INK);
    let line = fonts.line_height(label.face, label.size);
    let rail_w = CELLS as f64 * cw + (CELLS - 1) as f64 * gap + 4.0;
    let inner_w = rail_w.max(fonts.width(label, &language.s("풀숲")));
    let rect = Rect::new(x, y, inner_w + 16.0, line + 8.0 + ch + 4.0 + 16.0);
    hgss::fill_frame(canvas, rect, hgss::RADIUS_PANEL, 0.0, PAPER, 1.0, k);
    hgss::stroke_frame(canvas, rect, hgss::RADIUS_PANEL, 1.0, 2.0, INK, 1.0, k);
    text::draw(
        fonts,
        canvas,
        label,
        &language.s("풀숲"),
        (x + 8.0, y + 8.0),
        k,
        1.0,
    );
    let rail = Rect::new(x + 8.0, y + 8.0 + line + 8.0, rail_w, ch + 4.0);
    hgss::fill_rect(canvas, rail, INK, 1.0, k);
    for i in 0..CELLS {
        let cell = Rect::new(rail.x + 2.0 + i as f64 * (cw + gap), rail.y + 2.0, cw, ch);
        stripes(canvas, cell, (0xC2C2C2, 0xFFFFFF, 0.35, 0x999999), k);
        let lit = (filled - i as f64 * cw).clamp(0.0, cw);
        if lit > 0.0 {
            stripes(
                canvas,
                Rect::new(cell.x, cell.y, lit, ch),
                (0x1CCC40, 0xFFFFFF, 0.55, 0x006626),
                k,
            );
        }
    }
}

/// A gauge cell: its fill, a 2-point highlight on top and a 2-point shade at the bottom.
fn stripes(
    canvas: &mut Canvas,
    r: Rect,
    (fill, top, top_opacity, bottom): (u32, u32, f64, u32),
    k: f64,
) {
    hgss::fill_rect(canvas, r, fill, 1.0, k);
    hgss::fill_rect(canvas, Rect::new(r.x, r.y, r.w, 2.0), top, top_opacity, k);
    hgss::fill_rect(
        canvas,
        Rect::new(r.x, r.y + r.h - 2.0, r.w, 2.0),
        bottom,
        1.0,
        k,
    );
}

/// `HGSSGrassGauge`: the HP-bar look with a yellow "풀숲" tag.
fn grass_gauge(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    progress: f64,
    (x, y): (f64, f64),
    k: f64,
) -> f64 {
    let tag = Style::new(Face::Bold, 12.0, 0xFFFF00);
    let label = language.s("풀숲");
    let tw = fonts.width(tag, &label);
    let th = fonts.line_height(tag.face, tag.size).max(10.0);
    let rect = Rect::new(x, y, 4.0 + tw + 3.0 + BAR + 4.0, th + 4.0);
    hgss::fill_frame(canvas, rect, 2.0, 0.0, INK, 1.0, k);
    text::draw(fonts, canvas, tag, &label, (x + 4.0, y + 2.0), k, 1.0);
    let bar = Rect::new(x + 4.0 + tw + 3.0, y + 2.0 + (th - 10.0) / 2.0, BAR, 10.0);
    hgss::fill_frame(canvas, bar, 2.0, 0.0, 0x21382E, 1.0, k);
    let fill = ((BAR - 4.0) * progress.clamp(0.0, 1.0) / 2.0).floor() * 2.0;
    if fill > 0.0 {
        let lit = Rect::new(bar.x + 2.0, bar.y + 2.0, fill, 6.0);
        hgss::fill_rect(canvas, lit, 0x45F236, 1.0, k);
        hgss::fill_rect(
            canvas,
            Rect::new(lit.x, lit.y, fill, 2.0),
            0xFFFFFF,
            0.65,
            k,
        );
    }
    rect.h
}

/// `WildBattleOffer`'s answers.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Answer {
    Yes,
    No,
}

/// `HGSSEncounterWaitingPanel` with an offer: the full grass, the field "!" over the pet, and YES/NO.
pub struct Offer {
    pub can_battle: bool,
    pub selects_no: bool,
    /// A gauge trainer's class name (`trainerName`).
    pub trainer: Option<String>,
}

impl Offer {
    pub fn new(can_battle: bool) -> Offer {
        Offer {
            can_battle,
            selects_no: false,
            trainer: None,
        }
    }

    fn selected(&self) -> usize {
        usize::from(self.selects_no || !self.can_battle)
    }

    fn answer(&self) -> Answer {
        if self.selected() == 1 {
            Answer::No
        } else {
            Answer::Yes
        }
    }

    pub fn key(&mut self, key: Key) -> Option<Answer> {
        match key {
            Key::Left | Key::Up | Key::Number(1) => self.selects_no = false,
            Key::Right | Key::Down | Key::Number(2) => self.selects_no = true,
            Key::Confirm => return Some(self.answer()),
            Key::Cancel | Key::Back => return Some(Answer::No),
            _ => {}
        }
        None
    }

    /// 예 / 아니요 in the field window; 예 does nothing while the lead has fainted.
    pub fn click(
        &mut self,
        point: (f64, f64),
        fonts: &Fonts,
        language: Language,
    ) -> Option<Answer> {
        let rows = Self::choice_rects(fonts, language);
        let index = rows.iter().position(|r| r.contains(point))?;
        if index == 0 && !self.can_battle {
            return None;
        }
        self.selects_no = index == 1;
        Some(self.answer())
    }

    fn titles(language: Language) -> [String; 2] {
        [language.s("예"), language.s("아니요")]
    }

    fn choices_at(fonts: &Fonts, language: Language) -> (f64, f64) {
        let titles = Self::titles(language);
        let (w, h) = field::choices_size(fonts, &[titles[0].as_str(), titles[1].as_str()]);
        (512.0 - 8.0 - w, 384.0 - 4.0 - h)
    }

    fn choice_rects(fonts: &Fonts, language: Language) -> Vec<Rect> {
        let mut scratch = Canvas::new(1, 1, 0);
        let titles = Self::titles(language);
        let at = Self::choices_at(fonts, language);
        field::choices(
            &mut scratch,
            fonts,
            None,
            &[titles[0].as_str(), titles[1].as_str()],
            0,
            at,
            0.0,
        )
    }

    /// `pictures`: the lead, the field "!" and the field window frame.
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        (art, alert, frame): (Option<&Art>, Option<&Image>, Option<&Image>),
        k: f64,
    ) {
        hgss::fill_rect(
            canvas,
            Rect::new(0.0, 0.0, 512.0, 384.0),
            hgss::AQUA,
            1.0,
            k,
        );
        // The pet box and the gauge, centred in the room above the message (`Spacer`s around the row).
        let gauge_w = 4.0
            + fonts.width(Style::new(Face::Bold, 12.0, 0), &language.s("풀숲"))
            + 3.0
            + BAR
            + 4.0;
        let row_w = PET_SIDE + 24.0 + gauge_w;
        let row_h = PET_SIDE + HEADROOM;
        let bottom = 384.0 - 4.0 - field::DIALOGUE_HEIGHT;
        let (x, y) = ((512.0 - row_w) / 2.0, (bottom - 4.0 - row_h) / 2.0);
        pet(
            canvas,
            art.map(|a| &a.sprite),
            Rect::new(x, y + HEADROOM, PET_SIDE, PET_SIDE),
            art.map_or(1.0, |a| a.panel_scale),
            k,
        );
        if let (Some(alert), Some(art)) = (alert, art) {
            let (ax, ay) = (x + art.alert.0, y + art.alert.1);
            canvas.draw_picture(alert, (ax * k, ay * k), (24.0 * k, 24.0 * k), 1.0);
        }
        let gh = 18.0;
        grass_gauge(
            canvas,
            fonts,
            language,
            1.0,
            (x + PET_SIDE + 24.0, y + (row_h - gh) / 2.0),
            k,
        );
        let message = format!(
            "{}\n{}",
            match &self.trainer {
                Some(name) => language.t("{name|이/가} 승부를 걸어왔어요!", &[("name", name)]),
                None => language.s("야생 포켓몬이 나타났어요!"),
            },
            if self.can_battle {
                language.s("배틀할까요?")
            } else {
                language.s("포켓몬을 먼저 회복해 주세요.")
            }
        );
        let (cx, _) = Self::choices_at(fonts, language);
        field::dialogue_frame(
            canvas,
            Rect::new(8.0, bottom, cx - 8.0 - 8.0, field::DIALOGUE_HEIGHT),
            k,
        );
        field::dialogue_text(canvas, fonts, &message, (32.0, bottom + 16.0), INK, k);
        let titles = Self::titles(language);
        field::choices(
            canvas,
            fonts,
            frame,
            &[titles[0].as_str(), titles[1].as_str()],
            self.selected(),
            Self::choices_at(fonts, language),
            k,
        );
    }
}

#[cfg(test)]
mod tests;
