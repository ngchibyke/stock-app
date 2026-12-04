//! Limits per network address on the routes anyone can call without signing in.

mod common;

use std::{net::SocketAddr, sync::Arc};

use axum::{Router, body::Body, extract::ConnectInfo, http::Request};
use common::TestApp;
use http_body_util::BodyExt;
use server::address_limit::AddressLimiter;
use sqlx::PgPool;
use tower::ServiceExt;

/// A POST arriving from `peer`, with an optional `X-Forwarded-For`. The empty body is
/// refused by validation, which is enough to be counted and keeps the test fast.
async fn post(router: &Router, path: &str, peer: &str, forwarded: Option<&str>) -> (u16, String) {
    let mut req = Request::builder()
        .method("POST")
        .uri(path)
        .header("content-type", "application/json");
    if let Some(f) = forwarded {
        req = req.header("x-forwarded-for", f);
    }
    let mut req = req.body(Body::from("{}")).unwrap();
    let peer: SocketAddr = peer.parse().unwrap();
    req.extensions_mut().insert(ConnectInfo(peer));
    let res = router.clone().oneshot(req).await.unwrap();
    let status = res.status().as_u16();
    let bytes = res.into_body().collect().await.unwrap().to_bytes();
    (status, String::from_utf8_lossy(&bytes).into_owned())
}

async fn use_up(router: &Router, path: &str, peer: &str, forwarded: Option<&str>, times: u32) {
    for i in 0..times {
        let (status, body) = post(router, path, peer, forwarded).await;
        assert_ne!(status, 429, "{path} attempt {i}: {body}");
    }
}

const A: &str = "203.0.113.5:4000";
const B: &str = "203.0.113.6:4000";

#[sqlx::test]
async fn each_open_route_stops_one_address_after_its_allowance(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let router = server::build_app(app.state.clone());
    for (path, allowed) in [
        ("/auth/sign-in", 30),
        ("/auth/sign-up", 20),
        ("/auth/password-reset", 20),
        ("/auth/verify-phone", 30),
    ] {
        use_up(&router, path, A, None, allowed).await;
        let (status, body) = post(&router, path, A, None).await;
        assert_eq!(status, 429, "{path}: {body}");
        assert!(body.contains("\"too_many_attempts\""), "{body}");
        // A new connection from the same machine is the same address.
        assert_eq!(post(&router, path, "203.0.113.5:5999", None).await.0, 429);
        // Someone else is unaffected.
        assert_ne!(post(&router, path, B, None).await.0, 429, "{path}");
    }
}

#[sqlx::test]
async fn guessing_reset_codes_shares_the_allowance_for_guessing_sign_up_codes(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let router = server::build_app(app.state.clone());
    use_up(&router, "/auth/verify-phone", A, None, 30).await;
    let (status, _) = post(&router, "/auth/password-reset/confirm", A, None).await;
    assert_eq!(status, 429);
}

#[sqlx::test]
async fn a_forwarded_address_is_ignored_unless_a_proxy_is_trusted(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let router = server::build_app(app.state.clone());
    for i in 0..30 {
        post(
            &router,
            "/auth/sign-in",
            A,
            Some(&format!("198.51.100.{i}")),
        )
        .await;
    }
    let (status, _) = post(&router, "/auth/sign-in", A, Some("198.51.100.200")).await;
    assert_eq!(status, 429, "a made-up header must not reset the count");
}

#[sqlx::test]
async fn behind_one_proxy_the_address_the_proxy_saw_is_counted(pool: PgPool) {
    let mut app = TestApp::new(pool).await;
    app.state.address_limits = Arc::new(AddressLimiter::new(1));
    let router = server::build_app(app.state.clone());
    let proxy = "127.0.0.1:9000";
    use_up(&router, "/auth/sign-in", proxy, Some("198.51.100.1"), 30).await;
    // Whatever the caller wrote in front, the last entry is the proxy's.
    let spoofed = Some("192.0.2.77, 198.51.100.1");
    assert_eq!(post(&router, "/auth/sign-in", proxy, spoofed).await.0, 429);
    let other = Some("198.51.100.2");
    assert_ne!(post(&router, "/auth/sign-in", proxy, other).await.0, 429);
}

#[sqlx::test]
async fn other_routes_are_not_limited(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let router = server::build_app(app.state.clone());
    for _ in 0..40 {
        assert_ne!(post(&router, "/auth/sign-out", A, None).await.0, 429);
    }
}

#[sqlx::test]
async fn the_listening_server_knows_who_is_calling(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let addr = app.spawn_server().await;
    let client = reqwest::Client::new();
    let url = format!("http://{addr}/auth/sign-in");
    let mut last = 0;
    for _ in 0..31 {
        last = client
            .post(&url)
            .header("content-type", "application/json")
            .body("{}")
            .send()
            .await
            .unwrap()
            .status()
            .as_u16();
    }
    assert_eq!(last, 429);
}
