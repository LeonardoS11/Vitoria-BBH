//! The relay's logic, free of sockets so it can be tested: feed it
//! datagrams with their source address and the current time, send what it
//! returns.
//!
//! A player is identified by its UDP source address. The id in a client's
//! header is ignored: the relay stamps the id it assigned, so one client
//! cannot speak for another.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::time::{Duration, Instant};

use g6mp_proto::{Message, Packet, PlayerState, RefuseReason};

pub const TIMEOUT: Duration = Duration::from_secs(10);
/// States per second a client may send; extra ones are dropped.
pub const MAX_RATE: u32 = 60;

#[derive(Debug)]
struct Player {
    id: u32,
    name: String,
    last_seen: Instant,
    last_seq: Option<u32>,
    window_start: Instant,
    in_window: u32,
}

#[derive(Debug)]
pub struct Relay {
    secret: u64,
    /// Accepted too during a secret change (G6MP_SECRET_OLD), until removed.
    old_secret: Option<u64>,
    max_players: usize,
    next_id: u32,
    players: HashMap<SocketAddr, Player>,
}

pub type Out = Vec<(SocketAddr, Vec<u8>)>;

impl Relay {
    pub fn new(secret: u64, max_players: usize) -> Self {
        Relay { secret, old_secret: None, max_players, next_id: 1, players: HashMap::new() }
    }

    /// Also accept `old` (transition window while clients move to the new secret).
    pub fn with_old_secret(mut self, old: Option<u64>) -> Self {
        self.old_secret = old.filter(|&o| o != self.secret);
        self
    }

    pub fn player_count(&self) -> usize {
        self.players.len()
    }

    fn to_others(&self, from: SocketAddr, packet: &Packet, out: &mut Out) {
        let bytes = packet.encode();
        out.extend(self.players.keys().filter(|&&a| a != from).map(|&a| (a, bytes.clone())));
    }

    pub fn receive(&mut self, from: SocketAddr, datagram: &[u8], now: Instant) -> Out {
        let mut out = Vec::new();
        let packet = match Packet::decode(datagram) {
            Ok(p) => p,
            Err(g6mp_proto::DecodeError::Version(_)) => {
                let r = Packet::new(0, Message::Refused { reason: RefuseReason::Version });
                out.push((from, r.encode()));
                return out;
            }
            // Not ours: say nothing (no amplification for spoofed sources).
            Err(_) => return out,
        };
        match packet.message {
            Message::Hello { secret, name } => self.hello(from, secret, name, now, &mut out),
            Message::State(state) => self.state(from, state, now, &mut out),
            Message::Bye => {
                if let Some(p) = self.players.remove(&from) {
                    self.to_others(from, &Packet::new(p.id, Message::Bye), &mut out);
                }
            }
            // Relay-to-client messages coming from a client are ignored.
            _ => {}
        }
        out
    }

    fn hello(&mut self, from: SocketAddr, secret: u64, name: String, now: Instant, out: &mut Out) {
        if secret != self.secret && Some(secret) != self.old_secret {
            out.push((from, Packet::new(0, Message::Refused { reason: RefuseReason::BadSecret }).encode()));
            return;
        }
        if let Some(p) = self.players.get_mut(&from) {
            // A repeated hello (lost welcome): answer again, same id.
            p.last_seen = now;
            out.push((from, Packet::new(0, Message::Welcome { id: p.id }).encode()));
            return;
        }
        if self.players.len() >= self.max_players {
            out.push((from, Packet::new(0, Message::Refused { reason: RefuseReason::Full }).encode()));
            return;
        }
        let id = self.next_id;
        self.next_id += 1;
        out.push((from, Packet::new(0, Message::Welcome { id }).encode()));
        // Tell the newcomer who is here, and everyone else about the newcomer.
        for p in self.players.values() {
            out.push((from, Packet::new(0, Message::Joined { id: p.id, name: p.name.clone() }).encode()));
        }
        let joined = Packet::new(0, Message::Joined { id, name: name.clone() });
        self.to_others(from, &joined, out);
        self.players.insert(
            from,
            Player { id, name, last_seen: now, last_seq: None, window_start: now, in_window: 0 },
        );
    }

    fn state(&mut self, from: SocketAddr, state: PlayerState, now: Instant, out: &mut Out) {
        let Some(p) = self.players.get_mut(&from) else { return };
        p.last_seen = now;
        if now.duration_since(p.window_start) >= Duration::from_secs(1) {
            p.window_start = now;
            p.in_window = 0;
        }
        p.in_window += 1;
        if p.in_window > MAX_RATE {
            return;
        }
        // Drop reordered or repeated samples (wrapping compare).
        if let Some(last) = p.last_seq
            && state.seq.wrapping_sub(last) as i32 <= 0
        {
            return;
        }
        if !state.pos.iter().chain(&state.vel).all(|v| v.is_finite()) || !state.heading.is_finite() {
            return;
        }
        p.last_seq = Some(state.seq);
        let id = p.id;
        self.to_others(from, &Packet::new(id, Message::State(state)), out);
    }

    /// Removes players silent for [`TIMEOUT`] and tells the others.
    pub fn expire(&mut self, now: Instant) -> Out {
        let gone: Vec<SocketAddr> = self
            .players
            .iter()
            .filter(|(_, p)| now.duration_since(p.last_seen) >= TIMEOUT)
            .map(|(&a, _)| a)
            .collect();
        let mut out = Vec::new();
        for a in gone {
            if let Some(p) = self.players.remove(&a) {
                self.to_others(a, &Packet::new(p.id, Message::Bye), &mut out);
            }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SECRET: u64 = 42;

    fn addr(port: u16) -> SocketAddr {
        SocketAddr::from(([127, 0, 0, 1], port))
    }

    fn hello(name: &str, secret: u64) -> Vec<u8> {
        Packet::new(0, Message::Hello { secret, name: name.into() }).encode()
    }

    fn state(seq: u32, x: f32) -> Vec<u8> {
        Packet::new(999, Message::State(PlayerState { seq, pos: [x, 0.0, 0.0], ..Default::default() })).encode()
    }

    fn decode(out: &Out) -> Vec<(SocketAddr, Packet)> {
        out.iter().map(|(a, b)| (*a, Packet::decode(b).unwrap())).collect()
    }

    #[test]
    fn accepts_old_secret_in_transition() {
        let t = Instant::now();
        let mut r = Relay::new(SECRET, 8).with_old_secret(Some(7));
        assert!(matches!(decode(&r.receive(addr(1), &hello("A", SECRET), t))[0].1.message, Message::Welcome { .. }));
        assert!(matches!(decode(&r.receive(addr(2), &hello("B", 7), t))[0].1.message, Message::Welcome { .. }));
        assert!(matches!(
            decode(&r.receive(addr(3), &hello("C", 8), t))[0].1.message,
            Message::Refused { reason: RefuseReason::BadSecret }
        ));
    }

    #[test]
    fn two_players_see_each_other() {
        let mut r = Relay::new(SECRET, 8);
        let t = Instant::now();
        let a = decode(&r.receive(addr(1), &hello("A", SECRET), t));
        assert_eq!(a, vec![(addr(1), Packet::new(0, Message::Welcome { id: 1 }))]);
        let b = decode(&r.receive(addr(2), &hello("B", SECRET), t));
        assert!(b.contains(&(addr(2), Packet::new(0, Message::Welcome { id: 2 }))));
        assert!(b.contains(&(addr(2), Packet::new(0, Message::Joined { id: 1, name: "A".into() }))));
        assert!(b.contains(&(addr(1), Packet::new(0, Message::Joined { id: 2, name: "B".into() }))));

        // A's state reaches B only, stamped with A's id (not the 999 it claimed).
        let s = decode(&r.receive(addr(1), &state(1, 5.0), t));
        assert_eq!(s.len(), 1);
        assert_eq!(s[0].0, addr(2));
        assert_eq!(s[0].1.sender, 1);
    }

    #[test]
    fn strangers_and_old_samples_are_dropped() {
        let mut r = Relay::new(SECRET, 8);
        let t = Instant::now();
        let refused = decode(&r.receive(addr(1), &hello("X", 1), t));
        assert_eq!(refused[0].1.message, Message::Refused { reason: RefuseReason::BadSecret });
        assert_eq!(r.player_count(), 0);
        // State from an unknown address: nothing.
        assert!(r.receive(addr(1), &state(1, 0.0), t).is_empty());
        // Garbage: nothing.
        assert!(r.receive(addr(1), b"hello world, not ours", t).is_empty());

        r.receive(addr(1), &hello("A", SECRET), t);
        r.receive(addr(2), &hello("B", SECRET), t);
        assert_eq!(r.receive(addr(1), &state(5, 1.0), t).len(), 1);
        assert!(r.receive(addr(1), &state(4, 1.0), t).is_empty(), "older seq");
        assert!(r.receive(addr(1), &state(5, 1.0), t).is_empty(), "repeated seq");
        assert_eq!(r.receive(addr(1), &state(6, 1.0), t).len(), 1);
        assert!(r.receive(addr(1), &state(7, f32::NAN), t).is_empty(), "non-finite");
    }

    #[test]
    fn full_rate_limit_and_timeout() {
        let mut r = Relay::new(SECRET, 2);
        let t = Instant::now();
        r.receive(addr(1), &hello("A", SECRET), t);
        r.receive(addr(2), &hello("B", SECRET), t);
        let full = decode(&r.receive(addr(3), &hello("C", SECRET), t));
        assert_eq!(full[0].1.message, Message::Refused { reason: RefuseReason::Full });

        let sent = (1..=MAX_RATE + 10).filter(|&s| !r.receive(addr(1), &state(s, 0.0), t).is_empty()).count();
        assert_eq!(sent, MAX_RATE as usize);

        // B keeps talking, A goes silent: A expires and B hears Bye from id 1.
        let later = t + TIMEOUT;
        r.receive(addr(2), &state(1, 0.0), later);
        let bye = decode(&r.expire(later));
        assert_eq!(bye, vec![(addr(2), Packet::new(1, Message::Bye))]);
        assert_eq!(r.player_count(), 1);
    }
}
