//! `g6mp-client.cfg` (path in `VICTORY_MP`): `key = value` lines, `#` comments.
//!
//! ```text
//! relay  = exemplo.invalid:0     # required: host:port of the group's relay
//! secret = the group's secret    # required
//! name   = jogador1
//! hz     = 20
//! mode   = game                  # game | circle (synthetic walk, to test without the game)
//! ghost  = on                    # show the other player as an NPC moved by the game's SetMatrix
//! chains = 9e2d030:c90:200, 9e2d070:a0:200   # image RVA : offsets…, hex (each but the last is dereferenced)
//! ```

/// Paths to the player's CHARACTER position (character = object of class
/// 0x65a9450, position at +0x180; several paths survive a restart of the game):
/// `[image+rva]`, then `[p+off]` for each middle offset, position at `p+last`.
/// (Chains through 0x9c3b740 or 0x75e77b8 reach the camera, not the character.)
pub const DEFAULT_CHAINS: &[&[u64]] = &[
    &[0x9e5b750, 0x180],
    &[0x9e5b750, 0xc8, 0x180],
    &[0x71b6488, 0x200, 0x180],
    &[0x758fc38, 0x1a0, 0x180],
    &[0x759a450, 0xc0, 0x180],
    &[0x9e2ff60, 0x200, 0x180],
    &[0x99f7838, 0x0, 0x670],
];

/// Camera position chains (kept for reference/testing): `chains = 9c3b740:30, 75e77b8:790`.
pub const CAMERA_CHAINS: &[&[u64]] = &[&[0x9c3b740, 0x30], &[0x75e77b8, 0x790]];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Game,
    Circle,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Config {
    pub relay: String,
    pub secret: String,
    pub name: String,
    pub hz: u32,
    pub mode: Mode,
    pub chains: Vec<Vec<u64>>,
    /// Show the first other player as a "ghost": an NPC moved with the game's SetMatrix.
    pub ghost: bool,
    /// Turn the ghost NPC to the other player's heading (rotation rows of its matrix).
    pub ghost_turn: bool,
}

/// For logs: a name or address from the cfg or the network without control
/// characters (no forged lines or terminal escapes), at most 64 characters.
pub fn printable(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).take(64).collect()
}

fn hex(s: &str) -> Option<u64> {
    u64::from_str_radix(s.trim().trim_start_matches("0x"), 16).ok()
}

pub fn parse(text: &str) -> Result<Config, String> {
    let mut c = Config {
        relay: String::new(),
        secret: String::new(),
        name: "jogador".into(),
        hz: 20,
        mode: Mode::Game,
        chains: DEFAULT_CHAINS.iter().map(|c| c.to_vec()).collect(),
        ghost: false,
        ghost_turn: true,
    };
    for (n, raw) in text.lines().enumerate() {
        let line = raw.split('#').next().unwrap_or("").trim();
        if line.is_empty() {
            continue;
        }
        let (k, v) = line.split_once('=').ok_or_else(|| format!("line {}: expected key = value", n + 1))?;
        let v = v.trim();
        match k.trim() {
            "relay" => c.relay = v.into(),
            "secret" => c.secret = v.into(),
            "name" => c.name = v.into(),
            "hz" => c.hz = v.parse().ok().filter(|h| (1..=60).contains(h)).ok_or("hz must be 1..60")?,
            "mode" => {
                c.mode = match v {
                    "game" => Mode::Game,
                    "circle" => Mode::Circle,
                    _ => return Err("mode must be game or circle".into()),
                }
            }
            "ghost" => {
                c.ghost = match v {
                    "on" | "1" | "true" => true,
                    "off" | "0" | "false" => false,
                    _ => return Err("ghost must be on or off".into()),
                }
            }
            "ghost_turn" => c.ghost_turn = matches!(v, "on" | "1" | "true"),
            "chains" => {
                c.chains = v
                    .split(',')
                    .map(|p| p.split(':').map(hex).collect::<Option<Vec<u64>>>().filter(|c| c.len() >= 2))
                    .collect::<Option<_>>()
                    .ok_or("chains: rva:offset[:offset…], hex, comma-separated")?;
            }
            other => return Err(format!("line {}: unknown key {other}", n + 1)),
        }
    }
    if c.relay.is_empty() || c.secret.is_empty() {
        return Err("relay and secret are required".into());
    }
    Ok(c)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_and_defaults() {
        let c = parse("relay = exemplo.invalid:0\nsecret = s # comment\n").unwrap();
        assert_eq!(c.relay, "exemplo.invalid:0");
        assert_eq!(c.secret, "s");
        assert_eq!(c.hz, 20);
        assert_eq!(c.mode, Mode::Game);
        assert_eq!(c.chains.len(), DEFAULT_CHAINS.len());
        assert!(!c.ghost);
        assert!(parse("relay=a:1\nsecret=x\nghost=on").unwrap().ghost);

        let c = parse("relay=a:1\nsecret=x\nmode=circle\nhz=5\nchains=10:20, 0x30:4:8\nname=jogador1").unwrap();
        assert_eq!((c.mode, c.hz, c.name.as_str()), (Mode::Circle, 5, "jogador1"));
        assert_eq!(c.chains, vec![vec![0x10, 0x20], vec![0x30, 4, 8]]);
    }

    #[test]
    fn printable_strips_control_characters() {
        assert_eq!(printable("jogador1"), "jogador1");
        assert_eq!(printable("a
falso[2Jb"), "afalso[2Jb");
        assert_eq!(printable(&"x".repeat(100)).len(), 64);
    }

    #[test]
    fn rejects_bad_input() {
        assert!(parse("secret=x").is_err());
        assert!(parse("relay=a:1\nsecret=x\nhz=0").is_err());
        assert!(parse("relay=a:1\nsecret=x\nfoo=1").is_err());
        assert!(parse("relay=a:1\nsecret=x\nchains=zz").is_err());
        assert!(parse("relay=a:1\nsecret=x\nchains=10").is_err());
    }
}
