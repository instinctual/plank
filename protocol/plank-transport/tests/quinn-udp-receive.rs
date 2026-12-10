// SPDX-License-Identifier: AGPL-3.0-or-later
#![cfg(unix)]

use quinn::udp::{RecvMeta, UdpSocketState};
use std::io::IoSliceMut;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, UdpSocket};
use std::time::Duration;

// Use Quinn's public UDP layer and PLANK's production lockfile. Queue two
// distinct senders before reading so a batch can contain different addresses.
#[test]
fn receive_slots_report_the_source_of_each_datagram() {
    for ip in [
        IpAddr::V4(Ipv4Addr::LOCALHOST),
        IpAddr::V6(Ipv6Addr::LOCALHOST),
    ] {
        let receiver = UdpSocket::bind((ip, 0)).unwrap();
        let state = UdpSocketState::new((&receiver).into()).unwrap();
        receiver.set_nonblocking(false).unwrap();
        receiver
            .set_read_timeout(Some(Duration::from_secs(2)))
            .unwrap();
        let destination = receiver.local_addr().unwrap();
        let senders = [0, 1].map(|_| UdpSocket::bind((ip, 0)).unwrap());
        for (index, sender) in senders.iter().enumerate() {
            sender.send_to(&[index as u8], destination).unwrap();
        }

        let mut seen = [false; 2];
        let mut remaining = senders.len();
        while remaining > 0 {
            let mut payloads = [[0; 8]; 2];
            let mut buffers = payloads.each_mut().map(|data| IoSliceMut::new(data));
            let mut meta = [RecvMeta::default(); 2];
            let received = state
                .recv(
                    (&receiver).into(),
                    &mut buffers[..remaining],
                    &mut meta[..remaining],
                )
                .unwrap();
            assert!((1..=remaining).contains(&received));
            for (data, packet) in payloads.iter().zip(&meta).take(received) {
                assert_eq!(packet.len, 1);
                let sender = usize::from(data[0]);
                assert!(!seen[sender], "duplicate datagram");
                assert_eq!(packet.addr, senders[sender].local_addr().unwrap());
                seen[sender] = true;
            }
            remaining -= received;
        }
        assert_eq!(seen, [true; 2]);
    }
}
