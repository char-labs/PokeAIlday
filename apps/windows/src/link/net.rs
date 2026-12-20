//! macOS `BonjourLink`'s connection half: one TCP connection at a time, each line a 4-byte big-endian length and
//! the JSON. Every blocking call (accept, connect, read, write) runs on a worker; the UI drains `events` after
//! `notify`, which the app makes a `PostMessageW`.

use std::io::{Read, Write};
use std::net::{Shutdown, SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use serde::Serialize;
use serde::de::DeserializeOwned;

/// A line carries one Pokémon or a party of six; anything larger is not ours.
pub const MAXIMUM_MESSAGE_LENGTH: usize = 256 * 1024;
/// A connection that does not open, or a busy caller that says nothing, is given up by then.
pub const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Debug, PartialEq)]
pub enum Event<M> {
    Message(M),
    /// The held connection ended (closed, failed, timed out or sent something that is not ours).
    Disconnected,
}

pub type Busy<M> = Arc<dyn Fn(M) -> Option<M> + Send + Sync>;
type Notify = Arc<dyn Fn() + Send + Sync>;

struct Held {
    id: u64,
    /// None while an outgoing connection is still opening.
    stream: Option<TcpStream>,
    out: Sender<Vec<u8>>,
}

impl Held {
    fn close(self) {
        if let Some(stream) = self.stream {
            let _ = stream.shutdown(Shutdown::Both);
        }
    }
}

struct Shared<M> {
    held: Mutex<Option<Held>>,
    next: AtomicU64,
    events: Sender<Event<M>>,
    notify: Notify,
    busy: Option<Busy<M>>,
}

impl<M> Shared<M> {
    fn emit(&self, id: u64, event: Event<M>) {
        let current = self
            .held
            .lock()
            .is_ok_and(|h| h.as_ref().is_some_and(|h| h.id == id));
        if current && self.events.send(event).is_ok() {
            (self.notify)();
        }
    }
}

pub struct Link<M> {
    shared: Arc<Shared<M>>,
    pub events: Receiver<Event<M>>,
    listener: Option<(u16, Arc<AtomicBool>)>,
}

impl<M: Serialize + DeserializeOwned + Send + 'static> Link<M> {
    /// `busy` answers the first line of a second connection while one is held (battle); None closes it (trade).
    pub fn new(notify: impl Fn() + Send + Sync + 'static, busy: Option<Busy<M>>) -> Self {
        let (events, receiver) = channel();
        Link {
            shared: Arc::new(Shared {
                held: Mutex::new(None),
                next: AtomicU64::new(1),
                events,
                notify: Arc::new(notify),
                busy,
            }),
            events: receiver,
            listener: None,
        }
    }

    /// Listens on every interface; the port to advertise, or None when the network refuses.
    pub fn listen(&mut self) -> Option<u16> {
        if let Some((port, _)) = self.listener {
            return Some(port);
        }
        let listener = TcpListener::bind(("0.0.0.0", 0)).ok()?;
        let port = listener.local_addr().ok()?.port();
        let stop = Arc::new(AtomicBool::new(false));
        let (shared, stopped) = (self.shared.clone(), stop.clone());
        thread::Builder::new()
            .name("link-listen".into())
            .spawn(move || {
                for incoming in listener.incoming() {
                    if stopped.load(Ordering::Acquire) {
                        break;
                    }
                    if let Ok(stream) = incoming {
                        adopt_or_answer_busy(&shared, stream);
                    }
                }
            })
            .ok()?;
        self.listener = Some((port, stop));
        Some(port)
    }

    pub fn port(&self) -> Option<u16> {
        self.listener.as_ref().map(|l| l.0)
    }

    /// Opens the connection on a worker. Lines sent meanwhile wait and go once it opens; a failure is `Disconnected`.
    pub fn connect(&mut self, to: SocketAddr) {
        self.disconnect();
        let id = self.shared.next.fetch_add(1, Ordering::Relaxed);
        let (out, queue) = channel();
        // Held from now, so `send` queues and `disconnect` cancels.
        if let Ok(mut held) = self.shared.held.lock() {
            *held = Some(Held {
                id,
                stream: None,
                out,
            });
        }
        let shared = self.shared.clone();
        let _ = thread::Builder::new()
            .name("link-connect".into())
            .spawn(
                move || match TcpStream::connect_timeout(&to, CONNECT_TIMEOUT) {
                    Ok(stream) => {
                        let still = shared.held.lock().ok().and_then(|mut h| {
                            let held = h.as_mut().filter(|h| h.id == id)?;
                            held.stream = Some(stream.try_clone().ok()?);
                            Some(())
                        });
                        if still.is_some() {
                            run(&shared, id, stream, queue);
                        }
                    }
                    Err(_) => drop_connection(&shared, id),
                },
            );
    }

    pub fn is_connected(&self) -> bool {
        self.shared.held.lock().is_ok_and(|h| h.is_some())
    }

    /// Queues one line on the held connection; nothing happens without one.
    pub fn send(&self, message: &M) {
        let Some(frame) = frame(message) else { return };
        if let Ok(held) = self.shared.held.lock()
            && let Some(held) = held.as_ref()
        {
            let _ = held.out.send(frame);
        }
    }

    /// `sendFinal`: the line goes out on the held connection, which is then let go (closed once written) without
    /// a `Disconnected` event, so the next request finds the link free.
    pub fn send_final(&mut self, message: &M) {
        let Some(held) = self.shared.held.lock().ok().and_then(|mut h| h.take()) else {
            return;
        };
        if let Some(frame) = frame(message) {
            let _ = held.out.send(frame);
        }
        // Dropping the queue's sender ends the writer after this line; it then closes the socket. A line still
        // opening is dropped with it.
        drop(held);
    }

    /// Closes the held connection without a `Disconnected` event.
    pub fn disconnect(&mut self) {
        if let Some(held) = self.shared.held.lock().ok().and_then(|mut h| h.take()) {
            held.close();
        }
    }

    pub fn stop(&mut self) {
        self.stop_inner();
    }
}

impl<M> Link<M> {
    fn stop_inner(&mut self) {
        if let Some(held) = self.shared.held.lock().ok().and_then(|mut h| h.take()) {
            held.close();
        }
        self.stop_listening();
    }

    /// Stops taking new connections (`setDiscoverable(false)`); the held one goes on. `listen` opens a new port.
    pub fn stop_listening(&mut self) {
        if let Some((port, stop)) = self.listener.take() {
            stop.store(true, Ordering::Release);
            // Wakes the blocked accept so the thread sees the flag.
            let _ = TcpStream::connect_timeout(
                &SocketAddr::from(([127, 0, 0, 1], port)),
                Duration::from_secs(1),
            );
        }
    }
}

impl<M> Drop for Link<M> {
    fn drop(&mut self) {
        self.stop_inner();
    }
}

/// One line: a 4-byte big-endian length, then the JSON.
pub fn frame<M: Serialize>(message: &M) -> Option<Vec<u8>> {
    let body = serde_json::to_vec(message).ok()?;
    let length = u32::try_from(body.len())
        .ok()
        .filter(|&l| l as usize <= MAXIMUM_MESSAGE_LENGTH)?;
    let mut line = length.to_be_bytes().to_vec();
    line.extend(body);
    Some(line)
}

/// Reads one line; None when the connection ended or sent something that is not ours.
pub fn read_line<M: DeserializeOwned>(stream: &mut impl Read) -> Option<M> {
    let mut header = [0u8; 4];
    stream.read_exact(&mut header).ok()?;
    let length = u32::from_be_bytes(header) as usize;
    if length == 0 || length > MAXIMUM_MESSAGE_LENGTH {
        return None;
    }
    let mut body = vec![0u8; length];
    stream.read_exact(&mut body).ok()?;
    serde_json::from_slice(&body).ok()
}

fn adopt_or_answer_busy<M: Serialize + DeserializeOwned + Send + 'static>(
    shared: &Arc<Shared<M>>,
    stream: TcpStream,
) {
    let id = shared.next.fetch_add(1, Ordering::Relaxed);
    let (out, queue) = channel();
    let adopted = shared.held.lock().ok().and_then(|mut held| {
        if held.is_some() {
            return None;
        }
        *held = Some(Held {
            id,
            stream: Some(stream.try_clone().ok()?),
            out,
        });
        Some(())
    });
    let shared = shared.clone();
    if adopted.is_some() {
        // A caller that says nothing in time is let go (`awaitingFirstMessage`): it would hold the only line.
        let _ = stream.set_read_timeout(Some(CONNECT_TIMEOUT));
        let _ = thread::Builder::new()
            .name("link-held".into())
            .spawn(move || run(&shared, id, stream, queue));
        return;
    }
    // One trade or battle at a time: the caller's first line gets the busy reply, if any, then the line closes.
    let Some(busy) = shared.busy.clone() else {
        let _ = stream.shutdown(Shutdown::Both);
        return;
    };
    let _ = thread::Builder::new()
        .name("link-busy".into())
        .spawn(move || {
            let mut stream = stream;
            let _ = stream.set_read_timeout(Some(CONNECT_TIMEOUT));
            if let Some(reply) = read_line(&mut stream)
                .and_then(|m| busy(m))
                .and_then(|r| frame(&r))
            {
                let _ = stream.write_all(&reply);
            }
            let _ = stream.shutdown(Shutdown::Both);
        });
}

/// Reads on this thread and writes on another until either side ends.
fn run<M: DeserializeOwned + Send + 'static>(
    shared: &Arc<Shared<M>>,
    id: u64,
    stream: TcpStream,
    queue: Receiver<Vec<u8>>,
) {
    keepalive(&stream);
    let _ = stream.set_nodelay(true);
    if let Ok(mut writer) = stream.try_clone() {
        let _ = thread::Builder::new()
            .name("link-write".into())
            .spawn(move || {
                for line in queue {
                    if writer.write_all(&line).is_err() {
                        break;
                    }
                }
                // The queue ended: a disconnect, or the last line of `send_final` is out.
                let _ = writer.shutdown(Shutdown::Both);
            });
    }
    let mut reader = stream;
    while let Some(message) = read_line(&mut reader) {
        let _ = reader.set_read_timeout(None);
        shared.emit(id, Event::Message(message));
    }
    drop_connection(shared, id);
}

fn drop_connection<M>(shared: &Shared<M>, id: u64) {
    shared.emit(id, Event::Disconnected);
    if let Ok(mut held) = shared.held.lock()
        && held.as_ref().is_some_and(|h| h.id == id)
        && let Some(h) = held.take()
    {
        h.close();
    }
}

/// macOS keepalive: 5 s idle, then probes 2 s apart, so a peer that vanished ends the session in about ten seconds.
/// Windows sends 10 probes (fixed since Vista), so it notices in about 25 s.
#[cfg(windows)]
fn keepalive(stream: &TcpStream) {
    use std::os::windows::io::AsRawSocket;
    use windows_sys::Win32::Networking::WinSock::{SIO_KEEPALIVE_VALS, WSAIoctl};
    #[repr(C)]
    struct Values {
        on: u32,
        time: u32,
        interval: u32,
    }
    let values = Values {
        on: 1,
        time: 5_000,
        interval: 2_000,
    };
    let mut returned = 0u32;
    // SAFETY: the socket is open for the call, and the buffers are the sizes passed.
    unsafe {
        WSAIoctl(
            stream.as_raw_socket() as usize,
            SIO_KEEPALIVE_VALS,
            (&values as *const Values).cast(),
            size_of::<Values>() as u32,
            std::ptr::null_mut(),
            0,
            &mut returned,
            std::ptr::null_mut(),
            None,
        );
    }
}

#[cfg(not(windows))]
fn keepalive(_: &TcpStream) {}

#[cfg(test)]
mod tests {
    use super::super::message::TradeMessage;
    use super::*;
    use std::time::Instant;

    fn wait<M>(link: &Link<M>) -> Option<Event<M>> {
        link.events.recv_timeout(Duration::from_secs(5)).ok()
    }

    #[test]
    fn a_line_is_a_big_endian_length_then_json_and_a_bad_one_ends_the_read() {
        let line = frame(&TradeMessage::Cancel {}).expect("frames");
        assert_eq!(&line[..4], &[0, 0, 0, 13]);
        assert_eq!(&line[4..], br#"{"cancel":{}}"#);
        assert_eq!(
            read_line::<TradeMessage>(&mut &line[..]),
            Some(TradeMessage::Cancel {})
        );
        let too_long = [0u8, 4, 0, 1];
        assert_eq!(read_line::<TradeMessage>(&mut &too_long[..]), None);
        assert_eq!(read_line::<TradeMessage>(&mut &[0u8, 0, 0, 0][..]), None);
        let mut foreign = 5u32.to_be_bytes().to_vec();
        foreign.extend(b"hello");
        assert_eq!(read_line::<TradeMessage>(&mut &foreign[..]), None);
    }

    /// Loopback: lines go both ways, a second caller gets the busy reply or is closed, and a close is seen.
    #[test]
    fn two_links_talk_over_loopback_one_at_a_time() {
        let busy: Busy<TradeMessage> = Arc::new(|_| Some(TradeMessage::Decline {}));
        let mut host = Link::<TradeMessage>::new(|| {}, Some(busy));
        let port = host.listen().expect("listens");
        let to = SocketAddr::from(([127, 0, 0, 1], port));
        let mut guest = Link::<TradeMessage>::new(|| {}, None);
        guest.connect(to);
        guest.send(&TradeMessage::Committed {});
        assert_eq!(
            wait(&host),
            Some(Event::Message(TradeMessage::Committed {}))
        );
        host.send(&TradeMessage::Cancel {});
        assert_eq!(wait(&guest), Some(Event::Message(TradeMessage::Cancel {})));

        // A second caller: its first line is answered, then it is closed; the held line is untouched.
        let mut second = TcpStream::connect(to).expect("connects");
        second
            .write_all(&frame(&TradeMessage::Cancel {}).expect("frames"))
            .expect("writes");
        assert_eq!(
            read_line::<TradeMessage>(&mut second),
            Some(TradeMessage::Decline {})
        );
        assert!(host.is_connected());

        let started = Instant::now();
        guest.disconnect();
        assert_eq!(wait(&host), Some(Event::Disconnected));
        assert!(started.elapsed() < Duration::from_secs(5) && !host.is_connected());
        // `sendFinal`: the reply arrives, then the line closes without a disconnect event on this side.
        guest.connect(to);
        guest.send(&TradeMessage::Committed {});
        assert_eq!(
            wait(&host),
            Some(Event::Message(TradeMessage::Committed {}))
        );
        host.send_final(&TradeMessage::Decline {});
        assert!(!host.is_connected());
        assert_eq!(wait(&guest), Some(Event::Message(TradeMessage::Decline {})));
        assert_eq!(wait(&guest), Some(Event::Disconnected));
        assert!(host.events.try_recv().is_err());
        // A listener stopped and opened again takes callers on a new port.
        host.stop_listening();
        let port = host.listen().expect("listens again");
        let mut silent = TcpStream::connect(("127.0.0.1", port)).expect("connects");
        // A caller that never speaks is let go after the timeout, so it cannot hold the line.
        let started = Instant::now();
        let mut byte = [0u8; 1];
        assert_eq!(silent.read(&mut byte).ok(), Some(0));
        assert!(started.elapsed() >= CONNECT_TIMEOUT - Duration::from_secs(1));
        assert_eq!(wait(&host), Some(Event::Disconnected));
        // A refused connection ends as a disconnect, not a hang.
        host.stop();
        let to = SocketAddr::from(([127, 0, 0, 1], port));
        guest.connect(to);
        assert_eq!(wait(&guest), Some(Event::Disconnected));
    }
}
