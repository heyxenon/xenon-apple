//! The Apple Watch's xenon: it joins the network as a device of its own and
//! asks the devices that answer, as a thin client of the routes they serve.
//! Go can't build for watchOS, so this is the watch's own small core.

mod chats;
mod code;
mod network;
mod peers;
mod relay;
mod serve;

use std::sync::{Arc, OnceLock};

use network::Net;

uniffi::setup_scaffolding!();

/// What the app tells the core about the watch.
#[derive(uniffi::Record)]
pub struct Settings {
    /// The name it asks for on the network, e.g. "apple-watch".
    pub hostname: String,
    /// What people see, e.g. "Gokul's Apple Watch".
    pub label: String,
    /// The device the watch asks, or "" before the person picks one.
    pub think_on: String,
}

/// What the core asks of the app, as Go's bind.Host does.
#[uniffi::export(with_foreign)]
pub trait Host: Send + Sync {
    /// Tells the app of a change, with a JSON body, on a background thread.
    fn event(&self, topic: String, body: String);
    /// A secret kept in the watch's keychain, or "" when none is.
    fn secret(&self, name: String) -> Result<String, WatchError>;
    /// Keeps a secret in the watch's keychain; "" forgets it.
    fn set_secret(&self, name: String, secret: String) -> Result<(), WatchError>;
    /// Makes an HTTPS request with URLSession, the only networking watchOS lets an app
    /// do, and returns the answer. It waits for it, so the core calls it off its async
    /// threads.
    fn fetch(&self, method: String, url: String, body: Vec<u8>) -> Fetched;
}

/// The answer to Host.fetch.
#[derive(uniffi::Record)]
pub struct Fetched {
    /// The HTTP status, or 0 when no answer came.
    pub status: u16,
    pub body: Vec<u8>,
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum WatchError {
    /// `why` is a word as JSON, as Go's are, or plain text from elsewhere.
    #[error("{why}")]
    Failed { why: String },
}

// What the app threw that isn't a WatchError, such as the keychain's own errors.
impl From<uniffi::UnexpectedUniFFICallbackError> for WatchError {
    fn from(error: uniffi::UnexpectedUniFFICallbackError) -> Self {
        WatchError::Failed { why: error.reason }
    }
}

impl From<String> for WatchError {
    fn from(why: String) -> Self {
        WatchError::Failed { why }
    }
}

/// The watch on the network.
#[derive(uniffi::Object)]
pub struct Watch {
    runtime: tokio::runtime::Runtime,
    settings: Settings,
    host: Arc<dyn Host>,
    net: OnceLock<Arc<Net>>,
}

#[uniffi::export]
impl Watch {
    #[uniffi::constructor]
    pub fn new(settings: Settings, host: Arc<dyn Host>) -> Arc<Self> {
        let runtime = tokio::runtime::Runtime::new().expect("the watch can start threads");
        Arc::new(Watch {
            runtime,
            settings,
            host,
            net: OnceLock::new(),
        })
    }

    /// Joins the network and returns once the watch is on it. A watch that
    /// hasn't joined gets the event "code" to show; it can take minutes, so
    /// call it off the main thread.
    pub fn start(&self) -> Result<(), WatchError> {
        let net = self.runtime.block_on(network::join(&self.settings, self.host.clone()))?;
        self.net.set(net).ok();
        Ok(())
    }

    /// Asks device to answer text in chat, keyed by message, so that sending
    /// it again after an error doesn't get it answered twice. It can take
    /// seconds, so call it off the main thread.
    pub fn send(&self, device: String, chat: String, message: String, text: String) -> Result<(), WatchError> {
        let net = self.net.get().ok_or_else(|| network::word("devices.not_joined", &[]))?;
        self.runtime.block_on(net.chats.send(net, &device, &chat, &message, &text))?;
        Ok(())
    }
}

/// The parts of xenon.json the watch reads.
#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct Config {
    control_url: url::Url,
    join_seconds: u64,
    peer_port: u16,
    join_url: String,
    relay_url: String,
}

fn config() -> &'static Config {
    static CONFIG: OnceLock<Config> = OnceLock::new();
    CONFIG.get_or_init(|| {
        let all: serde_json::Value = serde_json::from_str(include_str!("../../../shared/libxenon/xenon.json")).expect("xenon.json is JSON");
        serde_json::from_value(all["network"].clone()).expect("xenon.json has the network's settings")
    })
}
