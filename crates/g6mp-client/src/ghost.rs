//! The "ghost": the other player shown in this game as an NPC that the
//! game's own SetMatrix (`image+0x1a5f20`) moves to the positions received
//! from the relay.
//!
//! The call must happen inside the game's frame, not on our network thread,
//! so the frame task `image+0x229980` (36 bytes: profile-begin(0x10), the
//! frame step `0x2299b0`, profile-end(0x10), return 1) is replaced by a
//! 14-byte absolute jump to [`frame_hook`], which does the same three calls
//! and moves the ghost between the step and the end marker. The original
//! bytes are checked before patching and put back by [`uninstall`].
//!
//! The 14 bytes are swapped while the game runs, so the swap is done in
//! steps a running thread cannot trip over (see [`swap_code`]): first a
//! 2-byte `jmp $` parks any thread that enters, then bytes 2..14 change,
//! then the first two bytes, each step an atomic store.
//!
//! Why not victory's present callback: Present runs on the render thread,
//! after the frame has been simulated. The ghost has to be moved on the
//! simulation thread, between the physics step (0x2299b0) and the render of
//! that frame: SetMatrix and the physics position row (phys+0x80) must be
//! written after the step has run, or it overwrites them, and before the
//! render reads the entity. From Present (or our network thread) the write
//! races the simulation. Until the layer offers a per-frame callback at this
//! point, the frame task is the only safe place.
//!
//! The NPC is picked from the pool of character objects (descriptor at
//! `[image+0x99f7838]`: +0 base, +8 stride (u32), +0x28 per-slot flags,
//! +0x30 "alive" mask): an object of class `0x65a9450` whose entity
//! (`obj+0xb0`, class `0x62f7170`) is not the player's, nearest to the
//! player within 60 m.

use std::ffi::c_void;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU16, AtomicU32, AtomicU64, Ordering};
use std::time::{Duration, Instant};

use windows_sys::Win32::System::Diagnostics::Debug::FlushInstructionCache;
use windows_sys::Win32::System::Memory::{PAGE_EXECUTE_READWRITE, VirtualProtect};
use windows_sys::Win32::System::Threading::GetCurrentProcess;

use crate::position::{Smoother, pack, plausible, unpack, yaw_rows};
use crate::win::{read, read_u64};

const FRAME_TASK: u64 = 0x229980;
const FRAME_TASK_BYTES: [u8; 36] = [
    0x48, 0x83, 0xec, 0x28, 0xb9, 0x10, 0x00, 0x00, 0x00, 0xe8, 0x22, 0x1b, 0xd8, 0x04, 0xe8, 0x1d, 0x00, 0x00,
    0x00, 0xb9, 0x10, 0x00, 0x00, 0x00, 0xe8, 0x33, 0x8f, 0xb7, 0x04, 0xb0, 0x01, 0x48, 0x83, 0xc4, 0x28, 0xc3,
];
const PROFILE_BEGIN: u64 = 0x4fab4b0;
const FRAME_STEP: u64 = 0x2299b0;
const PROFILE_END: u64 = 0x4da28d0;
const SET_MATRIX: u64 = 0x1a5f20;
const SET_MATRIX_PROLOGUE: [u8; 16] = [
    0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xec, 0x38,
];
const PLAYER_OBJECT: u64 = 0x9e5b750;
/// `0x50f2210(entity)` = the entity's physics instance (`[0x4e63d10(id) + 0x860]`); the physics pushes its
/// matrix (physics+0x50, position row at +0x80) into the entity every step, so NPCs need both.
const PHYS_GETTER: u64 = 0x50f2210;
const PHYS_GETTER_BYTES: [u8; 16] = [0x48, 0x83, 0xec, 0x28, 0x8b, 0x89, 0x9c, 0x00, 0x00, 0x00, 0xe8, 0xf1, 0x1a, 0xd7, 0xff, 0x48];
const POOL: u64 = 0x99f7838;
const OBJECT_CLASS: u64 = 0x65a9450;
const ENTITY_CLASS: u64 = 0x62f7170;
const MAX_SLOTS: u64 = 4096;
const PICK_RADIUS: f32 = 60.0;

/// Latest state of the other player: (position, velocity, heading, when it arrived).
/// (position, velocity, heading, when it arrived).
pub type Target = ([f32; 3], [f32; 3], f32, Instant);
pub static TARGET: Mutex<Option<Target>> = Mutex::new(None);
/// Turn the NPC to the other player's heading (config `ghost_turn`).
pub static TURN: AtomicBool = AtomicBool::new(true);
/// Frame-to-frame smoothing state, used only from the game's frame.
static SMOOTH: Mutex<(Option<Instant>, Smoother)> = Mutex::new((None, Smoother::new()));

static IMAGE: AtomicU64 = AtomicU64::new(0);
static INSTALLED: AtomicBool = AtomicBool::new(false);
static GHOST: AtomicU64 = AtomicU64::new(0); // entity address, 0 = none
/// When the last pick found no NPC: the pool is scanned again at most once a second.
static LAST_EMPTY_PICK: Mutex<Option<Instant>> = Mutex::new(None);
pub static FRAMES: AtomicU32 = AtomicU32::new(0);
pub static MOVES: AtomicU32 = AtomicU32::new(0);
pub static PICKS: AtomicU32 = AtomicU32::new(0);
pub static PHYS_WRITES: AtomicU32 = AtomicU32::new(0);
/// Last pick: candidates (entity, object, distance) nearest first, for the log.
pub static LAST_PICK: Mutex<Vec<(u64, u64, f32)>> = Mutex::new(Vec::new());

type VoidFn = unsafe extern "C" fn();
type MarkFn = unsafe extern "C" fn(u32);
type SetMatrixFn = unsafe extern "C" fn(entity: u64, m: *const Matrix, p3: u64, p4: u32, warp: u8);

#[repr(C, align(16))]
struct Matrix([u8; 64]);

pub fn ghost_entity() -> u64 {
    GHOST.load(Ordering::Relaxed)
}

/// Where the ghost entity is now (read from its packed position).
pub fn ghost_position() -> Option<[f32; 3]> {
    let g = GHOST.load(Ordering::Relaxed);
    (g > 0x10000).then(|| entity_position(g)).flatten()
}

pub fn installed() -> bool {
    INSTALLED.load(Ordering::Relaxed)
}

/// Replaces the first 14 bytes at `addr` (16-byte aligned: the frame task)
/// while game threads may be running it, so that a thread never decodes a
/// half-written instruction:
/// 1. one atomic 2-byte store of `EB FE` (`jmp $`): a thread that enters now
///    waits on that instruction;
/// 2. a pause, so a thread already past byte 2 leaves the range (the task's
///    only call inside it returns to byte 14, which is never touched);
/// 3. bytes 2..14 are written; 4. one atomic 2-byte store of the new first two.
///
/// A thread that enters during the pause waits about 50 ms, once.
fn swap_code(addr: u64, new: &[u8; 14]) -> Result<(), String> {
    if !addr.is_multiple_of(16) {
        return Err("frame task not 16-byte aligned".into());
    }
    let mut old = 0u32;
    // SAFETY: our own process; `addr` is the frame task of this build (bytes
    // checked by the caller); protection restored afterwards. The 2-byte
    // stores are aligned, hence atomic on x86-64.
    unsafe {
        if VirtualProtect(addr as *const c_void, 16, PAGE_EXECUTE_READWRITE, &mut old) == 0 {
            return Err(format!("VirtualProtect failed: {}", std::io::Error::last_os_error()));
        }
        let head = &*(addr as *const AtomicU16);
        let flush = || FlushInstructionCache(GetCurrentProcess(), addr as *const c_void, 16);
        head.store(u16::from_le_bytes([0xeb, 0xfe]), Ordering::SeqCst);
        flush();
        std::thread::sleep(Duration::from_millis(50));
        std::ptr::copy_nonoverlapping(new[2..].as_ptr(), (addr + 2) as *mut u8, 12);
        std::sync::atomic::fence(Ordering::SeqCst);
        flush();
        head.store(u16::from_le_bytes([new[0], new[1]]), Ordering::SeqCst);
        flush();
        let mut ignored = 0u32;
        VirtualProtect(addr as *const c_void, 16, old, &mut ignored);
    }
    Ok(())
}

/// Patches the frame task to jump to [`frame_hook`].
pub fn install(image: u64) -> Result<(), String> {
    if read::<16>(image + SET_MATRIX) != Some(SET_MATRIX_PROLOGUE) {
        return Err("SetMatrix bytes differ from this build".into());
    }
    if read::<16>(image + PHYS_GETTER) != Some(PHYS_GETTER_BYTES) {
        return Err("physics getter bytes differ from this build".into());
    }
    if read::<36>(image + FRAME_TASK) != Some(FRAME_TASK_BYTES) {
        return Err("frame task bytes differ from this build (already hooked?)".into());
    }
    IMAGE.store(image, Ordering::Release);
    let mut jump = [0u8; 14];
    jump[..6].copy_from_slice(&[0xff, 0x25, 0, 0, 0, 0]); // jmp [rip+0]
    jump[6..].copy_from_slice(&(frame_hook as unsafe extern "C" fn() -> u8 as usize as u64).to_le_bytes());
    swap_code(image + FRAME_TASK, &jump)?;
    INSTALLED.store(true, Ordering::Release);
    Ok(())
}

/// Puts the original frame task back.
pub fn uninstall() -> Result<(), String> {
    // IMAGE stays set: a game thread may still be inside frame_hook.
    if !INSTALLED.swap(false, Ordering::AcqRel) {
        return Ok(());
    }
    let mut original = [0u8; 14];
    original.copy_from_slice(&FRAME_TASK_BYTES[..14]);
    swap_code(IMAGE.load(Ordering::Acquire) + FRAME_TASK, &original)
}

/// Runs in the game's frame instead of `image+0x229980`.
unsafe extern "C" fn frame_hook() -> u8 {
    let image = IMAGE.load(Ordering::Relaxed);
    // SAFETY: addresses of this build's functions (checked at install).
    unsafe {
        std::mem::transmute::<usize, MarkFn>((image + PROFILE_BEGIN) as usize)(0x10);
        std::mem::transmute::<usize, VoidFn>((image + FRAME_STEP) as usize)();
    }
    FRAMES.fetch_add(1, Ordering::Relaxed);
    // Never let a panic unwind into the game.
    let _ = std::panic::catch_unwind(|| move_ghost(image));
    // SAFETY: as above.
    unsafe { std::mem::transmute::<usize, MarkFn>((image + PROFILE_END) as usize)(0x10) };
    1
}

fn entity_position(entity: u64) -> Option<[f32; 3]> {
    read::<16>(entity + 0x70).map(|b| unpack(&b))
}

fn player_entity(image: u64) -> Option<u64> {
    let obj = read_u64(image + PLAYER_OBJECT).filter(|&p| p > 0x10000)?;
    read_u64(obj + 0xb0).filter(|&p| p > 0x10000)
}

fn valid_ghost(image: u64, entity: u64) -> bool {
    entity > 0x10000 && read_u64(entity) == Some(image + ENTITY_CLASS)
}

/// The NPC nearest to the player (not the player) in the character pool.
fn pick(image: u64) -> Option<u64> {
    let me = player_entity(image)?;
    let here = entity_position(me)?;
    let pool = read_u64(image + POOL).filter(|&p| p > 0x10000)?;
    let base = read_u64(pool)?;
    let stride = u64::from(u32::from_le_bytes(read::<4>(pool + 8)?));
    let flags = read_u64(pool + 0x28)?;
    let alive = u32::from_le_bytes(read::<4>(pool + 0x30)?);
    if base < 0x10000 || !(0x40..=0x4000).contains(&stride) {
        return None;
    }
    let mut all: Vec<(u64, u64, f32)> = Vec::new();
    for i in 0..MAX_SLOTS {
        let Some(f) = read::<4>(flags.wrapping_add(4 * i)).map(u32::from_le_bytes) else { break };
        if !f & alive != 0 {
            continue;
        }
        let obj = base.wrapping_add(i * stride);
        if read_u64(obj) != Some(image + OBJECT_CLASS) {
            continue;
        }
        let Some(e) = read_u64(obj.wrapping_add(0xb0)) else { continue };
        if e == me || !valid_ghost(image, e) {
            continue;
        }
        let Some(p) = entity_position(e) else { continue };
        let d = ((p[0] - here[0]).powi(2) + (p[1] - here[1]).powi(2) + (p[2] - here[2]).powi(2)).sqrt();
        if d <= PICK_RADIUS {
            all.push((e, obj, d));
        }
    }
    all.sort_by(|a, b| a.2.total_cmp(&b.2));
    let first = all.first().map(|c| c.0);
    all.truncate(8);
    if let Ok(mut l) = LAST_PICK.try_lock() {
        *l = all;
    }
    first
}

fn move_ghost(image: u64) {
    let target = match TARGET.try_lock() {
        Ok(g) => *g,
        Err(_) => return, // the network thread holds it this instant; next frame
    };
    let Some((raw, vel, heading, at)) = target else { return };
    let age = at.elapsed().as_secs_f32();
    if age > 2.0 {
        return; // the other player went quiet: leave the NPC alone
    }
    let pos = match SMOOTH.try_lock() {
        Ok(mut g) => {
            let now = Instant::now();
            let dt = g.0.map_or(0.0, |t| now.duration_since(t).as_secs_f32());
            g.0 = Some(now);
            g.1.step(raw, vel, age, dt)
        }
        Err(_) => raw,
    };
    if !plausible(pos) {
        return; // checked on arrival too; never hand the game a bad position
    }
    let mut ghost = GHOST.load(Ordering::Relaxed);
    if !valid_ghost(image, ghost) {
        if let Ok(t) = LAST_EMPTY_PICK.try_lock()
            && t.is_some_and(|t| t.elapsed() < Duration::from_secs(1))
        {
            return;
        }
        ghost = pick(image).unwrap_or(0);
        if let Ok(mut t) = LAST_EMPTY_PICK.try_lock() {
            *t = (ghost == 0).then(Instant::now);
        }
        GHOST.store(ghost, Ordering::Relaxed);
        if ghost == 0 {
            return;
        }
        PICKS.fetch_add(1, Ordering::Relaxed);
    }
    let Some(current) = read::<64>(ghost + 0x40) else { return };
    let mut m = Matrix(current);
    let packed = pack(pos);
    m.0[48..64].copy_from_slice(&packed);
    if TURN.load(Ordering::Relaxed) && heading.is_finite() {
        for (r, row) in yaw_rows(heading).iter().enumerate() {
            for (c, v) in row.iter().enumerate() {
                m.0[16 * r + 4 * c..16 * r + 4 * c + 4].copy_from_slice(&v.to_le_bytes());
            }
        }
    }
    // SAFETY: checked at install; runs in the game's frame like its own calls.
    unsafe {
        let f: SetMatrixFn = std::mem::transmute((image + SET_MATRIX) as usize);
        f(ghost, &m, 0, 0, 1);
        let getter: unsafe extern "C" fn(u64) -> u64 = std::mem::transmute((image + PHYS_GETTER) as usize);
        let phys = getter(ghost);
        if phys > 0x10000 && read_u64(phys + 0x48) == Some(ghost) {
            // Position row of the physics matrix (16 bytes: local f32 x,y,z + cell).
            std::ptr::copy_nonoverlapping(packed.as_ptr(), (phys + 0x80) as *mut u8, 16);
            PHYS_WRITES.fetch_add(1, Ordering::Relaxed);
        }
    }
    MOVES.fetch_add(1, Ordering::Relaxed);
}
