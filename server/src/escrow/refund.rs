//! Full refunds of a paid order: items + delivery go back to the buyer, the
//! platform takes no cut (and absorbs the provider's collection fee).
//!
//! Two steps, so no provider call ever runs inside a DB transaction:
//! 1. [`begin_refund`] (inside the caller's transaction, under the order lock):
//!    order `paid -> refund_pending`, optional stock restore, a `refunds` row
//!    with a fresh `RF` reference (status `requested`), ledger `escrow -T`,
//!    `refunds +T` (key `("refund", id)`), and the absorbed collection fee
//!    `provider_fees +share`, `platform_revenue -share` (key
//!    `("refund_fee", id)`, none when the share is 0). A courier shipment is
//!    moved in the same transaction ([`shipments::on_refund`]): a booked one goes
//!    to the cancel outbox, so the refund never depends on the courier.
//! 2. [`send_refund`] (after commit): claims the row, calls `provider.refund`
//!    with the same reference every time, and records the answer:
//!    - Ok: refund `processing` (the buyer gets the money within about 10
//!      working days; not `completed`), order `refunded`. A `partial` refund
//!      (`refunds.kind`, see [`super::partial`]) leaves its order `completed`:
//!      the rest of the order's money was released to the seller;
//!    - NotSupported: refund `manual`, order stays `refund_pending` (the owner
//!      refunds by hand, then marks the refund done, which makes it `refunded`);
//!    - Rejected: refund `failed`, order stays `refund_pending` (owner follow-up);
//!    - Unavailable/Timeout: refund stays `requested` with `last_error`, order
//!      stays `refund_pending`; a later call retries with the SAME reference.
//!
//!    A refund that used up [`MAX_REFUND_ATTEMPTS`] sends is never claimed
//!    again (the sweeper moves it to `manual`), whoever calls: the job, a buyer
//!    re-cancel or an owner refund.

use std::time::Duration;

use anyhow::Context;
use serde_json::json;
use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    AppState, audit,
    checkout::service::busy_err,
    delivery::shipments,
    disputes,
    error::AppError,
    ledger::{self, Account, Entry},
    limits::MAX_STOCK,
    notify::{kinds::Kind, service as notify},
    payments::{self, ProviderError, RefundRequest, RefundState},
    stock,
};

const REFERENCE_PREFIX: &str = "RF";
const LOCK_TIMEOUT: &str = "SET LOCAL lock_timeout = '5s'";
/// Longest wait for the provider's refund answer. Well under the 2-minute
/// claim, so a slow call cannot outlive its claim; past it the outcome is a Timeout.
pub const REFUND_CALL_TIMEOUT: Duration = Duration::from_secs(30);
/// Refund sends (the inline one included) before a `requested` refund goes to
/// `manual` for the owner (same cap as payouts).
pub const MAX_REFUND_ATTEMPTS: i32 = 8;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RefundOutcome {
    pub refund_id: Uuid,
    pub reference: String,
    /// The refund's status after this call: requested, processing, completed, failed or manual.
    pub status: String,
}

fn db_err(ctx: &'static str) -> impl FnOnce(sqlx::Error) -> AppError {
    busy_err("order_busy", ctx)
}

/// The owner's refund from the admin route, audited with `actor` and `note`.
/// Beyond what [`refund_order`] accepts, it refunds a **held** `picked_up`,
/// `out_for_delivery` or `delivered` order (a complaint the owner decided for
/// the buyer), without restoring stock: the goods may be with the buyer
/// (returns are plan 5). An
/// unheld shipped order is 409 `order_not_held` (hold it first, which stops
/// its release). Not a no-op on retry: an order already `refund_pending` or
/// `refunded` (or in any other state) is 409 `invalid_order_state` naming it;
/// a `completed` order is 409 `already_released`. An order with an open
/// dispute is 409 `dispute_open`: its decision settles it ([`crate::disputes::decide`]).
pub async fn owner_refund_order(
    state: &AppState,
    order_id: Uuid,
    actor: Uuid,
    note: &str,
) -> Result<RefundOutcome, AppError> {
    // Decides only whether to take the variant locks (they come before the
    // order lock); begin_refund restores stock only for an order still `paid`
    // under the lock.
    let status: String = sqlx::query_scalar("SELECT status::text FROM orders WHERE id = $1")
        .bind(order_id)
        .fetch_optional(&state.db)
        .await
        .context("load order")?
        .ok_or(AppError::NotFound)?;
    let mut tx = state.db.begin().await.context("begin")?;
    sqlx::query(LOCK_TIMEOUT)
        .execute(&mut *tx)
        .await
        .context("set lock_timeout")?;
    let begun = begin(&mut tx, order_id, status == "paid", "owner_decision", true).await?;
    // Checked under the order lock `begin` took; an error rolls back what it
    // booked. An open dispute is settled through its decision, never directly.
    if disputes::service::open_for_order(&mut tx, order_id)
        .await?
        .is_some()
    {
        return Err(AppError::Conflict("dispute_open"));
    }
    audit::record(
        &mut tx,
        Some(actor),
        "admin.order_refunded",
        "order",
        Some(order_id),
        json!({
            "note": note,
            "prior_status": begun.prior_status,
            "refund_id": begun.refund_id,
            "restore_stock": begun.restored,
        }),
    )
    .await?;
    tx.commit().await.map_err(db_err("commit refund"))?;
    send_refund(state, begun.refund_id).await
}

/// The owner's full refund of a dispute (reason `dispute_refund`), **inside
/// the caller's transaction**: what [`owner_refund_order`] books (a held
/// shipped order, no stock restored, the platform absorbs the collection
/// fee), without its audit or commit. Returns the refund id. It sends
/// nothing: after the commit the caller sends the refund with
/// [`send_refund`] (never inside the transaction).
pub async fn owner_begin_in(conn: &mut PgConnection, order_id: Uuid) -> Result<Uuid, AppError> {
    Ok(begin(conn, order_id, false, "dispute_refund", true)
        .await?
        .refund_id)
}

struct Begun {
    refund_id: Uuid,
    prior_status: String,
    restored: bool,
}

/// Refunds a `paid` order in full, or retries the provider call of an order
/// already `refund_pending`. `restore_stock` puts the sold units back on hand
/// (false when they were never taken, e.g. paid after expiry with no stock).
/// A `completed` order is 409 `already_released` (clawback is plan 5); any
/// other status is 409 `not_refundable`. Idempotent: a refunded order returns
/// its refund unchanged.
pub async fn refund_order(
    state: &AppState,
    order_id: Uuid,
    restore_stock: bool,
) -> Result<RefundOutcome, AppError> {
    let mut tx = state.db.begin().await.context("begin")?;
    sqlx::query(LOCK_TIMEOUT)
        .execute(&mut *tx)
        .await
        .context("set lock_timeout")?;
    let refund_id = begin_refund(&mut tx, order_id, restore_stock, "refund").await?;
    tx.commit().await.map_err(db_err("commit refund"))?;
    send_refund(state, refund_id).await
}

/// Step 1 (see the module docs), inside the caller's transaction. Locks the
/// order's variants (only when restoring stock, id order), then the order.
/// Callers that already hold those locks (settlement) may call it directly.
/// Returns the refund id; for an order already `refund_pending`/`refunded`,
/// the existing refund's id with nothing changed.
pub async fn begin_refund(
    conn: &mut PgConnection,
    order_id: Uuid,
    restore_stock: bool,
    reason: &str,
) -> Result<Uuid, AppError> {
    Ok(begin(conn, order_id, restore_stock, reason, false)
        .await?
        .refund_id)
}

/// [`begin_refund`]; `owner` widens and tightens it as [`owner_refund_order`]
/// documents.
async fn begin(
    conn: &mut PgConnection,
    order_id: Uuid,
    restore_stock: bool,
    reason: &str,
    owner: bool,
) -> Result<Begun, AppError> {
    // (variant, quantity, on-hand stock at the order's branch under the locks)
    let mut branch = None;
    let items: Vec<(Uuid, i32, i32)> = if restore_stock {
        // An order's branch never changes, so it is read before the order lock.
        let branch_id: Uuid = sqlx::query_scalar("SELECT branch_id FROM orders WHERE id = $1")
            .bind(order_id)
            .fetch_optional(&mut *conn)
            .await
            .context("load order branch")?
            .ok_or(AppError::NotFound)?;
        branch = Some(branch_id);
        let items: Vec<(Uuid, i32)> = sqlx::query_as(
            "SELECT variant_id, quantity FROM order_items WHERE order_id = $1 ORDER BY variant_id",
        )
        .bind(order_id)
        .fetch_all(&mut *conn)
        .await
        .context("load order items")?;
        let ids: Vec<Uuid> = items.iter().map(|(id, _)| *id).collect();
        sqlx::query(
            "SELECT id FROM product_variants WHERE id = ANY($1) ORDER BY id FOR NO KEY UPDATE",
        )
        .bind(&ids)
        .fetch_all(&mut *conn)
        .await
        .map_err(db_err("lock variants"))?;
        // Then the branch rows (lock order), with what each holds on hand.
        let mut out = Vec::with_capacity(items.len());
        for (id, q) in items {
            let on_hand = stock::lock_counts(conn, branch_id, id).await?.stock;
            out.push((id, q, on_hand));
        }
        out
    } else {
        Vec::new()
    };

    let (status, items_total, delivery_fee, fee_share, checkout_id, provider, held): (
        String,
        i64,
        i64,
        i64,
        Uuid,
        String,
        bool,
    ) = sqlx::query_as(
        "SELECT o.status::text, o.items_total_kobo, o.delivery_fee_kobo, \
                    o.collection_fee_share_kobo + o.collection_fee_courier_kobo, \
                    o.checkout_id, c.provider, \
                    o.held_at IS NOT NULL \
             FROM orders o JOIN checkouts c ON c.id = o.checkout_id \
             WHERE o.id = $1 FOR UPDATE OF o",
    )
    .bind(order_id)
    .fetch_optional(&mut *conn)
    .await
    .map_err(db_err("lock order"))?
    .ok_or(AppError::NotFound)?;
    let state_err =
        || AppError::ConflictDetail("invalid_order_state", format!("order is {status}"));
    match status.as_str() {
        "paid" => {}
        "picked_up" | "out_for_delivery" | "delivered" if owner && held => {}
        "picked_up" | "out_for_delivery" | "delivered" if owner => {
            return Err(AppError::Conflict("order_not_held"));
        }
        "refund_pending" | "refunded" if owner => return Err(state_err()),
        "refund_pending" | "refunded" => {
            let id: Uuid = sqlx::query_scalar("SELECT id FROM refunds WHERE order_id = $1")
                .bind(order_id)
                .fetch_one(&mut *conn)
                .await
                .context("load refund")?;
            return Ok(Begun {
                refund_id: id,
                prior_status: status,
                restored: false,
            });
        }
        "completed" => return Err(AppError::Conflict("already_released")),
        _ if owner => return Err(state_err()),
        _ => return Err(AppError::Conflict("not_refundable")),
    }
    // Only goods still with the seller go back on hand.
    let restore = restore_stock && status == "paid";
    let amount = items_total
        .checked_add(delivery_fee)
        .ok_or_else(|| anyhow::anyhow!("refund amount overflow"))?;

    // A handover code still on the order can no longer be used.
    sqlx::query(
        "UPDATE orders SET status = 'refund_pending', handover_code_enc = NULL WHERE id = $1",
    )
    .bind(order_id)
    .execute(&mut *conn)
    .await
    .context("mark refund pending")?;
    shipments::on_refund(conn, order_id).await?;
    // Units back on hand at the order's branch, clamped at the stock cap (the
    // seller may have restocked meanwhile); the clamped units are recorded in the
    // audit row.
    let mut clamped_units: i64 = 0;
    if let (true, Some(branch)) = (restore, branch) {
        for (variant_id, quantity, on_hand) in &items {
            let wanted = i64::from(*on_hand) + i64::from(*quantity);
            let clamped = (wanted - i64::from(MAX_STOCK)).max(0);
            clamped_units += clamped;
            let back = i32::try_from(i64::from(*quantity) - clamped).context("restore range")?;
            stock::apply(conn, branch, *variant_id, back, 0).await?;
        }
    }
    let reference = payments::new_reference(REFERENCE_PREFIX);
    let refund_id: Uuid = sqlx::query_scalar(
        "INSERT INTO refunds (order_id, reference, provider, amount_kobo, reason) \
         VALUES ($1, $2, $3, $4, $5) RETURNING id",
    )
    .bind(order_id)
    .bind(&reference)
    .bind(&provider)
    .bind(amount)
    .bind(reason)
    .fetch_one(&mut *conn)
    .await
    .context("insert refund")?;
    notify::tell_buyer(conn, Kind::RefundStarted, order_id).await?;
    let entry = |account, amount_kobo| Entry {
        order_id: Some(order_id),
        checkout_id: Some(checkout_id),
        account,
        amount_kobo,
        kind: "refund",
        reference: Some(reference.clone()),
    };
    ledger::post(
        conn,
        ("refund", &refund_id.to_string()),
        &[
            entry(Account::Escrow, -amount),
            entry(Account::Refunds, amount),
        ],
    )
    .await?;
    // The provider kept its collection fee on the payment and the buyer gets
    // the full amount back, so the platform absorbs the fee (by ruling). It
    // is booked here, as release books it, so `provider_fees` matches cash.
    if fee_share > 0 {
        const FEE_KIND: &str = "refund_fee";
        let fee_entry = |account, amount_kobo| Entry {
            kind: FEE_KIND,
            ..entry(account, amount_kobo)
        };
        ledger::post(
            conn,
            (FEE_KIND, &refund_id.to_string()),
            &[
                fee_entry(Account::ProviderFees, fee_share),
                fee_entry(Account::PlatformRevenue, -fee_share),
            ],
        )
        .await?;
    }
    audit::record(
        conn,
        None,
        "order.refund_requested",
        "order",
        Some(order_id),
        json!({
            "refund_id": refund_id,
            "amount_kobo": amount,
            "absorbed_fee_kobo": fee_share,
            "restore_stock": restore,
            "clamped_units": clamped_units,
        }),
    )
    .await?;
    Ok(Begun {
        refund_id,
        prior_status: status,
        restored: restore,
    })
}

#[derive(sqlx::FromRow)]
struct Claimed {
    order_id: Uuid,
    reference: String,
    provider: String,
    amount_kobo: i64,
    reason: String,
    /// `full` or `partial`; only a full refund moves the order to `refunded`.
    kind: String,
    /// Fencing token: the outcome is written only while the claim still holds it.
    claimed_until: OffsetDateTime,
    payment_reference: String,
}

/// Step 2 (see the module docs). Never call it inside an open transaction.
/// Only one caller at a time sends a given refund (a 2-minute claim on the row,
/// and the provider call is cut off after [`REFUND_CALL_TIMEOUT`]); anyone else
/// gets the refund's current status. The outcome is written only if the claim
/// is still ours (`sending_until` unchanged), so a late answer never
/// overwrites a newer sender's.
pub async fn send_refund(state: &AppState, refund_id: Uuid) -> Result<RefundOutcome, AppError> {
    let claimed: Option<Claimed> = sqlx::query_as(
        "UPDATE refunds r SET sending_until = now() + interval '2 minutes', \
                attempts = attempts + 1, updated_at = now() \
         FROM orders o JOIN checkouts c ON c.id = o.checkout_id \
         WHERE r.id = $1 AND o.id = r.order_id AND r.status = 'requested' \
           AND r.attempts < $2 \
           AND (r.sending_until IS NULL OR r.sending_until < now()) \
         RETURNING r.order_id, r.reference, r.provider, r.amount_kobo, r.reason, r.kind, \
                   r.sending_until AS claimed_until, c.reference AS payment_reference",
    )
    .bind(refund_id)
    .bind(MAX_REFUND_ATTEMPTS)
    .fetch_optional(&state.db)
    .await
    .context("claim refund")?;
    let Some(c) = claimed else {
        return current(&state.db, refund_id).await;
    };

    let result = match state.providers.by_name(&c.provider) {
        Some(provider) => {
            let call = provider.refund(RefundRequest {
                reference: c.reference.clone(),
                payment_reference: c.payment_reference.clone(),
                amount_kobo: c.amount_kobo,
                reason: c.reason.clone(),
            });
            tokio::time::timeout(REFUND_CALL_TIMEOUT, call)
                .await
                .unwrap_or(Err(ProviderError::Timeout))
        }
        None => Err(ProviderError::Unavailable(anyhow::anyhow!(
            "provider not configured"
        ))),
    };
    // (refund status, provider refund id, accepted?, sanitised error)
    let (status, provider_id, accepted, error): (&str, Option<String>, bool, Option<&str>) =
        match result {
            Ok(h) => ("processing", Some(h.provider_refund_id), true, None),
            // The buyer is not paid back until the owner refunds by hand.
            Err(ProviderError::NotSupported) => ("manual", None, false, None),
            Err(ProviderError::Rejected { .. }) => ("failed", None, false, Some("rejected")),
            Err(ProviderError::Timeout) => ("requested", None, false, Some("timed out")),
            Err(_) => ("requested", None, false, Some("unavailable")),
        };
    tracing::info!(
        provider = c.provider.as_str(),
        outcome = status,
        "refund sent"
    );

    let mut tx = state.db.begin().await.context("begin")?;
    // Lock order: orders before refunds.
    sqlx::query("SELECT id FROM orders WHERE id = $1 FOR UPDATE")
        .bind(c.order_id)
        .execute(&mut *tx)
        .await
        .map_err(db_err("lock order"))?;
    // Fenced on our claim: if it expired and another sender claimed the row,
    // that sender owns the outcome and this late answer is dropped.
    let fenced: Option<Uuid> = sqlx::query_scalar(
        "UPDATE refunds SET status = $2::refund_status, \
                provider_refund_id = COALESCE($3, provider_refund_id), \
                last_error = $4, sending_until = NULL, updated_at = now(), \
                timeouts = timeouts + CASE WHEN $4 = 'timed out' THEN 1 ELSE 0 END \
         WHERE id = $1 AND status = 'requested' AND sending_until = $5 RETURNING id",
    )
    .bind(refund_id)
    .bind(status)
    .bind(&provider_id)
    .bind(error)
    .bind(c.claimed_until)
    .fetch_optional(&mut *tx)
    .await
    .context("record refund outcome")?;
    if fenced.is_none() {
        drop(tx);
        tracing::warn!(
            provider = c.provider.as_str(),
            outcome = status,
            "refund claim lost to a newer sender; late answer not recorded"
        );
        return current(&state.db, refund_id).await;
    }
    // A partial refund's order was released (`completed`) with the rest of
    // its money in the same transaction; only a full refund makes it `refunded`.
    let partial = c.kind == "partial";
    let done = accepted && !partial;
    if done {
        sqlx::query(
            "UPDATE orders SET status = 'refunded' WHERE id = $1 AND status = 'refund_pending'",
        )
        .bind(c.order_id)
        .execute(&mut *tx)
        .await
        .context("mark order refunded")?;
    }
    if accepted && partial {
        audit::record(
            &mut tx,
            None,
            "refund.partial_sent",
            "refund",
            Some(refund_id),
            json!({
                "order_id": c.order_id,
                "refund_id": refund_id,
                "refund_status": status,
                "amount_kobo": c.amount_kobo,
            }),
        )
        .await?;
    } else if done {
        audit::record(
            &mut tx,
            None,
            "order.refunded",
            "order",
            Some(c.order_id),
            json!({ "refund_id": refund_id, "refund_status": status }),
        )
        .await?;
    } else if status == "manual" {
        audit::record(
            &mut tx,
            None,
            "refund.manual_required",
            "refund",
            Some(refund_id),
            json!({ "order_id": c.order_id, "reason": "not_supported" }),
        )
        .await?;
    }
    tx.commit().await.context("commit")?;
    Ok(RefundOutcome {
        refund_id,
        reference: c.reference,
        status: status.to_string(),
    })
}

/// Asks the provider how a `processing` refund ended, and records a final answer: paid
/// makes it `completed`; failed, or stuck until a person acts, hands it to the owner as
/// `manual`, with a full refund's order back to `refund_pending` because the buyer has not
/// been paid. No money moves in the ledger: it left escrow when the refund was requested.
/// `true` when the provider gave an answer (even "not yet"); `false` when it has no lookup.
pub async fn check_refund(state: &AppState, refund_id: Uuid) -> Result<bool, AppError> {
    let row: Option<(Uuid, String, String, String, String, String)> = sqlx::query_as(
        "SELECT r.order_id, r.provider, r.provider_refund_id, r.reference, c.reference, r.kind \
         FROM refunds r JOIN orders o ON o.id = r.order_id \
         JOIN checkouts c ON c.id = o.checkout_id \
         WHERE r.id = $1 AND r.status = 'processing' AND r.provider_refund_id IS NOT NULL",
    )
    .bind(refund_id)
    .fetch_optional(&state.db)
    .await
    .context("load processing refund")?;
    let Some((order_id, provider_name, provider_id, reference, payment_reference, kind)) = row
    else {
        return Ok(false);
    };
    let provider = state
        .providers
        .by_name(&provider_name)
        .ok_or_else(|| anyhow::anyhow!("provider not configured"))?;
    // No transaction is open across the call.
    let call = provider.refund_status(&provider_id, &reference, &payment_reference);
    let answer = tokio::time::timeout(REFUND_CALL_TIMEOUT, call)
        .await
        .unwrap_or(Err(ProviderError::Timeout));
    let (status, settled_by, problem, action) = match answer {
        Ok(RefundState::Pending) => return Ok(true),
        Ok(RefundState::Completed) => ("completed", Some("provider"), None, "refund.completed"),
        Ok(RefundState::Failed) => (
            "manual",
            None,
            Some("failed at the provider"),
            "refund.manual_required",
        ),
        Ok(RefundState::NeedsAttention) => (
            "manual",
            None,
            Some("the provider needs attention"),
            "refund.manual_required",
        ),
        Err(ProviderError::NotSupported) => return Ok(false),
        Err(_) => return Err(anyhow::anyhow!("refund status unavailable").into()),
    };

    let mut tx = state.db.begin().await.context("begin")?;
    sqlx::query(LOCK_TIMEOUT)
        .execute(&mut *tx)
        .await
        .context("set lock_timeout")?;
    // Lock order: orders before refunds.
    sqlx::query("SELECT id FROM orders WHERE id = $1 FOR UPDATE")
        .bind(order_id)
        .execute(&mut *tx)
        .await
        .map_err(db_err("lock order"))?;
    // Fenced on `processing`: someone else may have settled it while we asked.
    let updated = sqlx::query(
        "UPDATE refunds SET status = $2::refund_status, settled_by = $3, last_error = $4, \
                next_attempt_at = NULL, updated_at = now() \
         WHERE id = $1 AND status = 'processing'",
    )
    .bind(refund_id)
    .bind(status)
    .bind(settled_by)
    .bind(problem)
    .execute(&mut *tx)
    .await
    .context("record refund status")?;
    if updated.rows_affected() != 1 {
        return Ok(true);
    }
    if status == "manual" && kind == "full" {
        sqlx::query(
            "UPDATE orders SET status = 'refund_pending' WHERE id = $1 AND status = 'refunded'",
        )
        .bind(order_id)
        .execute(&mut *tx)
        .await
        .context("reopen refunded order")?;
    }
    audit::record(
        &mut tx,
        None,
        action,
        "refund",
        Some(refund_id),
        json!({ "order_id": order_id, "reason": problem }),
    )
    .await?;
    tx.commit().await.context("commit refund status")?;
    tracing::info!(
        provider = provider_name.as_str(),
        outcome = status,
        "refund settled"
    );
    Ok(true)
}

async fn current(db: &sqlx::PgPool, refund_id: Uuid) -> Result<RefundOutcome, AppError> {
    let (reference, status): (String, String) =
        sqlx::query_as("SELECT reference, status::text FROM refunds WHERE id = $1")
            .bind(refund_id)
            .fetch_optional(db)
            .await
            .context("load refund")?
            .ok_or(AppError::NotFound)?;
    Ok(RefundOutcome {
        refund_id,
        reference,
        status,
    })
}
