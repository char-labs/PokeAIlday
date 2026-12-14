//! Nearby trade for the app: the `link::center` state lives here so a hidden panel keeps the trade, and its effects
//! run here: the TCP link and the mDNS advert and browse on their workers, the one wait as a coalesced timer, and
//! toasts while the panel is hidden. Workers post `WM_APP_LINK`; nothing here blocks the UI thread.

use std::sync::{Arc, Mutex};

use pokeailday::battle::data::Data;
use pokeailday::link::center::{Center, Cx, Effect};
use pokeailday::link::mdns::{self, Advert, Browser, Found, Peer, TRADE_SERVICE};
use pokeailday::link::message::TradeMessage;
use pokeailday::link::net::{Event, Link};
use pokeailday::pokemon::Catalog;
use windows_sys::Win32::Foundation::HWND;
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
    link: Option<Link<TradeMessage>>,
    advert: Option<Advert>,
    browser: Option<Browser>,
    found: Arc<Mutex<Vec<Found>>>,
    nearby: Vec<Peer>,
    /// Read when the trade screen first opens.
    tables: Option<(Catalog, Data)>,
}

fn post(window: usize) {
    // SAFETY: a post to our own window; a failure only loses a wake-up the next one brings.
    unsafe { PostMessageW(window as HWND, WM_APP_LINK, 0, 0) };
}

impl App {
    /// Runs one step of the trade on the save and carries out what it leaves.
    pub(super) fn trade_step(&mut self, step: impl FnOnce(&mut Center, &mut Cx)) {
        let language = self.language();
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
        };
        step(&mut runtime.center, &mut cx);
        self.trade_effects();
    }

    fn trade_effects(&mut self) {
        let effects = self.trade.center.take_effects();
        if effects.is_empty() {
            return;
        }
        for effect in effects {
            match effect {
                Effect::Start(me) => self.trade_start(&me),
                Effect::Stop => {
                    let runtime = &mut self.trade;
                    runtime.browser = None;
                    runtime.advert = None;
                    if let Some(mut link) = runtime.link.take() {
                        link.stop();
                    }
                    runtime.nearby.clear();
                    if let Ok(mut found) = runtime.found.lock() {
                        found.clear();
                    }
                    // SAFETY: killing a timer that is not set is harmless.
                    unsafe { KillTimer(self.window, TIMER_TRADE) };
                }
                Effect::Connect(addr) => {
                    if let Some(link) = &mut self.trade.link {
                        link.connect(addr);
                    }
                }
                Effect::Disconnect => {
                    if let Some(link) = &mut self.trade.link {
                        link.disconnect();
                    }
                }
                Effect::Send(message) => {
                    if let Some(link) = &self.trade.link {
                        link.send(&message);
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
                Effect::Attention(_, text) => {
                    let notice = pokeailday::notices::Notice {
                        key: format!("trade-{text}"),
                        // macOS `gameNotifications.trade(title: "교환")`; the text names the trainer.
                        title: self.language().s("교환"),
                        body: text,
                    };
                    self.balloon(&notice);
                }
                Effect::Save => {
                    self.mark_dirty();
                    self.flush();
                }
            }
        }
        super::panel::trade_changed();
    }

    fn trade_start(&mut self, me: &pokeailday::link::message::Trainer) {
        let window = self.window as usize;
        let mut link = Link::<TradeMessage>::new(move || post(window), None);
        let port = link.listen();
        let found = self.trade.found.clone();
        let browser = Browser::new(
            TRADE_SERVICE,
            me,
            Arc::new(move |news| {
                if let Ok(mut all) = found.lock() {
                    all.push(news);
                }
                post(window);
            }),
        );
        let advert =
            port.and_then(|port| Advert::new(TRADE_SERVICE, port, &mdns::record(me, None)));
        let runtime = &mut self.trade;
        if advert.is_none() || browser.is_none() {
            runtime.center.unavailable();
        }
        (runtime.link, runtime.advert, runtime.browser) = (Some(link), advert, browser);
    }

    /// `WM_APP_LINK`: lines, a dropped connection and trainers found or gone, in the order they came.
    pub(super) fn on_link(&mut self) {
        let news: Vec<Found> = self
            .trade
            .found
            .lock()
            .map(|mut f| std::mem::take(&mut *f))
            .unwrap_or_default();
        if !news.is_empty() {
            for found in news {
                match found {
                    Found::Added(peer) => {
                        self.trade
                            .nearby
                            .retain(|p| !p.trainer.id.eq_ignore_ascii_case(&peer.trainer.id));
                        self.trade.nearby.push(peer);
                    }
                    Found::Removed(id) => self
                        .trade
                        .nearby
                        .retain(|p| !p.trainer.id.eq_ignore_ascii_case(&id)),
                }
            }
            let nearby = self.trade.nearby.clone();
            self.trade_step(|c, cx| c.peers_changed(cx, nearby));
        }
        while let Some(event) = self
            .trade
            .link
            .as_ref()
            .and_then(|l| l.events.try_recv().ok())
        {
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
        if self.trade.center.is_open {
            self.trade_step(|c, _| c.close());
        }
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
            A::Unblock(peer) => app.trade_step(|c, cx| c.unblock(cx, peer)),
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

/// Whether a nearby trade is going on (`TradeCenter.isOpen`): 통신 then skips its chooser.
pub(super) fn in_progress() -> bool {
    super::with_app(|app| Some(app.trade.center.is_open)).unwrap_or(false)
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
