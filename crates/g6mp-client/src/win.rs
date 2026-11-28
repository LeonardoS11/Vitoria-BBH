//! `start` (victory's `mp` feature), the worker thread, memory reads and
//! the relay connection.

use std::ffi::c_void;
use std::fs::OpenOptions;
use std::io::Write;
use std::net::UdpSocket;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::time::{Duration, Instant};

use g6mp_proto::{MAX_DATAGRAM, Message, Packet, PlayerState, Recv, recv_one, secret_from};
use windows_sys::Win32::System::Diagnostics::Debug::ReadProcessMemory;
use windows_sys::Win32::System::Threading::GetCurrentProcess;

use crate::config::{self, Config, Mode};
use crate::config::printable;
use crate::position::{Motion, acceptable_remote, circle, consensus};

/// Where the log and `g6mp-ghost.off` live: next to the config file.
static DLL_DIR: OnceLock<PathBuf> = OnceLock::new();
static CFG_PATH: OnceLock<PathBuf> = OnceLock::new();

/// Sets where the cfg is (and the log goes); false if already set.
pub(crate) fn set_cfg_path(cfg_path: &Path) -> bool {
    if CFG_PATH.set(cfg_path.to_path_buf()).is_err() {
        return false;
    }
    let _ = DLL_DIR.set(cfg_path.parent().map(PathBuf::from).unwrap_or_else(|| PathBuf::from(".")));
    true
}

pub(crate) fn log(msg: &str) {
    let Some(dir) = DLL_DIR.get() else { return };
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(dir.join("g6mp-client.log")) {
        let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default();
        let _ = writeln!(f, "[{}.{:03}] {msg}", t.as_secs(), t.subsec_millis());
    }
}

/// Starts the client inside victory itself (feature `mp`, `VICTORY_MP=<cfg>`):
/// no DLL, no injection. `image_base` is the mapped game image; the log goes
/// next to `cfg_path`. Returns at once; the client runs on its own thread and
/// waits a few seconds before touching the game. Only the first call counts.
pub fn start(image_base: u64, cfg_path: &Path) {
    if !set_cfg_path(cfg_path) {
        return;
    }
    let _ = std::thread::Builder::new().name("g6mp-client".into()).spawn(move || {
        log("started by victory (mp)");
        // Started right after the image is mapped, before the title runs: give it
        // time to start its frame (positions read as none till then).
        if std::panic::catch_unwind(|| run(image_base, Duration::from_secs(20))).is_err() {
            log("client thread panicked; stopped");
        }
    });
}

/// Reads through ReadProcessMemory on our own process: a stale pointer
/// gives a failed read, never an access violation in the game.
pub(crate) fn read<const N: usize>(addr: u64) -> Option<[u8; N]> {
    let mut b = [0u8; N];
    let mut got = 0usize;
    // SAFETY: reading into our own buffer.
    let ok = unsafe {
        ReadProcessMemory(GetCurrentProcess(), addr as *const c_void, b.as_mut_ptr().cast(), N, &mut got)
    };
    (ok != 0 && got == N).then_some(b)
}

pub(crate) fn read_u64(addr: u64) -> Option<u64> {
    read::<8>(addr).map(u64::from_le_bytes)
}

fn chain_position(image: u64, chain: &[u64]) -> Option<[f32; 3]> {
    let (&last, middle) = chain[1..].split_last()?;
    let mut ptr = u64::from_le_bytes(read::<8>(image.wrapping_add(chain[0]))?);
    for &off in middle {
        if ptr < 0x10000 {
            return None;
        }
        ptr = u64::from_le_bytes(read::<8>(ptr.wrapping_add(off))?);
    }
    if ptr < 0x10000 {
        return None;
    }
    let b = read::<12>(ptr.wrapping_add(last))?;
    Some(std::array::from_fn(|i| f32::from_le_bytes(b[i * 4..i * 4 + 4].try_into().unwrap())))
}

/// Reads the cfg (path set by [`set_cfg_path`]) and runs the client.
/// `settle`: wait before hooking the game's frame.
pub(crate) fn run(image_base: u64, settle: Duration) {
    let cfg = match CFG_PATH.get().map(std::fs::read_to_string) {
        Some(Ok(text)) => match config::parse(&text) {
            Ok(c) => c,
            Err(e) => return log(&format!("config error: {e}")),
        },
        _ => return log("g6mp-client.cfg not found or unreadable; stopped"),
    };
    log(&format!("relay {} as {:?}, mode {:?}, {} Hz", printable(&cfg.relay), printable(&cfg.name), cfg.mode, cfg.hz));
    let image = match cfg.mode {
        Mode::Circle => None,
        Mode::Game => {
            log(&format!("game image at 0x{image_base:x}"));
            std::thread::sleep(settle);
            Some(image_base)
        }
    };
    if cfg.ghost {
        crate::ghost::TURN.store(cfg.ghost_turn, std::sync::atomic::Ordering::Relaxed);
        match image {
            Some(base) => match crate::ghost::install(base) {
                Ok(()) => log("ghost: frame hook installed"),
                Err(e) => log(&format!("ghost: not installed: {e}")),
            },
            None => log("ghost: needs mode = game"),
        }
    }
    if let Err(e) = network(&cfg, image) {
        log(&format!("network stopped: {e}"));
    }
    if cfg.ghost {
        match crate::ghost::uninstall() {
            Ok(()) => log("ghost: network stopped; frame hook removed if it was ours"),
            Err(e) => log(&format!("ghost: could not remove the hook: {e}")),
        }
    }
}

fn network(cfg: &Config, image: Option<u64>) -> std::io::Result<()> {
    let socket = UdpSocket::bind("0.0.0.0:0")?;
    socket.connect(&cfg.relay)?;
    let period = Duration::from_secs_f64(1.0 / f64::from(cfg.hz));
    socket.set_read_timeout(Some(Duration::from_millis(5)))?;
    let hello = Packet::new(0, Message::Hello { secret: secret_from(&cfg.secret), name: cfg.name.clone() }).encode();

    let start = Instant::now();
    let (mut id, mut seq) = (0u32, 0u32);
    let (mut next_send, mut next_hello, mut next_report) = (start, start, start + Duration::from_secs(5));
    let mut motion = Motion::default();
    let (mut sent, mut unknown, mut heard, mut dropped) = (0u64, 0u64, 0u64, 0u64);
    let mut last_pos: Option<[f32; 3]> = None;
    let mut last_state_sent = start;
    let mut last_reads: Vec<Option<[f32; 3]>> = Vec::new();
    let mut buf = [0u8; MAX_DATAGRAM];
    loop {
        let now = Instant::now();
        // Hello until welcomed; afterwards also as a keepalive while there is
        // no position to send (the relay drops a silent player after 10 s and
        // answers a hello with the same id, or a new one if it had dropped us).
        if (id == 0 || now.duration_since(last_state_sent) > Duration::from_secs(2)) && now >= next_hello {
            socket.send(&hello)?;
            next_hello = now + Duration::from_secs(if id == 0 { 1 } else { 2 });
        }
        if id != 0 && now >= next_send {
            next_send += period;
            if next_send < now {
                next_send = now + period; // fell behind (game stalled us); don't burst
            }
            let t = now.duration_since(start).as_secs_f32();
            let pos = match image {
                None => Some(circle(t)),
                Some(base) => {
                    let reads: Vec<Option<[f32; 3]>> =
                        cfg.chains.iter().map(|c| chain_position(base, c)).collect();
                    let p = consensus(&reads, 2.min(cfg.chains.len()), 0.75);
                    last_reads = reads;
                    p
                }
            };
            match pos {
                Some(p) => {
                    let (vel, heading) = motion.update(p, t);
                    seq = seq.wrapping_add(1);
                    let s = PlayerState { seq, time_ms: (t * 1000.0) as u32, pos: p, vel, heading, flags: 1 };
                    socket.send(&Packet::new(id, Message::State(s)).encode())?;
                    sent += 1;
                    last_pos = Some(p);
                    last_state_sent = now;
                }
                None => unknown += 1,
            }
        }
        if now >= next_report {
            next_report = now + Duration::from_secs(5);
            let p = last_pos.map(|p| format!("{:.2},{:.2},{:.2}", p[0], p[1], p[2])).unwrap_or("-".into());
            log(&format!("id {id}: sent {sent}, no position {unknown}, heard {heard}, last {p}"));
            let each: Vec<String> = last_reads
                .iter()
                .map(|r| r.map(|v| format!("{:.2},{:.2},{:.2}", v[0], v[1], v[2])).unwrap_or("-".into()))
                .collect();
            log(&format!("   chains: {}", each.join(" | ")));
            // Creating g6mp-ghost.off next to the DLL removes the frame hook.
            if cfg.ghost && DLL_DIR.get().is_some_and(|d| d.join("g6mp-ghost.off").exists()) {
                match crate::ghost::uninstall() {
                    Ok(()) => {}
                    Err(e) => log(&format!("ghost: could not remove the hook: {e}")),
                }
            }
            if cfg.ghost {
                use std::sync::atomic::Ordering::Relaxed;
                let target = crate::ghost::TARGET.lock().ok().and_then(|t| *t).map(|(p, ..)| format!("{:.2},{:.2},{:.2}", p[0], p[1], p[2]));
                let now = crate::ghost::ghost_position().map(|p| format!("{:.2},{:.2},{:.2}", p[0], p[1], p[2]));
                log(&format!(
                    "   ghost: hook {}, frames {}, moves {} (physics {}), picks {}, entity 0x{:x} at {}, target {}",
                    if crate::ghost::installed() { "on" } else { "off" },
                    crate::ghost::FRAMES.load(Relaxed),
                    crate::ghost::MOVES.load(Relaxed),
                    crate::ghost::PHYS_WRITES.load(Relaxed),
                    crate::ghost::PICKS.load(Relaxed),
                    crate::ghost::ghost_entity(),
                    now.unwrap_or("-".into()),
                    target.unwrap_or("-".into())
                ));
                if let Ok(c) = crate::ghost::LAST_PICK.lock() {
                    let s: Vec<String> = c.iter().map(|(e, o, d)| format!("0x{e:x}(obj 0x{o:x}) {d:.1} m")).collect();
                    log(&format!("   ghost candidates: {}", if s.is_empty() { "-".into() } else { s.join(", ") }));
                }
            }
        }
        match recv_one(&socket, &mut buf) {
            Recv::Got(n, _) => match Packet::decode(&buf[..n]).map(|p| (p.sender, p.message)) {
                Ok((_, Message::Welcome { id: mine })) => {
                    if mine == id {
                        continue; // keepalive answer
                    }
                    id = mine;
                    next_send = Instant::now();
                    log(&format!("joined as id {id}"));
                }
                Ok((_, Message::Refused { reason })) => {
                    log(&format!("refused: {reason:?}"));
                    return Ok(());
                }
                Ok((_, Message::Joined { id, name })) => log(&format!("+ {id} {}", printable(&name))),
                Ok((who, Message::Bye)) => log(&format!("- {who}")),
                Ok((who, Message::State(s))) => {
                    heard += 1;
                    // Only states the game can take reach the ghost (see acceptable_remote).
                    if who != id
                        && acceptable_remote(s.pos, s.vel, s.heading)
                        && let Ok(mut t) = crate::ghost::TARGET.lock()
                    {
                        *t = Some((s.pos, s.vel, s.heading, Instant::now()));
                    }
                }
                _ => {}
            },
            Recv::Nothing => {}
            // Too big, or an ICMP error from an earlier send: drop it, keep going.
            Recv::Dropped(e) => {
                dropped += 1;
                if dropped == 1 || dropped.is_multiple_of(1000) {
                    log(&format!("dropped {dropped} datagram(s); last: {e}"));
                }
            }
        }
    }
}
