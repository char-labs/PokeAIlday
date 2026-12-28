//! Nearby trade for the app: the `link::center` state lives here so a hidden panel keeps the trade, and its effects
//! run here: the TCP link and the mDNS advert and browse on their workers, the one wait as a coalesced timer, and
//! toasts. Workers post `WM_APP_LINK`; nothing here blocks the UI thread.
//!
//! As on macOS 0.4.2 the card stays advertised while the app runs (not while the session is locked) and requests
//! arrive outside the lobby; only an open, shown lobby looks for trainers. `Presence` is that state for one service.

use std::sync::{Arc, Mutex};

use pokeailday::battle::data::Data;
use pokeailday::link::center::{Center, Click, Cx, Effect, Invitations, Route};
use pokeailday::link::mdns::{self, Advert, Browser, Found, Peer, TRADE_SERVICE};
use pokeailday::link::message::{RequestFailure, TradeMessage, Trainer};
use pokeailday::link::net::{Busy, Event, Link};
use pokeailday::pokemon::Catalog;
use serde::Serialize;
use serde::de::DeserializeOwned;
use windows_sys::Win32::Foundation::HWND;
use windows_sys::Win32::UI::Shell::{NIF_INFO, NIM_MODIFY, NOTIFYICONDATAW, Shell_NotifyIconW};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    KillTimer, PostMessageW, SetCoalescableTimer, WM_APP,
};

use super::{App, unix_now};

/// A worker has news: a line, a dropped connection or a trainer found or gone.
pub(super) const WM_APP_LINK: u32 = WM_APP + 14;
pub(super) const TIMER_TRADE: usize = 6;

#[derive(Default)]
pub(super) struct Runtime {
    pub center: Center,
    /// The center got its ID seed (the first step makes it).
    seeded: bool,
    presence: Presence<TradeMessage>,
    /// Read when the trade screen first opens.
    tables: Option<(Catalog, Data)>,
    /// `NearbyInvitationLimit`, shared with the battle center.
    pub invitations: Invitations,
    /// The nearby notice in the tray balloon; any other balloon clears it.
    pub route: Option<Route>,
    /// The incoming request seen after the last step, to retire its notice once it is answered or gone.
    incoming: Option<String>,
}

/// The advert, the listener and the browse of one service, kept to what the center asks for
/// (`BonjourLink.setAdvertising`/`setBrowsing`/`setDiscoverable`).
pub(super) struct Presence<M> {
    link: Option<Link<M>>,
    advert: Option<Advert>,
    browser: Option<Browser>,
    found: Arc<Mutex<Vec<Found>>>,
    nearby: Vec<Peer>,
    /// The advertised card, from `Start` until `Stop`.
    me: Option<Trainer>,
    browsing: bool,
    /// `setAdvertising`: the card is shown to nearby trainers (설정's 근처 트레이너에게 내 카드 표시).
    advertising: bool,
}

impl<M> Default for Presence<M> {
    fn default() -> Self {
        Presence {
            link: None,
            advert: None,
            browser: None,
            found: Arc::default(),
            nearby: Vec::new(),
            me: None,
            browsing: false,
            advertising: true,
        }
    }
}

impl<M: Serialize + DeserializeOwned + Send + 'static> Presence<M> {
    pub fn link(&mut self) -> Option<&mut Link<M>> {
        self.link.as_mut()
    }

    pub fn start(&mut self, me: Trainer) {
        if self.me.as_ref() != Some(&me) {
            self.advert = None;
            self.browser = None;
        }
        self.me = Some(me);
    }

    pub fn browse(&mut self, on: bool) {
        self.browsing = on;
    }

    /// Takes effect at the next `sync`: hidden, the advert says goodbye while the listener stays for the
    /// sessions the player starts.
    pub fn set_advertising(&mut self, on: bool) {
        self.advertising = on;
    }

    /// Closes everything; the advert says goodbye.
    pub fn stop(&mut self) {
        self.me = None;
        self.browser = None;
        self.advert = None;
        if let Some(mut link) = self.link.take() {
            link.stop();
        }
        self.forget();
    }

    fn forget(&mut self) {
        self.nearby.clear();
        if let Ok(mut found) = self.found.lock() {
            found.clear();
        }
    }

    /// Brings the listener, advert and browse in line with the card, the lobby and `discoverable` (not locked).
    /// False when the network refused what was wanted.
    pub fn sync(
        &mut self,
        window: usize,
        message: u32,
        (service, version): (&str, Option<&str>),
        discoverable: bool,
        busy: impl FnOnce() -> Busy<M>,
    ) -> bool {
        let Some(me) = self.me.clone() else {
            self.stop();
            return true;
        };
        let link = self
            .link
            .get_or_insert_with(|| Link::new(move || post(window, message), Some(busy())));
        if !discoverable {
            // Established sessions go on (`setDiscoverable(false)`).
            link.stop_listening();
            self.advert = None;
            self.browser = None;
            self.forget();
            return true;
        }
        let port = link.listen();
        if !self.advertising {
            self.advert = None;
        } else if self.advert.is_none() {
            self.advert =
                port.and_then(|port| Advert::new(service, port, &mdns::record(&me, version)));
        }
        if !self.browsing {
            self.browser = None;
            self.forget();
        } else if self.browser.is_none() {
            let found = self.found.clone();
            self.browser = Browser::new(
                service,
                &me,
                Arc::new(move |news| {
                    if let Ok(mut all) = found.lock() {
                        all.push(news);
                    }
                    post(window, message);
                }),
            );
        }
        (!self.advertising || self.advert.is_some()) && (!self.browsing || self.browser.is_some())
    }

    /// Everyone around after the trainers found or gone since the last call; None when nobody came or went.
    pub fn news(&mut self) -> Option<Vec<Peer>> {
        let news: Vec<Found> = self
            .found
            .lock()
            .map(|mut f| std::mem::take(&mut *f))
            .unwrap_or_default();
        if news.is_empty() {
            return None;
        }
        for found in news {
            match found {
                Found::Added(peer) => {
                    self.nearby
                        .retain(|p| !p.trainer.id.eq_ignore_ascii_case(&peer.trainer.id));
                    self.nearby.push(peer);
                }
                Found::Removed(id) => self
                    .nearby
                    .retain(|p| !p.trainer.id.eq_ignore_ascii_case(&id)),
            }
        }
        Some(self.nearby.clone())
    }

    pub fn event(&self) -> Option<Event<M>> {
        self.link.as_ref().and_then(|l| l.events.try_recv().ok())
    }
}

fn post(window: usize, message: u32) {
    // SAFETY: a post to our own window; a failure only loses a wake-up the next one brings.
    unsafe { PostMessageW(window as HWND, message, 0, 0) };
}

/// One trade at a time: a second caller hears the busy answer it can read (`onBusyMessage`).
fn trade_busy() -> Busy<TradeMessage> {
    Arc::new(|message| match message {
        TradeMessage::Request {
            detailed_replies: Some(true),
            ..
        } => Some(TradeMessage::Unavailable {
            reason: RequestFailure::Busy,
        }),
        TradeMessage::Request { .. } => Some(TradeMessage::Decline {}),
        _ => None,
    })
}

impl App {
    /// Runs one step of the trade on the save and carries out what it leaves.
    pub(super) fn trade_step(&mut self, step: impl FnOnce(&mut Center, &mut Cx)) {
        let language = self.language();
        let other_busy = self.locked || self.link_battle.center.blocks_new_request();
        let runtime = &mut self.trade;
        if !std::mem::replace(&mut runtime.seeded, true) {
            runtime.center = Center::new(unix_now() as u64 ^ (u64::from(std::process::id()) << 32));
        }
        let (catalog, data) = runtime
            .tables
            .get_or_insert_with(|| (Catalog::load(), Data::load()));
        let mut cx = Cx {
            save: &mut self.game,
            catalog,
            data,
            language,
            now: unix_now(),
            other_busy,
            invitations: &mut runtime.invitations,
        };
        step(&mut runtime.center, &mut cx);
        self.trade_effects();
        let incoming = self
            .trade
            .center
            .session
            .as_ref()
            .filter(|s| s.phase == pokeailday::link::trade::Phase::Incoming)
            .map(|s| s.id.clone());
        if let Some(gone) = std::mem::replace(&mut self.trade.incoming, incoming.clone())
            && incoming.as_ref() != Some(&gone)
        {
            self.retire_notice(false, &gone);
        }
    }

    fn trade_effects(&mut self) {
        // No early return without effects: trainers found or gone and the other side's lines only change the screen.
        let effects = self.trade.center.take_effects();
        let mut presence = false;
        for effect in effects {
            match effect {
                Effect::Start(me) => {
                    self.trade.presence.start(me);
                    presence = true;
                }
                Effect::Stop => {
                    self.trade.presence.stop();
                    // SAFETY: killing a timer that is not set is harmless.
                    unsafe { KillTimer(self.window, TIMER_TRADE) };
                }
                Effect::Browse(on) => {
                    self.trade.presence.browse(on);
                    presence = true;
                }
                Effect::Connect(addr) => {
                    if let Some(link) = self.trade.presence.link() {
                        link.connect(addr);
                    }
                }
                Effect::Disconnect => {
                    if let Some(link) = self.trade.presence.link() {
                        link.disconnect();
                    }
                }
                Effect::Send(message) => {
                    if let Some(link) = self.trade.presence.link() {
                        link.send(&message);
                    }
                }
                Effect::SendFinal(message) => {
                    if let Some(link) = self.trade.presence.link() {
                        link.send_final(&message);
                    }
                }
                Effect::Wait(wait) => match wait {
                    // SAFETY: a one-shot timer on our own window, killed when it fires.
                    Some(d) => unsafe {
                        SetCoalescableTimer(
                            self.window,
                            TIMER_TRADE,
                            d.as_millis() as u32,
                            None,
                            1_000,
                        );
                    },
                    // SAFETY: as above.
                    None => unsafe {
                        KillTimer(self.window, TIMER_TRADE);
                    },
                },
                Effect::Attention(_, text) => self.nearby_notice(false, text),
                Effect::Save => {
                    self.mark_dirty();
                    self.flush();
                }
            }
        }
        if presence {
            self.trade_presence();
        }
        super::panel::trade_changed();
    }

    fn trade_presence(&mut self) {
        let (window, discoverable) = (self.window as usize, !self.locked);
        let runtime = &mut self.trade;
        runtime
            .presence
            .set_advertising(!self.game.display.nearby_hidden);
        if !runtime.presence.sync(
            window,
            WM_APP_LINK,
            (TRADE_SERVICE, None),
            discoverable,
            trade_busy,
        ) {
            runtime.center.unavailable();
        }
    }

    /// `NearbyPreferences.onChange` → `refreshAdvertising` on both services: the advert follows 내 카드 표시, and a
    /// request still unanswered ends when it may no longer be taken.
    pub(super) fn nearby_preferences_changed(&mut self) {
        self.trade_step(|c, cx| c.refresh(cx));
        self.battle_step(|c, cx| c.refresh(cx));
        self.trade_presence();
        self.battle_presence();
    }

    /// `listenForInvitations` for both services (on start and when the Trainer Card changes), and
    /// `setDiscoverable` when the session locks or unlocks: a locked PC is not listed and takes no request.
    pub(super) fn nearby_presence(&mut self, relisten: bool) {
        if relisten {
            self.trade_step(|c, cx| c.listen(cx));
            self.battle_step(|c, cx| c.listen(cx));
        }
        self.trade_presence();
        self.battle_presence();
        if self.locked {
            self.trade_step(|c, cx| c.peers_changed(cx, Vec::new()));
            self.battle_step(|c, cx| c.peers_changed(cx, Vec::new()));
        }
    }

    /// A toast about a session (macOS `gameNotifications.trade(session:)`); a request's notice is retired once the
    /// request is answered or gone. A line with no session is not announced.
    pub(super) fn nearby_notice(&mut self, battle: bool, text: String) {
        let session = if battle {
            self.link_battle.center.session.as_ref().map(|s| {
                (
                    s.id.clone(),
                    s.phase == pokeailday::link::battle::Phase::Incoming,
                )
            })
        } else {
            self.trade.center.session.as_ref().map(|s| {
                (
                    s.id.clone(),
                    s.phase == pokeailday::link::trade::Phase::Incoming,
                )
            })
        };
        let Some((session, invitation)) = session else {
            return;
        };
        let notice = pokeailday::notices::Notice {
            key: format!("{}-{text}", if battle { "battle" } else { "trade" }),
            // macOS `gameNotifications.trade(title: "교환" / "대전")`; the text names the trainer.
            title: self.language().s(if battle { "대전" } else { "교환" }),
            body: text,
        };
        self.balloon(&notice);
        self.trade.route = Some(Route {
            battle,
            session,
            invitation,
        });
    }

    /// `endInvitation`: the request was answered or went away, so its balloon goes; a late click is still known.
    pub(super) fn retire_notice(&mut self, battle: bool, session: &str) {
        if !self
            .trade
            .route
            .as_ref()
            .is_some_and(|r| r.retired_by(battle, session))
        {
            return;
        }
        // An empty text takes the balloon down.
        let data = NOTIFYICONDATAW {
            cbSize: size_of::<NOTIFYICONDATAW>() as u32,
            hWnd: self.window,
            uID: 1,
            uFlags: NIF_INFO,
            ..Default::default()
        };
        // SAFETY: `data` is initialised for the call; it changes only our own icon's balloon.
        unsafe { Shell_NotifyIconW(NIM_MODIFY, &data) };
    }

    /// The tray notice was clicked: a nearby one opens its session if it is still there (`openGameNotification`);
    /// a request already answered or gone says so instead. Returns `Some(battle)` when a request's screen should
    /// open, `None` otherwise.
    pub(super) fn open_nearby_notice(&mut self) -> Option<bool> {
        let route = self.trade.route.take()?;
        let now = if route.battle {
            self.link_battle.center.session.as_ref().map(|s| {
                (
                    s.id.as_str(),
                    s.phase == pokeailday::link::battle::Phase::Incoming,
                )
            })
        } else {
            self.trade.center.session.as_ref().map(|s| {
                (
                    s.id.as_str(),
                    s.phase == pokeailday::link::trade::Phase::Incoming,
                )
            })
        };
        let click = route.click(now);
        if click == Click::Open {
            return Some(route.battle);
        }
        if click == Click::Late {
            let notice = pokeailday::notices::Notice {
                key: "nearby-late".into(),
                title: self
                    .language()
                    .s(if route.battle { "대전" } else { "교환" }),
                body: self.language().s("이미 처리했거나 시간이 지난 신청이에요."),
            };
            self.balloon(&notice);
        }
        None
    }

    /// `WM_APP_LINK`: lines, a dropped connection and trainers found or gone, in the order they came.
    pub(super) fn on_link(&mut self) {
        if let Some(nearby) = self.trade.presence.news() {
            self.trade_step(|c, cx| c.peers_changed(cx, nearby));
        }
        while let Some(event) = self.trade.presence.event() {
            match event {
                Event::Message(message) => self.trade_step(|c, cx| c.receive(cx, message)),
                Event::Disconnected => self.trade_step(|c, cx| c.disconnected(cx)),
            }
        }
    }

    pub(super) fn on_trade_timer(&mut self) {
        // SAFETY: the wait is one-shot.
        unsafe { KillTimer(self.window, TIMER_TRADE) };
        self.trade_step(|c, cx| c.fire(cx));
    }

    /// Leaves nothing behind on exit: the other side hears a cancel and the advert says goodbye.
    pub(super) fn trade_exit(&mut self) {
        self.trade_step(|c, _| c.close());
        self.trade.presence.stop();
    }
}

/// What the trade screen draws now; None while the app is busy.
pub(super) fn snapshot() -> Option<pokeailday::ui::trade::Snapshot> {
    use pokeailday::link::{legality, pokemon::to_game, rules};
    use pokeailday::ui::trade::{Member, Snapshot};
    super::with_app(|app| {
        let language = app.language();
        let runtime = &mut app.trade;
        let (catalog, data) = runtime
            .tables
            .get_or_insert_with(|| (Catalog::load(), Data::load()));
        let save = &app.game;
        let peer_accepts = runtime
            .center
            .session
            .as_ref()
            .is_none_or(|s| s.peer_accepts_volt_tackle);
        let party = (0..save.party.len())
            .filter_map(|i| {
                let member = rules::member(save, i)?;
                let growth = member.growth.as_ref()?;
                let game = to_game(&member, catalog, data);
                let legal = game
                    .as_ref()
                    .is_some_and(|g| legality::verified(g, catalog, data).is_some());
                let volt = game
                    .as_ref()
                    .is_some_and(|g| g.moves.iter().any(|m| m.move_id == Some(344)));
                Some(Member {
                    id: member.id.clone(),
                    dex: catalog.species(&growth.species).map_or(0, |s| s.dex),
                    form: member.unown_form.clone(),
                    name: member
                        .nickname
                        .clone()
                        .unwrap_or_else(|| data.species_display(&growth.species, language)),
                    level: growth.level,
                    dimmed: member.hp == 0 || !legal || (volt && !peer_accepts),
                })
            })
            .collect();
        let names = catalog
            .species
            .iter()
            .map(|s| {
                (
                    s.dex,
                    s.name.clone(),
                    data.species_display(&s.name, language),
                )
            })
            .collect();
        let center = &runtime.center;
        Some(Snapshot {
            me: save.trainer.as_ref().and_then(|t| {
                serde_json::from_value(
                    serde_json::json!({"id": t.id, "name": t.name, "appearance": t.appearance}),
                )
                .ok()
            }),
            block: rules::block(save),
            unsettled: save.unsettled_trade.is_some(),
            status: center.status,
            rows: center.rows(save),
            notice: center.notice.clone(),
            session: center.session.clone(),
            completed: center.completed.clone(),
            party,
            names,
            blocks: pokeailday::ui::nearby_blocks::cards(
                &save.blocked_traders,
                &save.blocked_trainer_names,
                &center
                    .nearby
                    .iter()
                    .map(|p| p.trainer.clone())
                    .collect::<Vec<_>>(),
            ),
            blocked_count: save.blocked_traders.len(),
        })
    })
}

/// Carries out what the player did on the screen; the reason when an offer was refused.
pub(super) fn act(
    action: &pokeailday::ui::trade::Action,
) -> Option<pokeailday::link::trade::Rejection> {
    use pokeailday::ui::trade::Action as A;
    let mut refused = None;
    super::with_app(|app| {
        match action {
            A::Request(peer) => app.trade_step(|c, cx| c.request(cx, peer)),
            A::Block(id, blocked) => app.trade_step(|c, cx| {
                c.set_blocked(cx, id, *blocked);
            }),
            A::Accept => app.trade_step(|c, cx| c.accept(cx)),
            A::Decline => app.trade_step(|c, _| c.decline()),
            A::Cancel => app.trade_step(|c, _| c.cancel()),
            A::Confirm => app.trade_step(|c, cx| c.confirm(cx)),
            A::Offer(id) => app.trade_step(|c, cx| refused = c.offer(cx, id)),
            A::Preview(id) => app.trade_step(|c, cx| c.preview_focus(cx, id.as_deref())),
            A::Dismiss => app.trade_step(|c, _| c.dismiss_ending()),
            A::Finish => app.trade_step(|c, _| c.finish_trade()),
            A::Close => app.trade_step(|c, _| c.close()),
        }
        Some(())
    });
    refused
}

/// Whether a nearby trade is going on or a request waits (`TradeCenter.isOpen`, `pendingCommunication`): 통신
/// then skips its chooser.
pub(super) fn in_progress() -> bool {
    super::with_app(|app| Some(app.trade.center.is_open || app.trade.center.session.is_some()))
        .unwrap_or(false)
}

/// The trade screen opened (or came back with the panel).
pub(super) fn open() {
    super::with_app(|app| {
        app.trade_step(|c, cx| c.open(cx));
        Some(())
    });
}

/// The panel was hidden or shown with the trade screen on it.
pub(super) fn set_hidden(hidden: bool) {
    super::with_app(|app| {
        app.trade_step(|c, _| c.set_hidden(hidden));
        Some(())
    });
}
