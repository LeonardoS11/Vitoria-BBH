//! A datagram larger than the buffer must not stop the relay (WSAEMSGSIZE on Windows).

use std::net::UdpSocket;
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use g6mp_proto::{MAX_DATAGRAM, Message, Packet, secret_from};

#[test]
fn relay_survives_an_oversized_datagram() {
    let port = UdpSocket::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port();
    let mut relay = Command::new(env!("CARGO_BIN_EXE_g6mp-relay"))
        .args(["--bind", &format!("127.0.0.1:{port}")])
        .env("G6MP_SECRET", "teste")
        .env_remove("G6MP_SECRET_OLD")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let client = UdpSocket::bind("127.0.0.1:0").unwrap();
    client.connect(("127.0.0.1", port)).unwrap();
    client.set_read_timeout(Some(Duration::from_millis(200))).unwrap();
    let hello = Packet::new(0, Message::Hello { secret: secret_from("teste"), name: "jogador1".into() }).encode();
    let mut buf = [0u8; MAX_DATAGRAM];
    let deadline = Instant::now() + Duration::from_secs(10);
    let mut welcomed = false;
    while Instant::now() < deadline && !welcomed {
        let _ = client.send(&[0x47u8; MAX_DATAGRAM + 100]); // the killer
        let _ = client.send(&hello);
        if let Ok(n) = client.recv(&mut buf) {
            welcomed = matches!(Packet::decode(&buf[..n]).map(|p| p.message), Ok(Message::Welcome { .. }));
        }
    }
    let alive = relay.try_wait().unwrap().is_none();
    let _ = relay.kill();
    assert!(alive, "relay exited");
    assert!(welcomed, "no welcome after oversized datagrams");
}
