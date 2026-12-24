//! macOS `GitHubPetPage`: the 펫 page's GitHub window, in place of its options while the stage keeps the pet
//! walking. The switches share one line, the size sits beside a lone switch, and the other buttons go two to a line.

use super::hgss::{self, INK, Rect};
use super::keys::Key;
use super::options;
use super::text::{self, Face, Fonts, Style};
use super::trade::fit;
use crate::canvas::Canvas;
use crate::github::coordinator::{Action, Status, View};
use crate::l10n::Language;

const PADDING: f64 = 8.0;
const GAP: f64 = 4.0;
const ROW: f64 = 28.0;

/// The buttons in cursor order; a switch or the size carries the value a press sets.
pub fn actions(view: &View) -> Vec<Action> {
    let mini = Action::Mini(!view.mini);
    let size = Action::Scale(if view.scale == 1 { 2 } else { 1 });
    let gif = [mini, size, Action::SaveGif];
    if !view.available {
        return gif.to_vec();
    }
    match view.status {
        Status::Disconnected => view
            .uninstall
            .then_some(Action::UninstallApp)
            .into_iter()
            .chain([Action::Connect])
            .chain(gif)
            .collect(),
        Status::WaitingForCode(_) => [Action::CopyCode, Action::Connect]
            .into_iter()
            .chain(gif)
            .collect(),
        Status::NeedsProfileRepo(_) | Status::NeedsInstall(_) => [Action::Recheck]
            .into_iter()
            .chain(gif)
            .chain([Action::Disconnect])
            .collect(),
        Status::Connected => vec![
            Action::PublishNow,
            Action::Auto(!view.auto),
            mini,
            Action::ViewProfile,
            size,
            Action::SaveGif,
            Action::Remove,
            Action::Disconnect,
        ],
        Status::ConfirmingDisconnect => vec![
            Action::RemovePetAndDisconnect,
            Action::KeepPetAndDisconnect,
            Action::CancelDisconnect,
        ],
        Status::Working => Vec::new(),
    }
}

fn title(action: Action) -> &'static str {
    match action {
        Action::Connect => "GitHub 연결",
        Action::CopyCode => "코드 복사",
        Action::Recheck => "다시 확인",
        Action::PublishNow => "지금 반영",
        Action::Auto(_) => "자동 반영",
        Action::Mini(_) => "미니 펫",
        // The size in use; a press switches to the other one.
        Action::Scale(2) => "크기: 작게",
        Action::Scale(_) => "크기: 보통",
        Action::ViewProfile => "내 프로필 보기",
        Action::SaveGif => "GIF로 저장",
        Action::Remove => "프로필에서 제거",
        Action::Disconnect => "연결 해제",
        Action::RemovePetAndDisconnect => "펫도 지우기",
        Action::KeepPetAndDisconnect => "펫은 남기기",
        Action::CancelDisconnect => "닫기",
        Action::UninstallApp => "앱 설치 지우기",
    }
}

/// Whether a switch is on now; None for a button.
fn switch(action: Action) -> Option<bool> {
    match action {
        Action::Auto(next) | Action::Mini(next) => Some(!next),
        _ => None,
    }
}

/// Each action's place in `window`, laid out from the bottom.
fn layout(actions: &[Action], window: Rect) -> Vec<Rect> {
    let switches = actions.iter().filter(|a| switch(**a).is_some()).count();
    let on_top =
        |a: Action| switch(a).is_some() || (switches == 1 && matches!(a, Action::Scale(_)));
    let buttons = actions.iter().filter(|a| !on_top(**a)).count();
    let lines = buttons.div_ceil(2) + usize::from(switches > 0);
    let half = (window.w - 2.0 * PADDING - GAP) / 2.0;
    let top = window.y + window.h - PADDING - lines as f64 * (ROW + GAP) + GAP;
    let (mut first, mut rest) = (0, if switches > 0 { 2 } else { 0 });
    actions
        .iter()
        .map(|a| {
            let slot = if on_top(*a) { &mut first } else { &mut rest };
            let (line, column) = (*slot / 2, *slot % 2);
            *slot += 1;
            Rect::new(
                window.x + PADDING + column as f64 * (half + GAP),
                top + line as f64 * (ROW + GAP),
                half,
                ROW,
            )
        })
        .collect()
}

/// The button under `point`.
pub fn hit(view: &View, window: Rect, point: (f64, f64)) -> Option<usize> {
    layout(&actions(view), window)
        .iter()
        .position(|r| r.contains(point))
}

/// Enter presses the button at `cursor`; on the size ← picks the small one and → the normal one.
pub fn key(view: &View, cursor: usize, key: Key) -> Option<Action> {
    let action = *actions(view).get(cursor)?;
    match (key, action) {
        (Key::Confirm, _) => Some(action),
        (Key::Left, Action::Scale(_)) => Some(Action::Scale(1)),
        (Key::Right, Action::Scale(_)) => Some(Action::Scale(2)),
        _ => None,
    }
}

/// The window's text above its buttons: ink lines, the code, then what went wrong in coral.
fn lines(view: &View, language: Language) -> Vec<(String, Style)> {
    let plain = Style::medium(13.0, INK);
    let warning = Style::new(Face::Bold, 13.0, hgss::CORAL);
    let with = |source: &str, name: &str, value: &str| language.t(source, &[(name, value)]);
    let repo = |source: &str, login: &str| with(source, "repo", &format!("{login}/{login}"));
    // A failure matters more than the stand-in.
    let stand_in = view.stand_in.as_ref().filter(|_| view.failure.is_none());
    let mut texts = match &view.status {
        Status::Disconnected if view.uninstall => vec![
            with("{login} 연결을 해제했어요.", "login", &view.login),
            with(
                "GitHub에 남은 앱 설치는 「앱 설치 지우기」에서 {login} 계정으로 로그인해 지울 수 있어요.",
                "login",
                &view.login,
            ),
        ],
        Status::Disconnected => [
            "대표 펫이 프로필 README에서 걷고 뛰고 춤춰요.",
            "펫 그림, 이름, 레벨만 공개돼요.",
            "대표 펫이 바뀌면 앱이 저장소에 커밋을 남겨요.",
        ]
        .map(|l| language.s(l))
        .to_vec(),
        Status::WaitingForCode(_) => vec![
            language.s("브라우저에 이 코드를 붙여 넣어 주세요. 이미 복사해 뒀어요."),
            language.s("연결하고 몇 분 뒤에 프로필에 보여요."),
        ],
        Status::NeedsProfileRepo(login) => vec![repo(
            "{repo} 저장소가 없어요. GitHub에서 만들고 돌아와 주세요.",
            login,
        )],
        Status::NeedsInstall(login) => vec![repo(
            "{repo} 저장소에 PokeAIlday 앱을 설치하고 돌아와 주세요.",
            login,
        )],
        Status::Connected => std::iter::once(with(
            "{login} 프로필에 올라가 있어요.",
            "login",
            &view.login,
        ))
        .chain(
            // Not everything fits: right after 「지금 반영」 the message already says when.
            view.last_published
                .iter()
                .filter(|_| stand_in.is_none() || view.message.is_none())
                .map(|at| with("마지막 반영 {time}", "time", at)),
        )
        .chain(stand_in.map(|name| {
            with(
                "파티 1번이 기절해서 {name|이/가} 대신 올라가요.",
                "name",
                name,
            )
        }))
        .collect(),
        Status::ConfirmingDisconnect => vec![with(
            "{login} 연결을 해제해요. 프로필의 펫도 지울까요?",
            "login",
            &view.login,
        )],
        Status::Working => vec![language.s("GitHub에 반영하는 중이에요.")],
    }
    .into_iter()
    .map(|l| (l, plain))
    .collect::<Vec<_>>();
    if let Status::WaitingForCode(code) = &view.status {
        texts.push((code.clone(), Style::new(Face::Bold, 24.0, INK)));
    }
    let problems = [view.failure, view.message].into_iter().flatten();
    texts.extend(problems.map(|m| (language.s(m), warning)));
    texts
}

/// The lines wrapped for `window`: text, style and top.
fn wrapped(
    fonts: &Fonts,
    view: &View,
    language: Language,
    window: Rect,
) -> Vec<(String, Style, f64)> {
    let mut y = window.y + PADDING;
    let mut out = Vec::new();
    for (line, style) in lines(view, language) {
        for part in text::wrap(fonts, style, &line, window.w - 2.0 * PADDING) {
            out.push((part, style, y));
            y += fonts.line_height(style.face, style.size);
        }
        y += 2.0;
    }
    out
}

pub fn draw(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    view: &View,
    window: Rect,
    cursor: usize,
    k: f64,
) {
    for (line, style, y) in wrapped(fonts, view, language, window) {
        // The code is the window's one centred line.
        let x = if style.size > 20.0 {
            window.x + (window.w - fonts.width(style, &line)) / 2.0
        } else {
            window.x + PADDING
        };
        text::draw(fonts, canvas, style, &line, (x, y), k, 1.0);
    }
    let actions = actions(view);
    for (i, (action, rect)) in actions.iter().zip(layout(&actions, window)).enumerate() {
        if cursor == i {
            options::focus(canvas, rect, k);
        }
        let label = language.s(title(*action));
        let on = switch(*action);
        let room = rect.w
            - 8.0
            - if on.is_some() {
                options::SWITCH.0 + 4.0
            } else {
                0.0
            };
        let style = fit(fonts, Style::new(Face::Bold, 14.0, INK), &label, room);
        let x = if on.is_some() {
            rect.x + 4.0
        } else {
            rect.x + (rect.w - fonts.width(style, &label)) / 2.0
        };
        let y = rect.y + (rect.h - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(fonts, canvas, style, &label, (x, y), k, 1.0);
        if let Some(on) = on {
            let (w, h) = options::SWITCH;
            let place = Rect::new(rect.x + rect.w - 4.0 - w, rect.y + (rect.h - h) / 2.0, w, h);
            options::switch(canvas, place, on, k);
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    pub fn connected() -> View {
        View {
            available: true,
            status: Status::Connected,
            login: "a-rather-long-login".into(),
            last_published: Some("2027. 11. 15. 오후 12:46".into()),
            auto: true,
            scale: 2,
            ..View::default()
        }
    }

    /// macOS `GitHubPetPageTests`' states, with the longest texts each can show.
    pub fn states() -> Vec<(&'static str, View)> {
        let login = connected().login;
        let with = |status: Status, message| View {
            status,
            message,
            last_published: None,
            ..connected()
        };
        vec![
            ("disconnected", with(Status::Disconnected, None)),
            (
                "unavailable",
                View {
                    available: false,
                    message: Some(
                        "GIF를 프로필 저장소에 올리고, 복사한 줄을 README에 붙여 넣어 주세요.",
                    ),
                    ..with(Status::Disconnected, None)
                },
            ),
            (
                "code",
                with(
                    Status::WaitingForCode("WDJB-MJHT".into()),
                    Some("코드를 복사했어요."),
                ),
            ),
            (
                "offline",
                with(
                    Status::Disconnected,
                    Some("GitHub에 연결하지 못했어요. 인터넷 연결을 확인해 주세요."),
                ),
            ),
            ("repo", with(Status::NeedsProfileRepo(login.clone()), None)),
            ("install", with(Status::NeedsInstall(login), None)),
            ("confirm", with(Status::ConfirmingDisconnect, None)),
            ("working", with(Status::Working, None)),
            (
                "after",
                View {
                    uninstall: true,
                    ..with(
                        Status::Disconnected,
                        Some(
                            "프로필의 펫은 그대로 남아 있어요. 다시 연결해 「프로필에서 제거」로 지울 수 있어요.",
                        ),
                    )
                },
            ),
            ("connected", connected()),
            (
                "failed",
                View {
                    failure: Some("반영하지 못했어요. 잠시 뒤 다시 해 볼게요."),
                    message: Some("펫을 지우지 못해서 연결은 그대로 두었어요."),
                    ..connected()
                },
            ),
            (
                "gave-up",
                View {
                    failure: Some("반영하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요."),
                    ..connected()
                },
            ),
            (
                "stand-in",
                View {
                    message: Some("새 그림은 최대 10분 뒤에 프로필에 보여요."),
                    stand_in: Some("Dragonite".into()),
                    ..connected()
                },
            ),
            (
                "taken-over",
                View {
                    failure: Some("다른 기기에서 연결해서 자동 반영을 껐어요."),
                    auto: false,
                    scale: 1,
                    ..connected()
                },
            ),
            (
                "forbidden",
                View {
                    failure: Some("저장소에 쓸 수 없어요. 브랜치 보호 설정을 확인해 주세요."),
                    ..connected()
                },
            ),
        ]
    }

    #[test]
    fn each_state_offers_its_next_step() {
        use Action::*;
        let of = |name: &str| {
            let states = states();
            actions(&states.iter().find(|s| s.0 == name).unwrap().1)
        };
        assert_eq!(of("unavailable"), [Mini(true), Scale(1), SaveGif]);
        assert_eq!(of("disconnected"), [Connect, Mini(true), Scale(1), SaveGif]);
        assert_eq!(
            of("after"),
            [UninstallApp, Connect, Mini(true), Scale(1), SaveGif]
        );
        assert_eq!(
            of("code"),
            [CopyCode, Connect, Mini(true), Scale(1), SaveGif]
        );
        assert_eq!(of("repo"), of("install"));
        assert_eq!(
            of("repo"),
            [Recheck, Mini(true), Scale(1), SaveGif, Disconnect]
        );
        assert_eq!(
            of("taken-over"),
            [
                PublishNow,
                Auto(true),
                Mini(true),
                ViewProfile,
                Scale(2),
                SaveGif,
                Remove,
                Disconnect
            ]
        );
        assert_eq!(
            of("confirm"),
            [
                RemovePetAndDisconnect,
                KeepPetAndDisconnect,
                CancelDisconnect
            ]
        );
        assert!(of("working").is_empty());
    }

    #[test]
    fn arrows_pick_the_size_and_enter_presses() {
        let view = connected();
        assert_eq!(key(&view, 4, Key::Left), Some(Action::Scale(1)));
        assert_eq!(key(&view, 4, Key::Right), Some(Action::Scale(2)));
        assert_eq!(key(&view, 1, Key::Right), None);
        assert_eq!(key(&view, 1, Key::Confirm), Some(Action::Auto(false)));
        assert_eq!(key(&view, 8, Key::Confirm), None);
    }

    /// In every state and both languages the text ends above the buttons, no button leaves the window or overlaps
    /// another, and each is found where it is drawn.
    #[test]
    fn every_state_fits_the_window() {
        let fonts = crate::ui::reference::fonts();
        let window = crate::ui::pet_page::OPTIONS;
        for language in [Language::Korean, Language::English] {
            for (name, view) in states() {
                let places = layout(&actions(&view), window);
                let top = places.iter().fold(window.y + window.h, |t, r| t.min(r.y));
                let (last, style, y) = wrapped(&fonts, &view, language, window).pop().unwrap();
                let bottom = y + fonts.line_height(style.face, style.size);
                assert!(
                    bottom <= top,
                    "{name} {language:?}: {last} {bottom} > {top}"
                );
                for (i, r) in places.iter().enumerate() {
                    let middle = (r.x + r.w / 2.0, r.y + r.h / 2.0);
                    assert_eq!(hit(&view, window, middle), Some(i));
                    assert!(window.contains((r.x, r.y)));
                    assert!(window.contains((r.x + r.w, r.y + r.h)));
                }
                if language == Language::English {
                    let korean = |s: &str| s.chars().any(|c| ('가'..='힣').contains(&c));
                    let texts = lines(&view, language).into_iter().map(|l| l.0);
                    let titles = actions(&view).into_iter().map(|a| language.s(title(a)));
                    for text in texts.chain(titles) {
                        // The sample date is the shell's, not a translated text.
                        assert!(!korean(&text) || text.contains("2027"), "{text}");
                    }
                }
            }
        }
    }
}
