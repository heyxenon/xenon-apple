//! The other devices running xenon, with the state each one tells, as Go's
//! network package keeps them. tailscale-rs lists no peers, so the watch
//! learns a device when it calls: each device online calls every device it
//! sees come online, and again every two minutes, to catch up on the chats.

use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use hyper::Method;
use serde::{Deserialize, Serialize};

use crate::network::Net;

/// How often the watch looks again at which devices are online.
const LOOK_EVERY: Duration = Duration::from_secs(15);

/// The parts of a device's state the watch reads and tells.
#[derive(Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    pub label: String,
    pub kind: String,
    pub platform: String,
    pub model: String, // the model it answers with, or "" when it can't answer
}

/// A device as the app shows it, shaped as Go's network.Peer.
#[derive(Clone, PartialEq, Serialize)]
#[serde(rename_all = "PascalCase")]
struct Peer {
    name: String,
    online: bool,
    state: State,
}

#[derive(Default)]
pub struct Peers {
    states: Mutex<BTreeMap<String, State>>, // by device name
    shown: Mutex<Vec<Peer>>,
}

impl Peers {
    /// Meets device the first time it calls: gets its state and tells it
    /// the watch's.
    pub fn saw(&self, net: &Arc<Net>, device: &str) {
        let mut states = self.states.lock().unwrap();
        if states.contains_key(device) {
            return;
        }
        states.insert(device.into(), State::default());
        drop(states);
        tokio::spawn(meet(net.clone(), device.to_string()));
    }

    /// Keeps the state device told and shows the app.
    pub async fn set(&self, net: &Net, device: &str, state: State) {
        self.states.lock().unwrap().insert(device.into(), state);
        self.show(net).await;
    }

    /// Tells the app the devices online, if they changed, and forgets those
    /// that went offline: back online, each calls again.
    async fn show(&self, net: &Net) {
        let known = self.states.lock().unwrap().clone();
        let mut peers = Vec::new();
        for (name, state) in known {
            if net.online(&name).await {
                peers.push(Peer { name, online: true, state });
            } else {
                self.states.lock().unwrap().remove(&name);
            }
        }
        let mut shown = self.shown.lock().unwrap();
        if *shown != peers {
            net.host.event("peers".into(), serde_json::to_string(&peers).expect("JSON of our own"));
            *shown = peers;
        }
    }
}

async fn meet(net: Arc<Net>, device: String) {
    if let Ok(body) = net.call(&device, Method::GET, "/state", None::<&()>).await
        && let Ok(state) = serde_json::from_slice(&body)
    {
        net.peers.set(&net, &device, state).await;
    }
    net.call(&device, Method::PUT, "/state", Some(&net.state)).await.ok();
}

/// Looks again at which devices are online, until the app closes.
pub async fn keep_up(net: Arc<Net>) {
    loop {
        tokio::time::sleep(LOOK_EVERY).await;
        net.peers.show(&net).await;
    }
}
