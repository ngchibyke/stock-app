//! The public pages the API serves: account deletion, and the payment return page.

mod common;

use axum::http::Method;
use common::TestApp;
use server::{
    app_config::AppClientConfig,
    web::{render_page, render_return_page},
};
use sqlx::PgPool;

async fn get(app: &TestApp, path: &str) -> (u16, axum::http::HeaderMap, String) {
    use axum::{body::Body, http::Request};
    use http_body_util::BodyExt;
    use tower::ServiceExt;
    let router = server::build_app(app.state.clone());
    let res = router
        .oneshot(
            Request::builder()
                .method(Method::GET)
                .uri(path)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let status = res.status().as_u16();
    let headers = res.headers().clone();
    let bytes = res.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        headers,
        String::from_utf8_lossy(&bytes).into_owned(),
    )
}

#[sqlx::test]
async fn the_page_explains_deletion_and_offers_sign_in_with_no_inline_code(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let (status, h, body) = get(&app, "/account-deletion").await;
    assert_eq!(status, 200);
    assert_eq!(h["content-type"], "text/html; charset=utf-8");
    assert_eq!(h["cache-control"], "no-store");
    assert_eq!(h["x-content-type-options"], "nosniff");
    assert_eq!(h["referrer-policy"], "no-referrer");
    let csp = h["content-security-policy"].to_str().unwrap();
    for part in [
        "default-src 'none'",
        "script-src 'self'",
        "connect-src 'self'",
        "frame-ancestors 'none'",
        "form-action 'none'",
    ] {
        assert!(csp.contains(part), "{csp}");
    }
    assert!(
        !csp.contains("unsafe-inline") && !csp.contains("unsafe-eval"),
        "{csp}"
    );
    for text in [
        "Delete your account",
        "30 days",
        "Keep my account",
        "Phone number",
        "Password",
        "Privacy and data",
    ] {
        assert!(body.contains(text), "missing {text}");
    }
    // Nothing inline: one external script, no handlers, no style attributes, no leftover slot.
    assert_eq!(body.matches("<script").count(), 1);
    assert!(body.contains("<script src=\"/account-deletion/page.js\">"));
    for bad in [
        "onclick=",
        "onsubmit=",
        "javascript:",
        "style=\"",
        "{{SUPPORT}}",
    ] {
        assert!(!body.contains(bad), "{bad}");
    }
    // The form fields have labels.
    for id in ["phone", "password"] {
        assert!(body.contains(&format!("for=\"{id}\"")) && body.contains(&format!("id=\"{id}\"")));
    }
}

#[sqlx::test]
async fn the_script_and_styles_are_served_and_keep_nothing_in_the_browser(pool: PgPool) {
    let app = TestApp::new(pool).await;
    let (status, h, js) = get(&app, "/account-deletion/page.js").await;
    assert_eq!(status, 200);
    assert_eq!(h["content-type"], "text/javascript; charset=utf-8");
    assert_eq!(h["x-content-type-options"], "nosniff");
    // The password and the token live in page memory only.
    for bad in [
        "localStorage",
        "sessionStorage",
        "document.cookie",
        "eval(",
        "innerHTML",
        "document.write",
    ] {
        assert!(!js.contains(bad), "{bad}");
    }
    assert!(js.contains("credentials: \"omit\""));
    // Every call goes to this server's own paths.
    for path in ["/auth/sign-in", "/me/deletion", "/auth/sign-out"] {
        assert!(js.contains(path), "{path}");
    }
    assert!(!js.contains("http://") && !js.contains("https://"));
    let (status, h, css) = get(&app, "/account-deletion/page.css").await;
    assert_eq!(status, 200);
    assert_eq!(h["content-type"], "text/css; charset=utf-8");
    assert!(css.contains("focus-visible"));
    // Anything else under it is not found, in the usual envelope.
    let (status, _, _) = get(&app, "/account-deletion/other").await;
    assert_eq!(status, 404);
}

#[sqlx::test]
async fn the_support_address_is_shown_when_there_is_one_and_always_escaped(pool: PgPool) {
    let mut app = TestApp::new(pool).await;
    let (_, _, body) = get(&app, "/account-deletion").await;
    assert!(!body.contains("mailto:"), "no address configured, no line");
    app.use_app_config(
        AppClientConfig::from_lookup(&|n| {
            (n == "APP_SUPPORT_EMAIL").then(|| "help@shop.example".to_string())
        })
        .unwrap(),
    );
    let (_, _, body) = get(&app, "/account-deletion").await;
    assert!(body.contains("<a href=\"mailto:help@shop.example\">help@shop.example</a>"));
    // Whatever the address holds cannot break out of the page.
    let tricky = render_page(Some("a\"><script>x</script>@e.ng"));
    assert!(!tricky.contains("<script>x"), "{tricky}");
    assert!(tricky.contains("&lt;script&gt;x"));
}

#[sqlx::test]
async fn the_payment_return_page_sends_the_buyer_back_to_the_app_without_signing_in(pool: PgPool) {
    let app = TestApp::new(pool).await;
    // The provider adds its own query to the address; none of it may reach the page.
    let (status, h, body) = get(
        &app,
        "/checkout/return?trxref=ref-123&reference=%3Cscript%3Ealert(1)%3C%2Fscript%3E",
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(h["content-type"], "text/html; charset=utf-8");
    assert_eq!(h["cache-control"], "no-store");
    assert_eq!(h["x-content-type-options"], "nosniff");
    assert_eq!(h["referrer-policy"], "no-referrer");
    let csp = h["content-security-policy"].to_str().unwrap();
    assert!(csp.contains("default-src 'none'"), "{csp}");
    assert!(!csp.contains("unsafe-"), "{csp}");
    for text in ["Go back to the Stallway app", "Paid", "do not pay again"] {
        assert!(body.contains(text), "missing {text}");
    }
    for bad in [
        "ref-123",
        "alert(1)",
        "<script",
        "style=\"",
        "{{SUPPORT}}",
        "mailto:",
        // The page cannot know the outcome, so it never claims one.
        "successful",
    ] {
        assert!(!body.contains(bad), "{bad}");
    }
    assert!(body.contains("href=\"/checkout/return/page.css\""));
    let (status, h, css) = get(&app, "/checkout/return/page.css").await;
    assert_eq!(status, 200);
    assert_eq!(h["content-type"], "text/css; charset=utf-8");
    assert!(css.contains("prefers-reduced-motion"));
    // Reading a checkout itself still needs a signed-in buyer.
    let (status, _, _) = get(&app, "/checkout/0b8f3f0e-0000-0000-0000-000000000000").await;
    assert_eq!(status, 401);
}

#[sqlx::test]
async fn the_payment_return_page_shows_the_support_address_escaped(pool: PgPool) {
    let mut app = TestApp::new(pool).await;
    app.use_app_config(
        AppClientConfig::from_lookup(&|n| {
            (n == "APP_SUPPORT_EMAIL").then(|| "help@shop.example".to_string())
        })
        .unwrap(),
    );
    let (_, _, body) = get(&app, "/checkout/return").await;
    assert!(body.contains("<a href=\"mailto:help@shop.example\">help@shop.example</a>"));
    let tricky = render_return_page(Some("a\"><script>x</script>@e.ng"));
    assert!(!tricky.contains("<script>x"), "{tricky}");
}
