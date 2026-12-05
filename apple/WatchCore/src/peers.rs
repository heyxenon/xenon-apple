//! The other devices running xenon, with the state each one tells over its
//! link, as Go's network package keeps them.

use std::collections::BTreeMap;
use std::sync::Mutex;

use serde::{Deserialize, Serialize};

use crate::network::Net;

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
#[derive(Serialize)]
#[serde(rename_all = "PascalCase")]
struct Peer<'a> {
    name: &'a str,
    online: bool,
    state: &'a State,
}

/// The state of each linked device, by name.
#[derive(Default)]
pub struct Peers(Mutex<BTreeMap<String, State>>);

impl Peers {
    /// Keeps the state device told and shows the app.
    pub fn set(&self, net: &Net, device: &str, state: State) {
        let mut states = self.0.lock().unwrap();
        states.insert(device.into(), state);
        show(net, &states);
    }

    /// How the person knows device: its label, else its name.
    pub fn label(&self, device: &str) -> String {
        let states = self.0.lock().unwrap();
        states
            .get(device)
            .map(|s| s.label.clone())
            .filter(|l| !l.is_empty())
            .unwrap_or_else(|| device.into())
    }

    /// Forgets a device whose link closed; it tells its state again when a
    /// new link opens.
    pub fn forget(&self, net: &Net, device: &str) {
        let mut states = self.0.lock().unwrap();
        if states.remove(device).is_some() {
            show(net, &states);
        }
    }
}

/// Tells the app the devices linked, which are the ones online.
fn show(net: &Net, states: &BTreeMap<String, State>) {
    let peers: Vec<Peer> = states.iter().map(|(name, state)| Peer { name, online: true, state }).collect();
    net.host.event("peers".into(), serde_json::to_string(&peers).expect("JSON of our own"));
}
