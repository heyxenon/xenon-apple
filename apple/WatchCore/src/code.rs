//! Joining by a code: a watch has no browser to sign in with, so it shows a
//! code that the person types on a device already in the network, as Go's
//! bind does for a device that joins with a code.

use std::sync::Arc;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use tailscale::{AuthState, Device};

use crate::network::authorized;
use crate::relay::fetch;
use crate::{Host, config};

/// How soon the watch asks again when the join service gave it no code.
const CODE_RETRY: Duration = Duration::from_secs(5);

/// How often the watch asks the server whether it was added.
const ADDED_EVERY: Duration = Duration::from_secs(2);

/// The secret that holds the watch's DeviceID, as Go's network.deviceSecret.
const DEVICE_ID: &str = "network.device";

/// A code that adds the watch, as the join service gives it.
#[derive(Serialize, Deserialize)]
struct Code {
    code: String, // six digits, e.g. "482913"
    minutes: u64, // how long it can be typed
}

/// Shows a code for link, the watch's sign-in, until the person types it on
/// another device, and a new one each time the last runs out.
pub async fn show_until_added(device: &Device, host: &Arc<dyn Host>, link: &str) -> Result<(), String> {
    let mut next = tokio::time::Instant::now();
    loop {
        if tokio::time::Instant::now() >= next {
            next = tokio::time::Instant::now() + show_code(host, link).await;
        }
        if let AuthState::Authorized = authorized(device).await? {
            return Ok(());
        }
        tokio::time::sleep(ADDED_EVERY).await;
    }
}

/// Shows a new code for link and says when to ask for the next one.
async fn show_code(host: &Arc<dyn Host>, link: &str) -> Duration {
    match ask_code(host, link).await {
        Ok(code) => {
            host.event("code".into(), serde_json::to_string(&code).expect("JSON of our own"));
            Duration::from_secs(code.minutes * 60)
        }
        Err(_) => CODE_RETRY,
    }
}

/// How long a code is, as Go's network.CodeDigits; the join service gives
/// older apps six.
const CODE_DIGITS: usize = 8;

/// Asks the join service for a code that adds the watch, waiting to sign in
/// at link, to the network of whoever types it.
async fn ask_code(host: &Arc<dyn Host>, link: &str) -> Result<Code, String> {
    let asked = serde_json::json!({ "link": link, "device": device_id(host)?, "digits": CODE_DIGITS })
        .to_string()
        .into_bytes();
    let answer = fetch(host, "POST", format!("{}/codes", config().join_url), asked).await;
    if answer.status != 200 {
        return Err(format!("join service: {}", answer.status));
    }
    let code: Code = serde_json::from_slice(&answer.body).map_err(|e| e.to_string())?;
    let valid = [6, CODE_DIGITS].contains(&code.code.len()) && code.code.bytes().all(|b| b.is_ascii_digit()) && (1..=60).contains(&code.minutes);
    valid.then_some(code).ok_or_else(|| "join service: that isn't a code".to_string())
}

/// The watch's DeviceID, as Go's network.DeviceID: random, made once and
/// kept across joins, so the join service removes the watch's old copy and
/// it keeps its name.
fn device_id(host: &Arc<dyn Host>) -> Result<String, String> {
    let kept = host.secret(DEVICE_ID.into()).map_err(|e| e.to_string())?;
    if !kept.is_empty() {
        return Ok(kept);
    }
    const BASE32: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    let id: String = (0..26).map(|_| BASE32[rand::random_range(0..32)] as char).collect();
    host.set_secret(DEVICE_ID.into(), id.clone()).map_err(|e| e.to_string())?;
    Ok(id)
}
