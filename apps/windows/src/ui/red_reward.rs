//! macOS `RedRewardState` + `RedRewardView`: after beating Red, the other region's open case on a snowy summit,
//! its three balls and a gift ribbon. Pick a ball, answer 예, read where it went. Presentation only: the caller
//! claims the species (`Outcome::Claim`) and passes the result back with `show`.

use super::Assets;
use super::hgss::{self, INK, PAPER, RADIUS_PANEL, Rect, WHITE};
use super::keys::Key;
use super::starter::{BADGE_CASE, CASE_RING, ball_row, draw_plate, prompt_bar, species_name};
use super::text::{self, Face, Fonts, Style};
use crate::briefcase::{
    self as case, BALL_LIFT, BALL_SEAT, BALL_SIZE, Candidate, Plate, REWARD_LOOPS, Region,
};
use crate::canvas::{Canvas, blend};
use crate::l10n::Language;

const FIELD_WINDOW: &str = "HGSSFieldWindowArtwork/field-window.png";
const RIBBON: u32 = 0xB82129;
const RIBBON_SHADE: u32 = 0x78121F;
const RIBBON_TEXT: u32 = 0xFFEDA8;
const BALL_GOLD: u32 = 0xE8B820;
/// Seconds the light and confetti take to rise around the chosen ball.
pub const RISE: f64 = 0.8;

/// `RedRewardClaim`: where a claimed Pokémon went (or why it did not).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Claim {
    Party,
    /// Sent to a PC box; the box's display name.
    Box(String),
    NoRoom,
    Refused,
}

/// `RedRewardResult`: what the player reads after answering 예. `Failed` is a save that did not write.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RewardResult {
    Received { species: String, claim: Claim },
    Failed,
}

impl RewardResult {
    /// Received into the party or a box: the reward is no longer pending.
    pub fn took_reward(&self) -> bool {
        matches!(
            self,
            RewardResult::Received {
                claim: Claim::Party | Claim::Box(_),
                ..
            }
        )
    }

    pub fn message(&self, language: Language) -> String {
        match self {
            RewardResult::Failed => {
                language.s("저장하지 못해서 받지 않았어요.\n선물은 그대로 기다리고 있어요.")
            }
            RewardResult::Received { species, claim } => {
                let name = species_name(language, species);
                match claim {
                    Claim::Party => language.t("{pokemon|을/를} 받았다!", &[("pokemon", &name)]),
                    Claim::Box(name_of_box) => language.t(
                        "{pokemon|을/를} 받았다!\n{box|으로/로} 전송되었다!",
                        &[("pokemon", &name), ("box", name_of_box)],
                    ),
                    Claim::NoRoom => language.s(
                        "파티와 PC 박스가 모두 가득 찼어요.\n자리를 비우면 다음에 받을 수 있어요.",
                    ),
                    Claim::Refused => language.s("지금은 선물을 받을 수 없어요."),
                }
            }
        }
    }
}

/// `RedRewardSession`: when the reward screen takes the panel. A reward is pending, nothing else owns the panel
/// and the player has not chosen 나중에 받기 since the panel last opened.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct RedRewardSession {
    deferred: bool,
    /// The screen stays up on its result after the claim clears the pending reward.
    showing: Option<Region>,
}

impl RedRewardSession {
    pub fn region(&self, pending: Option<Region>, blocked: bool) -> Option<Region> {
        if blocked {
            return None;
        }
        self.showing.or(if self.deferred { None } else { pending })
    }
    pub fn claiming(&mut self, region: Region) {
        self.showing = Some(region);
    }
    /// 나중에 받기, or closing a result that left the reward waiting.
    pub fn later(&mut self) {
        self.deferred = true;
        self.showing = None;
    }
    pub fn panel_opened(&mut self) {
        self.deferred = false;
    }
    /// A closed panel drops the result on screen; a reward still pending is offered on the next opening.
    pub fn panel_closed(&mut self) {
        self.showing = None;
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Phase {
    Choosing,
    /// "Take {pokemon}?" with 예 (0) / 아니요 (1).
    Confirming(usize),
    Result(RewardResult),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// 예: claim this species, then call `show` with the result. Until then the question stays.
    Claim(&'static str),
    /// 나중에 받기 (Esc, the menu key, the mouse): the reward waits for the next panel opening.
    Later,
    /// The result was read and closed.
    Close(RewardResult),
}

pub struct RedRewardScreen {
    pub region: Region,
    pub index: usize,
    pub phase: Phase,
    pub reduced_motion: bool,
    motion_start: f64,
    later_focused: bool,
    later: Rect,
    rows: Vec<Rect>,
}

impl RedRewardScreen {
    /// `region` is the case on offer: "kanto" or "johto" (anything else shows Kanto).
    pub fn new(region: &str, reduced_motion: bool, now: f64) -> RedRewardScreen {
        RedRewardScreen {
            region: Region::from_name(region).unwrap_or(Region::Kanto),
            index: 0,
            phase: Phase::Choosing,
            reduced_motion,
            motion_start: now,
            later_focused: false,
            later: Rect::new(0.0, 0.0, 0.0, 0.0),
            rows: Vec::new(),
        }
    }

    /// The pictures `draw` reads from `Assets` (for a caller that preloads them on a worker).
    pub fn paths(&self) -> Vec<String> {
        let mut paths = vec![
            case::plate_path(Plate::Reward, self.region),
            case::BALL_PATH.to_owned(),
            FIELD_WINDOW.to_owned(),
        ];
        paths.extend(case::candidates(self.region).iter().map(sprite_path));
        paths
    }

    pub fn candidate(&self) -> Candidate {
        case::candidates(self.region)[self.index.min(2)]
    }

    /// The rays turn while the screen is up (no motion with reduced motion).
    pub fn animating(&self) -> bool {
        !self.reduced_motion
    }

    /// The claim's result: the screen stays on it until a key or click closes it.
    pub fn show(&mut self, result: RewardResult) {
        self.phase = Phase::Result(result);
    }

    fn move_to(&mut self, index: i32, now: f64) {
        self.later_focused = false;
        if self.phase == Phase::Choosing {
            let next = index.clamp(0, 2) as usize;
            if next != self.index {
                self.motion_start = now;
            }
            self.index = next;
        }
    }

    fn ask(&mut self) {
        if self.phase == Phase::Choosing {
            self.phase = Phase::Confirming(0);
        }
    }

    fn answer(&mut self, answer: usize) -> Option<Outcome> {
        if answer == 0 {
            Some(Outcome::Claim(self.candidate().species))
        } else {
            self.phase = Phase::Choosing;
            None
        }
    }

    pub fn key(&mut self, key: Key, now: f64) -> Option<Outcome> {
        let index = self.index as i32;
        match (self.phase.clone(), key) {
            (Phase::Choosing, Key::Left) => self.move_to(index - 1, now),
            (Phase::Choosing, Key::Right) => self.move_to(index + 1, now),
            (Phase::Choosing, Key::Number(n)) if (1..=3).contains(&n) => self.move_to(n - 1, now),
            (Phase::Choosing, Key::Down) => self.later_focused = true,
            (Phase::Choosing, Key::Up) => self.later_focused = false,
            (Phase::Choosing, Key::Confirm) if self.later_focused => return Some(Outcome::Later),
            (Phase::Choosing, Key::Confirm) => self.ask(),
            (Phase::Choosing, Key::Cancel | Key::Back | Key::Menu) => return Some(Outcome::Later),
            (Phase::Confirming(a), Key::Up | Key::Down) => self.phase = Phase::Confirming(1 - a),
            (Phase::Confirming(a), Key::Confirm) => return self.answer(a),
            (Phase::Confirming(_), Key::Cancel | Key::Back | Key::Menu) => {
                self.phase = Phase::Choosing
            }
            (Phase::Result(result), Key::Confirm | Key::Cancel | Key::Back | Key::Menu) => {
                return Some(Outcome::Close(result));
            }
            _ => {}
        }
        None
    }

    /// Hover moves the cursor; a click takes a ball, 나중에 받기, 예/아니요 or closes the result.
    pub fn pointer(&mut self, (x, y): (f64, f64), click: bool, now: f64) -> Option<Outcome> {
        match self.phase.clone() {
            Phase::Choosing => {
                if click && self.later.contains((x, y)) {
                    return Some(Outcome::Later);
                }
                let half = BALL_SIZE / 2.0;
                let hit = REWARD_LOOPS.iter().position(|&(lx, ly)| {
                    (x - lx).abs() <= half && (y - (ly - BALL_SEAT)).abs() <= half
                })?;
                self.move_to(hit as i32, now);
                if click {
                    self.ask();
                }
            }
            Phase::Confirming(_) => {
                let row = self.rows.iter().position(|r| r.contains((x, y)))?;
                self.phase = Phase::Confirming(row);
                if click {
                    return self.answer(row);
                }
            }
            Phase::Result(result) => {
                if click && y >= 288.0 {
                    return Some(Outcome::Close(result));
                }
            }
        }
        None
    }

    /// The 512×384 screen.
    pub fn draw(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        language: Language,
        now: f64,
        k: f64,
    ) {
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), PAPER, 1.0, k);
        let plate = assets.image(&case::plate_path(Plate::Reward, self.region));
        draw_plate(
            canvas,
            plate.as_deref(),
            Plate::Reward,
            (0.0, 0.0, 512.0, 384.0),
            k,
        );

        let elapsed = (now - self.motion_start).max(0.0);
        let selected =
            matches!(self.phase, Phase::Choosing | Phase::Confirming(_)).then_some(self.index);
        if let Some(i) = selected {
            let rise = if self.reduced_motion {
                1.0
            } else {
                (elapsed / RISE).min(1.0)
            };
            let (lx, ly) = REWARD_LOOPS[i];
            self.glow((lx, ly - BALL_SEAT - BALL_LIFT), elapsed, rise, canvas, k);
        }
        let ball = assets.image(case::BALL_PATH);
        ball_row(
            canvas,
            ball.as_deref(),
            &REWARD_LOOPS,
            selected,
            [1.0; 3],
            0.0,
            true,
            k,
        );

        // The ribbon, the line under it and the name tag, centred from 8 points down.
        let body = Style::new(Face::Regular, 22.0, RIBBON_TEXT);
        let title = language.s("레드에게 승리한 기념 선물");
        let band_h = fonts.line_height(body.face, body.size) + 12.0;
        let band_w = fonts.width(body, &title) + 56.0;
        let band = Rect::new(256.0 - band_w / 2.0, 8.0, band_w, band_h);
        ribbon(canvas, fonts, body, &title, band, k);
        let secondary = Style::new(Face::Secondary, 18.0, WHITE);
        let line = language.s("고르지 않은 지방의 포켓몬 한 마리를 데려갈 수 있어요");
        let line_y = band.y + band.h + 4.0;
        let line_x = 256.0 - fonts.width(secondary, &line) / 2.0;
        for (dx, dy) in [(2.0, 0.0), (-2.0, 0.0), (0.0, 2.0), (0.0, -2.0)] {
            let outline = Style {
                color: BADGE_CASE,
                ..secondary
            };
            text::draw(
                fonts,
                canvas,
                outline,
                &line,
                (line_x + dx, line_y + dy),
                k,
                1.0,
            );
        }
        text::draw(fonts, canvas, secondary, &line, (line_x, line_y), k, 1.0);
        let tag_y = line_y + fonts.line_height(secondary.face, secondary.size) + 4.0 + 8.0;
        self.name_tag(canvas, fonts, language, tag_y, k);

        if let Phase::Result(result) = &self.phase
            && result.took_reward()
        {
            self.received(canvas, fonts, assets, language, k);
        }

        match self.phase.clone() {
            Phase::Choosing => {
                self.rows.clear();
                self.later = prompt_bar(
                    canvas,
                    fonts,
                    &language.s("← → 고르기 · Enter 받기"),
                    &language.s("나중에 받기"),
                    self.later_focused,
                    k,
                );
            }
            Phase::Confirming(answer) => {
                let titles = [language.s("예"), language.s("아니요")];
                let titles = [titles[0].as_str(), titles[1].as_str()];
                let (w, h) = super::field::choices_size(fonts, &titles);
                let frame = assets.image(FIELD_WINDOW);
                let at = (512.0 - w, 288.0 - h);
                self.rows =
                    super::field::choices(canvas, fonts, frame.as_deref(), &titles, answer, at, k);
                let name = species_name(language, self.candidate().species);
                let question = language.t("{pokemon|을/를} 데려갈까요?", &[("pokemon", &name)]);
                message_window(canvas, fonts, &question, k);
            }
            Phase::Result(result) => {
                self.rows.clear();
                message_window(canvas, fonts, &result.message(language), k);
            }
        }
    }

    fn name_tag(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, y: f64, k: f64) {
        let c = self.candidate();
        let style = Style::new(Face::Bold, 20.0, INK);
        let label = format!("No.{:03}  {}", c.dex, species_name(language, c.species));
        let w = fonts.width(style, &label) + 16.0;
        let tag = Rect::new(
            256.0 - w / 2.0,
            y,
            w,
            fonts.line_height(style.face, style.size) + 4.0,
        );
        hgss::fill_frame(canvas, tag, RADIUS_PANEL, 0.0, WHITE, 1.0, k);
        hgss::stroke_frame(
            canvas,
            tag.inset(1.0),
            RADIUS_PANEL,
            0.0,
            2.0,
            BADGE_CASE,
            1.0,
            k,
        );
        text::draw(
            fonts,
            canvas,
            style,
            &label,
            (tag.x + 8.0, tag.y + 2.0),
            k,
            1.0,
        );
    }

    /// The received Pokémon over a soft white glow, 88 points below the panel's middle top.
    fn received(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        language: Language,
        k: f64,
    ) {
        let (cx, cy) = (256.0, 192.0);
        let (w, h) = (canvas.width as i64, canvas.height as i64);
        let (x0, x1) = (
            ((cx - 104.0) * k) as i64,
            (((cx + 104.0) * k) as i64).min(w),
        );
        let (y0, y1) = (
            ((cy - 104.0) * k) as i64,
            (((cy + 104.0) * k) as i64).min(h),
        );
        for y in y0.max(0)..y1 {
            for x in x0.max(0)..x1 {
                let r = ((x as f64 + 0.5) / k - cx).hypot((y as f64 + 0.5) / k - cy);
                let a = 0.9 * (1.0 - ((r - 40.0) / 64.0).clamp(0.0, 1.0));
                if a > 0.0 {
                    let target = &mut canvas.pixels[(y * w + x) as usize];
                    *target = blend(WHITE, *target, a);
                }
            }
        }
        let c = self.candidate();
        match assets.image(&sprite_path(&c)) {
            Some(sheet) => {
                let sprite = sheet.crop(0, 0, 80, 80);
                canvas.draw_picture(
                    &sprite,
                    ((cx - 80.0) * k, (cy - 80.0) * k),
                    (160.0 * k, 160.0 * k),
                    1.0,
                );
            }
            None => {
                let style = Style::new(Face::Secondary, 18.0, INK);
                let name = species_name(language, c.species);
                let at = (cx - fonts.width(style, &name) / 2.0, cy - 9.0);
                text::draw(fonts, canvas, style, &name, at, k, 1.0);
            }
        }
    }

    /// `RedRewardGlow`: gold rays behind the rising ball and paper confetti that falls once over the rise.
    fn glow(&self, (cx, cy): (f64, f64), elapsed: f64, rise: f64, canvas: &mut Canvas, k: f64) {
        let turn = if self.reduced_motion {
            0.0
        } else {
            elapsed * 0.4
        };
        for ray in 0..8 {
            let angle = f64::from(ray) * std::f64::consts::FRAC_PI_4 + turn;
            let tip = |a: f64| ((cx + a.cos() * 60.0) * k, (cy + a.sin() * 60.0) * k);
            let path = vec![(cx * k, cy * k), tip(angle - 0.12), tip(angle + 0.12)];
            canvas.fill_rings(&[path], CASE_RING, 0.45 * rise);
        }
        if self.reduced_motion || elapsed >= RISE {
            return;
        }
        const COLORS: [u32; 5] = [0xF55E57, 0x8CDBDE, BALL_GOLD, 0x1CCC40, WHITE];
        let fall = elapsed / RISE;
        for piece in 0..14 {
            let x = f64::from((piece * 37) % 120) - 60.0;
            let y = -50.0 + fall * 100.0 + f64::from((piece * 23) % 30);
            let rect = Rect::new(cx + x, cy + y, 4.0, 4.0);
            hgss::fill_rect(canvas, rect, COLORS[piece as usize % 5], 1.0 - fall, k);
        }
    }
}

fn sprite_path(c: &Candidate) -> String {
    format!("HGSSPokemonEntry/{:03}-front-male.png", c.dex)
}

/// `RedRewardRibbon`: the red band with swallow-tail ends behind it and a gold edge.
fn ribbon(canvas: &mut Canvas, fonts: &Fonts, style: Style, title: &str, band: Rect, k: f64) {
    let (x, y, w, h, tail) = (band.x, band.y, band.w, band.h, 20.0);
    let at = |px: f64, py: f64| ((x + px) * k, (y + py) * k);
    let left = vec![
        at(-tail, h * 0.25),
        at(tail, h * 0.25),
        at(tail, h + 6.0),
        at(-tail, h + 6.0),
        at(0.0, h * 0.6 + 3.0),
    ];
    let right = vec![
        at(w + tail, h * 0.25),
        at(w - tail, h * 0.25),
        at(w - tail, h + 6.0),
        at(w + tail, h + 6.0),
        at(w, h * 0.6 + 3.0),
    ];
    canvas.fill_rings(&[left], RIBBON_SHADE, 1.0);
    canvas.fill_rings(&[right], RIBBON_SHADE, 1.0);
    hgss::fill_frame(canvas, band, RADIUS_PANEL, 0.0, RIBBON, 1.0, k);
    hgss::stroke_frame(
        canvas,
        band.inset(1.0),
        RADIUS_PANEL,
        0.0,
        2.0,
        BALL_GOLD,
        1.0,
        k,
    );
    text::draw(fonts, canvas, style, title, (x + 28.0, y + 6.0), k, 1.0);
}

/// The full-width two-line window at the bottom (96 points).
fn message_window(canvas: &mut Canvas, fonts: &Fonts, message: &str, k: f64) {
    let window = Rect::new(0.0, 288.0, 512.0, 96.0);
    hgss::fill_frame(canvas, window, RADIUS_PANEL, 0.0, WHITE, 1.0, k);
    hgss::stroke_frame(
        canvas,
        window.inset(1.0),
        RADIUS_PANEL,
        0.0,
        2.0,
        INK,
        1.0,
        k,
    );
    let style = super::field::dialogue_style(INK);
    let line = super::field::DIALOGUE_LINE;
    let offset = (line - fonts.line_height(style.face, style.size)) / 2.0;
    for (i, text_line) in message.lines().take(2).enumerate() {
        let y = window.y + 16.0 + i as f64 * line + offset;
        text::draw(fonts, canvas, style, text_line, (24.0, y), k, 1.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `StarterCaseTests.rewardKeysLaterClaimAndClose`: Esc is 나중에 받기; Enter then 예 claims the selected
    /// species; any key closes the result.
    #[test]
    fn reward_keys_later_claim_and_close() {
        let mut screen = RedRewardScreen::new("johto", true, 0.0);
        assert_eq!(screen.key(Key::Cancel, 0.0), Some(Outcome::Later));
        screen.key(Key::Right, 0.0);
        assert_eq!(screen.key(Key::Confirm, 0.0), None);
        assert_eq!(screen.phase, Phase::Confirming(0));
        assert_eq!(
            screen.key(Key::Confirm, 0.0),
            Some(Outcome::Claim("Cyndaquil"))
        );
        assert_eq!(
            screen.phase,
            Phase::Confirming(0),
            "the question stays until the result comes"
        );
        let result = RewardResult::Received {
            species: "Cyndaquil".into(),
            claim: Claim::Party,
        };
        screen.show(result.clone());
        assert_eq!(screen.key(Key::Confirm, 0.0), Some(Outcome::Close(result)));

        // 아니요 and Esc on the question go back to the balls; ↓ then Enter is 나중에 받기.
        let mut screen = RedRewardScreen::new("kanto", false, 0.0);
        screen.key(Key::Number(3), 0.0);
        screen.key(Key::Confirm, 0.0);
        screen.key(Key::Down, 0.0);
        assert_eq!(screen.key(Key::Confirm, 0.0), None);
        assert_eq!(screen.phase, Phase::Choosing);
        screen.key(Key::Confirm, 0.0);
        screen.key(Key::Cancel, 0.0);
        assert_eq!((screen.phase.clone(), screen.index), (Phase::Choosing, 2));
        screen.key(Key::Right, 0.0);
        assert_eq!(screen.index, 2, "the cursor stops at the last ball");
        screen.key(Key::Down, 0.0);
        assert_eq!(screen.key(Key::Confirm, 0.0), Some(Outcome::Later));
    }

    /// `StarterCaseTests.laterReturnsOnTheNextOpeningAndEachClaimHasItsMessage`.
    #[test]
    fn later_returns_on_the_next_opening_and_each_claim_has_its_message() {
        let mut session = RedRewardSession::default();
        assert_eq!(
            session.region(Some(Region::Johto), false),
            Some(Region::Johto)
        );
        assert_eq!(session.region(Some(Region::Johto), true), None);
        session.later();
        assert_eq!(session.region(Some(Region::Johto), false), None);
        session.panel_opened();
        assert_eq!(
            session.region(Some(Region::Johto), false),
            Some(Region::Johto)
        );
        session.claiming(Region::Johto);
        assert_eq!(session.region(None, false), Some(Region::Johto));
        assert_eq!(session.region(None, true), None);

        let received = |claim| RewardResult::Received {
            species: "Chikorita".into(),
            claim,
        };
        let results = [
            received(Claim::Party),
            received(Claim::Box("박스 3".into())),
            received(Claim::NoRoom),
            received(Claim::Refused),
            RewardResult::Failed,
        ];
        let messages: std::collections::HashSet<_> = results
            .iter()
            .map(|r| r.message(Language::Korean))
            .collect();
        assert_eq!(messages.len(), results.len());
        assert!(results[1].message(Language::Korean).contains("박스 3"));
        assert_eq!(results[0].message(Language::Korean), "치코리타를 받았다!");
        let took: Vec<_> = results.iter().map(RewardResult::took_reward).collect();
        assert_eq!(took, [true, true, false, false, false]);
    }

    /// The mouse: a ball's hover moves the cursor, its click asks; 예 claims.
    #[test]
    fn the_mouse_takes_a_ball() {
        let mut screen = RedRewardScreen::new("kanto", true, 0.0);
        let (x, y) = REWARD_LOOPS[1];
        assert_eq!(screen.pointer((x, y - BALL_SEAT), false, 0.0), None);
        assert_eq!(screen.index, 1);
        screen.pointer((x, y - BALL_SEAT), true, 0.0);
        assert_eq!(screen.phase, Phase::Confirming(0));
        screen.rows = vec![
            Rect::new(400.0, 200.0, 80.0, 32.0),
            Rect::new(400.0, 232.0, 80.0, 32.0),
        ];
        assert_eq!(
            screen.pointer((410.0, 210.0), true, 0.0),
            Some(Outcome::Claim("Charmander"))
        );
    }

    /// Every phase draws in both languages (the plate falls back to flat ground without private-assets).
    /// With POKEAILDAY_MACOS_REFERENCE set, the frames are saved there as PNG.
    #[test]
    fn every_phase_draws() {
        let fonts = crate::ui::reference::fonts();
        let assets = std::env::var_os("POKEAILDAY_STARTER_ASSETS")
            .map_or_else(crate::ui::reference::assets, |root| {
                Assets::new(root.into())
            });
        for language in [Language::Korean, Language::English] {
            let suffix = if language == Language::Korean {
                "ko"
            } else {
                "en"
            };
            for region in ["kanto", "johto"] {
                let mut screen = RedRewardScreen::new(region, false, 0.0);
                let mut shots = vec![("choose", 0.8)];
                screen.key(Key::Right, 0.0);
                let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                screen.draw(&mut canvas, &fonts, &assets, language, 0.3, 1.0);
                crate::ui::reference::save(&format!("red-reward-rise-{region}-{suffix}"), &canvas);
                for (name, now) in shots.drain(..) {
                    let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                    screen.draw(&mut canvas, &fonts, &assets, language, now, 1.0);
                    crate::ui::reference::save(
                        &format!("red-reward-{name}-{region}-{suffix}"),
                        &canvas,
                    );
                }
                screen.key(Key::Confirm, 1.0);
                let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                screen.draw(&mut canvas, &fonts, &assets, language, 1.0, 1.0);
                assert_eq!(screen.rows.len(), 2);
                crate::ui::reference::save(
                    &format!("red-reward-confirm-{region}-{suffix}"),
                    &canvas,
                );
                for (i, claim) in [Claim::Party, Claim::Box("박스 18".into()), Claim::NoRoom]
                    .into_iter()
                    .enumerate()
                {
                    let species = screen.candidate().species.to_owned();
                    screen.show(RewardResult::Received { species, claim });
                    let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                    screen.draw(&mut canvas, &fonts, &assets, language, 2.0, 1.0);
                    crate::ui::reference::save(
                        &format!("red-reward-result-{i}-{region}-{suffix}"),
                        &canvas,
                    );
                }
            }
        }
    }
}
