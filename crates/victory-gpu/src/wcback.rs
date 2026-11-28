//! `VICTORY_SKIP_WC_BACK`, an experiment (after fxceless/victory-fork#868):
//! what shaders wrote into a card copy of title memory that the title
//! reserved write-combined is not fetched back into title memory. The
//! title's CPU does not read write-combined memory in the ordinary way, so
//! the fetch is thought to serve nobody there.
//!
//! - `count`: nothing changes; the pieces that would be left on the card
//!   are counted and logged beside the others.
//! - `1`: those pieces are left on the card. Title memory keeps its old
//!   bytes there, so whatever the host later takes from title memory in
//!   such a piece (a new copy, a texture made over it, an upload of a page
//!   the CPU wrote part of) is stale: expect picture faults.

use std::collections::BTreeMap;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

/// The console's protection bit for write-combined memory.
const WRITE_COMBINED: u32 = 0x400;
/// The bit the title adds to the write-combined page the GPU writes its
/// fences into (asked for as 0x42404, 64 KiB, right after a 0x2404 pool):
/// the CPU reads that page to see the GPU's progress, so what is written
/// there on the card is always fetched, never left there.
const FENCE_PAGE: u32 = 0x4_0000;
/// The bit of memory the GPU reaches (0x2004 and 0x22004 both have it).
const GPU_REACHED: u32 = 0x2000;
/// The bit that makes such memory coherent with the GPU (0x22004): without
/// it (0x2004, cached on the CPU) the console's CPU sees what the GPU wrote
/// only after the title has the caches written back or invalidated.
const COHERENT: u32 = 0x2_0000;

/// `VICTORY_SKIP_NC_BACK=1` (with `VICTORY_SKIP_WC_BACK=1`, or `count` to
/// only count it; off): memory
/// the GPU reaches without coherence (0x2004) is treated as write-combined
/// memory is: what shaders wrote there is left on the card. An experiment,
/// to count the MB a frame it saves; expect picture faults where the title
/// reads such memory after its own cache operations.
fn non_coherent_too() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var("VICTORY_SKIP_NC_BACK").is_ok_and(|v| v.trim() == "1"))
}

/// Whether memory asked for as `protect` has what shaders write there left
/// on the card under `VICTORY_SKIP_WC_BACK=1`.
fn leaves(protect: u32) -> bool {
    if protect & FENCE_PAGE != 0 {
        return false;
    }
    protect & WRITE_COMBINED != 0 || (non_coherent_too() && protect & GPU_REACHED != 0 && protect & COHERENT == 0)
}

/// Reservations of `XMemVirtualAlloc`: start to (length, the protection the
/// title asked for).
static RESERVATIONS: Mutex<BTreeMap<usize, (usize, u32)>> = Mutex::new(BTreeMap::new());

/// Pieces and bytes: left on the card (or, counting, that would be), and
/// fetched.
static LEFT: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];
static FETCHED: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];

/// 0 off, 1 counting, 2 leaving the pieces on the card.
fn mode() -> u8 {
    static MODE: std::sync::OnceLock<u8> = std::sync::OnceLock::new();
    *MODE.get_or_init(|| match std::env::var("VICTORY_SKIP_WC_BACK").as_deref() {
        Ok("1") => {
            tracing::warn!("VICTORY_SKIP_WC_BACK=1: shader writes to write-combined title memory are not copied back (experiment)");
            2
        }
        Ok("count") => 1,
        _ => 0,
    })
}

/// The runtime reserved `[at, at + len)` for the title with the console
/// protection `protect` (before the runtime cleans it).
pub fn title_memory_reserved(at: usize, len: usize, protect: u32) {
    if mode() == 0 || at == 0 || len == 0 {
        return;
    }
    RESERVATIONS.lock().unwrap_or_else(|e| e.into_inner()).insert(at, (len, protect));
}

/// The smallest host copy whose pieces are left on the card
/// (`VICTORY_SKIP_WC_BACK_MIN_KB`, 1024): with every title buffer in the
/// card's memory (`VICTORY_CARD_BUFFERS_MIN_KB=64`) the small ones hold
/// what the title's CPU does read (counts, lists of what is seen), and a
/// run that left those on the card drew half the frame, black.
fn least() -> u64 {
    static LEAST: std::sync::OnceLock<u64> = std::sync::OnceLock::new();
    *LEAST.get_or_init(|| {
        std::env::var("VICTORY_SKIP_WC_BACK_MIN_KB").ok().and_then(|v| v.trim().parse::<u64>().ok()).unwrap_or(1024) << 10
    })
}

/// The reservation `at` lies in: the protection the title asked for and the
/// reservation's length (diagnostics; known only while
/// `VICTORY_SKIP_WC_BACK` is set, which keeps the reservations).
#[cfg(feature = "diagnostics")]
pub(crate) fn reservation_of(at: usize) -> Option<(u32, usize)> {
    RESERVATIONS
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .range(..=at)
        .next_back()
        .filter(|&(&base, &(len, _))| at < base.saturating_add(len))
        .map(|(_, &(len, protect))| (protect, len))
}

/// Whether the piece `[from, to)` of title memory, which shaders wrote on
/// the card in a host copy of `copy` bytes, is left there.
pub(crate) fn skip(from: usize, to: usize, copy: u64) -> bool {
    let mode = mode();
    if mode == 0 || from >= to || copy < least() {
        return false;
    }
    let combined = RESERVATIONS.lock().unwrap_or_else(|e| e.into_inner()).range(..to).next_back().is_some_and(
        |(&base, &(len, protect))| base <= from && leaves(protect) && base.checked_add(len).is_some_and(|end| to <= end),
    );
    if combined {
        note_left(from, to);
    }
    let counter = if combined { &LEFT } else { &FETCHED };
    let n = counter[0].fetch_add(1, Relaxed) + 1;
    counter[1].fetch_add((to - from) as u64, Relaxed);
    if combined && n.is_power_of_two() {
        tracing::info!(
            "VICTORY_SKIP_WC_BACK ({}): {} pieces {} MB of write-combined memory, {} pieces {} MB of other memory so far",
            if mode == 2 { "left on the card" } else { "counting only" },
            n,
            LEFT[1].load(Relaxed) >> 20,
            FETCHED[0].load(Relaxed),
            FETCHED[1].load(Relaxed) >> 20
        );
    }
    combined && mode == 2
}

/// `VICTORY_SKIP_WC_COMPARE=1` (with `VICTORY_SKIP_WC_BACK=1`), the second
/// half of the experiment: the card does not hash or compare what shaders
/// are declared to write in a big copy of write-combined title memory, since
/// nothing of it is fetched back anyway. The CPU's changes still go up.
/// fxceless/victory-fork#868 calls its form unsafe: one tester's RTX 5080
/// lost its device 75 s into the world with it, cause unknown.
pub(crate) fn uncompared(copy: u64, ranges: &[(usize, usize)]) -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    let on = *ON.get_or_init(|| mode() == 2 && std::env::var_os("VICTORY_SKIP_WC_COMPARE").is_some_and(|v| v == "1"));
    if !on || copy < least() || ranges.is_empty() {
        return false;
    }
    let reservations = RESERVATIONS.lock().unwrap_or_else(|e| e.into_inner());
    let all = ranges.iter().all(|&(from, to)| {
        from < to
            && reservations.range(..to).next_back().is_some_and(|(&base, &(len, protect))| {
                base <= from && leaves(protect) && base.checked_add(len).is_some_and(|end| to <= end)
            })
    });
    if all {
        static LEFT_OUT: AtomicU64 = AtomicU64::new(0);
        let n = LEFT_OUT.fetch_add(1, Relaxed) + 1;
        if n.is_power_of_two() {
            tracing::info!("VICTORY_SKIP_WC_COMPARE: {n} declared writes of write-combined memory left out of the card's compares so far");
        }
    }
    all
}

/// Title memory whose newest bytes were (or, counting, would have been)
/// left on the card: start to end, joined where they touch.
static LEFT_RANGES: Mutex<BTreeMap<usize, usize>> = Mutex::new(BTreeMap::new());

/// Copies made over such memory, and their bytes over it: they start from
/// title memory, which is older there than the card ([`made_over`]).
static MADE_OVER: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];

fn note_left(from: usize, to: usize) {
    let mut left = LEFT_RANGES.lock().unwrap_or_else(|e| e.into_inner());
    let (mut from, mut to) = (from, to);
    // Join with what touches it on either side.
    let touching: Vec<(usize, usize)> = left.range(..=to).rev().take_while(|&(_, &end)| end >= from).map(|(&a, &b)| (a, b)).collect();
    for (a, b) in touching {
        left.remove(&a);
        from = from.min(a);
        to = to.max(b);
    }
    left.insert(from, to);
}

/// Bytes of title memory sent up whole over memory whose shaders' bytes
/// were left on the card ([`sent_over`]).
static SENT_OVER: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];

/// Title memory `[start, start + len)` goes up whole to a copy: what of it
/// lies where shaders' bytes were left on the card is counted (it would
/// put older bytes over theirs).
pub(crate) fn sent_over(start: usize, len: usize) {
    if mode() == 0 || len == 0 {
        return;
    }
    let over = overlap(start, start.saturating_add(len));
    if over == 0 {
        return;
    }
    let n = SENT_OVER[0].fetch_add(1, Relaxed) + 1;
    let bytes = SENT_OVER[1].fetch_add(over as u64, Relaxed) + over as u64;
    if n.is_power_of_two() {
        tracing::warn!(
            start = format_args!("{start:#x}"),
            len,
            over,
            "VICTORY_SKIP_WC_BACK: {n} whole sends so far over memory whose shaders' bytes were left on the card ({} KB of it)",
            bytes >> 10
        );
    }
}

/// Bytes of `[start, end)` that lie where shaders' bytes were left.
fn overlap(start: usize, end: usize) -> usize {
    let left = LEFT_RANGES.lock().unwrap_or_else(|e| e.into_inner());
    left.range(..end).rev().take_while(|&(_, &b)| b > start).map(|(&a, &b)| b.min(end) - a.max(start)).sum()
}

/// A new copy of title memory `[start, start + len)` is made, from title
/// memory: what of it lies where shaders' bytes were left on the card is
/// counted (with `VICTORY_SKIP_WC_BACK=1` it starts from older bytes there).
pub(crate) fn made_over(start: usize, len: usize) {
    if mode() == 0 || len == 0 {
        return;
    }
    let over = overlap(start, start.saturating_add(len));
    if over == 0 {
        return;
    }
    let n = MADE_OVER[0].fetch_add(1, Relaxed) + 1;
    let bytes = MADE_OVER[1].fetch_add(over as u64, Relaxed) + over as u64;
    if n.is_power_of_two() {
        tracing::warn!(
            start = format_args!("{start:#x}"),
            len,
            over,
            "VICTORY_SKIP_WC_BACK: {n} copies made so far over memory whose shaders' bytes were left on the card ({} MB of it)",
            bytes >> 20
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The fence page (0x42404) is always fetched; the write-combined pools
    /// (0x2404) are left; cached memory (0x2004, 0x22004) only with
    /// `VICTORY_SKIP_NC_BACK=1`, and the coherent kind never.
    #[test]
    fn the_fence_page_is_never_left_on_the_card() {
        assert!(!leaves(0x42404));
        assert!(leaves(0x2404));
        assert!(!leaves(0x22004));
        assert!(!leaves(0x4));
    }
}
