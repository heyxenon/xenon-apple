//! The Apple Watch's xenon: it joins the network as a device of its own and
//! asks the devices that answer, as a thin client of the routes they serve.
//! Go can't build for watchOS, so this is the watch's own small core.

mod chats;
mod code;
mod link;
mod network;
mod peers;
mod relay;
mod serve;
mod talk;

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
    /// Plays the next sound of the natural voice of the device talked to:
    /// 24 kHz mono float32 little-endian, in order with the events "speak" and "hush".
    fn speech(&self, pcm: Vec<u8>);
    /// How much of what was said the person has heard since the last "hush":
    /// the samples of speech played, and the characters "speak" said.
    fn played(&self) -> i64;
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

    /// Starts talking to device in chat: the watch's mic goes to it, and
    /// what it says comes back as the events "speak" and "hush" and speech.
    pub fn talk(&self, device: String, chat: String, cancels_echo: bool) -> Result<(), WatchError> {
        let net = self.net.get().ok_or_else(|| network::word("devices.not_joined", &[]))?;
        self.runtime.block_on(net.links.wait(&device)); // a link opening again after the app woke
        let _runtime = self.runtime.enter(); // the talk's timer runs on it
        Ok(net.talk.open(net, &device, &chat, cancels_echo)?)
    }

    /// With a talk open the app kept running, so only an idle watch may have stale links.
    pub fn woke(&self) {
        if let Some(net) = self.net.get().filter(|net| !net.talk.open_now()) {
            net.links.redial();
        }
    }

    /// Ends the talk, if one is open.
    pub fn stop_talking(&self) {
        if let Some(net) = self.net.get() {
            net.talk.close(net);
        }
    }

    /// Takes the mic's next sound while talking: 16 kHz mono float32 little-endian.
    pub fn hear(&self, pcm: Vec<u8>) {
        if let Some(net) = self.net.get() {
            net.talk.hear(net, &pcm);
        }
    }
}

/// The parts of xenon.jsonc the watch reads.
#[derive(serde::Deserialize)]
struct Shipped {
    network: Config,
    voice: Voice,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct Voice {
    talk_to: TalkTo,
}

/// Talking to another device, as Go's voice.TalkToConfig.
#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct TalkTo {
    frame_seconds: f64,
    silent_seconds: f64,
    played_seconds: f64,
}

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
    &shipped().network
}

fn talk_config() -> &'static TalkTo {
    &shipped().voice.talk_to
}

fn shipped() -> &'static Shipped {
    static SHIPPED: OnceLock<Shipped> = OnceLock::new();
    SHIPPED.get_or_init(|| {
        jsonc_parser::parse_to_serde_value(include_str!("../../../shared/libxenon/xenon.jsonc"), &Default::default())
            .expect("xenon.jsonc has the network's settings")
    })
}
