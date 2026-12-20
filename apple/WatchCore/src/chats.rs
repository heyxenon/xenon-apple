//! Asking another device: the watch keeps no chats and answers none, so it
//! hands each message to the device that answers, which runs the chat, and
//! hears the reply as that device tells its peers, as Go's chats package does.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use chrono::{DateTime, SecondsFormat, Utc};
use hyper::Method;
use serde::{Deserialize, Serialize};

use crate::network::{Failure, Net, word};

/// Bounds a message's text, as Go does.
const MOST_TEXT: usize = 64 << 10;

/// A message for the device that runs its chat, as Go's chats.Forwarded.
#[derive(Serialize)]
struct Handoff<'a> {
    message: Queued<'a>,
    #[serde(rename = "canRun")]
    can_run: bool, // never: the watch has no model to take a chat on with
}

#[derive(Serialize)]
struct Queued<'a> {
    id: &'a str,
    chat: &'a str,
    text: &'a str,
    from: &'a str,
    arrived: DateTime<Utc>,
}

/// How the device that runs a chat took a message: it queued it, or names
/// the device it handed the chat to.
#[derive(Deserialize, Default)]
#[serde(default)]
struct HandedOff {
    queued: bool,
    runner: String,
}

/// What a device tells its peers when one of its chats changes.
#[derive(Deserialize)]
pub struct News {
    summary: Summary,
    status: Status,
}

#[derive(Deserialize)]
struct Summary {
    chat: String,
    #[serde(default)]
    last: String, // the ID of its last event
}

/// What the device runs of the chat, as Go's chats.Status.
#[derive(Deserialize, Default)]
#[serde(default)]
struct Status {
    turn: String, // its last turn's: "running", "done", "stopped" or "failed"; "" when it ran none
    error: String,
    queue: Vec<Waiting>,
}

#[derive(Deserialize)]
struct Waiting {
    id: String,
}

/// A piece of a reply as the model writes it.
#[derive(Deserialize)]
pub struct Step {
    chat: String,
    parts: Vec<Part>,
}

/// A genai part; the watch shows text and thoughts, not tool calls.
#[derive(Serialize, Deserialize, Default)]
#[serde(default)]
struct Part {
    text: String,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    thought: bool,
    #[serde(rename = "functionCall", skip_serializing)]
    function_call: Option<serde_json::Value>,
}

/// A stored event of a chat, as the device that runs it lists them.
#[derive(Deserialize)]
struct Event {
    author: String, // "user" or "xenon"
    timestamp: DateTime<Utc>,
    #[serde(default)]
    content: Option<Content>,
}

#[derive(Deserialize)]
struct Content {
    #[serde(default)]
    parts: Vec<Part>,
}

/// A chat the watch asked in.
#[derive(Clone, Default)]
struct Asked {
    runner: String,               // the device that runs it
    message: String,              // the last message the watch sent
    answering: bool,              // the turn that answers the message began and hasn't ended
    since: Option<DateTime<Utc>>, // the last event the app has the reply of
    last: String,                 // the ID of the last event its turn stored
    reply_was_thought: bool,      // the turn stored an event since its last step
}

#[derive(Default)]
pub struct Chats {
    asked: Mutex<HashMap<String, Asked>>, // by chat
}

impl Chats {
    /// Hands text to device, which answers it in chat, or to the device it
    /// names as running the chat.
    pub async fn send(&self, net: &Arc<Net>, device: &str, chat: &str, message: &str, text: &str) -> Result<(), String> {
        if text.trim().is_empty() {
            return Err(word("chat.nothing_to_send", &[]));
        }
        if text.len() > MOST_TEXT {
            return Err(word("chat.too_long", &[]));
        }
        if !is_id(chat) || !is_id(message) {
            return Err(format!("{chat} or {message} isn't an ID"));
        }
        let handoff = Handoff {
            message: Queued {
                id: message,
                chat,
                text,
                from: &net.name,
                arrived: Utc::now(),
            },
            can_run: false,
        };
        let mut answer = self.hand_to(net, device, &handoff).await?;
        if !answer.runner.is_empty() && answer.runner != device {
            // The device handed the chat on already: try the one it names, once.
            let runner = answer.runner.clone();
            answer = self.hand_to(net, &runner, &handoff).await?;
        }
        if !answer.queued {
            return Err(word("chat.no_runner", &[]));
        }
        Ok(())
    }

    async fn hand_to(&self, net: &Net, runner: &str, handoff: &Handoff<'_>) -> Result<HandedOff, String> {
        let chat = handoff.message.chat;
        // Before the call, as its news can come before its answer.
        {
            let mut asked = self.asked.lock().unwrap();
            let entry = asked.entry(chat.into()).or_default();
            entry.runner = runner.into();
            entry.message = handoff.message.id.into();
            entry.answering = false;
        }
        let path = format!("/chats/{chat}/messages");
        match net.call(runner, Method::POST, &path, Some(handoff)).await {
            Ok(body) => serde_json::from_slice(&body).map_err(|e| e.to_string()),
            Err(Failure::Away) => Err(word("chat.offline", &[("device", runner)])),
            Err(Failure::Refused(why)) => Err(refusal(runner, &why)),
        }
    }

    /// Takes news of a chat from caller: the app hears how the turn that
    /// answers the watch's message is, and its reply once it ends.
    pub fn hear(&self, net: &Arc<Net>, caller: &str, news: News) {
        let (chat, last) = (news.summary.chat, news.summary.last);
        let Some(asked) = self.asked_of(&chat, caller) else { return };
        let status = news.status;
        let waiting = status.queue.iter().any(|m| m.id == asked.message);
        let running = status.turn == "running";
        if asked.answering && running && last != asked.last {
            self.update(&chat, |a| (a.last, a.reply_was_thought) = (last, true));
        }
        // The link keeps news in order, so the message's turn is the first to run once it left the queue.
        if waiting || status.turn.is_empty() || running == asked.answering {
            return; // news of the turn before it, or nothing new
        }
        self.update(&chat, |a| a.answering = running);
        let mut told = serde_json::json!({ "chat": chat, "device": caller, "state": status.turn });
        if !status.error.is_empty() {
            told["error"] = status.error.into();
        }
        net.host.event("turn".into(), told.to_string());
        if status.turn == "done" || status.turn == "stopped" {
            let (net, caller) = (net.clone(), caller.to_string());
            // Off the link, which keeps answering pings meanwhile.
            tokio::spawn(async move { net.chats.tell_reply(&net, &caller, &chat, asked.since).await });
        }
    }

    /// Tells the app a piece of the reply caller is writing to the watch's message.
    pub fn take_step(&self, net: &Net, caller: &str, step: Step) {
        let Some(asked) = self.asked_of(&step.chat, caller) else { return };
        if !asked.answering {
            return;
        }
        let parts: Vec<Part> = step.parts.into_iter().filter(|p| !p.text.is_empty()).collect();
        let mut told = serde_json::json!({ "chat": &step.chat, "parts": parts });
        if asked.reply_was_thought {
            // The model worked on after what it wrote before, so that was a note beside a tool call, not its reply.
            told["replyWasThought"] = true.into();
            self.update(&step.chat, |a| a.reply_was_thought = false);
        }
        net.host.event("step".into(), told.to_string());
    }

    /// Tells the app the reply runner wrote in chat after the watch's last
    /// message: the text of its events since, without its thoughts.
    async fn tell_reply(&self, net: &Net, runner: &str, chat: &str, since: Option<DateTime<Utc>>) {
        let mut path = format!("/chats/{chat}/events");
        if let Some(since) = since {
            path += &format!("?since={}", since.to_rfc3339_opts(SecondsFormat::Nanos, true));
        }
        let Ok(body) = net.call(runner, Method::GET, &path, None::<&()>).await else {
            return;
        };
        let Ok(events) = serde_json::from_slice::<Vec<Event>>(&body) else { return };
        if let Some(last) = events.last() {
            self.update(chat, |a| a.since = Some(last.timestamp));
        }
        net.host
            .event("reply".into(), serde_json::json!({ "chat": chat, "text": reply(&events) }).to_string());
    }

    /// The chat the watch asked in, if caller runs it.
    fn asked_of(&self, chat: &str, caller: &str) -> Option<Asked> {
        self.asked.lock().unwrap().get(chat).filter(|a| a.runner == caller).cloned()
    }

    fn update(&self, chat: &str, change: impl FnOnce(&mut Asked)) {
        if let Some(asked) = self.asked.lock().unwrap().get_mut(chat) {
            change(asked);
        }
    }
}

/// The text xenon wrote after the last of the person's messages and its
/// last tool call in events, without its thoughts: text written with or
/// before a call is a note of the model at work.
fn reply(events: &[Event]) -> String {
    let calls = |e: &Event| e.content.iter().flat_map(|c| &c.parts).any(|p| p.function_call.is_some());
    let start = events.iter().rposition(|e| e.author == "user" || calls(e)).map_or(0, |i| i + 1);
    let text: Vec<&str> = events[start..]
        .iter()
        .filter(|e| e.author == "xenon")
        .flat_map(|e| e.content.iter().flat_map(|c| &c.parts))
        .filter(|p| !p.thought && !p.text.is_empty())
        .map(|p| p.text.as_str())
        .collect();
    text.join("\n\n")
}

/// A device's refusal as Go says it: its word as it is, or else its plain
/// answer with its name.
fn refusal(device: &str, why: &str) -> String {
    let is_word = serde_json::from_str::<serde_json::Value>(why).is_ok_and(|v| v.get("word").is_some());
    if is_word { why.to_string() } else { format!("{device}: {why}") }
}

/// Whether id is safe in a path, as the IDs the app makes are.
fn is_id(id: &str) -> bool {
    (1..=64).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_reply_is_what_xenon_wrote_after_the_last_message_and_tool_call() {
        let events: Vec<Event> = serde_json::from_str(
            r#"[
            {"author":"xenon","timestamp":"2026-11-28T10:00:00Z","content":{"parts":[{"text":"an earlier reply"}]}},
            {"author":"user","timestamp":"2026-11-28T10:01:00Z","content":{"parts":[{"text":"what time is it?"}]}},
            {"author":"xenon","timestamp":"2026-11-28T10:01:01Z","content":{"parts":[{"text":"Let me look.","thought":true},{"text":"Checking."}]}},
            {"author":"xenon","timestamp":"2026-11-28T10:01:02Z","content":{"parts":[{"text":"Refs changed."},{"functionCall":{"name":"local_time","args":{}}}]}},
            {"author":"xenon","timestamp":"2026-11-28T10:01:03Z","content":{"parts":[{"text":"It's ten."}]}}
            ]"#,
        )
        .unwrap();
        assert_eq!(reply(&events), "It's ten.");
        assert_eq!(reply(&[]), "");
    }

    #[test]
    fn a_refusal_keeps_a_word_and_names_the_device_otherwise() {
        let offline = r#"{"word":"chat.offline","args":{"device":"mac"}}"#;
        assert_eq!(refusal("pixel", offline), offline);
        assert_eq!(refusal("pixel", "busy"), "pixel: busy");
        assert_eq!(refusal("pixel", "42"), "pixel: 42");
    }

    #[test]
    fn only_plain_ids_go_in_a_path() {
        assert!(is_id("0F8E-0259_ab"));
        assert!(!is_id(""));
        assert!(!is_id("../state"));
        assert!(!is_id("a?b"));
        assert!(!is_id(&"a".repeat(65)));
    }
}
