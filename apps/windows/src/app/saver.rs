//! Writes the save on its own thread. Sealing (DPAPI) and `sync_all` can stall on a slow disk or a
//! virus scan; on the UI thread that would freeze the pet and get it marked "Not responding".

use super::analytics::Analytics;
use pokeailday::analytics::Event;
use pokeailday::save::{GameSave, SaveStore};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::thread::JoinHandle;
use std::time::Duration;

/// A failed write is retried this often; the previous file stays intact meanwhile.
const RETRY: Duration = Duration::from_secs(30);
/// `saveReportInterval`: successful saves are counted and reported at most hourly.
const REPORT_EVERY: Duration = Duration::from_secs(3_600);

pub struct Saver {
    sender: Option<Sender<GameSave>>,
    thread: Option<JoinHandle<()>>,
}

impl Saver {
    pub fn start(store: SaveStore, analytics: Analytics) -> Saver {
        let (sender, receiver) = mpsc::channel();
        let thread = std::thread::Builder::new()
            .name("save".into())
            .stack_size(256 * 1024)
            .spawn(move || run(&store, &receiver, &analytics))
            .ok();
        Saver {
            sender: Some(sender),
            thread,
        }
    }

    /// Never blocks: the newest snapshot replaces any that has not been written yet.
    pub fn save(&self, game: GameSave) {
        if let Some(sender) = &self.sender {
            let _ = sender.send(game);
        }
    }

    /// Writes what is pending and waits for it: only on exit or session end.
    pub fn finish(&mut self) {
        self.sender = None;
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

fn run(store: &SaveStore, receiver: &Receiver<GameSave>, analytics: &Analytics) {
    super::watch::lower_priority();
    let mut pending: Option<GameSave> = None;
    let (mut saved, mut reported) = (0i64, std::time::Instant::now());
    loop {
        let next = if pending.is_some() {
            receiver.recv_timeout(RETRY)
        } else {
            receiver.recv().map_err(|_| RecvTimeoutError::Disconnected)
        };
        let closing = match next {
            Ok(game) => {
                pending = Some(game);
                false
            }
            Err(RecvTimeoutError::Timeout) => false,
            Err(RecvTimeoutError::Disconnected) => true,
        };
        while let Ok(game) = receiver.try_recv() {
            pending = Some(game);
        }
        if let Some(game) = &pending {
            // `recordSaveResult`: a failure at once, successes in hourly counts.
            if store.store(game).is_ok() {
                pending = None;
                saved += 1;
                if reported.elapsed() >= REPORT_EVERY {
                    analytics.record(Event::new(
                        "save_result",
                        vec![("result", "ok".into()), ("count", saved.into())],
                    ));
                    (saved, reported) = (0, std::time::Instant::now());
                }
            } else {
                analytics.record(Event::new(
                    "save_result",
                    vec![("result", "writeFailed".into()), ("count", 1i64.into())],
                ));
            }
        }
        if closing {
            return;
        }
    }
}
