//! Talking to another device: the watch's mic goes to the device that
//! answers, over their link, and what it hears, thinks and says comes back
//! to be played here, as Go's talkto.Caller does. The wire is Go's
//! (shared/libxenon/voice/talkto/wire.go), so any device answers unchanged.

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use base64::Engine;
use base64::engine::general_purpose::STANDARD;
use serde::{Deserialize, Serialize};

use crate::network::{Net, word};
use crate::talk_config;

/// The rate of the mic's sound, as Go's voice.Rate.
const RATE: f64 = 16_000.0;

/// Starts a talk, as Go's talkto.Open.
#[derive(Serialize)]
#[serde(rename_all = "PascalCase")]
struct Open<'a> {
    chat: &'a str,
    wake: bool,
    anyone: bool, // the watch can't learn the owner's voice, so the other device answers anyone
    cancels_echo: bool,
    owner: Option<()>,
}

/// An event for the app, from the device talked to.
#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Event {
    topic: String,
    body: serde_json::Value,
}

/// How much of the voice was played, as Go's talkto.played.
#[derive(Serialize, PartialEq, Clone, Copy)]
#[serde(rename_all = "PascalCase")]
struct Played {
    heard: i64,
    hushes: i64, // the hushes seen, so a report from before one is dropped
}

/// The open talk, if any.
#[derive(Default)]
pub struct Talk(Mutex<Option<Call>>);

struct Call {
    device: String,
    chat: String,
    hushes: i64,
    heard: Instant, // the last sign of life from device
}

impl Talk {
    /// Starts a talk in chat with device, which must be linked.
    pub fn open(&self, net: &Arc<Net>, device: &str, chat: &str, cancels_echo: bool) -> Result<(), String> {
        self.close(net);
        *self.0.lock().unwrap() = Some(Call {
            device: device.into(),
            chat: chat.into(),
            hushes: 0,
            heard: Instant::now(),
        });
        let open = Open {
            chat,
            wake: false,
            anyone: true,
            cancels_echo,
            owner: None,
        };
        if !net.links.send(device, "voice_open", &open) {
            self.hang_up(net);
            return Err(word("voice.peer_unreachable", &[("device", &net.peers.label(device))]));
        }
        tokio::spawn(watch_over(net.clone(), chat.to_string()));
        Ok(())
    }

    /// Sends the mic's sound to the device, in frames.
    pub fn hear(&self, net: &Net, pcm: &[u8]) {
        let Some(device) = self.device() else { return };
        let frame = (talk_config().frame_seconds * RATE) as usize * 4;
        for piece in pcm.chunks(frame) {
            net.links.send(&device, "voice_audio", &STANDARD.encode(piece));
        }
    }

    /// Ends the talk, if one is open: what is said stops, and the app is told.
    pub fn close(&self, net: &Net) {
        if let Some(chat) = self.hang_up(net) {
            net.host.event("hush".into(), "{}".into());
            net.host.event("talk".into(), serde_json::json!({ "chat": chat, "on": false }).to_string());
        }
    }

    /// Ends the talk because device is gone, if it was the one talked to.
    pub fn lost(&self, net: &Net, device: &str) {
        if self.device().as_deref() == Some(device) {
            self.fail(net, "voice.peer_lost");
        }
    }

    /// Takes what the device talked to sent: an event, speech, or a beat.
    pub fn take(&self, net: &Net, device: &str, kind: &str, body: serde_json::Value) {
        match kind {
            "voice_event" => {
                let Ok(e) = serde_json::from_value::<Event>(body) else { return };
                if !self.heard(device, e.topic == "hush", e.body["chat"].as_str()) {
                    return;
                }
                // Only what a talk says reaches the app, not any event the device names.
                if !matches!(e.topic.as_str(), "speak" | "hush" | "talk" | "speaking" | "hearing") {
                    return;
                }
                if e.topic == "talk" && e.body["on"] == false {
                    self.hang_up(net); // the device ended it, and waits for the watch to say it heard
                }
                net.host.event(e.topic, e.body.to_string());
            }
            "voice_speech" => {
                let pcm = body.as_str().and_then(|b| STANDARD.decode(b).ok());
                if let Some(pcm) = pcm.filter(|_| self.heard(device, false, None)) {
                    net.host.speech(pcm);
                }
            }
            _ => {
                self.heard(device, false, None);
            }
        }
    }

    /// Notes a sign of life from device, and a hush it told, which comes
    /// before the app is told, as that resets what it played. It says
    /// whether device is the one talked to, in the talk's chat if the event
    /// names one: ending an earlier talk, the device tells that talk's end.
    fn heard(&self, device: &str, hush: bool, chat: Option<&str>) -> bool {
        let mut call = self.0.lock().unwrap();
        let Some(c) = call.as_mut().filter(|c| c.device == device && chat.is_none_or(|chat| chat == c.chat)) else {
            return false;
        };
        c.heard = Instant::now();
        c.hushes += i64::from(hush);
        true
    }

    pub fn open_now(&self) -> bool {
        self.0.lock().unwrap().is_some()
    }

    fn device(&self) -> Option<String> {
        self.0.lock().unwrap().as_ref().map(|c| c.device.clone())
    }

    /// Ends the talk and tells the device, and says which chat it was in.
    fn hang_up(&self, net: &Net) -> Option<String> {
        let call = self.0.lock().unwrap().take()?;
        net.links.send(&call.device, "voice_close", &serde_json::json!({}));
        Some(call.chat)
    }

    /// Ends the talk by itself, and tells the app why.
    fn fail(&self, net: &Net, key: &str) {
        let Some(device) = self.device() else { return };
        let Some(chat) = self.hang_up(net) else { return };
        let why: serde_json::Value = serde_json::from_str(&word(key, &[("device", &net.peers.label(&device))])).expect("a word");
        net.host
            .event("hearing".into(), serde_json::json!({ "state": "failed", "why": why }).to_string());
        net.host.event("talk".into(), serde_json::json!({ "chat": chat, "on": false }).to_string());
    }
}

/// Tells the device how much of its voice was played, which it needs to
/// know when the person heard it all, and ends the talk once the device has
/// been silent too long, until the talk in chat ends.
async fn watch_over(net: Arc<Net>, chat: String) {
    let config = talk_config();
    let silent = Duration::from_secs_f64(config.silent_seconds);
    let mut tick = tokio::time::interval(Duration::from_secs_f64(config.played_seconds));
    let mut last = Played { heard: 0, hushes: 0 };
    loop {
        tick.tick().await;
        let (device, hushes) = {
            let call = net.talk.0.lock().unwrap();
            let Some(c) = call.as_ref().filter(|c| c.chat == chat) else { return };
            if c.heard.elapsed() > silent {
                drop(call);
                return net.talk.fail(&net, "voice.peer_silent");
            }
            (c.device.clone(), c.hushes) // before played, so a hush between them makes the report old, not new
        };
        let now = Played {
            heard: net.host.played(),
            hushes,
        };
        if now != last {
            last = now;
            net.links.send(&device, "voice_played", &now);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn talk_speaks_go_s_wire() {
        let open = Open {
            chat: "c1",
            wake: false,
            anyone: true,
            cancels_echo: true,
            owner: None,
        };
        assert_eq!(
            serde_json::to_string(&open).unwrap(),
            r#"{"Chat":"c1","Wake":false,"Anyone":true,"CancelsEcho":true,"Owner":null}"#
        );
        // Go sends []byte as base64.
        let frame = 0.5f32.to_le_bytes();
        assert_eq!(serde_json::to_string(&STANDARD.encode(frame)).unwrap(), r#""AAAAPw==""#);
        let e: Event = serde_json::from_str(r#"{"Topic":"talk","Body":{"chat":"c1","on":false}}"#).unwrap();
        assert_eq!((e.topic.as_str(), e.body["on"] == false), ("talk", true));
    }
}
