//! Nearby battle for the app: the `link::battle_center` state lives here so a hidden panel keeps the battle, and its
//! effects run here: the TCP link and the mDNS advert and browse on their workers (`_pokeailday-battle._tcp`, with
//! the battle version), the two waits as coalesced timers, and toasts while the panel is hidden. Workers post
//! `WM_APP_BATTLE_LINK`; nothing here blocks the UI thread.

use std::sync::Arc;

use pokeailday::battle::data::Data;
use pokeailday::link::battle::{self as rules, Phase, VERSION};
use pokeailday::link::battle_center::{Center, Cx, Effect, Slot};
use pokeailday::link::mdns::BATTLE_SERVICE;
use pokeailday::link::message::{BattleMessage, Decline};
use pokeailday::link::net::{Busy, Event};
use windows_sys::Win32::UI::WindowsAndMessaging::{KillTimer, SetCoalescableTimer, WM_APP};

use super::trade::Presence;
use super::{App, unix_now};

/// A battle worker has news: a line, a dropped connection or a trainer found or gone.
pub(super) const WM_APP_BATTLE_LINK: u32 = WM_APP + 19;
pub(super) const TIMER_BATTLE_MAIN: usize = 7;
pub(super) const TIMER_BATTLE_QUESTION: usize = 8;

#[derive(Default)]
pub(super) struct Runtime {
    pub center: Center,
    seeded: bool,
    presence: Presence<BattleMessage>,
    /// Read when the battle screen first opens.
    data: Option<Data>,
    /// The incoming request seen after the last step, to retire its notice once it is answered or gone.
    incoming: Option<String>,
}

fn timer(slot: Slot) -> usize {
    match slot {
        Slot::Main => TIMER_BATTLE_MAIN,
        Slot::Question => TIMER_BATTLE_QUESTION,
    }
}

/// One battle at a time: a second caller hears `decline(.busy)` (`onBusyMessage`).
fn battle_busy() -> Busy<BattleMessage> {
    Arc::new(|message| {
        matches!(message, BattleMessage::Request { .. }).then_some(BattleMessage::Decline {
            reason: Decline::Busy,
        })
    })
}

impl App {
    /// Runs one step of the battle on the save and carries out what it leaves.
    pub(super) fn battle_step(&mut self, step: impl FnOnce(&mut Center, &mut Cx)) {
        let language = self.language();
        let other_busy = self.locked || self.trade.center.blocks_new_request();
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
            other_busy,
            invitations: &mut self.trade.invitations,
        };
        step(&mut runtime.center, &mut cx);
        self.battle_effects();
        let incoming = self
            .link_battle
            .center
            .session
            .as_ref()
            .filter(|s| s.phase == Phase::Incoming)
            .map(|s| s.id.clone());
        if let Some(gone) = std::mem::replace(&mut self.link_battle.incoming, incoming.clone())
            && incoming.as_ref() != Some(&gone)
        {
            self.retire_notice(true, &gone);
        }
    }

    fn battle_effects(&mut self) {
        let effects = self.link_battle.center.take_effects();
        let mut presence = false;
        for effect in effects {
            match effect {
                Effect::Start(me) => {
                    self.link_battle.presence.start(me);
                    presence = true;
                }
                Effect::Stop => {
                    self.link_battle.presence.stop();
                    // SAFETY: killing timers that are not set is harmless.
                    unsafe {
                        KillTimer(self.window, TIMER_BATTLE_MAIN);
                        KillTimer(self.window, TIMER_BATTLE_QUESTION);
                    }
                }
                Effect::Browse(on) => {
                    self.link_battle.presence.browse(on);
                    presence = true;
                }
                Effect::Connect(addr) => {
                    if let Some(link) = self.link_battle.presence.link() {
                        link.connect(addr);
                    }
                }
                Effect::Disconnect => {
                    if let Some(link) = self.link_battle.presence.link() {
                        link.disconnect();
                    }
                }
                Effect::Send(message) => {
                    if let Some(link) = self.link_battle.presence.link() {
                        link.send(&message);
                    }
                }
                Effect::SendFinal(message) => {
                    if let Some(link) = self.link_battle.presence.link() {
                        link.send_final(&message);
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
                Effect::Attention(_, text) => self.nearby_notice(true, text),
                Effect::Save => {
                    self.mark_dirty();
                    self.flush();
                }
            }
        }
        if presence {
            self.battle_presence();
        }
        super::panel::link_battle_changed();
    }

    pub(super) fn battle_presence(&mut self) {
        let (window, discoverable) = (self.window as usize, !self.locked);
        let runtime = &mut self.link_battle;
        runtime
            .presence
            .set_advertising(!self.game.display.nearby_hidden);
        if !runtime.presence.sync(
            window,
            WM_APP_BATTLE_LINK,
            (BATTLE_SERVICE, Some(VERSION)),
            discoverable,
            battle_busy,
        ) {
            runtime.center.unavailable();
        }
    }

    /// `WM_APP_BATTLE_LINK`: lines, a dropped connection and trainers found or gone, in the order they came.
    pub(super) fn on_battle_link(&mut self) {
        if let Some(nearby) = self.link_battle.presence.news() {
            self.battle_step(|c, cx| c.peers_changed(cx, nearby));
        }
        while let Some(event) = self.link_battle.presence.event() {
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
        self.battle_step(|c, cx| c.close(cx));
        self.link_battle.presence.stop();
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

/// Carries out what the player did on the battle list.
pub(super) fn act(action: &pokeailday::ui::link_battle::Action) {
    use pokeailday::ui::link_battle::Action as A;
    super::with_app(|app| {
        match action {
            A::Request(peer, rule, size) => {
                app.battle_step(|c, cx| c.request(cx, peer, *rule, *size))
            }
            A::Answer(yes) => app.battle_step(|c, cx| c.answer(cx, *yes)),
            A::Block(id, blocked) => app.battle_step(|c, cx| {
                c.set_blocked(cx, id, *blocked);
            }),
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

/// Whether the nearby battle screen is in use or a request waits (`LinkBattleCenter.isOpen`,
/// `pendingCommunication`).
pub(super) fn in_progress() -> bool {
    super::with_app(|app| {
        Some(app.link_battle.center.is_open || app.link_battle.center.session.is_some())
    })
    .unwrap_or(false)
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
