#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(windows)]
mod app;

fn main() {
    #[cfg(windows)]
    {
        let args: Vec<String> = std::env::args().collect();
        if args.get(1).map(String::as_str) == Some("--trade-probe") {
            probe(args.get(2).map_or("trade-probe.txt", String::as_str));
            return;
        }
        app::run();
    }
    #[cfg(not(windows))]
    eprintln!(
        "PokeAIlday for Windows runs only on Windows; use `cargo test` for the core on other systems."
    );
}

/// Nearby trade without screens, for the VM check (`functional-check.ps1` does not run it): the real trade center,
/// link and mDNS on a save holding the macOS sample Bulbasaur, trading it with the first trainer found. Writes each
/// step and the party at the end to `out`. Ends after 90 s or once the trade is done.
#[cfg(windows)]
#[allow(unused_assignments)]
fn probe(out: &str) {
    use pokeailday::battle::data::Data;
    use pokeailday::link::center::{Center, Cx, Effect};
    use pokeailday::link::mdns::{self, Advert, Browser, Found, TRADE_SERVICE};
    use pokeailday::link::message::TradeMessage;
    use pokeailday::link::net::{Event, Link};
    use pokeailday::link::pokemon::{GamePokemon, from_game};
    use pokeailday::link::trade::Phase;
    use pokeailday::pokemon::Catalog;
    use pokeailday::save::{GameSave, Trainer};
    use std::io::Write;
    use std::sync::{Arc, Mutex};
    use std::time::{Duration, Instant};

    let Ok(mut log) = std::fs::File::create(out) else {
        return;
    };
    let mut write = |line: String| {
        let _ = writeln!(log, "{line}");
    };
    let samples: Vec<GamePokemon> =
        serde_json::from_str(include_str!("../data/fixtures/game-pokemon.json"))
            .unwrap_or_default();
    let Some(mut lead) = samples.first().and_then(from_game) else {
        return;
    };
    let mut save = GameSave {
        trainer: Some(Trainer {
            name: "Probe".into(),
            appearance: "female".into(),
            id: "5EED0000-0000-4000-8000-000000000001".into(),
        }),
        ..GameSave::default()
    };
    save.pet = lead.growth.take();
    save.party = vec![lead];
    let (catalog, data) = (Catalog::load(), Data::load());
    let mut center = Center::new(7);
    let mut link = Link::<TradeMessage>::new(|| {}, None);
    let found = Arc::new(Mutex::new(Vec::new()));
    let (mut advert, mut browser) = (None, None);
    let mut nearby = Vec::new();
    let mut wait: Option<Instant> = None;
    let started = Instant::now();
    let mut invitations = pokeailday::link::center::Invitations::default();
    macro_rules! step {
        ($f:expr) => {{
            let mut cx = Cx {
                save: &mut save,
                catalog: &catalog,
                data: &data,
                language: pokeailday::l10n::Language::Korean,
                now: 0,
                other_busy: false,
                invitations: &mut invitations,
            };
            #[allow(clippy::redundant_closure_call)]
            ($f)(&mut center, &mut cx);
            for effect in center.take_effects() {
                write(format!("effect {:?}", effect).chars().take(200).collect());
                match effect {
                    Effect::Start(me) => {
                        let port = link.listen().unwrap_or(0);
                        advert = Advert::new(TRADE_SERVICE, port, &mdns::record(&me, None));
                        let found = found.clone();
                        browser = Browser::new(
                            TRADE_SERVICE,
                            &me,
                            Arc::new(move |f| {
                                if let Ok(mut all) = found.lock() {
                                    all.push(f);
                                }
                            }),
                        );
                        write(format!(
                            "advert {} browse {}",
                            advert.is_some(),
                            browser.is_some()
                        ));
                    }
                    Effect::Stop => link.stop(),
                    Effect::Connect(addr) => link.connect(addr),
                    Effect::Disconnect => link.disconnect(),
                    Effect::Send(m) => link.send(&m),
                    Effect::SendFinal(m) => link.send_final(&m),
                    Effect::Browse(_) => {}
                    Effect::Wait(d) => wait = d.map(|d| Instant::now() + d),
                    Effect::Attention(..) | Effect::Save => {}
                }
            }
        }};
    }
    step!(|c: &mut Center, cx: &mut Cx| c.open(cx));
    let mut asked = false;
    while started.elapsed() < Duration::from_secs(90) {
        let news: Vec<Found> = found
            .lock()
            .map(|mut f| std::mem::take(&mut *f))
            .unwrap_or_default();
        if !news.is_empty() {
            for f in news {
                write(format!("{f:?}").chars().take(200).collect());
                if let Found::Added(p) = f {
                    nearby.retain(|q: &pokeailday::link::mdns::Peer| q.trainer.id != p.trainer.id);
                    nearby.push(p);
                }
            }
            let list = nearby.clone();
            step!(|c: &mut Center, cx: &mut Cx| c.peers_changed(cx, list));
        }
        while let Ok(event) = link.events.try_recv() {
            write(format!("event {event:?}").chars().take(200).collect());
            match event {
                Event::Message(m) => step!(|c: &mut Center, cx: &mut Cx| c.receive(cx, m)),
                Event::Disconnected => step!(|c: &mut Center, cx: &mut Cx| c.disconnected(cx)),
            }
        }
        if wait.is_some_and(|w| Instant::now() >= w) {
            wait = None;
            step!(|c: &mut Center, cx: &mut Cx| c.fire(cx));
        }
        if let (false, Some(peer)) = (asked, nearby.first().map(|p| p.trainer.clone())) {
            asked = true;
            step!(|c: &mut Center, cx: &mut Cx| c.request(cx, &peer));
        }
        let session = center.session.clone();
        if let Some(s) = session.filter(|s| s.phase == Phase::Choosing) {
            if s.my_offer.is_none() {
                let id = save.party[0].id.clone();
                step!(|c: &mut Center, cx: &mut Cx| write(format!("offer {:?}", c.offer(cx, &id))));
            } else if s.can_confirm() {
                step!(|c: &mut Center, cx: &mut Cx| c.confirm(cx));
            }
        }
        if center.completed.is_some() {
            write("completed".into());
            step!(|c: &mut Center, _: &mut Cx| c.finish_trade());
            break;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    let party: Vec<String> = (0..save.party.len())
        .filter_map(|i| {
            pokeailday::link::rules::member(&save, i)?
                .growth
                .map(|g| g.species)
        })
        .collect();
    write(format!(
        "party {party:?} unsettled {} recent {:?}",
        save.unsettled_trade.is_some(),
        save.recent_trade_ids
    ));
    drop(browser);
    drop(advert);
    link.stop();
    write("done".into());
}
