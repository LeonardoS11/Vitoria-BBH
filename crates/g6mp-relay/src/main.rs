//! `g6mp-relay --bind <addr:port> [--max 16]`, secret from the
//! `G6MP_SECRET` environment variable (required). During a secret change,
//! `G6MP_SECRET_OLD` (optional) is accepted as well; remove it to end the transition.
//!
//! One thread, one UDP socket, no game state. Meant to run on your own server.

use std::net::UdpSocket;
use std::time::{Duration, Instant};

use g6mp_proto::{MAX_DATAGRAM, Recv, recv_one, secret_from};
use g6mp_relay::Relay;

fn main() -> std::io::Result<()> {
    let mut bind = String::new();
    let mut max = 16usize;
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        match a.as_str() {
            "--bind" => bind = args.next().expect("--bind <addr:port>"),
            "--max" => max = args.next().and_then(|v| v.parse().ok()).expect("--max <n>"),
            _ => {
                eprintln!("usage: g6mp-relay --bind addr:port [--max n]  (secret in G6MP_SECRET)");
                std::process::exit(2);
            }
        }
    }
    if bind.is_empty() {
        eprintln!("usage: g6mp-relay --bind addr:port [--max n]  (secret in G6MP_SECRET)");
        std::process::exit(2);
    }
    let Ok(secret) = std::env::var("G6MP_SECRET") else {
        eprintln!("set G6MP_SECRET to the group's shared secret");
        std::process::exit(2);
    };
    let socket = UdpSocket::bind(&bind)?;
    socket.set_read_timeout(Some(Duration::from_millis(500)))?;
    println!("relay on {bind}, up to {max} players");
    let old = std::env::var("G6MP_SECRET_OLD").ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
    if old.is_some() {
        println!("also accepting the old secret (G6MP_SECRET_OLD)");
    }
    let mut relay = Relay::new(secret_from(&secret), max).with_old_secret(old.as_deref().map(secret_from));
    let mut buf = [0u8; MAX_DATAGRAM];
    let mut last_count = 0;
    let mut last_drop_log: Option<Instant> = None;
    loop {
        let now = Instant::now();
        let out = match recv_one(&socket, &mut buf) {
            Recv::Got(n, from) => relay.receive(from, &buf[..n], now),
            Recv::Nothing => Vec::new(),
            // A datagram the socket refused (too big, ICMP from an earlier send):
            // drop it and keep serving. Logged at most once a minute.
            Recv::Dropped(e) => {
                if last_drop_log.is_none_or(|t| now.duration_since(t) > Duration::from_secs(60)) {
                    eprintln!("dropped a datagram: {e}");
                    last_drop_log = Some(now);
                }
                Vec::new()
            }
        };
        for (to, bytes) in out.into_iter().chain(relay.expire(now)) {
            let _ = socket.send_to(&bytes, to);
        }
        if relay.player_count() != last_count {
            last_count = relay.player_count();
            println!("players: {last_count}");
        }
    }
}
