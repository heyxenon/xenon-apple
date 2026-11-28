//! Joining by a code: a watch has no browser to sign in with, so it shows a
//! code that the person types on a device already in the network, as Go's
//! bind does for a device that joins with a code.

use std::time::Duration;

use http_body_util::{BodyExt, Full, Limited};
use hyper::StatusCode;
use hyper::body::Bytes;
use serde::{Deserialize, Serialize};
use tailscale::{AuthState, Device};
use ts_http_util::ClientExt;

use crate::network::{MOST_READ, authorized};
use crate::{Host, config};

/// How soon the watch asks again when the join service gave it no code.
const CODE_RETRY: Duration = Duration::from_secs(5);

/// How often the watch asks the server whether it was added.
const ADDED_EVERY: Duration = Duration::from_secs(2);

/// A code that adds the watch, as the join service gives it.
#[derive(Serialize, Deserialize)]
struct Code {
    code: String, // six digits, e.g. "482913"
    minutes: u64, // how long it can be typed
}

/// Shows a code for link, the watch's sign-in, until the person types it on
/// another device, and a new one each time the last runs out.
pub async fn show_until_added(device: &Device, host: &dyn Host, link: &str) -> Result<(), String> {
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
async fn show_code(host: &dyn Host, link: &str) -> Duration {
    match ask_code(link).await {
        Ok(code) => {
            host.event("code".into(), serde_json::to_string(&code).expect("JSON of our own"));
            Duration::from_secs(code.minutes * 60)
        }
        Err(_) => CODE_RETRY,
    }
}

/// Asks the join service for a code that adds the watch, waiting to sign in
/// at link, to the network of whoever types it.
async fn ask_code(link: &str) -> Result<Code, String> {
    let url: url::Url = format!("{}/codes", config().join_url).parse().map_err(|e: url::ParseError| e.to_string())?;
    let body = serde_json::json!({ "link": link }).to_string();
    let asked = async {
        let client = ts_http_util::http1::connect_tls(&url).await.map_err(|e| e.to_string())?;
        let json = [(hyper::header::CONTENT_TYPE, hyper::header::HeaderValue::from_static("application/json"))];
        let response = client.post(&url, json, Full::new(Bytes::from(body))).await.map_err(|e| e.to_string())?;
        if response.status() != StatusCode::OK {
            return Err(format!("join service: {}", response.status()));
        }
        let answer = Limited::new(response.into_body(), MOST_READ)
            .collect()
            .await
            .map_err(|e| e.to_string())?
            .to_bytes();
        serde_json::from_slice(&answer).map_err(|e| e.to_string())
    };
    let code: Code = tokio::time::timeout(Duration::from_secs(30), asked)
        .await
        .map_err(|_| "join service: no answer".to_string())??;
    let valid = code.code.len() == 6 && code.code.bytes().all(|b| b.is_ascii_digit()) && (1..=60).contains(&code.minutes);
    valid.then_some(code).ok_or_else(|| "join service: that isn't a code".to_string())
}
