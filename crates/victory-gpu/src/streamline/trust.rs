//! Which files of NVIDIA's may be loaded (LOCAL, dlss/base): a fixed list
//! of names and SHA-256 hashes of one Streamline release. The folder
//! (`VICTORY_STREAMLINE_DIR`) must hold nothing else that loads (no other
//! `.dll`), every file is opened so that nobody can write, rename or delete
//! it while we hold it, hashed through that handle, its Authenticode
//! signature checked through the same handle and its signer's name compared;
//! the handles stay open for the life of the process (Streamline loads its
//! plugins, and NGX its models, from the folder by name later).
//!
//! Review round 23c asked for this in place of the upstream check, which
//! took any valid signature on `sl.interposer.dll` alone, by path.

use std::fs::File;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

/// The release the hashes are of.
pub const RELEASE: &str = "streamline-sdk-v2.14.16 (NVIDIA-RTX/Streamline, DLSS 310.9.16)";
const SIGNER: &str = "NVIDIA Corporation";

/// A file that may be in the folder: its name, its SHA-256, and whether
/// Streamline cannot start without it.
struct Pinned {
    name: &'static str,
    sha256: &'static str,
    needed: Need,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Need {
    Always,
    Dlss,
    FrameGen,
}

/// `bin/x64` of streamline-sdk-v2.14.16.zip (SHA-256
/// 32041e51db0cab709a271b72a352281b690c2abbd669a827809401a5dd23956b).
const PINNED: [Pinned; 8] = [
    Pinned {
        name: "sl.interposer.dll",
        sha256: "b1d7395aebd7b9722841d64dcf7433680020b6a8e421f851c16d5ba0c2182edf",
        needed: Need::Always,
    },
    Pinned {
        name: "sl.common.dll",
        sha256: "38eea3b4209afc455636ea372b5933d65fcc13becec6c84d101dcfc4d8648f75",
        needed: Need::Always,
    },
    Pinned {
        name: "sl.dlss.dll",
        sha256: "18871eea87c90345da97d8109faa81ea7d5840e8d99b51b55b0e46cfa177f84e",
        needed: Need::Dlss,
    },
    Pinned {
        name: "nvngx_dlss.dll",
        sha256: "d00b5b0ab29c3ca101b70c3a5ecb3a01b7ef33766a3383a28a18623083e6123e",
        needed: Need::Dlss,
    },
    Pinned {
        name: "sl.dlss_g.dll",
        sha256: "3ed9538df724993bea8a050195a6a78b9c8c8a566d5b05ade477aab3c390e90f",
        needed: Need::FrameGen,
    },
    Pinned {
        name: "nvngx_dlssg.dll",
        sha256: "8d59d49b36410dd6b62fef2503a5871d347415bd85d943fa0848563a95dd50c7",
        needed: Need::FrameGen,
    },
    Pinned {
        name: "sl.reflex.dll",
        sha256: "443577e869352436ff7ec8f4d9c90418d3e95368436ce219261e0f4f07a38122",
        needed: Need::FrameGen,
    },
    Pinned {
        name: "sl.pcl.dll",
        sha256: "5698c38e722318681f215c9fe68e45b9bedd51378acc699d8eee26e961e57770",
        needed: Need::FrameGen,
    },
];

/// The files checked, held open (read sharing only) until the process ends.
static HELD: OnceLock<Vec<File>> = OnceLock::new();

/// What [`check_folder`] found: the folder as the system names it and
/// whether frame generation's files are all there.
pub struct Checked {
    pub dir: PathBuf,
    pub framegen: bool,
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// The pinned entry for a file name (any case), if it is one of ours.
fn pinned(name: &str) -> Option<&'static Pinned> {
    PINNED.iter().find(|p| p.name.eq_ignore_ascii_case(name))
}

/// Whether a file name is one the loader would take for a library.
fn loads(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    [".dll", ".exe", ".sys", ".ocx", ".local", ".manifest", ".config"].iter().any(|e| lower.ends_with(e))
}

/// What is wrong with a folder's file names, if anything: a library that is
/// not one of the pinned ones, or a pinned one missing that `dlss` /
/// `framegen` need. Else, whether frame generation's are all there.
fn folder_names(names: &[String], dlss: bool, framegen: bool) -> Result<bool, String> {
    if let Some(extra) = names.iter().find(|n| loads(n) && pinned(n).is_none()) {
        return Err(format!(
            "{extra} is in the folder and is not one of the {} files of {RELEASE}: the folder must hold those alone",
            PINNED.len()
        ));
    }
    let has = |p: &Pinned| names.iter().any(|n| n.eq_ignore_ascii_case(p.name));
    let all_framegen = PINNED.iter().filter(|p| p.needed == Need::FrameGen).all(has);
    for p in &PINNED {
        let needed = match p.needed {
            Need::Always => true,
            Need::Dlss => dlss,
            Need::FrameGen => framegen,
        };
        if needed && !has(p) {
            return Err(format!("{} is not in the folder", p.name));
        }
    }
    Ok(all_framegen)
}

/// Checks every library of `dir` and holds them open. Call before anything
/// of the folder is loaded.
pub fn check_folder(dir: &Path, dlss: bool, framegen: bool) -> Result<Checked, String> {
    if HELD.get().is_some() {
        return Err("the folder was checked before".into());
    }
    let dir = std::fs::canonicalize(dir).map_err(|e| format!("the folder is not there ({e})"))?;
    // Without the `\\?\` in front of a drive's path (Streamline is given the
    // folder as text).
    let dir = match dir.to_str().and_then(|t| t.strip_prefix(r"\\?\")) {
        Some(plain) if plain.as_bytes().get(1) == Some(&b':') => PathBuf::from(plain),
        _ => dir,
    };
    let mut names = Vec::new();
    for entry in std::fs::read_dir(&dir).map_err(|e| e.to_string())? {
        let entry = entry.map_err(|e| e.to_string())?;
        let name = entry.file_name().to_string_lossy().into_owned();
        let kind = entry.file_type().map_err(|e| e.to_string())?;
        if kind.is_dir() || kind.is_symlink() {
            return Err(format!("{name} in the folder is a folder or a link: the folder must hold the pinned files alone"));
        }
        names.push(name);
    }
    let all_framegen = folder_names(&names, dlss, framegen)?;
    let mut held = Vec::new();
    for name in names.iter().filter(|n| loads(n)) {
        let p = pinned(name).ok_or("a file that is not pinned")?;
        let file = open_held(&dir.join(name)).map_err(|e| format!("{name} could not be opened for us alone to hold ({e})"))?;
        let hash = sha256(&file).map_err(|e| format!("{name} could not be hashed ({e})"))?;
        if hash != p.sha256 {
            return Err(format!("{name} has SHA-256 {hash}, not {} ({RELEASE})", p.sha256));
        }
        let signer = signer(&dir.join(name), &file)?;
        if signer != SIGNER {
            return Err(format!("{name} is signed by {signer:?}, not {SIGNER:?}"));
        }
        tracing::info!(file = name.as_str(), sha256 = hash.as_str(), signer = signer.as_str(), "Streamline: file checked and held");
        held.push(file);
    }
    HELD.set(held).map_err(|_| "the folder was checked before".to_string())?;
    Ok(Checked { dir, framegen: all_framegen })
}

/// AMD's FidelityFX SDK v2.4.0, `Kits/FidelityFX/signedbin` of
/// GPUOpen-LibrariesAndSDKs/FidelityFX-SDK at that tag (LOCAL).
pub const AMD_RELEASE: &str = "FidelityFX SDK v2.4.0 (GPUOpen-LibrariesAndSDKs/FidelityFX-SDK, signedbin)";
const AMD_SIGNER: &str = "Advanced Micro Devices";
const AMD_PINNED: [(&str, &str); 2] = [
    ("amd_fidelityfx_loader_dx12.dll", "e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb"),
    ("amd_fidelityfx_framegeneration_dx12.dll", "e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6"),
];
static AMD_HELD: OnceLock<Vec<File>> = OnceLock::new();

/// What may be in AMD's folder: the two pinned files, both, and nothing else
/// that loads.
fn amd_folder_names(names: &[String]) -> Result<(), String> {
    for name in names.iter().filter(|n| loads(n)) {
        if !AMD_PINNED.iter().any(|(p, _)| p.eq_ignore_ascii_case(name)) {
            return Err(format!("{name} is not a file of {AMD_RELEASE}: the folder must hold its two pinned files alone"));
        }
    }
    for (p, _) in AMD_PINNED {
        if !names.iter().any(|n| n.eq_ignore_ascii_case(p)) {
            return Err(format!("{p} is missing"));
        }
    }
    Ok(())
}

/// The folder of AMD's FidelityFX DLLs for FSR frame generation, by the rule
/// of [`check_folder`]: the two pinned files and nothing else that loads, each
/// by its SHA-256 and signed by AMD, held open from here on. The folder's
/// full path.
pub fn check_amd_folder(dir: &Path) -> Result<PathBuf, String> {
    if AMD_HELD.get().is_some() {
        return Err("the folder was checked before".into());
    }
    let dir = std::fs::canonicalize(dir).map_err(|e| format!("the folder is not there ({e})"))?;
    let dir = match dir.to_str().and_then(|t| t.strip_prefix(r"\\?\")) {
        Some(plain) if plain.as_bytes().get(1) == Some(&b':') => PathBuf::from(plain),
        _ => dir,
    };
    let mut names = Vec::new();
    for entry in std::fs::read_dir(&dir).map_err(|e| e.to_string())? {
        let entry = entry.map_err(|e| e.to_string())?;
        let name = entry.file_name().to_string_lossy().into_owned();
        let kind = entry.file_type().map_err(|e| e.to_string())?;
        if kind.is_dir() || kind.is_symlink() {
            return Err(format!("{name} in the folder is a folder or a link: the folder must hold the pinned files alone"));
        }
        names.push(name);
    }
    amd_folder_names(&names)?;
    let mut held = Vec::new();
    for name in names.iter().filter(|n| loads(n)) {
        let (_, pinned) = AMD_PINNED.iter().find(|(p, _)| p.eq_ignore_ascii_case(name)).ok_or("a file that is not pinned")?;
        let file = open_held(&dir.join(name)).map_err(|e| format!("{name} could not be opened for us alone to hold ({e})"))?;
        let hash = sha256(&file).map_err(|e| format!("{name} could not be hashed ({e})"))?;
        if hash != *pinned {
            return Err(format!("{name} has SHA-256 {hash}, not {pinned} ({AMD_RELEASE})"));
        }
        let signer = signer(&dir.join(name), &file)?;
        if signer != AMD_SIGNER {
            return Err(format!("{name} is signed by {signer:?}, not {AMD_SIGNER:?}"));
        }
        tracing::info!(file = name.as_str(), sha256 = hash.as_str(), signer = signer.as_str(), "FidelityFX: file checked and held");
        held.push(file);
    }
    AMD_HELD.set(held).map_err(|_| "the folder was checked before".to_string())?;
    Ok(dir)
}

/// Opens for reading, letting others read only: no write, rename or delete
/// goes through while the handle is open.
fn open_held(path: &Path) -> std::io::Result<File> {
    use std::os::windows::fs::OpenOptionsExt;
    const FILE_SHARE_READ: u32 = 1;
    std::fs::OpenOptions::new().read(true).share_mode(FILE_SHARE_READ).open(path)
}

fn sha256(mut file: &File) -> Result<String, String> {
    use windows_sys::Win32::Security::Cryptography::{BCRYPT_SHA256_ALG_HANDLE, BCryptHash};
    let mut bytes = Vec::new();
    file.read_to_end(&mut bytes).map_err(|e| e.to_string())?;
    let mut out = [0u8; 32];
    // SAFETY: a buffer of the length named in, 32 bytes out (SHA-256), the
    // system's own algorithm handle.
    let status = unsafe {
        BCryptHash(BCRYPT_SHA256_ALG_HANDLE, std::ptr::null(), 0, bytes.as_ptr(), bytes.len() as u32, out.as_mut_ptr(), 32)
    };
    if status != 0 {
        return Err(format!("BCryptHash {status:#x}"));
    }
    Ok(hex(&out))
}

/// The name of who signed `file` (Authenticode, embedded), verified through
/// the handle and without going online.
fn signer(path: &Path, file: &File) -> Result<String, String> {
    use std::os::windows::ffi::OsStrExt;
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Security::Cryptography::{CERT_NAME_SIMPLE_DISPLAY_TYPE, CertGetNameStringW};
    use windows_sys::Win32::Security::WinTrust::*;
    let wide: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
    let mut info = WINTRUST_FILE_INFO {
        cbStruct: size_of::<WINTRUST_FILE_INFO>() as u32,
        pcwszFilePath: wide.as_ptr(),
        hFile: file.as_raw_handle().cast(),
        pgKnownSubject: std::ptr::null_mut(),
    };
    let mut data = WINTRUST_DATA {
        cbStruct: size_of::<WINTRUST_DATA>() as u32,
        dwUIChoice: WTD_UI_NONE,
        fdwRevocationChecks: WTD_REVOKE_NONE,
        dwUnionChoice: WTD_CHOICE_FILE,
        Anonymous: WINTRUST_DATA_0 { pFile: &mut info },
        dwStateAction: WTD_STATEACTION_VERIFY,
        // Nothing is fetched: the game runs without the network.
        dwProvFlags: WTD_CACHE_ONLY_URL_RETRIEVAL | WTD_REVOCATION_CHECK_NONE,
        ..Default::default()
    };
    let mut action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
    // SAFETY: filled structures that live through both calls.
    let code = unsafe { WinVerifyTrust(std::ptr::null_mut(), &mut action, (&raw mut data).cast()) };
    let name = if code == 0 {
        // SAFETY: the state the call above made, read before it is closed;
        // each pointer is checked.
        unsafe {
            let provider = WTHelperProvDataFromStateData(data.hWVTStateData);
            let signer = if provider.is_null() { std::ptr::null_mut() } else { WTHelperGetProvSignerFromChain(provider, 0, 0, 0) };
            let cert = if signer.is_null() { std::ptr::null_mut() } else { WTHelperGetProvCertFromChain(signer, 0) };
            if cert.is_null() || (*cert).pCert.is_null() {
                None
            } else {
                let mut text = [0u16; 256];
                let len = CertGetNameStringW((*cert).pCert, CERT_NAME_SIMPLE_DISPLAY_TYPE, 0, std::ptr::null(), text.as_mut_ptr(), 256);
                Some(String::from_utf16_lossy(&text[..(len as usize).saturating_sub(1)]))
            }
        }
    } else {
        None
    };
    data.dwStateAction = WTD_STATEACTION_CLOSE;
    // SAFETY: as above; closes the state the first call opened.
    unsafe { WinVerifyTrust(std::ptr::null_mut(), &mut action, (&raw mut data).cast()) };
    if code != 0 {
        return Err(format!("{} is not validly signed ({:#x})", path.display(), code as u32));
    }
    name.ok_or_else(|| format!("{} has no signer to name", path.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn names(list: &[&str]) -> Vec<String> {
        list.iter().map(|s| (*s).to_string()).collect()
    }

    const SR: [&str; 4] = ["sl.interposer.dll", "sl.common.dll", "sl.dlss.dll", "nvngx_dlss.dll"];

    #[test]
    fn the_pinned_hashes_are_sha256_and_distinct() {
        for p in &PINNED {
            assert_eq!(p.sha256.len(), 64);
            assert!(p.sha256.bytes().all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase()));
            assert_eq!(PINNED.iter().filter(|q| q.sha256 == p.sha256 || q.name == p.name).count(), 1);
        }
    }

    #[test]
    fn a_folder_with_the_upscaling_files_serves_dlss_alone() {
        assert_eq!(folder_names(&names(&SR), true, false), Ok(false));
        assert!(folder_names(&names(&SR), true, true).is_err());
        let all: Vec<&str> = PINNED.iter().map(|p| p.name).collect();
        assert_eq!(folder_names(&names(&all), true, true), Ok(true));
        // Text beside them (where they came from, the licenses) is no library.
        let mut with_text = names(&SR);
        with_text.push("ORIGEM.txt".into());
        assert_eq!(folder_names(&with_text, true, false), Ok(false));
    }

    #[test]
    fn any_other_library_in_the_folder_is_refused() {
        for extra in ["version.dll", "dlssg_to_fsr3.DLL", "sl.dlss_d.dll", "nvngx.dll", "tool.exe", "sl.interposer.dll.local"] {
            let mut list = names(&SR);
            list.push(extra.into());
            assert!(folder_names(&list, true, false).is_err(), "{extra}");
        }
        assert!(folder_names(&names(&SR[..3]), true, false).is_err());
    }
}
