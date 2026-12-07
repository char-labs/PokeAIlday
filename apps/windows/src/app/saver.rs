//! Writes the save on its own thread. Sealing (DPAPI) and `sync_all` can stall on a slow disk or a
//! virus scan; on the UI thread that would freeze the pet and get it marked "Not responding".

use pokeailday::save::{GameSave, SaveStore};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::thread::JoinHandle;
use std::time::Duration;

/// A failed write is retried this often; the previous file stays intact meanwhile.
const RETRY: Duration = Duration::from_secs(30);

pub struct Saver {
    sender: Option<Sender<GameSave>>,
    thread: Option<JoinHandle<()>>,
}

impl Saver {
    pub fn start(store: SaveStore) -> Saver {
        let (sender, receiver) = mpsc::channel();
        let thread = std::thread::Builder::new()
            .name("save".into())
            .stack_size(256 * 1024)
            .spawn(move || run(&store, &receiver))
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

fn run(store: &SaveStore, receiver: &Receiver<GameSave>) {
    super::watch::lower_priority();
    let mut pending: Option<GameSave> = None;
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
        if let Some(game) = &pending
            && store.store(game).is_ok()
        {
            pending = None;
        }
        if closing {
            return;
        }
    }
}
