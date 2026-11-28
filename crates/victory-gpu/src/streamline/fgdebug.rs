//! What frame generation does, said apart every second (LOCAL): the frames
//! the title rendered (our presents) and the frames shown after DLSS Frame
//! Generation, with the reason when it does not run.
//!
//! One line a second, for tools (the kit reads it), all on one line, keys in
//! this order, no spaces in a value:
//!
//! `FGDEBUG real_fps=19.5 shown_fps=38.9 real_ms=51.3 mult=1.99 fg=on status=0x0 reason=ok presents_on=19 frames_reported=38 state_failed=0`
//!
//! - `real_fps`, `real_ms`: the title's frames, counted at our `Present`.
//! - `shown_fps`: the frames Streamline reports presented (rendered and
//!   generated); the real ones where frame generation did not run.
//! - `mult`: shown over real.
//! - `fg`: `on` (generated frames were shown), `idle` (set up, nothing
//!   generated this second), `off` (refused: `reason` says why).
//! - `status`: the `sl::DLSSGStatus` bits of the last answer.
//! - `presents_on`: our presents with frame generation switched on;
//!   `frames_reported`: the frames `slDLSSGGetState` said were presented for
//!   them; `state_failed`: how many of its calls failed (the last code in
//!   `reason` then).
//!
//! `VICTORY_FG_DEBUG`: 1 on, 0 off; unset, on in builds with `diagnostics`.
//! Only where `VICTORY_FRAMEGEN` asks for frame generation.

/// What a second of presents was.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Second {
    /// Our presents (the title's frames) and how long they took in all.
    pub real: f64,
    pub seconds: f64,
    /// Presents with frame generation on, and the frames it reported shown.
    pub on: u64,
    pub shown: u64,
    pub status: u32,
    pub stage: Stage,
    /// Calls of `slDLSSGGetState` that failed, and the last code.
    pub state_failed: u64,
    pub state_code: u32,
}

/// How far the setting up of frame generation got.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    /// Streamline did not load (no folder, a file refused, ...).
    NotLoaded,
    /// Loaded; DLSS Frame Generation is not supported on this GPU or driver.
    Unsupported,
    /// The device or the DXGI factory was not handed over to Streamline.
    NoDevice,
    /// Our swap chain is not Streamline's proxy.
    NoProxy,
    Ready,
}

/// The state and the reason of a second.
pub fn verdict(s: &Second) -> (&'static str, String) {
    let off = |why: &str| ("off", why.to_string());
    match s.stage {
        Stage::NotLoaded => off("streamline_not_loaded"),
        Stage::Unsupported => off("dlssg_not_supported_on_this_gpu_or_driver"),
        Stage::NoDevice => off("device_not_handed_to_streamline"),
        Stage::NoProxy => off("swap_chain_not_proxied"),
        Stage::Ready if s.on == 0 => ("idle", "no_upscaling_in_these_frames".into()),
        Stage::Ready if s.state_failed > 0 && s.shown == 0 => ("idle", format!("get_state_failed_code_{}", s.state_code)),
        Stage::Ready if s.status != 0 => ("idle", format!("status_{}", status_names(s.status))),
        Stage::Ready if shown(s) < s.real + 0.5 => ("idle", "no_generated_frames_reported".into()),
        Stage::Ready => ("on", "ok".into()),
    }
}

/// The names of `sl::DLSSGStatus` bits, joined by `+`.
pub fn status_names(status: u32) -> String {
    const NAMES: [(u32, &str); 9] = [
        (1, "resolution_too_low"),
        (2, "reflex_not_detected"),
        (4, "hdr_format_not_supported"),
        (8, "common_constants_invalid"),
        (16, "get_current_back_buffer_index_not_called"),
        (32, "depth_mvec_extent_invalid"),
        (64, "ui_extent_invalid"),
        (128, "hudless_extent_invalid"),
        (256, "ui_or_hudless_format_invalid"),
    ];
    let mut names: Vec<String> = NAMES.iter().filter(|(bit, _)| status & bit != 0).map(|(_, name)| name.to_string()).collect();
    let rest = status & !NAMES.iter().fold(0, |all, (bit, _)| all | bit);
    if rest != 0 || names.is_empty() {
        names.push(format!("{rest:#x}"));
    }
    names.join("+")
}

/// The frames shown in a second: what Streamline reported for the presents
/// with frame generation on, one for each present without it; never under
/// the title's own.
pub fn shown(s: &Second) -> f64 {
    if s.stage == Stage::Ready { (s.shown as f64 + (s.real - s.on as f64).max(0.0)).max(s.real) } else { s.real }
}

/// The log line and the caption's part for a second; `None` with no frame.
pub fn lines(s: &Second) -> Option<(String, String)> {
    if s.real < 1.0 || s.seconds <= 0.0 {
        return None;
    }
    let (state, reason) = verdict(s);
    let real_fps = s.real / s.seconds;
    let shown_fps = shown(s) / s.seconds;
    let real_ms = s.seconds * 1000.0 / s.real;
    let mult = shown_fps / real_fps;
    let log = format!(
        "FGDEBUG real_fps={real_fps:.1} shown_fps={shown_fps:.1} real_ms={real_ms:.1} mult={mult:.2} fg={state} status={:#x} reason={reason} presents_on={} frames_reported={} state_failed={}",
        s.status, s.on, s.shown, s.state_failed
    );
    let caption = if state == "on" {
        format!(" | FG on: real {real_fps:.0} fps ({real_ms:.1} ms) -> shown {shown_fps:.0} fps (x{mult:.2})")
    } else {
        format!(" | FG {state}: real {real_fps:.0} fps ({real_ms:.1} ms), nothing generated ({reason})")
    };
    Some((log, caption))
}

/// The lines for AMD's FSR 3 frame generation: `presents_on` is `None` where
/// its swap chain was not made (the files, DLSS upscaling or the swap chain
/// are missing: the log says which). FidelityFX reports no count: a frame is
/// taken as generated for each present configured with frame generation on
/// (`frames_reported=assumed`).
pub fn fsr_lines(real: f64, seconds: f64, presents_on: Option<u64>) -> Option<(String, String)> {
    if real < 1.0 || seconds <= 0.0 {
        return None;
    }
    let (state, reason, on) = match presents_on {
        None => ("off", "fsr_not_loaded_or_no_swap_chain", 0),
        Some(0) => ("idle", "no_upscaling_in_these_frames", 0),
        Some(on) => ("on", "ok", on),
    };
    let real_fps = real / seconds;
    let shown_fps = (real + (on as f64).min(real)) / seconds;
    let real_ms = seconds * 1000.0 / real;
    let mult = shown_fps / real_fps;
    let log = format!(
        "FGDEBUG real_fps={real_fps:.1} shown_fps={shown_fps:.1} real_ms={real_ms:.1} mult={mult:.2} fg={state} status=0x0 reason={reason} presents_on={on} frames_reported=assumed state_failed=0 kind=fsr3"
    );
    let caption = if state == "on" {
        format!(" | FSR FG on: real {real_fps:.0} fps ({real_ms:.1} ms) -> shown ~{shown_fps:.0} fps (x{mult:.2})")
    } else {
        format!(" | FSR FG {state}: real {real_fps:.0} fps ({real_ms:.1} ms), nothing generated ({reason})")
    };
    Some((log, caption))
}

/// Whether `VICTORY_FG_DEBUG` (its value, if set) has the lines made.
pub fn wanted(value: Option<&str>, diagnostics: bool) -> bool {
    match value.map(str::trim) {
        Some("0" | "off" | "false") => false,
        Some("") | None => diagnostics,
        Some(_) => true,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn second(stage: Stage, real: f64, on: u64, shown: u64, status: u32) -> Second {
        Second { real, seconds: 1.0, on, shown, status, stage, state_failed: 0, state_code: 0 }
    }

    #[test]
    fn running_doubles_the_frames() {
        let (log, caption) = lines(&second(Stage::Ready, 20.0, 20, 40, 0)).unwrap();
        assert_eq!(
            log,
            "FGDEBUG real_fps=20.0 shown_fps=40.0 real_ms=50.0 mult=2.00 fg=on status=0x0 reason=ok presents_on=20 frames_reported=40 state_failed=0"
        );
        assert_eq!(caption, " | FG on: real 20 fps (50.0 ms) -> shown 40 fps (x2.00)");
    }

    #[test]
    fn refused_shows_the_real_frames_and_why() {
        for (stage, why) in [
            (Stage::NotLoaded, "streamline_not_loaded"),
            (Stage::Unsupported, "dlssg_not_supported_on_this_gpu_or_driver"),
            (Stage::NoDevice, "device_not_handed_to_streamline"),
            (Stage::NoProxy, "swap_chain_not_proxied"),
        ] {
            // (Counters left from before a refusal are not believed.)
            let (log, _) = lines(&second(stage, 30.0, 30, 60, 0)).unwrap();
            assert!(log.starts_with(&format!("FGDEBUG real_fps=30.0 shown_fps=30.0 real_ms=33.3 mult=1.00 fg=off status=0x0 reason={why} ")), "{log}");
        }
    }

    #[test]
    fn ready_but_nothing_generated_is_idle() {
        let (log, _) = lines(&second(Stage::Ready, 25.0, 0, 0, 0)).unwrap();
        assert!(log.contains("mult=1.00 fg=idle status=0x0 reason=no_upscaling_in_these_frames "), "{log}");
        let (log, _) = lines(&second(Stage::Ready, 25.0, 25, 25, 2)).unwrap();
        assert!(log.contains("mult=1.00 fg=idle status=0x2 reason=status_reflex_not_detected "), "{log}");
        let (log, _) = lines(&second(Stage::Ready, 25.0, 25, 25, 0)).unwrap();
        assert!(log.contains("fg=idle status=0x0 reason=no_generated_frames_reported presents_on=25 frames_reported=25 "), "{log}");
        let failed = Second { state_failed: 25, state_code: 9, ..second(Stage::Ready, 25.0, 25, 0, 0) };
        assert!(lines(&failed).unwrap().0.contains("fg=idle status=0x0 reason=get_state_failed_code_9 presents_on=25 frames_reported=0 state_failed=25"));
    }

    #[test]
    fn a_second_partly_on_counts_both_kinds() {
        // 10 presents with it on showed 20 frames; 10 without showed 10.
        let s = second(Stage::Ready, 20.0, 10, 20, 0);
        assert_eq!(shown(&s), 30.0);
        assert!(lines(&s).unwrap().0.contains("shown_fps=30.0 real_ms=50.0 mult=1.50 fg=on"));
    }

    #[test]
    fn fsr_lines_say_what_is_assumed() {
        let (log, caption) = fsr_lines(20.0, 1.0, Some(20)).unwrap();
        assert_eq!(
            log,
            "FGDEBUG real_fps=20.0 shown_fps=40.0 real_ms=50.0 mult=2.00 fg=on status=0x0 reason=ok presents_on=20 frames_reported=assumed state_failed=0 kind=fsr3"
        );
        assert_eq!(caption, " | FSR FG on: real 20 fps (50.0 ms) -> shown ~40 fps (x2.00)");
        assert!(fsr_lines(20.0, 1.0, Some(0)).unwrap().0.contains("mult=1.00 fg=idle status=0x0 reason=no_upscaling_in_these_frames "));
        assert!(fsr_lines(20.0, 1.0, None).unwrap().0.contains("mult=1.00 fg=off status=0x0 reason=fsr_not_loaded_or_no_swap_chain "));
        assert_eq!(fsr_lines(0.0, 1.0, Some(3)), None);
    }

    #[test]
    fn no_frame_no_line() {
        assert_eq!(lines(&second(Stage::Ready, 0.0, 0, 0, 0)), None);
    }

    #[test]
    fn status_bits_named() {
        assert_eq!(status_names(1 | 8), "resolution_too_low+common_constants_invalid");
        assert_eq!(status_names(0x1000), "0x1000");
        assert_eq!(status_names(2 | 0x1000), "reflex_not_detected+0x1000");
    }

    #[test]
    fn the_key() {
        assert!(wanted(None, true) && !wanted(None, false));
        assert!(wanted(Some("1"), false) && !wanted(Some("0"), true));
    }
}
