//! What the other devices call on the watch, on the port every device
//! serves: its state, as Go's network.Serve answers, and the chats' calls a
//! device makes of each peer, as Go's chats.Routes answers them.

use std::convert::Infallible;
use std::sync::Arc;

use http_body_util::{BodyExt, Full, Limited};
use hyper::body::{Bytes, Incoming};
use hyper::{Method, Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use serde::de::DeserializeOwned;
use tailscale::netstack::TcpListener;

use crate::network::Net;

/// Bounds what a device sends in one call, as Go's chats do.
const MOST_SENT: usize = 1 << 20;

/// Answers each device that calls, until the app closes.
pub async fn serve(net: Arc<Net>, listener: TcpListener) {
    while let Ok(stream) = listener.accept().await {
        let net = net.clone();
        tokio::spawn(async move {
            let caller = net.caller(stream.remote_addr().ip()).await;
            let answer = hyper::service::service_fn(move |request| answer(net.clone(), caller.clone(), request));
            hyper::server::conn::http1::Builder::new()
                .serve_connection(TokioIo::new(stream), answer)
                .await
                .ok();
        });
    }
}

async fn answer(net: Arc<Net>, caller: Option<String>, request: Request<Incoming>) -> Result<Response<Full<Bytes>>, Infallible> {
    // The server's rules already keep other networks out; this is in case
    // they are ever wrong.
    let Some(caller) = caller else {
        return Ok(reply(StatusCode::FORBIDDEN, "Only devices of this network can call here."));
    };
    net.peers.saw(&net, &caller);
    let path = request.uri().path().to_string();
    let parts: Vec<&str> = path.split('/').skip(1).collect();
    let answered = match (request.method().clone(), parts.as_slice()) {
        (Method::GET, ["state"]) => Ok(serde_json::to_string(&net.state).expect("JSON of our own")),
        (Method::PUT, ["state"]) => take_state(&net, &caller, request).await,
        // The watch keeps no chats: the devices it asks keep them.
        (Method::GET, ["chats"]) => Ok("[]".into()),
        (Method::POST, ["chats", chat, "news"]) => take_news(&net, &caller, chat, request).await,
        (Method::POST, ["chats", chat, "step"]) => take_step(&net, &caller, chat, request).await,
        _ => return Ok(reply(StatusCode::NOT_FOUND, "Not here.")),
    };
    Ok(match answered {
        Ok(body) => reply(StatusCode::OK, &body),
        Err(why) => reply(StatusCode::BAD_REQUEST, &why),
    })
}

async fn take_state(net: &Net, caller: &str, request: Request<Incoming>) -> Result<String, String> {
    net.peers.set(net, caller, read(request).await?).await;
    Ok(String::new())
}

async fn take_news(net: &Net, caller: &str, chat: &str, request: Request<Incoming>) -> Result<String, String> {
    net.chats.hear(net, caller, chat, read(request).await?).await;
    Ok("{}".into())
}

async fn take_step(net: &Net, caller: &str, chat: &str, request: Request<Incoming>) -> Result<String, String> {
    net.chats.take_step(net, caller, chat, read(request).await?);
    Ok("{}".into())
}

/// Reads request's JSON body, if it isn't over MOST_SENT.
async fn read<T: DeserializeOwned>(request: Request<Incoming>) -> Result<T, String> {
    let body = Limited::new(request.into_body(), MOST_SENT)
        .collect()
        .await
        .map_err(|e| e.to_string())?
        .to_bytes();
    serde_json::from_slice(&body).map_err(|e| e.to_string())
}

fn reply(status: StatusCode, body: &str) -> Response<Full<Bytes>> {
    let mut response = Response::new(Full::new(Bytes::from(body.to_string())));
    *response.status_mut() = status;
    response
}
