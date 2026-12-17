//! The watch as a device of the network: joining it, and calling the other
//! devices on the port each one serves, as Go's network package does.

use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::time::Duration;

use http_body_util::{BodyExt, Full, Limited};
use hyper::body::Bytes;
use hyper::{Method, Request, StatusCode};
use serde::Serialize;
use tailscale::keys::PersistState;
use tailscale::netstack::TcpStream;
use tailscale::{AuthState, Device};
use ts_http_util::Client;

use crate::chats::Chats;
use crate::link::Links;
use crate::peers::{Peers, State};
use crate::relay::Relay;
use crate::talk::Talk;
use crate::{Host, Settings, code, config};

/// The secret that holds the watch's keys on the network.
const KEYS: &str = "network";

/// Keys of a join not done yet, so a code typed while the app was suspended still adds this watch.
const JOINING: &str = "network.joining";

/// Bounds what a device answers in one call.
pub const MOST_READ: usize = 4 << 20;

/// Bounds a call to a device, so one that is away doesn't hold up the watch.
const CALL_WAIT: Duration = Duration::from_secs(30);

pub struct Net {
    device: Device,
    pub name: String,
    pub state: State,
    pub host: Arc<dyn Host>,
    pub peers: Peers,
    pub chats: Chats,
    pub links: Links,
    pub talk: Talk,
}

/// Why a call to a device failed.
pub enum Failure {
    /// It couldn't be reached in time.
    Away,
    /// It answered, but not with 200: its word as JSON, or plain text.
    Refused(String),
}

/// Joins with the keys the watch kept, or with a code when it has none or
/// the network no longer takes them, then serves the other devices.
pub async fn join(settings: &Settings, host: Arc<dyn Host>) -> Result<Arc<Net>, String> {
    let secret = |name: &str| host.secret(name.into()).map_err(|_| word("watch.keychain_failed", &[]));
    let saved = secret(KEYS)?;
    let joining = if saved.is_empty() { secret(JOINING)? } else { String::new() };
    let keys = match [&saved, &joining].into_iter().find(|k| !k.is_empty()) {
        Some(kept) => serde_json::from_str(kept).map_err(|e| e.to_string())?,
        None => {
            let keys = PersistState::default();
            keep(&host, JOINING, &keys)?;
            keys
        }
    };
    // watchOS lets apps open no sockets, so the relay carries every connection.
    ts_http_util::set_dialer(Relay::new(host.clone()));
    let device = start(settings, keys.clone()).await?;
    let kept = added(&device, &host, !saved.is_empty()).await.and_then(|()| keep(&host, KEYS, &keys));
    if let Err(why) = kept {
        device.shutdown(Some(Duration::from_secs(1))).await;
        return Err(why);
    }
    host.set_secret(JOINING.into(), String::new()).ok();
    Net::up(device, settings, host).await
}

/// Keeps keys as the secret name, failing rather than joining a watch that
/// would need a new code at its next launch.
fn keep(host: &Arc<dyn Host>, name: &str, keys: &PersistState) -> Result<(), String> {
    let keys = serde_json::to_string(keys).map_err(|e| e.to_string())?;
    host.set_secret(name.into(), keys).map_err(|_| word("watch.keychain_failed", &[]))
}

async fn start(settings: &Settings, keys: PersistState) -> Result<Device, String> {
    let config = tailscale::Config {
        control_server_url: config().control_url.clone(),
        requested_hostname: Some(settings.hostname.clone()),
        direct_connections: false,
        ..keys.into()
    };
    // For development only, as tsnet's TS_AUTHKEY: joins without a code.
    let auth_key = std::env::var("TS_AUTHKEY").ok();
    // tailscale-rs waits for its first connection to the server, and doesn't dial again if it fails.
    joining(Device::new(&config, auth_key)).await
}

/// Returns once the network takes the watch's keys, showing codes to add it
/// until then.
async fn added(device: &Device, host: &Arc<dyn Host>, joined_before: bool) -> Result<(), String> {
    if let AuthState::NotAuthorized(link) = authorized(device).await? {
        if joined_before {
            host.event("removed".into(), "{}".into());
        }
        code::show_until_added(device, host, link.as_str()).await?;
    }
    Ok(())
}

/// Whether the network takes the watch's keys.
pub async fn authorized(device: &Device) -> Result<AuthState, String> {
    joining(device.is_authorized()).await
}

/// What the server answers within joinSeconds, or the word that the watch couldn't join.
async fn joining<T, E: ToString>(answer: impl Future<Output = Result<T, E>>) -> Result<T, String> {
    match tokio::time::timeout(Duration::from_secs(config().join_seconds), answer).await {
        Ok(answer) => answer.map_err(|e| e.to_string()),
        Err(_) => Err(word("join.couldnt", &[])),
    }
}

impl Net {
    async fn up(device: Device, settings: &Settings, host: Arc<dyn Host>) -> Result<Arc<Net>, String> {
        let name = joining(device.self_node()).await?.hostname;
        let ip = joining(device.ipv4_addr()).await?;
        let listener = device
            .tcp_listen(SocketAddr::new(ip.into(), config().peer_port))
            .await
            .map_err(|e| e.to_string())?;
        let state = State {
            label: settings.label.clone(),
            kind: "watch".into(),
            platform: "watchos".into(),
            model: String::new(),
        };
        let net = Arc::new(Net {
            device,
            name,
            state,
            host,
            peers: Peers::default(),
            chats: Chats::default(),
            links: Links::default(),
            talk: Talk::default(),
        });
        net.host.event("up".into(), serde_json::json!({ "Name": net.name }).to_string());
        tokio::spawn(crate::serve::serve(net.clone(), listener));
        tokio::spawn(crate::link::keep_linked(net.clone()));
        Ok(net)
    }

    /// Calls device at path on the port it serves, sending body as JSON
    /// unless it is None, and returns its answer.
    pub async fn call(&self, device: &str, method: Method, path: &str, body: Option<&impl Serialize>) -> Result<Bytes, Failure> {
        let sent = body.map(|b| serde_json::to_vec(b).expect("JSON of our own")).unwrap_or_default();
        let request = Request::builder()
            .method(method)
            .uri(path)
            .header("host", device)
            .header("content-type", "application/json")
            .body(Full::new(Bytes::from(sent)))
            .map_err(|e| Failure::Refused(e.to_string()))?;
        match tokio::time::timeout(CALL_WAIT, self.send(device, request)).await {
            Ok(answer) => answer,
            Err(_) => Err(Failure::Away),
        }
    }

    async fn send(&self, device: &str, request: Request<Full<Bytes>>) -> Result<Bytes, Failure> {
        let stream = self.connect(device).await.ok_or(Failure::Away)?;
        let client = ts_http_util::http1::connect(stream).await.map_err(|_| Failure::Away)?;
        let response = client.send(request).await.map_err(|_| Failure::Away)?;
        let status = response.status();
        let body = Limited::new(response.into_body(), MOST_READ)
            .collect()
            .await
            .map_err(|_| Failure::Away)?
            .to_bytes();
        if status != StatusCode::OK {
            return Err(Failure::Refused(String::from_utf8_lossy(&body).trim().to_string()));
        }
        Ok(body)
    }

    /// A connection to the port device serves, or None when it can't be reached.
    pub async fn connect(&self, device: &str) -> Option<TcpStream> {
        let node = self.device.peer_by_name(device).await.ok().flatten()?;
        let address = SocketAddr::new(node.tailnet_address.ipv4.addr().into(), config().peer_port);
        self.device.tcp_connect(address).await.ok()
    }

    /// The devices of this network online now, by name, without services
    /// such as the join service, which the server tags.
    pub async fn online(&self) -> Vec<String> {
        let peers = self.device.peers().await.unwrap_or_default();
        peers
            .into_iter()
            .filter(|node| node.tags.is_empty() && !matches!(node.status, ts_control::NodeStatus::Offline(_)))
            .map(|node| node.hostname)
            .collect()
    }

    /// The device of this network at ip, or None for anyone else, such as
    /// a service like the join service, which the server tags.
    pub async fn caller(&self, ip: IpAddr) -> Option<String> {
        let node = self.device.peer_by_tailnet_ip(ip).await.ok().flatten()?;
        node.tags.is_empty().then_some(node.hostname)
    }
}

/// A word from core/common/words/en.json as JSON, as Go's errors are, e.g.
/// word("chat.offline", &[("device", "mac")]).
pub fn word(key: &str, args: &[(&str, &str)]) -> String {
    if args.is_empty() {
        return serde_json::json!({ "word": key }).to_string();
    }
    let args: serde_json::Map<String, serde_json::Value> = args.iter().map(|(k, v)| (k.to_string(), (*v).into())).collect();
    serde_json::json!({ "word": key, "args": args }).to_string()
}
