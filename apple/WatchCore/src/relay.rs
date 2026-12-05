//! The watch's connections to Headscale and the DERP servers, carried over
//! HTTPS by xenon-relay, as watchOS lets apps open no sockets. Each one is a
//! stream the relay opens to the server: the watch sends what it writes, and
//! long-polls for what the server sends. A stream that breaks ends, and
//! tailscale-rs connects again.

use std::future::Future;
use std::io;
use std::net::{IpAddr, SocketAddr};
use std::pin::Pin;
use std::sync::Arc;
use std::time::Duration;

use serde::Deserialize;
use tokio::io::{AsyncReadExt, AsyncWriteExt, DuplexStream, ReadHalf, WriteHalf};
use ts_http_util::Stream;

use crate::{Fetched, Host, config};

/// What the watch sends in one request, as much as the relay takes.
const MOST_SENT: usize = 64 << 10;

/// How long a poll waits for the server to send something.
const POLL_SECONDS: u32 = 25;

/// How soon a poll the relay refused as a second one is sent again.
const POLL_AGAIN: Duration = Duration::from_millis(250);

pub struct Relay {
    host: Arc<dyn Host>,
    url: String,
}

impl Relay {
    pub fn new(host: Arc<dyn Host>) -> Self {
        // For development only: a relay of one's own, e.g. http://127.0.0.1:8794.
        let url = std::env::var("XENON_RELAY_URL").unwrap_or_else(|_| config().relay_url.clone());
        Relay { host, url }
    }
}

impl ts_http_util::Dialer for Relay {
    fn dial(&self, host: &str, port: u16) -> Pin<Box<dyn Future<Output = io::Result<(Stream, SocketAddr)>> + Send>> {
        let target = match host.parse::<IpAddr>() {
            Ok(ip) => SocketAddr::new(ip, port).to_string(),
            Err(_) => format!("{host}:{port}"),
        };
        Box::pin(open(self.host.clone(), self.url.clone(), target))
    }
}

#[derive(Deserialize)]
struct Opened {
    id: String,
    remote: String,
}

/// Opens a stream to target through the relay at url.
async fn open(host: Arc<dyn Host>, url: String, target: String) -> io::Result<(Stream, SocketAddr)> {
    let asked = serde_json::json!({ "target": target }).to_string().into_bytes();
    let answer = fetch(&host, "POST", format!("{url}/streams"), asked).await;
    if answer.status != 200 {
        return Err(io::Error::other(format!("the relay didn't open {target}: {}", answer.status)));
    }
    let opened: Opened = serde_json::from_slice(&answer.body).map_err(io::Error::other)?;
    let remote = opened.remote.parse().map_err(io::Error::other)?;
    let stream = format!("{url}/streams/{}", opened.id);
    let (ours, theirs) = tokio::io::duplex(MOST_SENT);
    tokio::spawn(async move {
        let (from_tailscale, to_tailscale) = tokio::io::split(theirs);
        // Either way ending drops both halves, so tailscale-rs sees the stream break and connects again.
        tokio::select! {
            () = send(&host, &stream, from_tailscale) => {}
            () = poll(&host, &stream, to_tailscale) => {}
        }
        fetch(&host, "DELETE", stream, Vec::new()).await;
    });
    Ok((Box::new(ours), remote))
}

/// Sends what tailscale-rs writes, in order, until it closes the stream or
/// sending fails.
async fn send(host: &Arc<dyn Host>, stream: &str, mut written: ReadHalf<DuplexStream>) {
    let mut piece = vec![0; MOST_SENT];
    loop {
        let n = written.read(&mut piece).await.unwrap_or(0);
        // A send that may not have arrived breaks the stream.
        if n == 0 || fetch(host, "POST", stream.into(), piece[..n].to_vec()).await.status != 204 {
            return;
        }
    }
}

/// Hands tailscale-rs what the server sends, until the server is done or a
/// poll fails.
async fn poll(host: &Arc<dyn Host>, stream: &str, mut to_tailscale: WriteHalf<DuplexStream>) {
    loop {
        let answer = fetch(host, "GET", format!("{stream}?wait={POLL_SECONDS}"), Vec::new()).await;
        // URLSession sends a poll again over a new connection when the old one closes, and the relay
        // holds the old poll until it sees that close.
        if answer.status == 409 {
            tokio::time::sleep(POLL_AGAIN).await;
            continue;
        }
        if answer.status != 200 || to_tailscale.write_all(&answer.body).await.is_err() {
            return; // 410 once the server closed; else what was polled may be lost
        }
    }
}

/// Host.fetch, which waits for its answer, on a thread that may wait.
pub async fn fetch(host: &Arc<dyn Host>, method: &str, url: String, body: Vec<u8>) -> Fetched {
    let (host, method) = (host.clone(), method.to_string());
    tokio::task::spawn_blocking(move || host.fetch(method, url, body))
        .await
        .unwrap_or(Fetched { status: 0, body: Vec::new() })
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use ts_http_util::Dialer;

    use super::*;
    use crate::WatchError;

    /// A relay that opens a stream to an echo server, as Host.fetch reaches it.
    #[derive(Default)]
    struct Echo {
        targets: Mutex<Vec<String>>,
        echoed: Mutex<Vec<u8>>,
        polls_refused: bool,
    }

    impl Host for Echo {
        fn event(&self, _: String, _: String) {}
        fn secret(&self, _: String) -> Result<String, WatchError> {
            Ok(String::new())
        }
        fn set_secret(&self, _: String, _: String) -> Result<(), WatchError> {
            Ok(())
        }
        fn fetch(&self, method: String, url: String, body: Vec<u8>) -> Fetched {
            let answer = |status, body: &[u8]| Fetched { status, body: body.to_vec() };
            match (method.as_str(), url.as_str()) {
                ("POST", "https://relay.test/streams") => {
                    let asked: serde_json::Value = serde_json::from_slice(&body).unwrap();
                    self.targets.lock().unwrap().push(asked["target"].as_str().unwrap().into());
                    answer(200, br#"{"id":"s1","remote":"203.0.113.7:443"}"#)
                }
                ("POST", "https://relay.test/streams/s1") => {
                    self.echoed.lock().unwrap().extend(body);
                    answer(204, b"")
                }
                ("GET", "https://relay.test/streams/s1?wait=25") if self.polls_refused => answer(410, b""),
                ("GET", "https://relay.test/streams/s1?wait=25") => {
                    std::thread::sleep(std::time::Duration::from_millis(10));
                    answer(200, &std::mem::take(&mut *self.echoed.lock().unwrap()))
                }
                ("DELETE", "https://relay.test/streams/s1") => answer(204, b""),
                _ => answer(404, b""),
            }
        }
        fn speech(&self, _: Vec<u8>) {}
        fn played(&self) -> i64 {
            0
        }
    }

    fn relay(echo: &Arc<Echo>) -> Relay {
        Relay {
            host: echo.clone(),
            url: "https://relay.test".into(),
        }
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn a_stream_carries_bytes_both_ways_through_the_relay() {
        let echo = Arc::new(Echo::default());
        let (mut stream, remote) = relay(&echo).dial("heyxenon.store", 443).await.unwrap();
        assert_eq!(remote, "203.0.113.7:443".parse().unwrap());
        stream.write_all(b"hello").await.unwrap();
        let mut read = [0; 5];
        stream.read_exact(&mut read).await.unwrap();
        assert_eq!(&read, b"hello");
        assert_eq!(*echo.targets.lock().unwrap(), ["heyxenon.store:443"]);
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn an_address_is_a_target_as_a_socket_address_writes_it() {
        let echo = Arc::new(Echo::default());
        relay(&echo).dial("2001:db8::1", 443).await.unwrap();
        relay(&echo).dial("192.0.2.1", 443).await.unwrap();
        assert_eq!(*echo.targets.lock().unwrap(), ["[2001:db8::1]:443", "192.0.2.1:443"]);
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn a_failed_poll_ends_the_stream_for_tailscale() {
        let echo = Arc::new(Echo {
            polls_refused: true,
            ..Echo::default()
        });
        let (mut stream, _) = relay(&echo).dial("heyxenon.store", 443).await.unwrap();
        let mut read = Vec::new();
        let ended = tokio::time::timeout(std::time::Duration::from_secs(5), stream.read_to_end(&mut read)).await;
        assert!(matches!(ended, Ok(Ok(0))));
    }
}
