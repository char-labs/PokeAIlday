//! macOS `GitHubPetCoordinator`: keeps the GitHub profile pet in step with the party's lead. One device login,
//! then every change of what the GIF shows is published after a quiet minute. It runs on one worker: `handle` takes
//! what happened, `tick` runs what is due at `deadline`, and `Host::show` hands the screen its state.

use super::api::{Client, DeviceCode, Error, Mode, Outcome, TokenStore, Transport};
use super::gif::Look;
use super::readme;
use crate::analytics::{Event as Record, Value};
use crate::l10n::Language;
use serde::{Deserialize, Serialize};

/// How long the pet must stay the same before it is published, so a run of level-ups makes one commit.
const QUIET: i64 = 60;
/// Retries of one picture, `QUIET` apart; then only a change, the user, a connection that came back or a relaunch
/// tries again (2026-12-23 user decision: no endless retries).
const MAX_RETRIES: u32 = 3;
/// While the user makes the profile repository or installs the app in the browser, it is looked for this often.
const SETUP_CHECK: i64 = 5;
/// 10 minutes of checks; after that 「다시 확인」 or coming back to the app starts them again.
const SETUP_CHECKS: u32 = 120;
const INSTALLATIONS: &str = "https://github.com/settings/installations";

/// The retries of `Failed` that are over.
const GAVE_UP: u32 = MAX_RETRIES + 1;

/// What the GIF shows of the lead (`PublicPet`); the nickname stays private.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Pet {
    pub species: String,
    pub form: Option<String>,
    pub shiny: bool,
    /// Some species' pictures differ between male and female.
    #[serde(default)]
    pub female: bool,
    pub level: u32,
    pub korean: bool,
}

impl Pet {
    fn language(&self) -> Language {
        if self.korean {
            Language::Korean
        } else {
            Language::English
        }
    }
}

/// Everything the GIF shows. A new app version checks its GIF once, since it may draw the pet differently.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Shown {
    pub pet: Pet,
    pub look: Look,
    version: String,
    branch: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
enum Failure {
    TakenOver,
    Forbidden,
    Other,
    /// Not tried again by itself.
    GaveUp,
}

impl Failure {
    fn text(self) -> &'static str {
        match self {
            Failure::TakenOver => "다른 기기에서 연결해서 자동 반영을 껐어요.",
            Failure::Forbidden => "저장소에 쓸 수 없어요. 브랜치 보호 설정을 확인해 주세요.",
            Failure::Other => "반영하지 못했어요. 잠시 뒤 다시 해 볼게요.",
            Failure::GaveUp => "반영하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.",
        }
    }
}

/// `state.json`: what this PC remembers besides the tokens.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    /// This PC's random ID, made once: it names nobody, only tells the last connected device apart in the README.
    owner: String,
    login: Option<String>,
    published: Option<Shown>,
    last_published: Option<i64>,
    failure: Option<Failure>,
    auto: bool,
    /// Another device publishes the pet; 자동 반영 is off meanwhile.
    taken_over: bool,
    /// The README has no pet: taken off in the app, or found deleted on GitHub.
    off_readme: bool,
    mini: bool,
    scale: u8,
}

impl Settings {
    /// `analyticsStatus`: where this PC stands, sent with every event.
    pub fn analytics_status(&self) -> &'static str {
        if self.login.is_none() {
            "none"
        } else if self.published.is_none() || self.off_readme {
            "connected"
        } else if self.auto {
            "published"
        } else {
            "paused"
        }
    }
}

impl Default for Settings {
    fn default() -> Settings {
        Settings {
            owner: crate::analytics::new_uuid().to_lowercase(),
            login: None,
            published: None,
            last_published: None,
            failure: None,
            auto: true,
            taken_over: false,
            off_readme: false,
            mini: false,
            scale: 2,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub enum Status {
    #[default]
    Disconnected,
    WaitingForCode(String),
    NeedsProfileRepo(String),
    NeedsInstall(String),
    Connected,
    /// 연결 해제 was pressed while connected: keep or remove the profile pet first.
    ConfirmingDisconnect,
    Working,
}

/// What the GitHub window draws. `failure` and `message` are Korean source texts.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct View {
    /// False when this build has no GitHub App Client ID: only 「GIF로 저장」 works then.
    pub available: bool,
    pub status: Status,
    /// The connected account, or the one just disconnected while its app installation can be removed on GitHub.
    pub login: String,
    pub uninstall: bool,
    pub last_published: Option<String>,
    pub failure: Option<&'static str>,
    pub message: Option<&'static str>,
    /// The Pokémon on the profile while the first of the party is fainted.
    pub stand_in: Option<String>,
    pub auto: bool,
    pub mini: bool,
    pub scale: u8,
}

/// The GitHub window's buttons.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Connect,
    CopyCode,
    Recheck,
    PublishNow,
    Auto(bool),
    Mini(bool),
    Scale(u8),
    ViewProfile,
    SaveGif,
    Remove,
    Disconnect,
    RemovePetAndDisconnect,
    KeepPetAndDisconnect,
    CancelDisconnect,
    UninstallApp,
}

pub enum Event {
    /// The lead and the desktop pet's 이름 표시 and 경험치 표시, which the README pet follows. `stand_in`: the lead's
    /// name while the first of the party is fainted.
    Pet {
        pet: Option<Pet>,
        stand_in: Option<String>,
        shows_name: bool,
        shows_level: bool,
    },
    Pressed(Action),
    /// The user came back to the app, perhaps from the browser.
    Returned,
    NetworkChanged,
}

/// The shell's side.
pub trait Host {
    fn now(&self) -> i64;
    /// `at` as the local date and time in the app's language.
    fn local_time(&self, at: i64, korean: bool) -> String;
    fn render(&mut self, shown: &Shown) -> Option<Vec<u8>>;
    fn copy(&mut self, text: &str);
    fn open(&mut self, link: &str);
    /// Asks where to save the GIF; None when the user cancelled, false when writing failed.
    fn save_gif(&mut self, gif: &[u8]) -> Option<bool>;
    fn store(&mut self, settings: &Settings);
    fn show(&mut self, view: View);
    /// Product analytics (spec 2026-12-23-github-pet-analytics) with `analytics_status` after the change; never the
    /// login, the repository or an error's text.
    fn record(&mut self, status: &'static str, event: Record);
}

struct Poll {
    code: DeviceCode,
    interval: i64,
    next: i64,
}

struct Scheduled {
    shown: Shown,
    at: i64,
    /// `FirstOrManual` only for retrying one of those, so its README block still gets there.
    mode: Mode,
}

/// The picture that failed to publish and how many times in a row.
struct Failed {
    shown: Shown,
    count: u32,
    offline: bool,
}

pub struct Coordinator<T, S, H> {
    client: Option<Client<T>>,
    tokens: S,
    pub host: H,
    settings: Settings,
    status: Status,
    message: Option<&'static str>,
    uninstall: Option<String>,
    version: String,
    pet: Option<Pet>,
    stand_in: Option<String>,
    shows_name: bool,
    shows_level: bool,
    scheduled: Option<Scheduled>,
    failed: Option<Failed>,
    poll: Option<Poll>,
    /// The next check for the profile repository or the installation, and how many are left.
    setup: Option<(i64, u32)>,
    /// The last GIF drawn, so the setup checks do not draw the same one again.
    rendered: Option<(Shown, Vec<u8>)>,
}

/// What asked for a publish.
#[derive(Clone, Copy, PartialEq, Eq)]
enum By {
    Clock,
    /// A press, which may open GitHub's page for the next step.
    User,
    /// A setup check, which leaves the screen alone until something changed.
    Setup,
}

fn trigger(mode: Mode) -> &'static str {
    match mode {
        Mode::Automatic => "automatic",
        Mode::FirstOrManual => "manual",
    }
}

const OFFLINE: &str = "GitHub에 연결하지 못했어요. 인터넷 연결을 확인해 주세요.";

impl<T: Transport, S: TokenStore, H: Host> Coordinator<T, S, H> {
    /// `client` is None in a build without the Client ID, which turns everything but the GIF off.
    pub fn new(
        client: Option<Client<T>>,
        tokens: S,
        mut host: H,
        stored: Option<Settings>,
        version: &str,
    ) -> Self {
        let settings = stored.unwrap_or_else(|| {
            let fresh = Settings::default();
            // The ID must be the same next time.
            host.store(&fresh);
            fresh
        });
        let connected = client.is_some() && settings.login.is_some() && tokens.load().is_some();
        let new = Coordinator {
            client,
            tokens,
            host,
            settings,
            status: if connected {
                Status::Connected
            } else {
                Status::Disconnected
            },
            message: None,
            uninstall: None,
            version: version.to_owned(),
            pet: None,
            stand_in: None,
            shows_name: true,
            shows_level: true,
            scheduled: None,
            failed: None,
            poll: None,
            setup: None,
            rendered: None,
        };
        let mut new = new;
        new.show();
        new
    }

    /// When `tick` has something to do; None while only events can bring work.
    pub fn deadline(&self) -> Option<i64> {
        let poll = self.poll.as_ref().map(|p| p.next.min(p.code.expiry));
        // An open question waits for its answer first.
        let publish = self
            .scheduled
            .as_ref()
            .filter(|_| self.status == Status::Connected)
            .map(|s| s.at);
        let setup = self.setup.map(|s| s.0);
        poll.into_iter().chain(publish).chain(setup).min()
    }

    pub fn tick(&mut self) {
        let now = self.host.now();
        if self
            .poll
            .as_ref()
            .is_some_and(|p| now >= p.next.min(p.code.expiry))
        {
            self.poll_login(now);
        }
        if self.status == Status::Connected
            && let Some(due) = self.scheduled.take_if(|s| now >= s.at)
        {
            self.publish(due.mode, By::Clock);
        }
        if let Some((_, left)) = self.setup.filter(|s| now >= s.0) {
            self.check_setup(left - 1);
        }
        self.show();
    }

    pub fn handle(&mut self, event: Event) {
        match event {
            Event::Pet {
                pet,
                stand_in,
                shows_name,
                shows_level,
            } => {
                (self.pet, self.stand_in) = (pet, stand_in);
                (self.shows_name, self.shows_level) = (shows_name, shows_level);
                self.schedule();
            }
            Event::NetworkChanged => {
                // Only a connection that was lost starts the retries again.
                if self
                    .failed
                    .take_if(|f| f.offline && f.count >= GAVE_UP)
                    .is_none()
                {
                    return;
                }
                self.schedule();
            }
            Event::Returned => match self.status {
                Status::NeedsProfileRepo(_) | Status::NeedsInstall(_) => {
                    self.check_setup(SETUP_CHECKS);
                }
                _ => return,
            },
            Event::Pressed(action) => self.press(action),
        }
        self.show();
    }

    fn press(&mut self, action: Action) {
        match action {
            Action::Connect => self.connect(),
            Action::CopyCode => {
                if let Status::WaitingForCode(code) = &self.status {
                    self.host.copy(code);
                    self.message = Some("코드를 복사했어요.");
                }
            }
            Action::Recheck | Action::PublishNow => self.publish(Mode::FirstOrManual, By::User),
            // Turning it on while another device publishes takes the profile back, or the next one would stop again.
            Action::Auto(true) if self.settings.taken_over => {
                self.publish(Mode::FirstOrManual, By::User);
            }
            Action::Auto(on) => {
                self.settings.auto = on;
                self.store();
                self.record_auto(on, "user");
                self.scheduled = None;
                self.failed = None;
                self.schedule();
            }
            Action::Mini(on) => {
                self.settings.mini = on;
                self.store();
                self.schedule();
            }
            Action::Scale(scale) => {
                if (1..=2).contains(&scale) {
                    self.settings.scale = scale;
                    self.store();
                    self.schedule();
                }
            }
            Action::ViewProfile => {
                if let Some(login) = &self.settings.login {
                    self.host.open(&format!("https://github.com/{login}"));
                }
            }
            Action::SaveGif => self.save_gif(),
            Action::Remove => {
                let Some(outcome) = self.remove() else { return };
                // Off, or the next change would put the GIF back without its README block.
                self.settings.auto = false;
                self.settings.taken_over = false;
                self.settings.published = None;
                if matches!(outcome, Outcome::Published | Outcome::Unchanged) {
                    self.settings.off_readme = true;
                    self.record_removal("app");
                }
                self.record_removal_failure(&outcome);
                self.apply(&outcome, Mode::FirstOrManual, &Status::Working, true, false);
                if outcome == Outcome::Published {
                    self.message = Some("제거해도 지난 커밋에는 남아요.");
                }
            }
            Action::Disconnect => {
                self.message = None;
                if self.status == Status::Connected {
                    self.status = Status::ConfirmingDisconnect;
                } else {
                    self.forget(false);
                }
            }
            Action::CancelDisconnect => {
                if self.status == Status::ConfirmingDisconnect {
                    self.status = Status::Connected;
                }
            }
            Action::KeepPetAndDisconnect => self.forget(false),
            Action::RemovePetAndDisconnect => {
                let Some(outcome) = self.remove() else { return };
                // Unchanged: the user had already taken it off the profile.
                if matches!(outcome, Outcome::Published | Outcome::Unchanged) {
                    self.settings.off_readme = true;
                    self.record_removal("disconnect");
                    self.forget(true);
                } else {
                    // Still connected, so the user can try again.
                    self.record_removal_failure(&outcome);
                    self.apply(&outcome, Mode::FirstOrManual, &Status::Working, true, false);
                    if self.status == Status::Connected {
                        self.message = Some("펫을 지우지 못해서 연결은 그대로 두었어요.");
                    }
                }
            }
            Action::UninstallApp => self.host.open(INSTALLATIONS),
        }
    }

    fn connect(&mut self) {
        if self.client.is_none() {
            return;
        }
        self.record("github_pet_connect_started", Vec::new());
        let Some(client) = &self.client else { return };
        self.poll = None;
        self.setup = None;
        self.message = None;
        self.uninstall = None;
        self.status = Status::Working;
        let view = self.view();
        self.host.show(view);
        let now = self.host.now();
        match client.start_device_login(now) {
            Ok(code) => {
                self.host.copy(&code.user_code);
                self.host.open(&code.verification_url);
                self.status = Status::WaitingForCode(code.user_code.clone());
                self.poll = Some(Poll {
                    interval: code.interval,
                    next: now + code.interval,
                    code,
                });
            }
            Err(error) => self.login_failed(error),
        }
    }

    fn poll_login(&mut self, now: i64) {
        let (Some(client), Some(mut poll)) = (&self.client, self.poll.take()) else {
            return;
        };
        let answer = if now >= poll.code.expiry {
            Err(Error::Expired)
        } else {
            client.poll_token(&poll.code, now)
        };
        match answer {
            // A dropped connection does not end the login: the code stays good until it expires.
            Err(Error::AuthorizationPending | Error::Offline | Error::Http(500..)) => {
                poll.next = now + poll.interval;
                self.poll = Some(poll);
            }
            Err(Error::SlowDown) => {
                poll.interval += 5;
                poll.next = now + poll.interval;
                self.poll = Some(poll);
            }
            Err(error) => self.login_failed(error),
            Ok(tokens) => match client.login(&tokens.access) {
                Ok(login) if self.tokens.save(&tokens) => {
                    self.settings.login = Some(login);
                    self.store();
                    self.record("github_pet_connected", Vec::new());
                    self.publish(Mode::FirstOrManual, By::User);
                }
                Ok(_) => self.login_failed(Error::Malformed),
                Err(error) => self.login_failed(error),
            },
        }
    }

    fn login_failed(&mut self, error: Error) {
        self.status = Status::Disconnected;
        self.message = Some(match error {
            Error::Expired => "코드 시간이 지났어요. 다시 연결해 주세요.",
            Error::Denied => "GitHub에서 연결을 거절했어요.",
            _ => OFFLINE,
        });
        let reason = match error {
            Error::Expired => "expired",
            Error::Denied => "denied",
            _ => "network",
        };
        self.record(
            "github_pet_connect_failed",
            vec![("connectFailure", reason.into())],
        );
    }

    fn gave_up(&self, shown: &Shown) -> bool {
        self.failed
            .as_ref()
            .is_some_and(|f| f.shown == *shown && f.count >= GAVE_UP)
    }

    fn shown(&self) -> Option<Shown> {
        Some(Shown {
            pet: self.pet.clone()?,
            look: Look {
                mini: self.settings.mini,
                scale: self.settings.scale,
                shows_name: self.shows_name,
                shows_level: self.shows_level,
            },
            version: self.version.clone(),
            branch: Some(readme::BRANCH.into()),
        })
    }

    /// A change of what the GIF shows waits out the quiet period; a newer change restarts the wait, but another
    /// report of the same state does not.
    fn schedule(&mut self) {
        if !self.settings.auto || self.status != Status::Connected {
            return;
        }
        let current = self.shown();
        if self.scheduled.as_ref().map(|s| &s.shown) == current.as_ref() {
            return;
        }
        let mode = self.scheduled.take().map_or(Mode::Automatic, |s| s.mode);
        if let Some(shown) = current
            && !self.gave_up(&shown)
            && (mode == Mode::FirstOrManual || self.settings.published.as_ref() != Some(&shown))
        {
            let at = self.host.now() + QUIET;
            self.scheduled = Some(Scheduled { shown, at, mode });
        }
    }

    fn waits_for_setup(&self) -> bool {
        matches!(
            self.status,
            Status::NeedsProfileRepo(_) | Status::NeedsInstall(_)
        )
    }

    /// macOS `waitForSetup`: looks now, and again while GitHub still asks for a step.
    fn check_setup(&mut self, left: u32) {
        self.publish(Mode::FirstOrManual, By::Setup);
        self.setup =
            (left > 0 && self.waits_for_setup()).then(|| (self.host.now() + SETUP_CHECK, left));
    }

    fn publish(&mut self, mode: Mode, by: By) {
        let Some(shown) = self.shown().filter(|_| self.client.is_some()) else {
            // An empty party has nothing to publish yet; the login stands.
            if self.settings.login.is_some() {
                self.status = Status::Connected;
            }
            return;
        };
        let previous = self.status.clone();
        self.scheduled = None;
        self.setup = None;
        if mode == Mode::FirstOrManual && by != By::Setup {
            self.message = None;
            self.status = Status::Working;
            let view = self.view();
            self.host.show(view);
        }
        let drawn = self.rendered.take().filter(|r| r.0 == shown);
        let Some(gif) = drawn.map(|r| r.1).or_else(|| self.host.render(&shown)) else {
            self.status = Status::Connected;
            self.message = Some("GIF를 만들지 못했어요.");
            return;
        };
        let Some(client) = &self.client else { return };
        let now = self.host.now();
        let outcome = client.publish(
            &mut self.tokens,
            &self.settings.owner,
            &gif,
            shown.pet.language(),
            mode,
            now,
        );
        // A network error, which the next check may not meet.
        if by == By::Setup && matches!(outcome, Outcome::Failed(_)) {
            self.rendered = Some((shown, gif));
            return;
        }
        if by == By::User {
            self.failed = None;
        }
        if let Outcome::Failed(error) = &outcome {
            let before = self.failed.take().filter(|f| f.shown == shown);
            self.failed = Some(Failed {
                shown: shown.clone(),
                // Another try cannot change a refused write.
                count: if *error == Error::Forbidden {
                    GAVE_UP
                } else {
                    before.map_or(1, |f| f.count + 1)
                },
                offline: *error == Error::Offline,
            });
        }
        if matches!(outcome, Outcome::Published | Outcome::Unchanged) {
            self.failed = None;
            let was_off = self.settings.published.is_none() || self.settings.off_readme;
            let shows = client.readme_shows_pet.get().unwrap_or(true);
            self.settings.published = Some(shown.clone());
            self.settings.off_readme = !shows;
            if !shows && !was_off {
                self.record_removal("readme");
            }
            // An unchanged GIF counts when it brings the pet back, as after a reconnect.
            if shows && (outcome == Outcome::Published || was_off) {
                self.record(
                    "github_pet_published",
                    vec![
                        ("trigger", trigger(mode).into()),
                        ("newlyShown", was_off.into()),
                        ("readmeMini", shown.look.mini.into()),
                        ("readmeScale", i64::from(shown.look.scale).into()),
                    ],
                );
            }
            // This PC owns the profile pet again, so it follows the pet again.
            if mode == Mode::FirstOrManual && self.settings.taken_over {
                self.settings.taken_over = false;
                self.settings.auto = true;
            }
        }
        let retrying = self.settings.auto && !self.gave_up(&shown);
        if let Outcome::Failed(error) = &outcome
            && !retrying
        {
            self.record_failure(error, trigger(mode));
        }
        self.apply(&outcome, mode, &previous, by != By::Clock, retrying);
        if self.waits_for_setup() {
            // The GIF is only worth keeping while the checks go on.
            self.rendered = Some((shown.clone(), gif));
            if by == By::User {
                self.setup = Some((self.host.now() + SETUP_CHECK, SETUP_CHECKS));
            }
        }
        if retrying && matches!(outcome, Outcome::Failed(_)) {
            self.scheduled = Some(Scheduled {
                shown,
                at: self.host.now() + QUIET,
                mode,
            });
        }
    }

    fn remove(&mut self) -> Option<Outcome> {
        self.client.as_ref()?;
        self.scheduled = None;
        self.message = None;
        self.status = Status::Working;
        let view = self.view();
        self.host.show(view);
        let now = self.host.now();
        Some(self.client.as_ref()?.remove(&mut self.tokens, now))
    }

    /// `previous`: the state before, so a step GitHub still asks for neither opens its page (`may_open`) nor counts a
    /// second time. `retrying`: a failure will be tried again by itself.
    fn apply(
        &mut self,
        outcome: &Outcome,
        mode: Mode,
        previous: &Status,
        may_open: bool,
        retrying: bool,
    ) {
        self.status = Status::Connected;
        match outcome {
            Outcome::Published | Outcome::Unchanged => {
                self.settings.failure = None;
                let published = *outcome == Outcome::Published;
                if published {
                    self.settings.last_published = Some(self.host.now());
                }
                // GitHub's server and the browser each keep the old picture for up to 5 minutes.
                if mode == Mode::FirstOrManual {
                    self.message = published.then_some("새 그림은 최대 10분 뒤에 프로필에 보여요.");
                }
            }
            Outcome::TakenOver => {
                self.settings.taken_over = true;
                self.settings.auto = false;
                self.settings.failure = Some(Failure::TakenOver);
                self.message = None;
                self.record_auto(false, "anotherMac");
            }
            Outcome::NeedsReconnect => {
                self.settings.login = None;
                self.status = Status::Disconnected;
                self.message = Some("GitHub 연결이 끊겼어요. 다시 연결해 주세요.");
                self.record_disconnect("expired", false);
            }
            Outcome::NeedsProfileRepo(login) => {
                self.status = Status::NeedsProfileRepo(login.clone());
                let changed = self.status != *previous;
                if changed {
                    self.record_setup("profileRepo", mode);
                }
                if changed && may_open {
                    self.host.open(&format!(
                        "https://github.com/new?name={login}&visibility=public"
                    ));
                }
            }
            Outcome::NeedsInstall(login) => {
                self.status = Status::NeedsInstall(login.clone());
                let changed = self.status != *previous;
                if changed {
                    self.record_setup("install", mode);
                }
                if changed && may_open {
                    self.host
                        .open("https://github.com/apps/pokeailday/installations/new");
                }
            }
            Outcome::Failed(error) => {
                self.settings.failure = Some(if *error == Error::Forbidden {
                    Failure::Forbidden
                } else if retrying {
                    Failure::Other
                } else {
                    Failure::GaveUp
                });
            }
        }
        self.store();
    }

    /// Forgets the login on this PC. The app installation stays on GitHub, which only the user can remove there.
    fn forget(&mut self, pet_removed: bool) {
        self.tokens.delete();
        self.poll = None;
        self.setup = None;
        self.rendered = None;
        self.scheduled = None;
        self.uninstall = self.settings.login.take();
        self.settings.published = None;
        self.settings.last_published = None;
        self.settings.failure = None;
        self.settings.off_readme = false;
        self.failed = None;
        self.store();
        self.record_disconnect("user", pet_removed);
        self.status = Status::Disconnected;
        self.message = Some(if pet_removed {
            "프로필에서 펫을 지웠어요. 지난 커밋에는 남아요."
        } else {
            "프로필의 펫은 그대로 남아 있어요. 다시 연결해 「프로필에서 제거」로 지울 수 있어요."
        });
    }

    fn save_gif(&mut self) {
        let Some(shown) = self.shown() else { return };
        let Some(gif) = self.host.render(&shown) else {
            self.message = Some("GIF를 만들지 못했어요.");
            return;
        };
        match self.host.save_gif(&gif) {
            Some(true) => {
                self.record("github_pet_gif_saved", Vec::new());
                self.host.copy(&readme::image(shown.pet.language(), &gif));
                self.message =
                    Some("GIF를 프로필 저장소에 올리고, 복사한 줄을 README에 붙여 넣어 주세요.");
            }
            Some(false) => self.message = Some("GIF를 저장하지 못했어요."),
            None => {}
        }
    }

    fn store(&mut self) {
        self.host.store(&self.settings);
    }

    fn record(&mut self, name: &'static str, properties: Vec<(&'static str, Value)>) {
        self.host.record(
            self.settings.analytics_status(),
            Record::new(name, properties),
        );
    }

    fn record_setup(&mut self, need: &'static str, mode: Mode) {
        self.record(
            "github_pet_setup_needed",
            vec![
                ("setupNeed", need.into()),
                ("trigger", trigger(mode).into()),
            ],
        );
    }

    fn record_failure(&mut self, error: &Error, trigger: &'static str) {
        let reason = match error {
            Error::Forbidden => "forbidden",
            Error::Conflict => "conflict",
            Error::Http(_) => "http",
            _ => "network",
        };
        let mut properties = vec![
            ("trigger", trigger.into()),
            ("publishFailure", reason.into()),
        ];
        if let Error::Http(status) = error {
            properties.push(("httpStatus", i64::from(*status).into()));
        }
        self.record("github_pet_publish_failed", properties);
    }

    fn record_removal_failure(&mut self, outcome: &Outcome) {
        if let Outcome::Failed(error) = outcome {
            self.record_failure(error, "remove");
        }
    }

    fn record_removal(&mut self, from: &'static str) {
        self.record("github_pet_removed", vec![("removedFrom", from.into())]);
    }

    fn record_disconnect(&mut self, reason: &'static str, pet_removed: bool) {
        self.record(
            "github_pet_disconnected",
            vec![
                ("disconnectReason", reason.into()),
                ("petRemoved", pet_removed.into()),
            ],
        );
    }

    fn record_auto(&mut self, on: bool, reason: &'static str) {
        self.record(
            "github_pet_auto_publish_changed",
            vec![("enabled", on.into()), ("autoPublishReason", reason.into())],
        );
    }

    fn view(&self) -> View {
        let connected = self.status == Status::Connected;
        let korean = self.pet.as_ref().is_none_or(|p| p.korean);
        View {
            available: self.client.is_some(),
            status: self.status.clone(),
            login: self
                .settings
                .login
                .clone()
                .or_else(|| self.uninstall.clone())
                .unwrap_or_default(),
            uninstall: self.uninstall.is_some() && self.settings.login.is_none(),
            last_published: self
                .settings
                .last_published
                .map(|at| self.host.local_time(at, korean)),
            failure: self
                .settings
                .failure
                .filter(|_| connected)
                .map(Failure::text),
            message: self.message,
            stand_in: self.stand_in.clone(),
            auto: self.settings.auto,
            mini: self.settings.mini,
            scale: self.settings.scale,
        }
    }

    fn show(&mut self) {
        let view = self.view();
        self.host.show(view);
    }
}

#[cfg(test)]
mod tests {
    use super::super::api::tests::{Fake, Memory, granted, tokens};
    use super::*;
    use serde_json::json;

    #[derive(Default)]
    struct Desk {
        now: i64,
        copied: Vec<String>,
        opened: Vec<String>,
        rendered: Vec<String>,
        stored: Option<Settings>,
        views: Vec<View>,
        events: Vec<(&'static str, Record)>,
        save: Option<bool>,
    }

    impl Host for Desk {
        fn now(&self) -> i64 {
            self.now
        }
        fn local_time(&self, at: i64, korean: bool) -> String {
            format!("{at}{}", if korean { "" } else { "en" })
        }
        fn render(&mut self, s: &Shown) -> Option<Vec<u8>> {
            let name = format!(
                "{}-{}{}{}@{}",
                s.pet.species,
                s.pet.level,
                if s.look.mini { "-mini" } else { "" },
                if s.look.shows_name { "" } else { "-noname" },
                s.look.scale
            );
            self.rendered.push(name.clone());
            Some(format!("GIF89a\u{1}\u{1}{name}").into_bytes())
        }
        fn copy(&mut self, text: &str) {
            self.copied.push(text.into());
        }
        fn open(&mut self, link: &str) {
            self.opened.push(link.into());
        }
        fn save_gif(&mut self, _: &[u8]) -> Option<bool> {
            self.save
        }
        fn store(&mut self, settings: &Settings) {
            self.stored = Some(settings.clone());
        }
        fn show(&mut self, view: View) {
            self.views.push(view);
        }
        fn record(&mut self, status: &'static str, event: Record) {
            self.events.push((status, event));
        }
    }

    type Tested<'a> = Coordinator<&'a Fake, Memory, Desk>;

    fn connected<'a>(fake: &'a Fake, stored: Option<Settings>, version: &str) -> Tested<'a> {
        let settings = stored.unwrap_or(Settings {
            login: Some("me".into()),
            ..Settings::default()
        });
        Coordinator::new(
            Some(client(fake)),
            tokens(1, 1_000_000),
            Desk::default(),
            Some(settings),
            version,
        )
    }

    fn client(fake: &Fake) -> Client<&Fake> {
        Client {
            client_id: "id".into(),
            transport: fake,
            readme_shows_pet: Default::default(),
        }
    }

    fn pet(species: &str, level: u32) -> Event {
        named(species, level, true)
    }

    fn named(species: &str, level: u32, shows_name: bool) -> Event {
        Event::Pet {
            pet: Some(Pet {
                species: species.into(),
                form: None,
                shiny: false,
                female: false,
                level,
                korean: true,
            }),
            stand_in: None,
            shows_name,
            shows_level: true,
        }
    }

    /// Lets `seconds` pass, running what falls due as the worker does.
    fn pass(c: &mut Tested, seconds: i64) {
        let end = c.host.now + seconds;
        while let Some(at) = c.deadline().filter(|at| *at <= end) {
            c.host.now = c.host.now.max(at);
            c.tick();
        }
        c.host.now = end;
    }

    fn view<'a>(c: &'a Tested) -> &'a View {
        c.host.views.last().unwrap()
    }

    #[test]
    fn only_the_last_of_rapid_changes_is_published_after_a_quiet_minute() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        for level in 5..8 {
            c.handle(pet("Pikachu", level));
            pass(&mut c, 30);
        }
        assert!(c.host.rendered.is_empty());
        // The same pet reported again does not postpone it.
        c.handle(pet("Pikachu", 7));
        pass(&mut c, 30);
        assert_eq!(c.host.rendered, ["Pikachu-7@2"]);
        c.handle(pet("Pikachu", 7));
        assert_eq!(c.deadline(), None);
        // Back to the published state within the minute: nothing to do.
        c.handle(pet("Pikachu", 8));
        c.handle(pet("Pikachu", 7));
        assert_eq!(c.deadline(), None);
    }

    #[test]
    fn legacy_connection_publishes_once_even_at_the_same_version() {
        let fake = Fake::default();
        let mut first = connected(&fake, None, "1");
        first.handle(pet("Pikachu", 5));
        pass(&mut first, 60);
        let mut json = serde_json::to_value(first.host.stored.as_ref().unwrap()).unwrap();
        json["published"].as_object_mut().unwrap().remove("branch");
        let mut stored: Settings = serde_json::from_value(json).unwrap();
        for (enabled, expected) in [(false, 0), (true, 1), (true, 0)] {
            stored.auto = enabled;
            let mut c = connected(&fake, Some(stored), "1");
            c.handle(pet("Pikachu", 5));
            pass(&mut c, 60);
            assert_eq!(c.host.rendered.len(), expected);
            stored = c.settings;
        }
    }

    #[test]
    fn the_look_and_the_app_version_publish_again() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        pass(&mut c, 60);
        c.handle(Event::Pressed(Action::Mini(true)));
        pass(&mut c, 60);
        c.handle(Event::Pressed(Action::Scale(1)));
        c.handle(Event::Pressed(Action::Scale(3)));
        pass(&mut c, 60);
        let stored = c.host.stored.clone();
        // The name was switched off while the app was closed.
        let mut c2 = connected(&fake, stored.clone(), "1");
        c2.handle(named("Pikachu", 5, false));
        pass(&mut c2, 60);
        assert_eq!(
            c.host.rendered[1..],
            ["Pikachu-5-mini@2", "Pikachu-5-mini@1"]
        );
        assert_eq!(c2.host.rendered, ["Pikachu-5-mini-noname@1"]);
        for (version, expected) in [("1", 0), ("2", 1)] {
            let mut c = connected(&fake, stored.clone(), version);
            c.handle(pet("Pikachu", 5));
            pass(&mut c, 60);
            assert_eq!(c.host.rendered.len(), expected);
        }
    }

    /// macOS 703359da: three retries a minute apart, then nothing until something changes.
    #[test]
    fn a_failed_publish_is_retried_three_times_and_then_stops() {
        let fake = Fake::default();
        *fake.offline.borrow_mut() = true;
        let mut c = connected(&fake, None, "1");
        // A network change with nothing waiting is no reason to publish.
        c.handle(Event::NetworkChanged);
        assert_eq!(c.deadline(), None);
        c.handle(pet("Pikachu", 5));
        for tries in 1..=4 {
            assert_eq!(c.deadline(), Some(tries * QUIET));
            pass(&mut c, QUIET);
            let expected = if tries < 4 {
                Failure::Other
            } else {
                Failure::GaveUp
            };
            assert_eq!(view(&c).failure, Some(expected.text()));
        }
        assert_eq!(c.deadline(), None);
        assert_eq!(names(&c), ["github_pet_publish_failed"], "once, at the end");
        // The same picture is left alone, a new one is not, and neither is a connection that came back.
        c.handle(Event::Pressed(Action::Mini(true)));
        c.handle(Event::Pressed(Action::Mini(false)));
        assert_eq!(c.deadline(), None);
        c.handle(Event::NetworkChanged);
        assert!(c.deadline().is_some());
        *fake.offline.borrow_mut() = false;
        pass(&mut c, QUIET);
        assert_eq!(view(&c).failure, None);
        assert!(fake.files.borrow().contains_key(readme::GIF_PATH));
        c.handle(Event::NetworkChanged);
        assert_eq!(c.deadline(), None);
    }

    fn names(c: &Tested) -> Vec<&'static str> {
        c.host.events.iter().map(|e| e.1.name).collect()
    }

    /// macOS `GitHubPetCoordinatorTests`: use, a block deleted on GitHub, 자동 반영 off, removal and the end of the
    /// connection, each with the state after it.
    #[test]
    fn use_and_leaving_are_recorded_with_the_state_after() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        // The user deletes the block on GitHub; the next automatic update notices, once.
        fake.files
            .borrow_mut()
            .insert("README.md".into(), b"# Hi".to_vec());
        for level in 6..8 {
            c.handle(pet("Pikachu", level));
            pass(&mut c, QUIET);
        }
        c.handle(Event::Pressed(Action::PublishNow));
        c.handle(Event::Pressed(Action::Auto(false)));
        c.handle(Event::Pressed(Action::Remove));
        c.handle(Event::Pressed(Action::Disconnect));
        c.handle(Event::Pressed(Action::KeepPetAndDisconnect));
        let seen: Vec<_> = c.host.events.iter().map(|(s, e)| (e.name, *s)).collect();
        assert_eq!(
            seen,
            [
                ("github_pet_published", "published"),
                ("github_pet_removed", "connected"),
                ("github_pet_published", "published"),
                ("github_pet_auto_publish_changed", "paused"),
                ("github_pet_removed", "connected"),
                ("github_pet_disconnected", "none"),
            ]
        );
        let value = |i: usize, key: &str| c.host.events[i].1.property(key).cloned();
        assert_eq!(value(0, "newlyShown"), Some(true.into()));
        assert_eq!(value(0, "trigger"), Some("manual".into()));
        assert_eq!(value(1, "removedFrom"), Some("readme".into()));
        assert_eq!(value(2, "newlyShown"), Some(true.into()));
        assert_eq!(value(4, "removedFrom"), Some("app".into()));
        assert_eq!(value(5, "petRemoved"), Some(false.into()));
    }

    #[test]
    fn a_missing_installation_is_recorded_once() {
        let fake = Fake::default();
        *fake.installed.borrow_mut() = false;
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        pass(&mut c, 60);
        c.handle(Event::Pressed(Action::Recheck));
        assert_eq!(names(&c), ["github_pet_setup_needed"]);
        assert_eq!(c.host.opened.len(), 1);
    }

    /// A first publish that failed keeps its README block for the retry, without opening the browser by itself.
    #[test]
    fn a_failed_first_publish_still_adds_the_block_later() {
        let fake = Fake::default();
        *fake.offline.borrow_mut() = true;
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        *fake.offline.borrow_mut() = false;
        pass(&mut c, QUIET);
        assert!(fake.files.borrow().contains_key("README.md"));
        assert!(c.host.opened.is_empty());
    }

    #[test]
    fn auto_update_off_publishes_nothing_until_asked() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::Auto(false)));
        assert_eq!(c.deadline(), None);
        c.handle(Event::Pressed(Action::PublishNow));
        assert_eq!(c.host.rendered, ["Pikachu-5@2"]);
        assert!(c.host.views.iter().any(|v| v.status == Status::Working));
        assert_eq!(
            view(&c).message,
            Some("새 그림은 최대 10분 뒤에 프로필에 보여요.")
        );
    }

    /// Another device connected later: this one stops, also after a relaunch, until 자동 반영 takes the profile back.
    #[test]
    fn another_device_stops_updates_until_turned_on_again() {
        let fake = Fake::default();
        connected(&fake, None, "1").handle(pet("Eevee", 1));
        let mut other = connected(&fake, None, "1");
        other.handle(pet("Eevee", 1));
        other.handle(Event::Pressed(Action::PublishNow));
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        pass(&mut c, 60);
        let mut c = connected(&fake, c.host.stored.clone(), "1");
        assert!(!view(&c).auto);
        assert_eq!(view(&c).failure, Some(Failure::TakenOver.text()));
        c.handle(pet("Pikachu", 6));
        assert_eq!(c.deadline(), None);
        c.handle(Event::Pressed(Action::Auto(true)));
        assert!(view(&c).auto && view(&c).failure.is_none());
        c.handle(pet("Pikachu", 7));
        pass(&mut c, 60);
        assert_eq!(c.host.rendered, ["Pikachu-6@2", "Pikachu-7@2"]);
    }

    #[test]
    fn the_login_waits_for_the_code_and_then_publishes() {
        let fake = Fake::default();
        fake.token.borrow_mut().extend([
            json!({"error": "authorization_pending"}),
            json!({"error": "slow_down"}),
            granted(1),
        ]);
        let mut c = Coordinator::new(
            Some(client(&fake)),
            Memory(None),
            Desk::default(),
            None,
            "1",
        );
        assert!(fake.sent.borrow().is_empty(), "no network before 연결");
        c.handle(pet("Pikachu", 5));
        assert_eq!(c.deadline(), None);
        c.handle(Event::Pressed(Action::Connect));
        assert_eq!(view(&c).status, Status::WaitingForCode("ABCD-1234".into()));
        assert_eq!(c.host.copied, ["ABCD-1234"]);
        assert_eq!(c.host.opened, ["https://github.com/login/device"]);
        // 5 s, 5 s, then 10 s after the slow_down.
        pass(&mut c, 19);
        assert_eq!(view(&c).status, Status::WaitingForCode("ABCD-1234".into()));
        pass(&mut c, 1);
        assert_eq!(view(&c).status, Status::Connected);
        assert_eq!(view(&c).login, "me");
        assert_eq!(c.host.rendered, ["Pikachu-5@2"]);
    }

    #[test]
    fn an_expired_or_refused_code_says_so() {
        let fake = Fake::default();
        let start = |c: &mut Tested| c.handle(Event::Pressed(Action::Connect));
        let fresh = || {
            Coordinator::new(
                Some(client(&fake)),
                Memory(None),
                Desk::default(),
                None,
                "1",
            )
        };
        let mut c = fresh();
        start(&mut c);
        // Offline while waiting: the code stays good until its end.
        *fake.offline.borrow_mut() = true;
        pass(&mut c, 899);
        assert_eq!(view(&c).status, Status::WaitingForCode("ABCD-1234".into()));
        pass(&mut c, 1);
        assert_eq!(
            view(&c).message,
            Some("코드 시간이 지났어요. 다시 연결해 주세요.")
        );
        start(&mut c);
        assert_eq!(view(&c).message, Some(OFFLINE));
        *fake.offline.borrow_mut() = false;
        fake.token
            .borrow_mut()
            .push(json!({"error": "access_denied"}));
        let mut c = fresh();
        start(&mut c);
        pass(&mut c, 5);
        assert_eq!(view(&c).message, Some("GitHub에서 연결을 거절했어요."));
        assert_eq!(c.deadline(), None);
    }

    #[test]
    fn a_missing_installation_opens_its_page_once_and_is_checked_on_return() {
        let fake = Fake::default();
        *fake.installed.borrow_mut() = false;
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Returned);
        assert!(c.host.rendered.is_empty());
        c.handle(Event::Pressed(Action::PublishNow));
        c.handle(Event::Returned);
        assert_eq!(view(&c).status, Status::NeedsInstall("me".into()));
        assert_eq!(c.host.opened.len(), 1);
        *fake.installed.borrow_mut() = true;
        c.handle(Event::Returned);
        assert_eq!(view(&c).status, Status::Connected);
        assert_eq!(c.deadline(), None);
    }

    /// macOS `anInstallationIsNoticedWithoutComingBackToTheApp`: every 5 seconds for 10 minutes, past a network
    /// error, without opening the browser again, showing 처리 중 or drawing the same GIF twice.
    #[test]
    fn an_installation_is_noticed_without_coming_back() {
        let fake = Fake::default();
        *fake.installed.borrow_mut() = false;
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        assert_eq!(c.deadline(), Some(SETUP_CHECK));
        let shown = c.host.views.len();
        pass(&mut c, 20);
        *fake.offline.borrow_mut() = true;
        pass(&mut c, 10);
        assert_eq!(view(&c).status, Status::NeedsInstall("me".into()));
        assert!(
            c.host.views[shown..]
                .iter()
                .all(|v| v.status != Status::Working)
        );
        *fake.offline.borrow_mut() = false;
        *fake.installed.borrow_mut() = true;
        pass(&mut c, SETUP_CHECK);
        assert_eq!(view(&c).status, Status::Connected);
        assert_eq!(view(&c).failure, None);
        assert_eq!(c.host.opened.len(), 1);
        assert_eq!(c.host.rendered.len(), 1);
        assert_eq!(c.deadline(), None);
    }

    /// macOS `disconnectingStopsLookingForTheInstallation`, and the end after 10 minutes.
    #[test]
    fn the_checks_stop_after_ten_minutes_or_a_disconnect() {
        let fake = Fake::default();
        *fake.installed.borrow_mut() = false;
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        pass(&mut c, 599);
        assert!(c.deadline().is_some());
        pass(&mut c, 1);
        assert_eq!(c.deadline(), None);
        c.handle(Event::Returned);
        assert!(c.deadline().is_some());
        c.handle(Event::Pressed(Action::Disconnect));
        assert_eq!(c.deadline(), None);
        assert_eq!(view(&c).status, Status::Disconnected);
    }

    #[test]
    fn disconnecting_asks_and_keeps_or_removes_the_pet() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        c.handle(pet("Pikachu", 6));
        c.handle(Event::Pressed(Action::Disconnect));
        assert_eq!(view(&c).status, Status::ConfirmingDisconnect);
        // The question is not answered by a publish falling due.
        assert_eq!(c.deadline(), None);
        c.handle(Event::Pressed(Action::CancelDisconnect));
        assert!(c.deadline().is_some());
        // GitHub cannot be reached: still connected.
        *fake.offline.borrow_mut() = true;
        c.handle(Event::Pressed(Action::RemovePetAndDisconnect));
        assert_eq!(view(&c).status, Status::Connected);
        assert_eq!(
            view(&c).message,
            Some("펫을 지우지 못해서 연결은 그대로 두었어요.")
        );
        *fake.offline.borrow_mut() = false;
        c.handle(Event::Pressed(Action::RemovePetAndDisconnect));
        assert!(!fake.files.borrow().contains_key(readme::GIF_PATH));
        assert!(view(&c).uninstall && view(&c).login == "me");
        assert!(c.tokens.0.is_none() && c.deadline().is_none());

        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        c.handle(Event::Pressed(Action::Disconnect));
        c.handle(Event::Pressed(Action::KeepPetAndDisconnect));
        assert_eq!(view(&c).status, Status::Disconnected);
        assert!(fake.files.borrow().contains_key(readme::GIF_PATH));
    }

    #[test]
    fn removing_turns_auto_update_off() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        c.handle(Event::Pressed(Action::Remove));
        assert_eq!(view(&c).message, Some("제거해도 지난 커밋에는 남아요."));
        assert!(!view(&c).auto && c.deadline().is_none());
    }

    #[test]
    fn without_a_client_id_only_the_gif_is_saved() {
        let mut c: Tested =
            Coordinator::new(None, tokens(1, 1_000_000), Desk::default(), None, "1");
        c.handle(pet("Pikachu", 5));
        for action in [Action::Connect, Action::PublishNow, Action::Remove] {
            c.handle(Event::Pressed(action));
        }
        assert!(!view(&c).available && c.host.rendered.is_empty());
        c.handle(Event::Pressed(Action::SaveGif));
        assert!(c.host.copied.is_empty(), "cancelled");
        c.host.save = Some(true);
        c.handle(Event::Pressed(Action::SaveGif));
        assert!(c.host.copied[0].starts_with("<div align=\"center\">"));
    }

    /// The stored state survives a round trip, and an older or partial file keeps its defaults.
    #[test]
    fn the_state_file_round_trips() {
        let fake = Fake::default();
        let mut c = connected(&fake, None, "1");
        c.handle(pet("Pikachu", 5));
        c.handle(Event::Pressed(Action::PublishNow));
        let stored = c.host.stored.clone().unwrap();
        let text = serde_json::to_string(&stored).unwrap();
        assert_eq!(serde_json::from_str::<Settings>(&text).unwrap(), stored);
        let partial: Settings = serde_json::from_str(r#"{"owner":"x"}"#).unwrap();
        assert!(partial.auto && partial.scale == 2 && partial.owner == "x");
    }
}
