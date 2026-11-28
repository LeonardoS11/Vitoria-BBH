use super::{
    A, B, DOWN, LEFT, LEFT_SHOULDER, LEFT_STICK, MENU, PadState, RIGHT, RIGHT_SHOULDER,
    RIGHT_STICK, UP, VIEW, X, Y,
};
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};
use windows_sys::Win32::{
    Foundation::{HWND, POINT, RECT},
    UI::{Input::KeyboardAndMouse::GetAsyncKeyState, WindowsAndMessaging as wm},
};

const BUTTONS: &[(&str, u32)] = &[
    ("A", A),
    ("B", B),
    ("X", X),
    ("Y", Y),
    ("LB", LEFT_SHOULDER),
    ("RB", RIGHT_SHOULDER),
    ("LS", LEFT_STICK),
    ("RS", RIGHT_STICK),
    ("Menu", MENU),
    ("View", VIEW),
    ("DpadUp", UP),
    ("DpadDown", DOWN),
    ("DpadLeft", LEFT),
    ("DpadRight", RIGHT),
];
const AXES: [&str; 6] = ["LT", "RT", "MoveLeft", "MoveRight", "MoveDown", "MoveUp"];

/// Keys and what each does, for one situation (on foot, in a vehicle).
#[derive(Clone, Default, Debug, PartialEq)]
struct Layout {
    buttons: Vec<(u8, u32)>,
    axes: [Vec<u8>; 6],
}

impl Layout {
    /// Binds `keys` to the output named `out`; `false` when no output has that name.
    fn bind(&mut self, out: &str, keys: &[u8]) -> bool {
        if let Some((_, bit)) = BUTTONS.iter().find(|(name, _)| name.eq_ignore_ascii_case(out)) {
            self.buttons.extend(keys.iter().map(|k| (*k, *bit)));
        } else if let Some(index) = AXES.iter().position(|s| s.eq_ignore_ascii_case(out)) {
            self.axes[index].extend(keys);
        } else {
            return false;
        }
        true
    }

    /// Takes `key` out of every role.
    fn free(&mut self, key: u8) {
        self.buttons.retain(|(k, _)| *k != key);
        for axis in &mut self.axes {
            axis.retain(|k| *k != key);
        }
    }

    fn pad(&self, held: impl Fn(u8) -> bool + Copy, stick: [f32; 2]) -> PadState {
        let axes = self.axes.each_ref().map(|keys| u8::from(keys.iter().copied().any(held)) as f32);
        PadState {
            buttons: self.buttons.iter().filter(|(vk, _)| held(*vk)).fold(0, |v, (_, bit)| v | bit),
            left_trigger: axes[0],
            right_trigger: axes[1],
            left_x: axes[3] - axes[2],
            left_y: axes[5] - axes[4],
            right_x: stick[0],
            right_y: stick[1],
        }
    }
}

/// The file's bindings. The vehicle layout is the on-foot one with the
/// `Vehicle.*` lines over it: a key named in one of them loses what it does
/// on foot (the idea of ExoCalibra's on-foot and vehicle layouts, d0f3daa).
/// A file without those lines has no vehicle layout and nothing switches.
struct Bindings {
    foot: Layout,
    vehicle: Option<Layout>,
    /// Keys that switch the layout and still do what their layout says
    /// (the key that enters and leaves a vehicle).
    toggle: Vec<u8>,
    /// Keys that only switch the layout, to put it right when out of step.
    switch: Vec<u8>,
    sensitivity: f32,
}

fn key(name: &str) -> Option<u8> {
    let name = name.trim().to_ascii_uppercase();
    if name.len() == 1 && name.as_bytes()[0].is_ascii_alphanumeric() {
        return Some(name.as_bytes()[0]);
    }
    if let Some(hex) = name.strip_prefix("0X") {
        return u8::from_str_radix(hex, 16)
            .ok()
            .filter(|v| *v > 0 && *v < 255);
    }
    Some(match name.as_str() {
        "MOUSE1" => 1,
        "MOUSE2" => 2,
        "MOUSE3" => 4,
        "MOUSE4" => 5,
        "MOUSE5" => 6,
        "BACKSPACE" => 8,
        "TAB" => 9,
        "ENTER" => 13,
        "SHIFT" => 16,
        "CTRL" => 17,
        "ALT" => 18,
        "CAPSLOCK" => 20,
        "ESC" => 27,
        "SPACE" => 32,
        "LEFT" => 37,
        "UP" => 38,
        "RIGHT" => 39,
        "DOWN" => 40,
        _ => return None,
    })
}

fn parse(file: &str) -> Result<Bindings, String> {
    let mut foot = Layout::default();
    let mut over = Layout::default();
    let mut freed = Vec::new();
    let (mut toggle, mut switch) = (Vec::new(), Vec::new());
    let mut sensitivity = 0.045;
    for (i, line) in file.lines().enumerate() {
        let line = line.split('#').next().unwrap_or("").trim();
        if line.is_empty() {
            continue;
        }
        let err = || format!("Invalid binding on line {}: {}", i + 1, line);
        let (out, input) = line.split_once('=').ok_or_else(err)?;
        let out = out.trim();
        if out.eq_ignore_ascii_case("Sensitivity") {
            sensitivity = input
                .trim()
                .parse::<f32>()
                .ok()
                .filter(|s| s.is_finite() && *s > 0.0)
                .ok_or_else(err)?;
            continue;
        }
        let keys = input
            .split(',')
            .map(|k| key(k).ok_or_else(err))
            .collect::<Result<Vec<_>, _>>()?;
        if out.eq_ignore_ascii_case("VehicleToggle") {
            toggle.extend(keys);
        } else if out.eq_ignore_ascii_case("VehicleSwitch") {
            switch.extend(keys);
        } else if let Some(out) = strip_prefix_ignore_case(out, "Vehicle.") {
            freed.extend(&keys);
            if !out.eq_ignore_ascii_case("Free") && !over.bind(out, &keys) {
                return Err(err());
            }
        } else if !foot.bind(out, &keys) {
            return Err(err());
        }
    }
    let vehicle = (!freed.is_empty()).then(|| {
        let mut vehicle = foot.clone();
        for key in freed {
            vehicle.free(key);
        }
        vehicle.buttons.extend(over.buttons);
        for (to, from) in vehicle.axes.iter_mut().zip(over.axes) {
            to.extend(from);
        }
        vehicle
    });
    Ok(Bindings { foot, vehicle, toggle, switch, sensitivity })
}

fn strip_prefix_ignore_case<'a>(text: &'a str, prefix: &str) -> Option<&'a str> {
    let head = text.get(..prefix.len())?;
    head.eq_ignore_ascii_case(prefix).then(|| &text[prefix.len()..])
}

/// Whether the vehicle layout is on, and whether a switching key was down at
/// the last sample (one switch per press). Not in [`Mouse`], which starts
/// over whenever the window loses the focus.
static VEHICLE: AtomicBool = AtomicBool::new(false);
static SWITCH_HELD: AtomicBool = AtomicBool::new(false);

/// The layout after a sample: it changes when a switching key goes down.
fn switched(vehicle: bool, was_held: bool, held: bool) -> bool {
    vehicle != (held && !was_held)
}

impl Bindings {
    /// The layout for this sample, switching it first if a switching key went down.
    fn layout(&self, held: impl Fn(u8) -> bool + Copy) -> &Layout {
        let Some(vehicle) = &self.vehicle else { return &self.foot };
        let down = self.toggle.iter().chain(&self.switch).copied().any(held);
        let before = VEHICLE.load(Relaxed);
        let now = switched(before, SWITCH_HELD.swap(down, Relaxed), down);
        if now != before {
            VEHICLE.store(now, Relaxed);
            victory_gpu::caption_note(if now { " [veiculo: W/S aceleram]" } else { "" });
            tracing::info!(vehicle = now, "mouse and keyboard: layout switched");
        }
        if now { vehicle } else { &self.foot }
    }
}

fn config() -> Option<&'static Bindings> {
    static CONFIG: OnceLock<Option<Bindings>> = OnceLock::new();
    CONFIG
        .get_or_init(|| {
            let file = std::env::var_os("VICTORY_MNK_BINDINGS")?;
            // A scripted run (VICTORY_KEYS) drives the stand-in pad; mouse and keyboard would take it over.
            if std::env::var_os("VICTORY_KEYS").is_some_and(|k| !k.is_empty()) {
                tracing::warn!("mouse and keyboard off: VICTORY_KEYS is set (a scripted run)");
                return None;
            }
            match std::fs::read_to_string(file)
                .map_err(|e| e.to_string())
                .and_then(|s| parse(&s))
            {
                Ok(b) => {
                    if b.vehicle.is_some() && b.toggle.is_empty() && b.switch.is_empty() {
                        tracing::warn!("mouse and keyboard: Vehicle.* lines but no VehicleToggle or VehicleSwitch key; the vehicle layout cannot be reached");
                    }
                    Some(b)
                }
                Err(e) => {
                    tracing::warn!("mouse and keyboard off: {e}");
                    None
                }
            }
        })
        .as_ref()
}

pub(crate) fn enabled() -> bool {
    config().is_some()
}

#[derive(Default)]
struct Mouse {
    window: usize,
    velocity: [f32; 2],
    stick: [f32; 2],
    last: Option<Instant>,
    last_motion: Option<Instant>,
    centered: bool,
}
fn mouse() -> std::sync::MutexGuard<'static, Mouse> {
    static STATE: OnceLock<Mutex<Mouse>> = OnceLock::new();
    STATE.get_or_init(Default::default).lock().unwrap_or_else(|e| e.into_inner())
}

// Sample cursor displacement on the input polling thread, independently of frame delivery.
fn recenter(hwnd: HWND) -> Option<[i32; 2]> {
    let mut rect = RECT::default();
    let mut cursor = POINT::default();
    unsafe {
        if wm::GetClientRect(hwnd, &mut rect) == 0 || rect.right <= 0 || rect.bottom <= 0 {
            return None;
        }
        let mut center = POINT {
            x: rect.right / 2,
            y: rect.bottom / 2,
        };
        if windows_sys::Win32::Graphics::Gdi::ClientToScreen(hwnd, &mut center) == 0
            || wm::GetCursorPos(&mut cursor) == 0
            || wm::GetForegroundWindow() != hwnd
        {
            return None;
        }
        let delta = [cursor.x - center.x, cursor.y - center.y];
        if delta != [0, 0] && wm::SetCursorPos(center.x, center.y) == 0 {
            return None;
        }
        Some(delta)
    }
}

impl Mouse {
    fn update_look(&mut self, delta: [i32; 2], now: Instant, elapsed: Duration, sensitivity: f32) {
        if delta != [0, 0] {
            self.last_motion = Some(now);
        }
        if self
            .last_motion
            .is_none_or(|t| now.duration_since(t) >= Duration::from_millis(40))
        {
            self.velocity = [0.0; 2];
            self.stick = [0.0; 2];
            return;
        }
        let seconds = elapsed.as_secs_f32();
        let weight = 1.0 - (-seconds / 0.020).exp();
        // Filter velocity before limiting it. Clamping bursts first loses motion at low FPS.
        for (v, d) in self
            .velocity
            .iter_mut()
            .zip([delta[0] as f32, -(delta[1] as f32)])
        {
            let target = d * sensitivity * 0.008 / seconds;
            *v += weight * (target - *v);
        }
        let length = self.velocity[0].hypot(self.velocity[1]);
        if length <= 0.001 {
            self.stick = [0.0; 2];
        } else {
            // Map small movements beyond the controller dead zone, retaining direction.
            let gain = (0.24 + 0.76 * length.min(1.0)) / length;
            self.stick = self.velocity.map(|v| v * gain);
        }
    }
}
pub(super) fn sample() -> Option<PadState> {
    let b = config()?;
    let mut m = mouse();
    let hwnd = unsafe { wm::GetForegroundWindow() };
    let mut pid = 0;
    unsafe { wm::GetWindowThreadProcessId(hwnd, &mut pid) };
    if hwnd.is_null() || pid != std::process::id() {
        *m = Mouse::default();
        SWITCH_HELD.store(false, Relaxed);
        return Some(PadState::default());
    }
    if m.window != hwnd as usize {
        *m = Mouse {
            window: hwnd as usize,
            ..Default::default()
        };
    }
    let now = Instant::now();
    let elapsed = m
        .last
        .map_or(Duration::from_millis(8), |last| now.duration_since(last));
    if elapsed >= Duration::from_millis(8) {
        let displacement = recenter(hwnd);
        let delta = if m.centered {
            displacement.unwrap_or_default()
        } else {
            [0, 0]
        };
        m.centered = displacement.is_some();
        m.update_look(delta, now, elapsed, b.sensitivity);
        m.last = Some(now);
    }
    let held = |vk: u8| (unsafe { GetAsyncKeyState(vk.into()) }) < 0;
    Some(b.layout(held).pad(held, m.stick))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn continuous_motion_and_release() {
        let mut m = Mouse::default();
        let start = Instant::now();
        let dt = Duration::from_millis(8);
        m.update_look([1, 0], start, dt, 0.135);
        assert!(m.stick[0] > 0.24);
        for i in 1..12 {
            m.update_look([20, -20], start + dt * i, dt, 0.135);
        }
        assert!((m.stick[0] - m.stick[1]).abs() < 0.001);
        assert!((m.stick[0].hypot(m.stick[1]) - 1.0).abs() < 0.001);
        m.update_look([0, 0], start + dt * 12, dt, 0.135);
        assert!(m.stick[0] > 0.0);
        m.update_look([0, 0], start + dt * 17, dt, 0.135);
        assert_eq!(m.stick, [0.0; 2]);
    }

    #[test]
    fn shipped_profile_maps_triggers_and_vehicle() {
        let b = parse(include_str!("../../../../bindings.ini")).unwrap();
        assert_eq!(b.foot.axes[1], [1]);
        assert_eq!(b.foot.axes[0], [2]);
        assert!(b.foot.buttons.contains(&(b'F', Y)));
        assert!(parse("RT=NotAKey").is_err());
        // Space jumps (A), Shift runs (LS), Ctrl is on X (the user's test of k2).
        assert!(b.foot.buttons.contains(&(32, A)) && b.foot.buttons.contains(&(16, LEFT_STICK)) && b.foot.buttons.contains(&(17, X)));
        // In a vehicle W and S are the triggers and no longer the stick; A and D still steer.
        let v = b.vehicle.as_ref().unwrap();
        let w = v.pad(|k| k == b'W', [0.0; 2]);
        assert_eq!((w.right_trigger, w.left_trigger, w.left_y), (1.0, 0.0, 0.0));
        let s = v.pad(|k| k == b'S', [0.0; 2]);
        assert_eq!((s.right_trigger, s.left_trigger, s.left_y), (0.0, 1.0, 0.0));
        assert_eq!(v.pad(|k| k == b'D', [0.0; 2]).left_x, 1.0);
        // The left mouse button no longer accelerates there: it is RB, which shoots from a vehicle.
        assert_eq!(v.pad(|k| k == 1, [0.0; 2]).buttons, RIGHT_SHOULDER);
        assert_eq!(v.pad(|k| k == 1, [0.0; 2]).right_trigger, 0.0);
        // On foot nothing changed: W walks, the left button is RT.
        let w = b.foot.pad(|k| k == b'W', [0.0; 2]);
        assert_eq!((w.left_y, w.right_trigger), (1.0, 0.0));
        assert_eq!(b.foot.pad(|k| k == 1, [0.0; 2]).right_trigger, 1.0);
        assert_eq!(b.toggle, [b'F']);
        assert!(b.switch.contains(&b'G'));
    }

    #[test]
    fn a_file_without_vehicle_lines_is_as_before() {
        let b = parse("MoveUp = W\nRT = Mouse1\nA = Shift, Enter\nSensitivity = 0.2").unwrap();
        assert!(b.vehicle.is_none() && b.toggle.is_empty() && b.switch.is_empty());
        assert_eq!(b.sensitivity, 0.2);
        assert_eq!(b.foot.buttons, [(16, A), (13, A)]);
        // Nothing switches without a vehicle layout, whatever is held.
        assert!(std::ptr::eq(b.layout(|_| true), &b.foot));
    }

    #[test]
    fn vehicle_lines_take_the_key_from_its_role_on_foot() {
        let b = parse("MoveUp = W\nX = Space\nRT = Mouse1\nVehicle.RT = W\nVehicle.RB = Space\nvehicle.free = Mouse1\nVehicleSwitch = CapsLock").unwrap();
        let v = b.vehicle.unwrap();
        assert_eq!(v.axes[5], [] as [u8; 0]);
        assert_eq!(v.axes[1], [b'W']);
        assert_eq!(v.buttons, [(32, RIGHT_SHOULDER)]);
        assert_eq!(b.switch, [20]);
        assert!(parse("Vehicle.Banana = W").is_err());
        assert!(parse("Vehicle.RT = NotAKey").is_err());
    }

    #[test]
    fn the_layout_switches_once_per_press() {
        let mut vehicle = false;
        let mut was = false;
        for (held, expect) in [(false, false), (true, true), (true, true), (false, true), (true, false), (false, false)] {
            vehicle = switched(vehicle, was, held);
            was = held;
            assert_eq!(vehicle, expect);
        }
    }
}
