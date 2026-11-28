//! Wire format between the game-side client and the relay
//! (GPL-3.0-or-later, like the rest of victory). Carries a player's name,
//! position, velocity and heading; nothing else about the player or the PC.
//!
//! Every datagram is a 12-byte header followed by one message body, all
//! little-endian:
//!
//! | offset | size | field |
//! |---|---|---|
//! | 0 | 4 | magic `G6MP` |
//! | 4 | 1 | protocol version ([`VERSION`]) |
//! | 5 | 1 | message kind ([`Kind`]) |
//! | 6 | 2 | reserved, 0 |
//! | 8 | 4 | sender's player id (0 before `Welcome`) |
//!
//! The relay keeps no game state beyond each player's last [`PlayerState`];
//! it never interprets positions, so cheating protection is out of scope
//! (this is for a private group).

pub const MAGIC: [u8; 4] = *b"G6MP";
pub const VERSION: u8 = 1;
pub const HEADER_LEN: usize = 12;
/// Largest datagram either side sends or accepts.
pub const MAX_DATAGRAM: usize = 512;
pub const NAME_LEN: usize = 32;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Kind {
    /// client → relay: join with a shared secret and a display name.
    Hello = 1,
    /// relay → client: the id assigned to this client.
    Welcome = 2,
    /// client → relay, then relay → every other client: one state sample.
    State = 3,
    /// either way: leaving / removed.
    Bye = 4,
    /// relay → client: another player joined (id + name).
    Joined = 5,
    /// relay → client: refused (bad secret, full, wrong version).
    Refused = 6,
}

impl Kind {
    fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Kind::Hello,
            2 => Kind::Welcome,
            3 => Kind::State,
            4 => Kind::Bye,
            5 => Kind::Joined,
            6 => Kind::Refused,
            _ => return None,
        })
    }
}

/// One sample of a player's on-foot state, in RAGE world space (metres, Z up).
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct PlayerState {
    /// Sender's sequence number; receivers drop older samples.
    pub seq: u32,
    /// Sender's clock in milliseconds, for interpolation.
    pub time_ms: u32,
    pub pos: [f32; 3],
    pub vel: [f32; 3],
    /// Radians, around Z.
    pub heading: f32,
    /// Game-specific bits (walking, running, in vehicle...); opaque to the relay.
    pub flags: u32,
}

const STATE_LEN: usize = 4 + 4 + 12 + 12 + 4 + 4;

#[derive(Debug, Clone, PartialEq)]
pub enum Message {
    Hello { secret: u64, name: String },
    Welcome { id: u32 },
    State(PlayerState),
    Bye,
    Joined { id: u32, name: String },
    Refused { reason: RefuseReason },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum RefuseReason {
    BadSecret = 1,
    Full = 2,
    Version = 3,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DecodeError {
    Short,
    Magic,
    Version(u8),
    Kind(u8),
    Body,
}

/// A decoded datagram: who it claims to come from, and what it says.
#[derive(Debug, Clone, PartialEq)]
pub struct Packet {
    pub sender: u32,
    pub message: Message,
}

fn put_name(out: &mut Vec<u8>, name: &str) {
    let mut buf = [0u8; NAME_LEN];
    // Cut on a char boundary so the name stays valid UTF-8.
    let mut end = name.len().min(NAME_LEN);
    while !name.is_char_boundary(end) {
        end -= 1;
    }
    buf[..end].copy_from_slice(&name.as_bytes()[..end]);
    out.extend_from_slice(&buf);
}

fn get_name(b: &[u8]) -> String {
    let end = b.iter().position(|&c| c == 0).unwrap_or(b.len());
    String::from_utf8_lossy(&b[..end]).into_owned()
}

fn f32s<const N: usize>(b: &[u8]) -> [f32; N] {
    std::array::from_fn(|i| f32::from_le_bytes(b[i * 4..i * 4 + 4].try_into().unwrap()))
}

fn u32_at(b: &[u8], at: usize) -> u32 {
    u32::from_le_bytes(b[at..at + 4].try_into().unwrap())
}

impl Packet {
    pub fn new(sender: u32, message: Message) -> Self {
        Packet { sender, message }
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(64);
        out.extend_from_slice(&MAGIC);
        out.push(VERSION);
        out.push(match &self.message {
            Message::Hello { .. } => Kind::Hello,
            Message::Welcome { .. } => Kind::Welcome,
            Message::State(_) => Kind::State,
            Message::Bye => Kind::Bye,
            Message::Joined { .. } => Kind::Joined,
            Message::Refused { .. } => Kind::Refused,
        } as u8);
        out.extend_from_slice(&[0, 0]);
        out.extend_from_slice(&self.sender.to_le_bytes());
        match &self.message {
            Message::Hello { secret, name } => {
                out.extend_from_slice(&secret.to_le_bytes());
                put_name(&mut out, name);
            }
            Message::Welcome { id } => out.extend_from_slice(&id.to_le_bytes()),
            Message::State(s) => {
                out.extend_from_slice(&s.seq.to_le_bytes());
                out.extend_from_slice(&s.time_ms.to_le_bytes());
                for v in s.pos.iter().chain(&s.vel).chain(std::iter::once(&s.heading)) {
                    out.extend_from_slice(&v.to_le_bytes());
                }
                out.extend_from_slice(&s.flags.to_le_bytes());
            }
            Message::Bye => {}
            Message::Joined { id, name } => {
                out.extend_from_slice(&id.to_le_bytes());
                put_name(&mut out, name);
            }
            Message::Refused { reason } => out.push(*reason as u8),
        }
        out
    }

    pub fn decode(b: &[u8]) -> Result<Packet, DecodeError> {
        if b.len() < HEADER_LEN {
            return Err(DecodeError::Short);
        }
        if b[..4] != MAGIC {
            return Err(DecodeError::Magic);
        }
        if b[4] != VERSION {
            return Err(DecodeError::Version(b[4]));
        }
        let kind = Kind::from_u8(b[5]).ok_or(DecodeError::Kind(b[5]))?;
        let sender = u32_at(b, 8);
        let body = &b[HEADER_LEN..];
        let need = |n: usize| if body.len() < n { Err(DecodeError::Body) } else { Ok(()) };
        let message = match kind {
            Kind::Hello => {
                need(8 + NAME_LEN)?;
                Message::Hello {
                    secret: u64::from_le_bytes(body[..8].try_into().unwrap()),
                    name: get_name(&body[8..8 + NAME_LEN]),
                }
            }
            Kind::Welcome => {
                need(4)?;
                Message::Welcome { id: u32_at(body, 0) }
            }
            Kind::State => {
                need(STATE_LEN)?;
                let f: [f32; 7] = f32s(&body[8..36]);
                Message::State(PlayerState {
                    seq: u32_at(body, 0),
                    time_ms: u32_at(body, 4),
                    pos: [f[0], f[1], f[2]],
                    vel: [f[3], f[4], f[5]],
                    heading: f[6],
                    flags: u32_at(body, 36),
                })
            }
            Kind::Bye => Message::Bye,
            Kind::Joined => {
                need(4 + NAME_LEN)?;
                Message::Joined {
                    id: u32_at(body, 0),
                    name: get_name(&body[4..4 + NAME_LEN]),
                }
            }
            Kind::Refused => {
                need(1)?;
                Message::Refused {
                    reason: match body[0] {
                        1 => RefuseReason::BadSecret,
                        2 => RefuseReason::Full,
                        3 => RefuseReason::Version,
                        _ => return Err(DecodeError::Body),
                    },
                }
            }
        };
        Ok(Packet { sender, message })
    }
}

/// Secret from text: the first 8 bytes of a simple FNV-1a 64 of it. Not
/// cryptography; it only keeps strangers' stray packets out of the group.
pub fn secret_from(text: &str) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for b in text.bytes() {
        h ^= u64::from(b);
        h = h.wrapping_mul(0x0000_0100_0000_01b3);
    }
    h
}

/// What one receive gave: a datagram, nothing yet, or a dropped one.
#[derive(Debug)]
pub enum Recv {
    Got(usize, std::net::SocketAddr),
    Nothing,
    /// The socket reported an error for one datagram (on Windows: one larger
    /// than the buffer, WSAEMSGSIZE; an ICMP port-unreachable from an earlier
    /// send). Never fatal: log it and keep going.
    Dropped(std::io::Error),
}

/// One receive that never ends a loop: oversized or bad datagrams from
/// anyone must not take the relay or the client down.
pub fn recv_one(socket: &std::net::UdpSocket, buf: &mut [u8]) -> Recv {
    match socket.recv_from(buf) {
        Ok((n, from)) => Recv::Got(n, from),
        Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => Recv::Nothing,
        Err(e) => {
            // An error that repeats at once (no datagram consumed) must not spin a core.
            std::thread::sleep(std::time::Duration::from_millis(1));
            Recv::Dropped(e)
        }
    }
}

#[cfg(test)]
mod recv_tests {
    use super::*;
    use std::net::UdpSocket;
    use std::time::Duration;

    #[test]
    fn oversized_datagram_is_dropped_not_fatal() {
        let rx = UdpSocket::bind("127.0.0.1:0").unwrap();
        rx.set_read_timeout(Some(Duration::from_millis(500))).unwrap();
        let tx = UdpSocket::bind("127.0.0.1:0").unwrap();
        let to = rx.local_addr().unwrap();
        tx.send_to(&[0u8; MAX_DATAGRAM + 100], to).unwrap();
        tx.send_to(b"ok", to).unwrap();
        let mut buf = [0u8; MAX_DATAGRAM];
        // Windows: the big one is an error (WSAEMSGSIZE); elsewhere it comes back truncated.
        match recv_one(&rx, &mut buf) {
            Recv::Dropped(_) => {}
            Recv::Got(n, _) => assert_eq!(n, MAX_DATAGRAM),
            Recv::Nothing => panic!("datagram lost"),
        }
        assert!(matches!(recv_one(&rx, &mut buf), Recv::Got(2, _)));
        assert_eq!(&buf[..2], b"ok");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn round(m: Message) {
        let p = Packet::new(7, m);
        assert_eq!(Packet::decode(&p.encode()).unwrap(), p);
    }

    #[test]
    fn every_message_round_trips() {
        round(Message::Hello { secret: 0xdead_beef_1234, name: "Lucia".into() });
        round(Message::Welcome { id: 3 });
        round(Message::State(PlayerState {
            seq: 9,
            time_ms: 1234,
            pos: [1.0, -2.5, 30.25],
            vel: [0.5, 0.0, -0.1],
            heading: 1.57,
            flags: 0b101,
        }));
        round(Message::Bye);
        round(Message::Joined { id: 4, name: "Jason".into() });
        round(Message::Refused { reason: RefuseReason::Full });
    }

    #[test]
    fn long_names_are_cut_on_a_char_boundary() {
        let name = "ação".repeat(20);
        let p = Packet::new(0, Message::Hello { secret: 1, name });
        let Message::Hello { name, .. } = Packet::decode(&p.encode()).unwrap().message else {
            unreachable!()
        };
        assert!(name.len() <= NAME_LEN && name.starts_with("ação"));
    }

    #[test]
    fn garbage_is_rejected() {
        assert_eq!(Packet::decode(b"short"), Err(DecodeError::Short));
        assert_eq!(Packet::decode(&[0u8; 20]), Err(DecodeError::Magic));
        let mut p = Packet::new(1, Message::Bye).encode();
        p[4] = 99;
        assert_eq!(Packet::decode(&p), Err(DecodeError::Version(99)));
        let mut p = Packet::new(1, Message::Welcome { id: 1 }).encode();
        p.truncate(HEADER_LEN + 2);
        assert_eq!(Packet::decode(&p), Err(DecodeError::Body));
    }
}
