//! Nearby battle for the app: the `link::battle_center` state lives here so a hidden panel keeps the battle, and its
//! effects run here: the TCP link and the mDNS advert and browse on their workers (`_pokeailday-battle._tcp`, with
//! the battle version), the two waits as coalesced timers, and toasts while the panel is hidden. Workers post
//! `WM_APP_BATTLE_LINK`; nothing here blocks the UI thread.

use std::sync::{Arc, Mutex};

use pokeailday::battle::data::Data;
use pokeailday::link::battle::{self as rules, Phase, VERSION};
use pokeailday::link::battle_center::{Center, Cx, Effect, Slot};
use pokeailday::link::mdns::{self, Advert, BATTLE_SERVICE, Browser, Found, Peer};
use pokeailday::link::message::BattleMessage;
use pokeailday::link::net::{Event, Link};
use windows_sys::Win32::Foundation::HWND;
use windows_sys::Win32::UI::WindowsAndMessaging::{
    KillTimer, PostMessageW, SetCoalescableTimer, WM_APP,
};

use super::{App, unix_now};

/// A battle worker has news: a line, a dropped connection or a trainer found or gone.
pub(super) const WM_APP_BATTLE_LINK: u32 = WM_APP + 19;
pub(super) const TIMER_BATTLE_MAIN: usize = 7;
pub(super) const TIMER_BATTLE_QUESTION: usize = 8;

#[derive(Default)]
pub(super) struct Runtime {
    pub center: Center,
    seeded: bool,
    link: Option<Link<BattleMessage>>,
    advert: Option<Advert>,
    browser: Option<Browser>,
    found: Arc<Mutex<Vec<Found>>>,
    nearby: Vec<Peer>,
    /// Read when the battle screen first opens.
    data: Option<Data>,
}

fn post(window: usize) {
    // SAFETY: a post to our own window; a failure only loses a wake-up the next one brings.
    unsafe { PostMessageW(window as HWND, WM_APP_BATTLE_LINK, 0, 0) };
}

fn timer(slot: Slot) -> usize {
    match slot {
        Slot::Main => TIMER_BATTLE_MAIN,
        Slot::Question => TIMER_BATTLE_QUESTION,
    }
}

impl App {
    /// Runs one step of the battle on the save and carries out what it leaves.
    pub(super) fn battle_step(&mut self, step: impl FnOnce(&mut Center, &mut Cx)) {
        let language = self.language();
        let runtime = &mut self.link_battle;
        if !std::mem::replace(&mut runtime.seeded, true) {
            runtime.center =
                Center::new(unix_now() as u64 ^ (u64::from(std::process::id()) << 32) ^ 0xBA77);
        }
        let data = runtime.data.get_or_insert_with(Data::load);
        let mut cx = Cx {
            save: &mut self.game,
            data,
            language,
            now: unix_now(),
            version: VERSION,
        };
        step(&mut runtime.center, &mut cx);
        self.battle_effects();
    }

    fn battle_effects(&mut self) {
        let effects = self.link_battle.center.take_effects();
        for effect in effects {
            match effect {
                Effect::Start(me) => self.battle_start(&me),
                Effect::Stop => {
                    let runtime = &mut self.link_battle;
                    runtime.browser = None;
                    runtime.advert = None;
                    if let Some(mut link) = runtime.link.take() {
                        link.stop();
                    }
                    runtime.nearby.clear();
                    if let Ok(mut found) = runtime.found.lock() {
                        found.clear();
                    }
                    // SAFETY: killing timers that are not set is harmless.
                    unsafe {
                        KillTimer(self.window, TIMER_BATTLE_MAIN);
                        KillTimer(self.window, TIMER_BATTLE_QUESTION);
                    }
                }
                Effect::Connect(addr) => {
                    if let Some(link) = &mut self.link_battle.link {
                        link.connect(addr);
                    }
                }
                Effect::Disconnect => {
                    if let Some(link) = &mut self.link_battle.link {
                        link.disconnect();
                    }
                }
                Effect::Send(message) => {
                    if let Some(link) = &self.link_battle.link {
                        link.send(&message);
                    }
                }
                // SAFETY: one-shot timers on our own window, killed when they fire.
                Effect::Wait(slot, Some(d)) => unsafe {
                    SetCoalescableTimer(
                        self.window,
                        timer(slot),
                        d.as_millis() as u32,
                        None,
                        1_000,
                    );
                },
                // SAFETY: as above.
                Effect::Wait(slot, None) => unsafe {
                    KillTimer(self.window, timer(slot));
                },
                Effect::Attention(_, text) => {
                    let notice = pokeailday::notices::Notice {
                        key: format!("battle-{text}"),
                        // macOS `gameNotifications.trade(title: "대전")`; the text names the trainer.
                        title: self.language().s("대전"),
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
        super::panel::link_battle_changed();
    }

    fn battle_start(&mut self, me: &pokeailday::link::message::Trainer) {
        let window = self.window as usize;
        // One battle at a time: a second caller hears `decline(.busy)` (`onBusyMessage`).
        let busy = Arc::new(|message: BattleMessage| {
            matches!(message, BattleMessage::Request { .. }).then_some(BattleMessage::Decline {
                reason: pokeailday::link::message::Decline::Busy,
            })
        });
        let mut link = Link::<BattleMessage>::new(move || post(window), Some(busy));
        let port = link.listen();
        let found = self.link_battle.found.clone();
        let browser = Browser::new(
            BATTLE_SERVICE,
            me,
            Arc::new(move |news| {
                if let Ok(mut all) = found.lock() {
                    all.push(news);
                }
                post(window);
            }),
        );
        let advert = port
            .and_then(|port| Advert::new(BATTLE_SERVICE, port, &mdns::record(me, Some(VERSION))));
        let runtime = &mut self.link_battle;
        if advert.is_none() || browser.is_none() {
            runtime.center.unavailable();
        }
        (runtime.link, runtime.advert, runtime.browser) = (Some(link), advert, browser);
    }

    /// `WM_APP_BATTLE_LINK`: lines, a dropped connection and trainers found or gone, in the order they came.
    pub(super) fn on_battle_link(&mut self) {
        let news: Vec<Found> = self
            .link_battle
            .found
            .lock()
            .map(|mut f| std::mem::take(&mut *f))
            .unwrap_or_default();
        if !news.is_empty() {
            for found in news {
                match found {
                    Found::Added(peer) => {
                        self.link_battle
                            .nearby
                            .retain(|p| !p.trainer.id.eq_ignore_ascii_case(&peer.trainer.id));
                        self.link_battle.nearby.push(peer);
                    }
                    Found::Removed(id) => self
                        .link_battle
                        .nearby
                        .retain(|p| !p.trainer.id.eq_ignore_ascii_case(&id)),
                }
            }
            let nearby = self.link_battle.nearby.clone();
            self.battle_step(|c, cx| c.peers_changed(cx, nearby));
        }
        while let Some(event) = self
            .link_battle
            .link
            .as_ref()
            .and_then(|l| l.events.try_recv().ok())
        {
            match event {
                Event::Message(message) => self.battle_step(|c, cx| c.receive(cx, message)),
                Event::Disconnected => self.battle_step(|c, cx| c.disconnected(cx)),
            }
        }
    }

    pub(super) fn on_battle_timer(&mut self, id: usize) {
        // SAFETY: the waits are one-shot.
        unsafe { KillTimer(self.window, id) };
        let slot = if id == TIMER_BATTLE_MAIN {
            Slot::Main
        } else {
            Slot::Question
        };
        self.battle_step(|c, cx| c.fire(cx, slot));
    }

    /// Leaves nothing behind on exit: a running battle is forfeited and the advert says goodbye.
    pub(super) fn battle_exit(&mut self) {
        if self.link_battle.center.is_open {
            self.battle_step(|c, cx| c.close(cx));
        }
    }
}

/// What the battle list draws now; None while the app is busy.
pub(super) fn snapshot() -> Option<pokeailday::ui::link_battle::Snapshot> {
    use pokeailday::ui::link_battle::{Peer as Row, Snapshot};
    super::with_app(|app| {
        let language = app.language();
        let save = &app.game;
        let center = &app.link_battle.center;
        let me: Option<pokeailday::link::message::Trainer> = save.trainer.as_ref().and_then(|t| {
            serde_json::from_value(
                serde_json::json!({"id": t.id, "name": t.name, "appearance": t.appearance}),
            )
            .ok()
        });
        let (w, l, d) = rules::totals(save);
        let record = |id: &str| rules::record_text(save.link_battle_records.get(id), language);
        let session = center.session.as_ref();
        let me_name = save.trainer.as_ref().map_or("", |t| t.name.as_str());
        let text = session.map_or_else(String::new, |s| match s.phase {
            Phase::Requesting => language.t(
                "{name}의 응답을 기다리고 있습니다...",
                &[("name", &s.peer.name)],
            ),
            Phase::Incoming => rules::incoming_text(s, language),
            Phase::Ended(ending) => rules::ending_text(ending, s, language),
            _ => language.s("통신 중입니다.\n잠시 기다려 주십시오..."),
        });
        Some(Snapshot {
            me,
            totals: rules::totals_text(w, l, d, language),
            blocker: rules::blocker(save).map(|m| language.s(m)),
            status: center.status,
            peers: center
                .peers(save)
                .into_iter()
                .map(|p| Row {
                    matches: p.version.as_deref() == Some(VERSION),
                    record: record(&p.trainer.id),
                    trainer: p.trainer,
                })
                .collect(),
            notice: center.notice.clone(),
            phase: session.map(|s| s.phase),
            peer: session.map(|s| (s.peer.clone(), record(&s.peer.id))),
            text,
            result: session.map_or_else(Vec::new, |s| {
                rules::ending_pages(
                    s,
                    me_name,
                    center.saved_first_record,
                    center.saved_battle_points,
                    language,
                )
            }),
            size: session.map(|s| s.size),
            ready: session.is_some_and(|s| s.is_ready),
            party: save.party.len(),
            names: Vec::new(),
        })
    })
}

/// Carries out what the player did on the battle list.
pub(super) fn act(action: &pokeailday::ui::link_battle::Action) {
    use pokeailday::ui::link_battle::Action as A;
    super::with_app(|app| {
        match action {
            A::Request(peer, rule, size) => {
                app.battle_step(|c, cx| c.request(cx, peer, *rule, *size))
            }
            A::Answer(yes) => app.battle_step(|c, cx| c.answer(cx, *yes)),
            A::Cancel => app.battle_step(|c, cx| c.cancel(cx)),
            A::Dismiss => app.battle_step(|c, cx| c.dismiss_ending(cx)),
            A::Close => app.battle_step(|c, cx| c.close(cx)),
            A::Enter(slots) => {
                let entries = entries(app, slots);
                app.battle_step(|c, cx| c.enter(cx, entries));
            }
        }
        Some(())
    });
}

/// The chosen party members as they leave the save (`pokemonForTrade`).
fn entries(app: &mut App, slots: &[usize]) -> Vec<pokeailday::link::pokemon::GamePokemon> {
    let catalog = pokeailday::pokemon::Catalog::load();
    let data = app.link_battle.data.get_or_insert_with(Data::load);
    slots
        .iter()
        .filter_map(|&i| {
            let member = pokeailday::link::rules::member(&app.game, i)?;
            pokeailday::link::pokemon::to_game(&member, &catalog, data)
        })
        .collect()
}

/// A command on the battle screens during a nearby battle (`LinkBattlePresentation.reply`).
pub(super) fn choose(action: pokeailday::battle::link::Action) {
    super::with_app(|app| {
        app.battle_step(|c, cx| c.choose(cx, action));
        Some(())
    });
}

pub(super) fn forfeit() {
    super::with_app(|app| {
        app.battle_step(|c, cx| c.forfeit(cx));
        Some(())
    });
}

/// Back to the list after the battle's last line.
pub(super) fn dismiss() {
    act(&pokeailday::ui::link_battle::Action::Dismiss);
}

/// Whether the nearby battle screen is in use (`LinkBattleCenter.isOpen`).
pub(super) fn in_progress() -> bool {
    super::with_app(|app| Some(app.link_battle.center.is_open)).unwrap_or(false)
}

pub(super) fn open() {
    super::with_app(|app| {
        app.battle_step(|c, cx| c.open(cx));
        Some(())
    });
}

pub(super) fn set_hidden(hidden: bool) {
    super::with_app(|app| {
        app.battle_step(|c, cx| c.set_hidden(cx, hidden));
        Some(())
    });
}

/// What the battle screens play now: the viewer's battle, the steps not yet played as pages, whether this side
/// must pick a replacement, whether it waits on the other trainer, and the ending lines.
pub(super) struct Battle {
    pub outcome: pokeailday::adventure::Outcome,
    pub forced: bool,
    pub waiting: bool,
    pub running: bool,
    pub ending: Vec<String>,
    /// The other trainer's name and appearance, for the entrance.
    pub peer: pokeailday::link::message::Trainer,
    /// Battle id, so the entrance plays once per battle.
    pub id: String,
}

pub(super) fn battle() -> Option<Battle> {
    super::with_app(|app| {
        let language = app.language();
        let me = app
            .game
            .trainer
            .as_ref()
            .map_or_else(String::new, |t| t.name.clone());
        let runtime = &mut app.link_battle;
        let data = runtime.data.get_or_insert_with(Data::load);
        let steps = runtime.center.take_steps();
        let center = &runtime.center;
        let session = center.session.as_ref()?;
        let engine = session.engine.as_ref()?;
        let cx = pokeailday::battle::Cx {
            d: data,
            lang: language,
            link: true,
            mirrored: false,
            foe: None,
        };
        let shown = engine.viewer_game();
        let outcome = pokeailday::adventure::view(&cx, &shown, &steps);
        // Mid-turn, the side still awaited picks a replacement (after a faint, or the Baton Pass target).
        let forced = session.phase == Phase::Battling
            && engine.is_mid_turn()
            && engine.awaiting().contains(&session.side);
        Some(Battle {
            outcome,
            forced,
            waiting: rules::is_waiting(session),
            running: session.phase == Phase::Battling,
            ending: rules::ending_pages(
                session,
                &me,
                center.saved_first_record,
                center.saved_battle_points,
                language,
            ),
            peer: session.peer.clone(),
            id: session.id.clone(),
        })
    })
}
