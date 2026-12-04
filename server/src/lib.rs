pub mod access_codes;
pub mod address_limit;
pub mod admin;
pub mod app_config;
pub mod art;
pub mod audit;
pub mod auth;
pub mod cart;
pub mod catalog;
pub mod chat;
pub mod checkout;
pub mod config;
pub mod couriers;
pub mod crypto;
pub mod delivery;
pub mod disputes;
pub mod error;
pub mod escrow;
pub mod extract;
pub mod identity;
pub mod ledger;
pub mod limits;
pub mod market;
pub mod moderation;
pub mod money;
pub mod notify;
pub mod orders;
pub mod partners;
pub mod payments;
pub mod payout_accounts;
pub mod phone;
pub mod privacy;
pub mod products;
pub mod ready;
pub mod reviews;
pub mod settings;
pub mod statement;
pub mod stock;
pub mod stores;
pub mod uploads;
pub mod web;

use axum::{Json, Router, extract::MatchedPath, http::Request, routing::get};
use std::sync::Arc;

use serde_json::{Value, json};
use sqlx::PgPool;
use tower_http::trace::TraceLayer;

use crate::{
    auth::otp::OtpSender, crypto::FieldCipher, error::AppError, payments::ProviderRegistry,
};

#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub cipher: Arc<FieldCipher>,
    pub index_key: Arc<[u8; 32]>,
    pub otp: Arc<dyn OtpSender>,
    /// Configured payment providers. Production never registers `FakeProvider`.
    pub providers: Arc<ProviderRegistry>,
    /// Fixed return URL sent to the payment provider (config `PUBLIC_REDIRECT_URL`).
    pub payment_redirect_url: String,
    /// Cooldown and concurrency cap on outbound payment verify calls.
    pub verify_gate: Arc<payments::VerifyGate>,
    /// Postcode check for delivery addresses (`ManualPostcode` until a NIPOST adapter exists).
    pub postcodes: Arc<dyn delivery::postcode::PostcodeProvider>,
    /// Courier provider (Shipbubble); `None` when no key is configured.
    pub courier: Option<Arc<dyn couriers::CourierProvider>>,
    /// Tone check for chat and reviews. Production always has a real one.
    pub tone: Arc<dyn moderation::tone::ToneChecker>,
    /// Photo storage. Production always has a real one.
    pub objects: Arc<dyn uploads::store::ObjectStore>,
    /// Sends notices to devices. Production always has a real one.
    pub push: Arc<dyn notify::push::PushSender>,
    /// Live pushes to open sockets.
    pub chat_hub: Arc<chat::hub::ChatHub>,
    /// The provider's daily statement, for reconciliation. `None` until a
    /// provider adapter exists (see [`statement`]).
    pub statements: Option<Arc<dyn statement::StatementSource>>,
    /// What `GET /app/config` answers (config `APP_*`).
    pub app_config: Arc<app_config::AppClientConfig>,
    /// The market map and its room types, checked once at startup.
    pub market: Arc<market::layout::Layout>,
    /// Identity check provider; `None` until `IDENTITY_PROVIDER` is set (starts answer 503).
    pub identity: Option<Arc<dyn identity::IdentityProvider>>,
    /// Key of the NIN fingerprint (`NIN_INDEX_KEY`), its own key. `None` disables the check.
    pub nin_key: Option<Arc<[u8; 32]>>,
    /// The partner-services seam: one gateway that is safe with no partner at all.
    pub partner: Arc<partners::PartnerGateway>,
    /// Per network address limits on the routes that need no sign-in.
    pub address_limits: Arc<address_limit::AddressLimiter>,
}

async fn health() -> Json<Value> {
    Json(json!({ "status": "ok" }))
}

/// Unknown paths get the JSON envelope; the path is never echoed back.
async fn not_found() -> AppError {
    AppError::NotFound
}

async fn method_not_allowed() -> AppError {
    AppError::MethodNotAllowed
}

/// Builds the application router. Request tracing records only the method,
/// the matched route template and the response status: never the URI query,
/// headers or bodies (no PII in logs).
pub fn build_app(state: AppState) -> Router {
    let trace = TraceLayer::new_for_http()
        .make_span_with(|req: &Request<_>| {
            let route = req
                .extensions()
                .get::<MatchedPath>()
                .map(MatchedPath::as_str)
                .unwrap_or("unmatched");
            tracing::info_span!("request", method = %req.method(), route = %route)
        })
        .on_request(())
        .on_response(
            |res: &axum::response::Response,
             latency: std::time::Duration,
             _span: &tracing::Span| {
                tracing::info!(
                    status = res.status().as_u16(),
                    latency_ms = latency.as_millis() as u64,
                    "response"
                );
            },
        );

    Router::new()
        .route("/health", get(health))
        .merge(app_config::router())
        .merge(auth::routes::router())
        .merge(access_codes::routes::router())
        .merge(stores::routes::router())
        .merge(products::routes::router())
        .merge(stock::router())
        .merge(catalog::categories::router())
        .merge(catalog::browse::router())
        .merge(catalog::stores::router())
        .merge(market::router())
        .merge(uploads::routes::router())
        .merge(settings::routes::router())
        .merge(payout_accounts::routes::router())
        .merge(cart::routes::router())
        .merge(checkout::routes::router())
        .merge(orders::routes::router())
        .merge(chat::routes::router())
        .merge(reviews::routes::router())
        .merge(disputes::routes::router())
        .merge(identity::routes::router())
        .merge(privacy::routes::router())
        .merge(ready::router())
        .merge(web::router())
        .merge(partners::routes::router())
        .merge(notify::routes::router())
        .merge(delivery::addresses::router())
        .merge(delivery::options::router())
        .merge(payments::webhooks::router())
        .merge(couriers::webhooks::router())
        .merge(admin::routes::router())
        // Must follow every route: it applies to the method routers registered so far.
        .method_not_allowed_fallback(method_not_allowed)
        .fallback(not_found)
        .layer(axum::middleware::from_fn_with_state(
            state.clone(),
            address_limit::enforce,
        ))
        .layer(trace)
        .with_state(state)
}

/// Options for the server's database pool. Every connection gets
/// `idle_in_transaction_session_timeout = 60s`: a transaction left open (a
/// stuck job claim, a hung request) is ended by Postgres instead of holding
/// its row locks and blocking VACUUM on the hot tables.
pub fn pool_options(max_connections: u32) -> sqlx::postgres::PgPoolOptions {
    sqlx::postgres::PgPoolOptions::new()
        .max_connections(max_connections)
        .after_connect(|conn, _meta| {
            Box::pin(async move {
                sqlx::Executor::execute(conn, "SET idle_in_transaction_session_timeout = '60s'")
                    .await?;
                Ok(())
            })
        })
}
