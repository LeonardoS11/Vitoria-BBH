//! Title memory the GPU may only read (after trustno1 #1014 259c993, ported
//! by hand): ranges the title asked for with a read-only GPU page
//! protection (`PAGE_GRAPHICS_READONLY`, `_EXECUTE`, `_EXECUTE_READ`, and
//! neither `PAGE_GRAPHICS_READWRITE` nor `_EXECUTE_READWRITE`). The
//! console's GPU cannot store there, so a shader's declared unordered-access
//! write over such a range writes nothing in it.
//!
//! The title places its 174 MiB heap over a 27 MiB prefix asked for
//! `PAGE_GRAPHICS_EXECUTE_READ` (a ring the CPU fills) and 147 MiB asked for
//! `PAGE_GRAPHICS_READWRITE`, and binds one raw view over all of it: every
//! fill of the prefix then waited for the submissions that "write" it, or
//! went to `card_steps`.
//!
//! - `VICTORY_GPU_RO_SKIP=1` (off by default; upstream has it on): the
//!   read-only parts are cut out of what shaders are declared to write
//!   ([`crate::shadow::Shadow::shader_writes`]).
//! - `VICTORY_GPU_RO_CHECK=1` (off; wins over `_SKIP`): nothing is cut, but
//!   the card's compares tell whether a piece wholly inside such a range ever
//!   changed ([`checked`]): it must not, for `_SKIP` to be safe.
//!
//! - `VICTORY_GPU_RO_GUARD=1` (off; only with `_SKIP`): one declaration in
//!   [`GUARD_EVERY`] that meets read-only memory is kept whole, and the card's
//!   compares after it are looked at as `_CHECK` looks at them; a changed piece
//!   wholly inside a read-only range turns the skip off for the rest of the run,
//!   with one warning ([`guard_keeps_whole`], [`checked`]). Idea from foxhound
//!   20ee694 (readmet3xt-lab/foxhound, GPL-3.0), written for this module.
//!
//! With all off nothing is recorded and nothing here is reached.
//!
//! What is kept is said by the title's calls, each one for the range it
//! names, as the latest word: every `XMemVirtualAlloc` (a reservation, a
//! commit, a placeholder's part replaced) and every `VirtualProtect` of the
//! title sets its range read-only or not ([`title_memory_gpu_protection`]);
//! every free or decommit forgets its range, the whole allocation when it
//! names no length ([`freed`]), and everything when that cannot be found.
//! Mapping physical pages into a range keeps what its reservation said: the
//! console gives a range's GPU protection with the range, not the pages.

use std::sync::RwLock;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

/// The console's GPU page-protection bits.
const PAGE_GRAPHICS_READONLY: u32 = 0x0000_1000;
const PAGE_GRAPHICS_READWRITE: u32 = 0x0000_2000;
const PAGE_GRAPHICS_EXECUTE: u32 = 0x0000_4000;
const PAGE_GRAPHICS_EXECUTE_READ: u32 = 0x0000_8000;
const PAGE_GRAPHICS_EXECUTE_READWRITE: u32 = 0x0001_0000;
const READ_ONLY: u32 = PAGE_GRAPHICS_READONLY | PAGE_GRAPHICS_EXECUTE | PAGE_GRAPHICS_EXECUTE_READ;
const WRITABLE: u32 = PAGE_GRAPHICS_READWRITE | PAGE_GRAPHICS_EXECUTE_READWRITE;

/// Whether a range asked for as `protect` is one shaders cannot write.
/// (`PAGE_GRAPHICS_NOACCESS`, 0x800, is not: the title passes it for empty
/// placeholders before it replaces their parts.)
pub(crate) fn read_only(protect: u32) -> bool {
    protect & READ_ONLY != 0 && protect & WRITABLE == 0
}

/// `VICTORY_GPU_RO_CHECK=1`: see the module.
pub(crate) fn check() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("VICTORY_GPU_RO_CHECK").is_some_and(|v| v == "1"))
}

/// `VICTORY_GPU_RO_SKIP=1` (and not `VICTORY_GPU_RO_CHECK=1`): see the module.
pub(crate) fn skip() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        !check() && std::env::var_os("VICTORY_GPU_RO_SKIP").is_some_and(|v| v == "1")
    })
}

/// `VICTORY_GPU_RO_GUARD=1` (with [`skip`]): see the module.
pub(crate) fn guard() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| skip() && std::env::var_os("VICTORY_GPU_RO_GUARD").is_some_and(|v| v == "1"))
}

/// [`guard`]: one declaration meeting read-only memory in this many is kept whole.
const GUARD_EVERY: u64 = 64;

/// [`guard`] saw the GPU change read-only memory: the skip is off for the run.
static TRIPPED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Since the start: declarations meeting read-only memory the guard saw, those kept whole.
static GUARD_SEEN: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];

/// Whether the read-only parts are cut out now: [`skip`], unless [`guard`] tripped.
pub(crate) fn skip_now() -> bool {
    skip() && !TRIPPED.load(Relaxed)
}

/// Whether the card's compares are looked at for read-only memory: [`check`],
/// or [`guard`] until it trips.
pub(crate) fn looked_at() -> bool {
    check() || guard() && !TRIPPED.load(Relaxed)
}

/// Whether the `seen`-th declaration (from 0) meeting read-only memory is kept whole.
fn guard_picks(seen: u64) -> bool {
    seen % GUARD_EVERY == 0
}

/// [`guard`]'s choice for a declaration that meets read-only memory: true
/// (kept whole, so its compare shows whether the GPU wrote there) for one in
/// [`GUARD_EVERY`].
pub(crate) fn guard_keeps_whole() -> bool {
    if !guard() {
        return false;
    }
    let keep = guard_picks(GUARD_SEEN[0].fetch_add(1, Relaxed));
    if keep {
        GUARD_SEEN[1].fetch_add(1, Relaxed);
    }
    keep
}

/// Whether read-only ranges are kept at all (either switch).
pub fn tracking() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        let on = skip() || check();
        if on {
            tracing::warn!(
                skip = skip(),
                check = check(),
                "GPU-read-only title memory is kept (VICTORY_GPU_RO_SKIP / VICTORY_GPU_RO_CHECK)"
            );
        }
        on
    })
}

/// The read-only ranges, `[start, end)`, sorted, apart and not touching.
static RANGES: RwLock<Vec<(u64, u64)>> = RwLock::new(Vec::new());

/// The lowest start and highest end of [`RANGES`] (0, 0 when empty): most
/// declarations fall outside, and are told so without the lock.
static BOUNDS: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];

/// Since the last frame-rate line: bytes cut out of declared writes (or,
/// checking, that would have been) and the declarations they were cut out
/// of; changed pieces the card's compares found wholly inside a read-only
/// range, and on its edge (partly inside).
static LINE: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];
/// Since the start: changed pieces wholly inside a read-only range.
static HITS: AtomicU64 = AtomicU64::new(0);

fn set_bounds(all: &[(u64, u64)]) {
    let (lo, hi) = match (all.first(), all.last()) {
        (Some(first), Some(last)) => (first.0, last.1),
        _ => (0, 0),
    };
    BOUNDS[0].store(lo, Relaxed);
    BOUNDS[1].store(hi, Relaxed);
}

/// Whether `[start, end)` lies outside every range, told by [`BOUNDS`].
fn outside(start: u64, end: u64) -> bool {
    start >= end || BOUNDS[1].load(Relaxed) <= start || BOUNDS[0].load(Relaxed) >= end
}

/// `all` with `[start, end)` taken out (and, `read_only`, put in as one
/// range joined with those it touches).
fn reset(all: &[(u64, u64)], start: u64, end: u64, read_only: bool) -> Vec<(u64, u64)> {
    let mut next = Vec::with_capacity(all.len() + 2);
    for &(a, b) in all {
        if b <= start || a >= end {
            next.push((a, b));
        } else {
            if a < start {
                next.push((a, start));
            }
            if b > end {
                next.push((end, b));
            }
        }
    }
    if read_only {
        let at = next.partition_point(|&(_, b)| b < start);
        let (mut s, mut e) = (start, end);
        let mut last = at;
        while last < next.len() && next[last].0 <= e {
            s = s.min(next[last].0);
            e = e.max(next[last].1);
            last += 1;
        }
        next.splice(at..last, [(s, e)]);
    }
    next
}

/// The title asked for `[at, at + len)` as `protect` (an `XMemVirtualAlloc`
/// that succeeded, or its `VirtualProtect`): the range is read-only for the
/// GPU from now on if `protect` says so, else not (whatever it was).
pub fn title_memory_gpu_protection(at: usize, len: usize, protect: u32) {
    if !tracking() || at == 0 || len == 0 {
        return;
    }
    let start = at as u64;
    let end = start.saturating_add(len as u64);
    let read_only = read_only(protect);
    if !read_only && outside(start, end) {
        return;
    }
    let mut all = RANGES.write().unwrap_or_else(|e| e.into_inner());
    let next = reset(&all, start, end, read_only);
    *all = next;
    set_bounds(&all);
    let (count, bytes) = (all.len(), all.iter().map(|&(a, b)| b - a).sum::<u64>());
    drop(all);
    if read_only {
        static NOTED: AtomicU64 = AtomicU64::new(0);
        let n = NOTED.fetch_add(1, Relaxed) + 1;
        if n <= 16 || n.is_power_of_two() {
            tracing::info!(
                at = format_args!("{start:#x}"),
                len = format_args!("{len:#x}"),
                protect = format_args!("{protect:#x}"),
                ranges = count,
                mb = bytes >> 20,
                n,
                "GPU-read-only title memory noted"
            );
        }
    }
}

/// The title frees or decommits `[at, at + len)`; `end`: where the
/// allocation at `at` ends when `len` is 0 (`None`: not known). Read-only
/// ranges in it are forgotten; when the end is not known, all of them.
pub(crate) fn freed(at: usize, len: usize, end: impl FnOnce() -> Option<usize>) {
    if !tracking() || BOUNDS[1].load(Relaxed) == 0 {
        return;
    }
    let start = at as u64;
    let end = if len != 0 {
        Some(start.saturating_add(len as u64))
    } else {
        end().map(|e| e as u64)
    };
    match end {
        Some(end) => {
            if outside(start, end) {
                return;
            }
            let mut all = RANGES.write().unwrap_or_else(|e| e.into_inner());
            let next = reset(&all, start, end, false);
            *all = next;
            set_bounds(&all);
        }
        None => {
            let mut all = RANGES.write().unwrap_or_else(|e| e.into_inner());
            if all.is_empty() {
                return;
            }
            all.clear();
            set_bounds(&all);
            drop(all);
            tracing::warn!(
                at = format_args!("{start:#x}"),
                "GPU-read-only title memory: a free of unknown length, every read-only range forgotten"
            );
        }
    }
}

/// The parts of `[start, start + len)` shaders can write: `None` when no
/// read-only range meets it (no allocation), else the parts left (maybe
/// none).
pub(crate) fn writable(start: u64, len: u64) -> Option<Vec<(u64, u64)>> {
    let end = start.saturating_add(len);
    if outside(start, end) {
        return None;
    }
    let all = RANGES.read().unwrap_or_else(|e| e.into_inner());
    writable_in(&all, start, end)
}

fn writable_in(all: &[(u64, u64)], start: u64, end: u64) -> Option<Vec<(u64, u64)>> {
    let mut i = all.partition_point(|&(_, b)| b <= start);
    if all.get(i).is_none_or(|&(a, _)| a >= end) {
        return None;
    }
    let mut out = Vec::new();
    let mut cursor = start;
    while let Some(&(a, b)) = all.get(i) {
        if a >= end {
            break;
        }
        if a > cursor {
            out.push((cursor, a));
        }
        cursor = cursor.max(b.min(end));
        if cursor >= end {
            break;
        }
        i += 1;
    }
    if cursor < end {
        out.push((cursor, end));
    }
    Some(out)
}

/// A declaration of `len` bytes had `kept` of them left writable.
pub(crate) fn clipped(len: u64, kept: u64) {
    LINE[0].fetch_add(len - kept, Relaxed);
    LINE[1].fetch_add(1, Relaxed);
}

/// How `[start, start + len)` lies against the read-only ranges: 0 apart,
/// 1 partly inside, 2 wholly inside.
fn inside(start: u64, len: u64) -> u8 {
    let end = start.saturating_add(len);
    if outside(start, end) {
        return 0;
    }
    let all = RANGES.read().unwrap_or_else(|e| e.into_inner());
    let i = all.partition_point(|&(_, b)| b <= start);
    match all.get(i) {
        Some(&(a, b)) if a <= start && end <= b => 2,
        Some(&(a, _)) if a < end => 1,
        _ => 0,
    }
}

/// `VICTORY_GPU_RO_CHECK=1` or [`guard`]: the card's compare found the piece
/// `[at, at + len)` of title memory changed by the GPU, in a range declared
/// `declared`. Counted, and said, when the piece lies in read-only memory.
pub(crate) fn checked(at: u64, len: u64, declared: (usize, usize)) {
    match inside(at, len) {
        2 if !check() => {
            // (the guard: kept whole and changed – the rule the skip rests on is broken)
            if guard() && !TRIPPED.swap(true, Relaxed) {
                tracing::warn!(
                    piece = format_args!("{at:#x}..{:#x}", at + len),
                    declared = format_args!("{:#x}..{:#x}", declared.0, declared.1),
                    "VICTORY_GPU_RO_GUARD: the GPU changed a piece of GPU-read-only title memory:                      VICTORY_GPU_RO_SKIP is off for the rest of the run"
                );
            }
        }
        2 => {
            LINE[2].fetch_add(1, Relaxed);
            let n = HITS.fetch_add(1, Relaxed) + 1;
            if n <= 16 || n.is_power_of_two() {
                tracing::warn!(
                    hit = n,
                    piece = format_args!("{at:#x}..{:#x}", at + len),
                    declared = format_args!("{:#x}..{:#x}", declared.0, declared.1),
                    "VICTORY_GPU_RO_CHECK: the GPU changed a piece of GPU-read-only title memory"
                );
            }
        }
        1 => {
            LINE[3].fetch_add(1, Relaxed);
        }
        _ => {}
    }
}

/// For the frame-rate line, with either switch on.
pub(crate) fn line(frames: f64) {
    if !tracking() {
        return;
    }
    let [cut, declarations, hits, edges] =
        [0, 1, 2, 3].map(|i| LINE[i].swap(0, Relaxed) as f64 / frames);
    let (count, bytes) = {
        let all = RANGES.read().unwrap_or_else(|e| e.into_inner());
        (all.len(), all.iter().map(|&(a, b)| b - a).sum::<u64>())
    };
    tracing::info!(
        "GPU-read-only title memory per frame ({}): {:.1} MB declared written cut out of {declarations:.0} declarations{}; \
         {hits:.1} changed pieces wholly inside it, {edges:.1} on its edge ({} inside since the start); {count} ranges {} MB known{}",
        if skip() {
            "VICTORY_GPU_RO_SKIP=1"
        } else {
            "VICTORY_GPU_RO_CHECK=1"
        },
        cut / 1e6,
        if skip() { "" } else { " (would be)" },
        HITS.load(Relaxed),
        bytes >> 20,
        if guard() {
            format!(
                "; guard (VICTORY_GPU_RO_GUARD): {} declarations met it, {} kept whole and checked, {}",
                GUARD_SEEN[0].load(Relaxed),
                GUARD_SEEN[1].load(Relaxed),
                if TRIPPED.load(Relaxed) { "TRIPPED: the skip is off" } else { "not tripped" }
            )
        } else {
            String::new()
        },
    );
}

#[cfg(test)]
mod tests {
    use super::{GUARD_EVERY, guard_picks, read_only, reset, writable_in};

    /// The guard keeps the first declaration of every 64 whole, and no two in a row.
    #[test]
    fn the_guard_keeps_one_declaration_in_sixty_four() {
        let kept: Vec<u64> = (0..256).filter(|&n| guard_picks(n)).collect();
        assert_eq!(kept, vec![0, 64, 128, 192]);
        assert_eq!(GUARD_EVERY, 64);
    }

    #[test]
    fn read_only_protections() {
        assert!(read_only(0x8004));
        assert!(read_only(0x1002));
        assert!(read_only(0x4000));
        assert!(!read_only(0x2004));
        assert!(!read_only(0xa004), "a writable bit wins");
        assert!(!read_only(0x1_8004));
        assert!(!read_only(0x801), "no access is not read-only");
        assert!(!read_only(0x04));
    }

    /// The heap's case: a read-only prefix, a writable rest.
    #[test]
    fn a_read_only_prefix_is_cut_off() {
        let base = 0x7e10_0000_0000u64;
        let (ro, rw) = (0x1b0_0000u64, 0x930_0000u64);
        let all = reset(&[], base, base + ro, true);
        let all = reset(&all, base + ro, base + ro + rw, false);
        assert_eq!(all, vec![(base, base + ro)]);
        assert_eq!(
            writable_in(&all, base, base + ro + rw),
            Some(vec![(base + ro, base + ro + rw)])
        );
        assert_eq!(writable_in(&all, base + ro, base + ro + rw), None);
        assert_eq!(writable_in(&all, base, base + 0x1000), Some(vec![]));
        assert_eq!(reset(&all, base, base + ro + rw, false), vec![]);
    }

    #[test]
    fn holes_and_joins() {
        let b = 0x7e20_0000_0000u64;
        let all = reset(&[], b + 0x2_0000, b + 0x5_0000, true);
        assert_eq!(writable_in(&all, b + 0x3_0000, b + 0x4_0000), Some(vec![]));
        assert_eq!(
            writable_in(&all, b, b + 0x8_0000),
            Some(vec![(b, b + 0x2_0000), (b + 0x5_0000, b + 0x8_0000)])
        );
        assert_eq!(
            writable_in(&all, b, b + 0x4_0000),
            Some(vec![(b, b + 0x2_0000)])
        );
        assert_eq!(writable_in(&all, b, b + 0x2_0000), None);
        assert_eq!(writable_in(&all, b + 0x5_0000, b + 0x8_0000), None);
        // Touching and overlapping ranges join.
        let all = reset(&all, b, b + 0x2_0000, true);
        let all = reset(&all, b + 0x4_0000, b + 0x6_0000, true);
        assert_eq!(all, vec![(b, b + 0x6_0000)]);
        let all = reset(&all, b + 0x8_0000, b + 0x9_0000, true);
        assert_eq!(all, vec![(b, b + 0x6_0000), (b + 0x8_0000, b + 0x9_0000)]);
        // A writable part in the middle splits it; set read-only again, joins.
        let split = reset(&all, b + 0x2_0000, b + 0x4_0000, false);
        assert_eq!(
            split,
            vec![
                (b, b + 0x2_0000),
                (b + 0x4_0000, b + 0x6_0000),
                (b + 0x8_0000, b + 0x9_0000)
            ]
        );
        assert_eq!(reset(&split, b + 0x2_0000, b + 0x4_0000, true), all);
        // A read-only range over two joins them all.
        assert_eq!(
            reset(&all, b + 0x5_0000, b + 0x8_0000, true),
            vec![(b, b + 0x9_0000)]
        );
    }
}
