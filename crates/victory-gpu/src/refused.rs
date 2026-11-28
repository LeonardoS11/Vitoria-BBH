//! Diagnostics: whether the pipelines the title asks for through device
//! methods 0x1c8 and 0x218 (made from code the console already compiled;
//! refused here, E_NOTIMPL) come back later as ordinary creations. The
//! description of each refused one names (address, size) pairs; the first
//! 24 bytes at each that is long enough are kept, and so is the 64-bit
//! word after them that looks like the title's own hash. Every shader
//! container an ordinary creation brings is looked through for both, at
//! 4-byte steps. The line says how many refused codes and hashes were
//! found again: most found again, the title made the pipelines another
//! way; none, it went without them (or the container holds the code in
//! another form).

use std::collections::HashMap;
use std::sync::Mutex;

/// Key: 24 bytes of code, or 8 of a hash (rest zero, `kind` 1). Value: the
/// slot it was refused at, and whether a container held it since.
type Found = HashMap<([u8; 24], u8), (u16, bool)>;

static FOUND: Mutex<Option<Found>> = Mutex::new(None);

/// A refused description at `desc` (sixteen 64-bit words read already).
pub(crate) fn note(slot: usize, words: &[u64]) {
    let mut keys: Vec<([u8; 24], u8)> = Vec::new();
    let pointer = |w: u64| (1u64 << 32..1u64 << 44).contains(&w);
    let mut i = 1;
    while i + 1 < words.len() {
        let (at, len) = (words[i], words[i + 1]);
        if pointer(at) && (0x40..=1 << 20).contains(&len) {
            let mut bytes = [0u8; 24];
            if crate::host::read_into(at as *const u8, &mut bytes) && bytes.iter().any(|&b| b != 0) {
                keys.push((bytes, 0));
            }
        }
        i += 2;
    }
    // The word after the pairs and two pointers: the title's hash (as in
    // `[.., 90729a6e0, 907269de0, d7e7b1a22f0c3802, ..]`).
    if let Some(&h) = words.get(11)
        && h != 0
        && !pointer(h)
    {
        let mut bytes = [0u8; 24];
        bytes[..8].copy_from_slice(&h.to_le_bytes());
        keys.push((bytes, 1));
    }
    let mut found = FOUND.lock().unwrap_or_else(|e| e.into_inner());
    let found = found.get_or_insert_with(HashMap::new);
    for key in keys {
        found.entry(key).or_insert((slot as u16, false));
    }
}

/// An ordinary creation brought the container `bytes`.
pub(crate) fn scan(bytes: &[u8]) {
    let mut found = FOUND.lock().unwrap_or_else(|e| e.into_inner());
    let Some(found) = found.as_mut() else {
        return;
    };
    if found.is_empty() || bytes.len() < 8 {
        return;
    }
    let mut at = 0;
    while at + 8 <= bytes.len() {
        let mut hash = [0u8; 24];
        hash[..8].copy_from_slice(&bytes[at..at + 8]);
        if let Some(e) = found.get_mut(&(hash, 1)) {
            e.1 = true;
        }
        if at + 24 <= bytes.len() {
            let code: [u8; 24] = bytes[at..at + 24].try_into().unwrap_or([0; 24]);
            if let Some(e) = found.get_mut(&(code, 0)) {
                e.1 = true;
            }
        }
        at += 4;
    }
}

/// With the frame line, when there is something new to say.
pub(crate) fn line() {
    use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
    static SAID: AtomicU64 = AtomicU64::new(0);
    let found = FOUND.lock().unwrap_or_else(|e| e.into_inner());
    let Some(found) = found.as_ref() else {
        return;
    };
    // codes and hashes by slot (0x1c8, 0x218), and of them found again.
    let mut n = [[0u64; 2]; 4];
    for (&(_, kind), &(slot, again)) in found {
        let row = usize::from(kind) * 2 + usize::from(slot == 0x218);
        n[row][0] += 1;
        n[row][1] += u64::from(again);
    }
    let sum: u64 = n.iter().flatten().sum::<u64>() * 2 + n.iter().map(|r| r[1]).sum::<u64>();
    if SAID.swap(sum, Relaxed) == sum {
        return;
    }
    tracing::info!(
        "refused precompiled pipelines (0x1c8 / 0x218), found again in ordinary shader containers: codes {}/{} and {}/{}, hashes {}/{} and {}/{}",
        n[0][1], n[0][0], n[1][1], n[1][0], n[2][1], n[2][0], n[3][1], n[3][0]
    );
}
