//! A line a minute with the levels of what may run out over a long game
//! (always on): the dynamic descriptor slots (free now, the fewest free in
//! the minute, tables refused since the start), the card's memory (budget,
//! in use, the PC's shared memory in use), the process's private memory,
//! and how long the title has run. A long game that turns bad (the washed-out
//! picture after about ten minutes, pc-amigo1, 26/11) shows here what was
//! running out when it did. Said as warnings so that the play sessions' logs,
//! which keep warnings only, have them.

use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::Relaxed};

/// The fewest dynamic slots seen free since the last line.
static FEWEST: AtomicU32 = AtomicU32::new(u32::MAX);

/// Called with each frame: notes the free slots, and writes the line once a
/// minute.
pub(crate) fn frame() {
    static STARTED: std::sync::OnceLock<std::time::Instant> = std::sync::OnceLock::new();
    static LAST: AtomicU64 = AtomicU64::new(0);
    static FRAMES: AtomicU64 = AtomicU64::new(0);
    let started = *STARTED.get_or_init(std::time::Instant::now);
    FRAMES.fetch_add(1, Relaxed);
    let slots = crate::descriptor::dynamic_levels();
    if let Some((free, _)) = slots {
        FEWEST.fetch_min(free, Relaxed);
    }
    let secs = started.elapsed().as_secs();
    let minute = secs / 60;
    if minute == 0 || LAST.swap(minute, Relaxed) == minute {
        return;
    }
    let fewest = FEWEST.swap(u32::MAX, Relaxed);
    let refused = crate::descriptor::host::DYNAMIC_REFUSED.load(Relaxed);
    let [budget, used, shared, _] = crate::host::host().and_then(|h| h.video_memory()).unwrap_or([0; 4]);
    let mb = |b: u64| b >> 20;
    // Host copies of textures the title fills: alive and bytes; let go as
    // idle since the start and bytes; made again after that and bytes.
    let k: Vec<u64> = crate::resource::KINDS.iter().map(|v| v.load(Relaxed)).collect();
    static BEFORE: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];
    let let_go = k[2] - BEFORE[0].swap(k[2], Relaxed);
    let again = k[4] - BEFORE[1].swap(k[4], Relaxed);
    let [host_textures, host_bytes] = [0, 1].map(|i| crate::resource::HOST_TEXTURES[i].load(Relaxed));
    let [queued, due, away, partly, oldest] = [0, 1, 2, 3, 4].map(|i| crate::draw::HEAP_TEXTURES_QUEUE[i].load(Relaxed));
    tracing::warn!(
        "levels at minute {minute}, textures: host copies the title fills {} alive {} MB, in the minute {let_go} let go as idle          and {again} made again (since the start {} let go {} MB, {} made again {} MB); host textures {host_textures} alive {} MB;          textures picked by index: {queued} slots, {due} due (the oldest {oldest} frames), {away} waiting for their memory,          {partly} uploaded in part",
        k[0],
        mb(k[1]),
        k[2],
        mb(k[3]),
        k[4],
        mb(k[5]),
        mb(host_bytes)
    );
    tracing::warn!(
        "levels at minute {minute} ({} frames): dynamic slots {} free of {} (fewest in the minute {}), {refused} tables refused          since the start; the card's memory {} MB in use of a budget of {} MB, the PC's shared memory {} MB in use;          the process's private memory {} MB",
        FRAMES.swap(0, Relaxed),
        slots.map_or(0, |s| s.0),
        slots.map_or(0, |s| s.1),
        if fewest == u32::MAX { 0 } else { fewest },
        mb(used),
        mb(budget),
        mb(shared),
        private_mb()
    );
}

fn private_mb() -> u64 {
    use windows_sys::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS_EX};
    use windows_sys::Win32::System::Threading::GetCurrentProcess;
    let mut c: PROCESS_MEMORY_COUNTERS_EX = unsafe { std::mem::zeroed() };
    c.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
    // SAFETY: our own process and a structure of the size given.
    let ok = unsafe { GetProcessMemoryInfo(GetCurrentProcess(), (&raw mut c).cast(), c.cb) };
    if ok == 0 { 0 } else { (c.PrivateUsage >> 20) as u64 }
}
