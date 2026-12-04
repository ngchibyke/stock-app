//! Limits per network address on the routes anyone can call without signing in: sign-up,
//! sign-in, asking for a password reset and trying a code. The per-phone and per-account
//! limits stay; these stop one caller working through many phone numbers.
//!
//! An address is personal data, so it is kept in memory only, for at most the length of its
//! window: never stored, logged or sent anywhere. A restart forgets the counts, and two
//! server processes would each count on their own.

use std::{
    collections::HashMap,
    net::{IpAddr, Ipv6Addr, SocketAddr},
    sync::Mutex,
    time::{Duration, Instant},
};

use axum::{
    Router,
    extract::{
        ConnectInfo, MatchedPath, Request, State, connect_info::IntoMakeServiceWithConnectInfo,
    },
    http::{HeaderMap, Method},
    middleware::Next,
    response::{IntoResponse, Response},
};

use crate::{AppState, error::AppError, limits};

/// What is counted. Routes that guess the same kind of secret share one count.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Rule {
    SignIn,
    SignUp,
    PasswordReset,
    Code,
}

impl Rule {
    fn of(method: &Method, route: &str) -> Option<Self> {
        if method != Method::POST {
            return None;
        }
        match route {
            "/auth/sign-in" => Some(Self::SignIn),
            "/auth/sign-up" => Some(Self::SignUp),
            "/auth/password-reset" => Some(Self::PasswordReset),
            "/auth/verify-phone" | "/auth/password-reset/confirm" => Some(Self::Code),
            _ => None,
        }
    }

    /// Calls allowed per window.
    fn allowance(self) -> (u32, Duration) {
        let (calls, secs) = match self {
            Self::SignIn => limits::SIGN_INS_PER_ADDRESS,
            Self::SignUp => limits::SIGN_UPS_PER_ADDRESS,
            Self::PasswordReset => limits::RESETS_PER_ADDRESS,
            Self::Code => limits::CODE_TRIES_PER_ADDRESS,
        };
        (calls, Duration::from_secs(secs))
    }
}

/// One caller's window: when it opened and how many calls it has had.
struct Window {
    opened: Instant,
    calls: u32,
}

pub struct AddressLimiter {
    /// Proxies in front of the server that append to `X-Forwarded-For`.
    trusted_hops: usize,
    /// Most callers remembered at once.
    capacity: usize,
    seen: Mutex<HashMap<(Rule, IpAddr), Window>>,
}

impl AddressLimiter {
    pub fn new(trusted_hops: usize) -> Self {
        Self::with_capacity(trusted_hops, limits::MAX_ADDRESSES_REMEMBERED)
    }

    fn with_capacity(trusted_hops: usize, capacity: usize) -> Self {
        Self {
            trusted_hops,
            capacity,
            seen: Mutex::new(HashMap::new()),
        }
    }

    /// The address to count. With no trusted proxy that is the connection's peer, and the
    /// header is ignored because anyone can write it. Behind `n` proxies it is the `n`th
    /// entry from the right, the one the outermost trusted proxy saw.
    fn caller(&self, peer: IpAddr, headers: &HeaderMap) -> IpAddr {
        let forwarded = (self.trusted_hops > 0)
            .then(|| {
                headers
                    .get_all("x-forwarded-for")
                    .iter()
                    .filter_map(|v| v.to_str().ok())
                    .flat_map(|v| v.split(','))
                    .collect::<Vec<_>>()
            })
            .and_then(|all| {
                let at = all.len().checked_sub(self.trusted_hops)?;
                all.get(at)?.trim().parse::<IpAddr>().ok()
            });
        network_of(forwarded.unwrap_or(peer))
    }

    /// Counts a call and says whether it is within the allowance. Refused calls are not
    /// counted, so waiting out the window always works. When the memory is full of live
    /// windows a new caller is let through: the other limits still apply, and refusing
    /// would let someone with many addresses shut everyone else out.
    fn allow_at(&self, rule: Rule, caller: IpAddr, now: Instant) -> bool {
        let (calls, length) = rule.allowance();
        let mut seen = self.seen.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(w) = seen.get_mut(&(rule, caller)) {
            if now.duration_since(w.opened) >= length {
                *w = Window {
                    opened: now,
                    calls: 1,
                };
                return true;
            }
            if w.calls >= calls {
                return false;
            }
            w.calls += 1;
            return true;
        }
        if seen.len() >= self.capacity {
            seen.retain(|(r, _), w| now.duration_since(w.opened) < r.allowance().1);
        }
        if seen.len() < self.capacity {
            seen.insert(
                (rule, caller),
                Window {
                    opened: now,
                    calls: 1,
                },
            );
        }
        true
    }
}

/// An IPv6 caller usually holds a whole /64, so that is what is counted.
fn network_of(address: IpAddr) -> IpAddr {
    match address.to_canonical() {
        IpAddr::V4(v4) => IpAddr::V4(v4),
        IpAddr::V6(v6) => IpAddr::V6(Ipv6Addr::from_bits(v6.to_bits() & (u128::MAX << 64))),
    }
}

/// Refuses a call over its address's allowance with 429 `too_many_attempts`. A request with
/// no connection address (the router called directly, as most tests do) is not counted;
/// the listening server always has one (see [`service`]).
pub async fn enforce(State(state): State<AppState>, req: Request, next: Next) -> Response {
    let rule = req
        .extensions()
        .get::<MatchedPath>()
        .and_then(|p| Rule::of(req.method(), p.as_str()));
    let peer = req.extensions().get::<ConnectInfo<SocketAddr>>();
    if let (Some(rule), Some(ConnectInfo(peer))) = (rule, peer) {
        let limiter = &state.address_limits;
        let caller = limiter.caller(peer.ip(), req.headers());
        if !limiter.allow_at(rule, caller, Instant::now()) {
            return AppError::TooManyRequests("too_many_attempts").into_response();
        }
    }
    next.run(req).await
}

/// The router as the listening server serves it: every request knows its peer address.
pub fn service(router: Router) -> IntoMakeServiceWithConnectInfo<Router, SocketAddr> {
    router.into_make_service_with_connect_info::<SocketAddr>()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ip(s: &str) -> IpAddr {
        s.parse().unwrap()
    }

    #[test]
    fn the_allowance_comes_back_when_the_window_ends() {
        let limiter = AddressLimiter::new(0);
        let (calls, length) = Rule::SignIn.allowance();
        let start = Instant::now();
        let who = ip("203.0.113.5");
        for _ in 0..calls {
            assert!(limiter.allow_at(Rule::SignIn, who, start));
        }
        let almost = start + length - Duration::from_secs(1);
        assert!(!limiter.allow_at(Rule::SignIn, who, almost));
        assert!(limiter.allow_at(Rule::SignIn, who, start + length));
    }

    #[test]
    fn memory_is_bounded_and_ended_windows_are_forgotten() {
        let limiter = AddressLimiter::with_capacity(0, 2);
        let start = Instant::now();
        for who in ["203.0.113.1", "203.0.113.2", "203.0.113.3"] {
            assert!(limiter.allow_at(Rule::SignIn, ip(who), start));
        }
        assert_eq!(limiter.seen.lock().unwrap().len(), 2);
        let later = start + Rule::SignIn.allowance().1;
        assert!(limiter.allow_at(Rule::SignIn, ip("203.0.113.4"), later));
        assert_eq!(limiter.seen.lock().unwrap().len(), 1);
    }

    #[test]
    fn an_ipv6_network_counts_as_one_caller_and_a_mapped_ipv4_as_itself() {
        assert_eq!(
            network_of(ip("2001:db8:1:2::1")),
            network_of(ip("2001:db8:1:2:ffff::9"))
        );
        assert_ne!(
            network_of(ip("2001:db8:1:2::1")),
            network_of(ip("2001:db8:1:3::1"))
        );
        assert_eq!(network_of(ip("::ffff:203.0.113.5")), ip("203.0.113.5"));
    }

    #[test]
    fn a_header_that_cannot_be_trusted_falls_back_to_the_peer() {
        let behind_two = AddressLimiter::new(2);
        let peer = ip("127.0.0.1");
        let mut headers = HeaderMap::new();
        assert_eq!(behind_two.caller(peer, &headers), peer);
        headers.insert("x-forwarded-for", "198.51.100.1".parse().unwrap());
        assert_eq!(behind_two.caller(peer, &headers), peer, "too few entries");
        headers.insert("x-forwarded-for", "nonsense, 10.0.0.2".parse().unwrap());
        assert_eq!(behind_two.caller(peer, &headers), peer, "not an address");
        headers.insert("x-forwarded-for", "198.51.100.1, 10.0.0.2".parse().unwrap());
        assert_eq!(behind_two.caller(peer, &headers), ip("198.51.100.1"));
    }
}
