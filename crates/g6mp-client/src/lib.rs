//! Multiplayer client for victory (GPL-3.0-or-later, like the rest of victory).
//!
//! What it does, and only when victory is started with `VICTORY_MP=<cfg>`
//! (the launcher's Multiplayer mode; without it nothing here runs and no
//! socket is opened):
//! - reads the player character's position from the game's memory;
//! - sends the chosen name and that position/velocity, by UDP, to the relay
//!   named in the cfg (no address is built in), and receives the others';
//! - draws the other player by moving an NPC near you with the game's own
//!   SetMatrix, once per frame.
//!
//! The game image addresses it uses (position chains, SetMatrix, the frame
//! task) are those of the GTA VI Xbox build; each code patch is checked
//! byte for byte first and skipped if it does not match.
//!
//! Entry point: [`start`], called by victory (its `mp` feature) right after
//! the game image is mapped. It starts one thread of its own; that thread
//! reads the player's position through pointer chains into the game image
//! (`config::DEFAULT_CHAINS`) and exchanges states with the relay. With
//! `ghost = on` the first other player is shown as an NPC moved by the
//! game's own SetMatrix inside the game's frame (see `ghost.rs`).
//!
//! The game itself stays offline (victory's network filter covers the
//! game's imports); only this client talks, and only to the relay in the cfg.

pub mod config;
pub mod position;

#[cfg(windows)]
mod ghost;
#[cfg(windows)]
mod win;

#[cfg(windows)]
pub use win::start;
