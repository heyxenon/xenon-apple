//! The link: each two devices online keep one WebSocket between them, which
//! carries what one tells the other the moment it happens, in order, as Go's
//! network package keeps them. Of two devices, the one whose name sorts
//! first opens it.

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use futures_util::{SinkExt, StreamExt};
use http_body_util::Full;
use hyper::body::{Bytes, Incoming};
use hyper::{Request, Response, StatusCode, header};
use hyper_util::rt::TokioIo;
use serde::{Deserialize, Serialize};
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::sync::{Notify, mpsc};
use tokio_tungstenite::WebSocketStream;
use tokio_tungstenite::tungstenite::Message as Frame;
use tokio_tungstenite::tungstenite::handshake::derive_accept_key;
use tokio_tungstenite::tungstenite::protocol::{Role, WebSocketConfig};

use crate::config;
use crate::network::Net;

/// How often the watch looks for online devices it has no link to yet.
const LINK_CHECK: Duration = Duration::from_secs(2);

/// Bounds opening a link and writing one message on it.
const LINK_WAIT: Duration = Duration::from_secs(10);

/// How long a link may stay silent: the other device pings it every 5 s, and
/// one whose app was killed leaves a link that looks open.
const LINK_SILENCE: Duration = Duration::from_secs(15);

/// Bounds one message a device sends, as Go does.
const MOST_READ: usize = 1 << 20;

/// One thing a device tells another over their link.
#[derive(Serialize, Deserialize)]
struct Message {
    kind: String, // "state", "chats", "chat", "step", or talk's "voice_…"
    body: serde_json::Value,
}

/// The link to each device, opening or open, by its number, so that a link
/// that closes after a newer one replaced it forgets nothing; an open one
/// with what is sent on it.
#[derive(Default)]
pub struct Links {
    current: Mutex<HashMap<String, (u64, Option<mpsc::UnboundedSender<String>>)>>,
    count: AtomicU64,
    woke: Notify,
}

impl Links {
    /// Numbers a new link to device, which replaces any before it.
    fn begin(&self, device: &str) -> u64 {
        let number = self.count.fetch_add(1, Ordering::Relaxed);
        self.current.lock().unwrap().insert(device.into(), (number, None));
        number
    }

    /// Lets link number to device take what is sent, if it is still the current one.
    fn opened(&self, device: &str, number: u64, sent: mpsc::UnboundedSender<String>) {
        if let Some(link) = self.current.lock().unwrap().get_mut(device).filter(|link| link.0 == number) {
            link.1 = Some(sent);
        }
    }

    /// Sends device body as a message of kind, after every message sent to it
    /// before, and says whether a link to it was open to take it.
    pub fn send(&self, device: &str, kind: &str, body: &impl Serialize) -> bool {
        let current = self.current.lock().unwrap();
        let Some((_, Some(sent))) = current.get(device) else { return false };
        sent.send(message(kind, body)).is_ok()
    }

    /// Lets go of link number to device, and says whether it was the current one.
    fn end(&self, device: &str, number: u64) -> bool {
        let mut current = self.current.lock().unwrap();
        let ended = current.get(device).is_some_and(|link| link.0 == number);
        if ended {
            current.remove(device);
        }
        ended
    }

    fn has(&self, device: &str) -> bool {
        self.current.lock().unwrap().contains_key(device)
    }

    /// Waits up to LINK_WAIT for the link to device to open.
    pub async fn wait(&self, device: &str) {
        let open = || matches!(self.current.lock().unwrap().get(device), Some((_, Some(_))));
        let _ = tokio::time::timeout(LINK_WAIT, async {
            while !open() {
                tokio::time::sleep(Duration::from_millis(100)).await;
            }
        })
        .await;
    }

    /// After a suspension links may look open though the other side closed them, so they open anew.
    pub fn redial(&self) {
        self.current.lock().unwrap().clear();
        self.woke.notify_one();
    }
}

/// Opens a link to each online device that has none and sorts after the
/// watch, until the app closes.
pub async fn keep_linked(net: Arc<Net>) {
    loop {
        for device in net.online().await {
            if net.name < device && !net.links.has(&device) {
                let number = net.links.begin(&device);
                tokio::spawn(dial(net.clone(), device, number));
            }
        }
        tokio::select! {
            () = tokio::time::sleep(LINK_CHECK) => {}
            () = net.links.woke.notified() => {}
        }
    }
}

async fn dial(net: Arc<Net>, device: String, number: u64) {
    let url = format!("ws://{device}:{}/link", config().peer_port);
    let opened = tokio::time::timeout(LINK_WAIT, async {
        let stream = net.connect(&device).await?;
        tokio_tungstenite::client_async_with_config(url, stream, Some(limits())).await.ok()
    })
    .await;
    match opened {
        Ok(Some((link, _))) => use_link(&net, &device, number, link).await,
        _ => {
            net.links.end(&device, number);
        }
    }
}

/// Answers GET /link from device, which opens its link to the watch.
pub fn accept(net: Arc<Net>, device: String, mut request: Request<Incoming>) -> Response<Full<Bytes>> {
    let Some(key) = request.headers().get(header::SEC_WEBSOCKET_KEY) else {
        let mut refused = Response::new(Full::new(Bytes::from("Not a WebSocket.")));
        *refused.status_mut() = StatusCode::BAD_REQUEST;
        return refused;
    };
    let accepted = derive_accept_key(key.as_bytes());
    let upgrade = hyper::upgrade::on(&mut request);
    tokio::spawn(async move {
        if let Ok(upgraded) = upgrade.await {
            let number = net.links.begin(&device);
            let link = WebSocketStream::from_raw_socket(TokioIo::new(upgraded), Role::Server, Some(limits())).await;
            use_link(&net, &device, number, link).await;
        }
    });
    Response::builder()
        .status(StatusCode::SWITCHING_PROTOCOLS)
        .header(header::CONNECTION, "Upgrade")
        .header(header::UPGRADE, "websocket")
        .header(header::SEC_WEBSOCKET_ACCEPT, accepted)
        .body(Full::default())
        .expect("a valid response")
}

fn limits() -> WebSocketConfig {
    WebSocketConfig::default().max_message_size(Some(MOST_READ))
}

/// Tells device the watch's state over link, then sends what is sent to
/// device and takes what device tells, until the link closes or goes silent.
async fn use_link<S: AsyncRead + AsyncWrite + Unpin>(net: &Arc<Net>, device: &str, number: u64, mut link: WebSocketStream<S>) {
    // The watch keeps no chats, so it has none for device to catch up with.
    let opening = [message("state", &net.state), message("chats", &[(); 0])];
    for text in opening {
        if !matches!(tokio::time::timeout(LINK_WAIT, link.send(Frame::text(text))).await, Ok(Ok(()))) {
            net.links.end(device, number);
            return;
        }
    }
    let (sent, mut sending) = mpsc::unbounded_channel();
    net.links.opened(device, number, sent);
    let silence = tokio::time::sleep(LINK_SILENCE);
    tokio::pin!(silence);
    loop {
        tokio::select! {
            // Reading also answers the pings that keep the link open.
            frame = link.next() => match frame {
                Some(Ok(frame)) => {
                    silence.as_mut().reset(tokio::time::Instant::now() + LINK_SILENCE);
                    if let Frame::Text(text) = frame {
                        take(net, device, &text);
                    }
                }
                _ => break,
            },
            text = sending.recv() => {
                let Some(text) = text else { break }; // redial let go of it
                if !matches!(tokio::time::timeout(LINK_WAIT, link.send(Frame::text(text))).await, Ok(Ok(()))) {
                    break;
                }
            }
            () = &mut silence => break,
        }
    }
    if net.links.end(device, number) {
        net.talk.lost(net, device);
        net.peers.forget(net, device);
    }
}

fn message(kind: &str, body: &impl Serialize) -> String {
    let body = serde_json::to_value(body).expect("JSON of our own");
    serde_json::to_string(&Message { kind: kind.into(), body }).expect("JSON of our own")
}

/// Takes one message device told, in the order it told them.
fn take(net: &Arc<Net>, device: &str, text: &str) {
    let Ok(Message { kind, body }) = serde_json::from_str(text) else { return };
    match kind.as_str() {
        "state" => {
            if let Ok(state) = serde_json::from_value(body) {
                net.peers.set(net, device, state);
            }
        }
        "chat" => {
            if let Ok(news) = serde_json::from_value(body) {
                net.chats.hear(net, device, news);
            }
        }
        "step" => {
            if let Ok(step) = serde_json::from_value(body) {
                net.chats.take_step(net, device, step);
            }
        }
        "voice_event" | "voice_speech" | "voice_beat" => net.talk.take(net, device, &kind, body),
        _ => {} // "chats": the watch keeps none to catch up on
    }
}
