//! Turning raw reads into one trusted position, and samples into velocity
//! and heading. Pure logic; the reads themselves live in `win.rs`.

/// A world coordinate a player can be at (RAGE metres, Z up).
pub fn plausible(p: [f32; 3]) -> bool {
    p.iter().all(|v| v.is_finite())
        && p[0].abs() < 20_000.0
        && p[1].abs() < 20_000.0
        && p[2].abs() < 3_000.0
        && p[0].abs() + p[1].abs() > 1.0
}

/// Fastest speed a received state may claim (m/s; a car flat out is ~70).
pub const MAX_REMOTE_SPEED: f32 = 100.0;

/// A state from the network is used only if it describes a place and a
/// motion the game can take: NaN, infinities or huge values from a forged
/// or broken packet must never reach SetMatrix or the physics.
pub fn acceptable_remote(pos: [f32; 3], vel: [f32; 3], heading: f32) -> bool {
    plausible(pos)
        && vel.iter().all(|v| v.is_finite())
        && (vel[0] * vel[0] + vel[1] * vel[1] + vel[2] * vel[2]).sqrt() < MAX_REMOTE_SPEED
        && heading.is_finite()
        && heading.abs() <= 64.0
}

/// The position most chains agree on (within `tolerance` metres), if at
/// least `quorum` of them do. Copies of the player's position are updated
/// at slightly different moments in a frame, hence the tolerance.
pub fn consensus(reads: &[Option<[f32; 3]>], quorum: usize, tolerance: f32) -> Option<[f32; 3]> {
    let good: Vec<[f32; 3]> = reads.iter().flatten().copied().filter(|&p| plausible(p)).collect();
    let mut best: Option<(usize, [f32; 3])> = None;
    for &a in &good {
        let n = good
            .iter()
            .filter(|b| (a[0] - b[0]).hypot(a[1] - b[1]) <= tolerance && (a[2] - b[2]).abs() <= tolerance)
            .count();
        if best.is_none_or(|(m, _)| n > m) {
            best = Some((n, a));
        }
    }
    best.filter(|&(n, _)| n >= quorum).map(|(_, p)| p)
}

/// Velocity and heading from successive samples. Heading is RAGE's: 0 faces
/// +Y, counter-clockwise positive; kept when standing still.
#[derive(Debug, Default)]
pub struct Motion {
    last: Option<([f32; 3], f32)>,
    heading: f32,
}

impl Motion {
    /// `t` in seconds. Returns (velocity, heading).
    pub fn update(&mut self, p: [f32; 3], t: f32) -> ([f32; 3], f32) {
        let mut vel = [0.0; 3];
        if let Some((q, tq)) = self.last {
            let dt = t - tq;
            if dt > 1e-3 {
                vel = [(p[0] - q[0]) / dt, (p[1] - q[1]) / dt, (p[2] - q[2]) / dt];
                // A teleport (cutscene, respawn) is not a velocity.
                if vel[0].hypot(vel[1]) > 80.0 {
                    vel = [0.0; 3];
                }
            }
        }
        if vel[0].hypot(vel[1]) > 0.3 {
            self.heading = (-vel[0]).atan2(vel[1]);
        }
        self.last = Some((p, t));
        (vel, self.heading)
    }
}

/// A walk in a circle, for `mode = circle` (no game memory read).
pub fn circle(t: f32) -> [f32; 3] {
    let (r, w) = (5.0f32, 0.3f32);
    [-2755.0 + r * (w * t).cos(), -2915.0 + r * (w * t).sin(), 12.0]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn consensus_needs_a_quorum_and_ignores_junk() {
        let p = [-2755.5, -2915.6, 12.9];
        let near = [-2755.6, -2915.6, 12.9];
        let other = [100.0, 200.0, 10.0];
        assert_eq!(consensus(&[Some(p), Some(near), Some(other), None], 2, 0.5), Some(p));
        assert_eq!(consensus(&[Some(p), Some(other), None], 2, 0.5), None);
        assert_eq!(consensus(&[Some([0.0, 0.0, 0.0]), Some([f32::NAN, 1.0, 1.0])], 1, 0.5), None);
        assert_eq!(consensus(&[Some(other)], 1, 0.5), Some(other));
    }

    #[test]
    fn remote_states_are_checked() {
        let p = [-2338.8, -5542.7, 2.9];
        assert!(acceptable_remote(p, [3.0, -1.0, 0.0], 1.0));
        assert!(!acceptable_remote([f32::NAN, 1.0, 1.0], [0.0; 3], 0.0));
        assert!(!acceptable_remote([1e30, 1.0, 1.0], [0.0; 3], 0.0));
        assert!(!acceptable_remote(p, [f32::INFINITY, 0.0, 0.0], 0.0));
        assert!(!acceptable_remote(p, [99.0, 99.0, 0.0], 0.0)); // 140 m/s
        assert!(!acceptable_remote(p, [0.0; 3], f32::NAN));
        assert!(!acceptable_remote(p, [0.0; 3], 1e9));
    }

    #[test]
    fn motion_from_samples() {
        let mut m = Motion::default();
        assert_eq!(m.update([0.0, 0.0, 0.0], 0.0), ([0.0; 3], 0.0));
        // 1 m/s towards +X: heading -pi/2.
        let (v, h) = m.update([1.0, 0.0, 0.0], 1.0);
        assert!((v[0] - 1.0).abs() < 1e-6 && (h + std::f32::consts::FRAC_PI_2).abs() < 1e-5);
        // Standing still keeps the heading.
        let (v, h2) = m.update([1.0, 0.0, 0.0], 2.0);
        assert_eq!(v, [0.0; 3]);
        assert_eq!(h2, h);
        // A teleport gives no velocity.
        let (v, _) = m.update([500.0, 0.0, 0.0], 2.1);
        assert_eq!(v, [0.0; 3]);
    }
}

/// The game's packed position: f32 local x,y,z plus a 32 m cell (i16 x, i16 y),
/// world = local + 32 * cell (Z has no cell). Returns the 16 bytes as stored.
pub fn pack(p: [f32; 3]) -> [u8; 16] {
    let cx = (p[0] / 32.0).round().clamp(i16::MIN as f32, i16::MAX as f32) as i16;
    let cy = (p[1] / 32.0).round().clamp(i16::MIN as f32, i16::MAX as f32) as i16;
    let local = [p[0] - 32.0 * f32::from(cx), p[1] - 32.0 * f32::from(cy), p[2]];
    let mut b = [0u8; 16];
    for (i, v) in local.iter().enumerate() {
        b[4 * i..4 * i + 4].copy_from_slice(&v.to_le_bytes());
    }
    b[12..14].copy_from_slice(&cx.to_le_bytes());
    b[14..16].copy_from_slice(&cy.to_le_bytes());
    b
}

/// Inverse of [`pack`].
pub fn unpack(b: &[u8]) -> [f32; 3] {
    let f = |j: usize| f32::from_le_bytes(b[4 * j..4 * j + 4].try_into().unwrap());
    let cx = f32::from(i16::from_le_bytes([b[12], b[13]]));
    let cy = f32::from(i16::from_le_bytes([b[14], b[15]]));
    [f(0) + 32.0 * cx, f(1) + 32.0 * cy, f(2)]
}

/// Smooths the remote player's samples (about 10 Hz) into a position per
/// game frame: extrapolates the last sample with its velocity (at most
/// 0.3 s ahead) and eases the shown position towards it (time constant
/// 0.1 s); jumps straight there when it is more than 5 m away.
#[derive(Debug, Default)]
pub struct Smoother {
    shown: Option<[f32; 3]>,
}

impl Smoother {
    pub const fn new() -> Self {
        Smoother { shown: None }
    }

    /// `age` = seconds since the sample arrived, `dt` = seconds since the last call.
    pub fn step(&mut self, pos: [f32; 3], vel: [f32; 3], age: f32, dt: f32) -> [f32; 3] {
        let ahead = age.clamp(0.0, 0.3);
        let target = [pos[0] + vel[0] * ahead, pos[1] + vel[1] * ahead, pos[2] + vel[2] * ahead];
        let next = match self.shown {
            Some(s) if dist(s, target) <= 5.0 => {
                let k = 1.0 - (-dt.clamp(0.0, 0.5) / 0.1).exp();
                [s[0] + (target[0] - s[0]) * k, s[1] + (target[1] - s[1]) * k, s[2] + (target[2] - s[2]) * k]
            }
            _ => target,
        };
        self.shown = Some(next);
        next
    }
}

fn dist(a: [f32; 3], b: [f32; 3]) -> f32 {
    ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2) + (a[2] - b[2]).powi(2)).sqrt()
}

/// Rotation rows (right, forward, up; w = 0) for a RAGE heading (0 faces +Y,
/// counter-clockwise positive), as the game's 4x4 matrices store them.
pub fn yaw_rows(heading: f32) -> [[f32; 4]; 3] {
    let (s, c) = heading.sin_cos();
    [[c, s, 0.0, 0.0], [-s, c, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]]
}

#[cfg(test)]
mod smooth_tests {
    use super::*;

    #[test]
    fn eases_extrapolates_and_snaps() {
        let mut s = Smoother::default();
        assert_eq!(s.step([0.0, 0.0, 0.0], [0.0; 3], 0.0, 0.0), [0.0, 0.0, 0.0]); // first: snap
        let p = s.step([1.0, 0.0, 0.0], [0.0; 3], 0.0, 0.05); // eases, not jumps
        assert!(p[0] > 0.0 && p[0] < 1.0);
        let far = s.step([100.0, 0.0, 0.0], [0.0; 3], 0.0, 0.05); // > 5 m: snap
        assert_eq!(far, [100.0, 0.0, 0.0]);
        let mut e = Smoother::default();
        let ex = e.step([0.0, 0.0, 0.0], [2.0, 0.0, 0.0], 1.0, 0.0); // 0.3 s ahead at most
        assert!((ex[0] - 0.6).abs() < 1e-5);
    }

    #[test]
    fn yaw_forward_matches_heading() {
        // Heading 0 faces +Y; heading -pi/2 faces +X (see Motion).
        let r = yaw_rows(0.0);
        assert!((r[1][1] - 1.0).abs() < 1e-6);
        let r = yaw_rows(-std::f32::consts::FRAC_PI_2);
        assert!((r[1][0] - 1.0).abs() < 1e-6 && r[1][1].abs() < 1e-6);
    }
}

#[cfg(test)]
mod pack_tests {
    use super::*;

    #[test]
    fn pack_round_trip_and_game_sample() {
        // Sample read from the game: local (-2.861,-6.695,2.934), cell (-73,-173).
        let w = [-2338.862f32, -5542.695, 2.934];
        let b = pack(w);
        assert_eq!(i16::from_le_bytes([b[12], b[13]]), -73);
        assert_eq!(i16::from_le_bytes([b[14], b[15]]), -173);
        let back = unpack(&b);
        for i in 0..3 {
            assert!((back[i] - w[i]).abs() < 0.01);
        }
    }
}
