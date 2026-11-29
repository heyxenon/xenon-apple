//! What the other devices call on the watch, on the port every device
//! serves: the link, as Go's network.Routes answers it. The watch keeps no
//! chats, so it answers none of the chats' calls.

use std::convert::Infallible;
use std::sync::Arc;

use http_body_util::Full;
use hyper::body::{Bytes, Incoming};
use hyper::{Method, Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use tailscale::netstack::TcpListener;

use crate::network::Net;

/// Answers each device that calls, until the app closes.
pub async fn serve(net: Arc<Net>, listener: TcpListener) {
    while let Ok(stream) = listener.accept().await {
        let net = net.clone();
        tokio::spawn(async move {
            let caller = net.caller(stream.remote_addr().ip()).await;
            let answer = hyper::service::service_fn(move |request| answer(net.clone(), caller.clone(), request));
            hyper::server::conn::http1::Builder::new()
                .serve_connection(TokioIo::new(stream), answer)
                .with_upgrades()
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
    if request.method() == Method::GET && request.uri().path() == "/link" {
        return Ok(crate::link::accept(net, caller, request));
    }
    Ok(reply(StatusCode::NOT_FOUND, "Not here."))
}

fn reply(status: StatusCode, body: &str) -> Response<Full<Bytes>> {
    let mut response = Response::new(Full::new(Bytes::from(body.to_string())));
    *response.status_mut() = status;
    response
}
