// SPDX-License-Identifier: AGPL-3.0-or-later
//! Per-socket kernel limits shared by the native QUIC client and server.

use crate::{UdpBufferSize, UdpSocketBuffers};
use socket2::Socket;
use std::io;

pub(crate) const RECEIVE_BUFFER_BYTES: usize = 4 * 1024 * 1024;
#[cfg(target_os = "linux")]
const SEND_BUFFER_BYTES: usize = 2 * 1024 * 1024;

fn request_buffer(
    option: &str,
    requested_bytes: usize,
    ceiling: usize,
    read: impl Fn() -> io::Result<usize>,
    set: impl FnOnce(usize) -> io::Result<()>,
) -> io::Result<UdpBufferSize> {
    // Linux doubles explicit requests for accounting. Preserve an existing
    // grant at or above that target. A successful set can still be capped.
    let attainable = requested_bytes.min(ceiling);
    let target = attainable * if cfg!(target_os = "linux") { 2 } else { 1 };
    let mut reported_bytes = read()?;
    if reported_bytes < target {
        if let Err(error) = set(requested_bytes) {
            log::warn!("Unable to request QUIC UDP {option}: {error}");
        }
        reported_bytes = read()?;
    }
    Ok(UdpBufferSize {
        requested_bytes,
        reported_bytes,
    })
}

/// Apply the per-socket PLANK policy and report the OS grants before QUIC starts.
pub fn configure_socket_buffers(socket: &Socket) -> io::Result<UdpSocketBuffers> {
    let receive = request_buffer(
        "SO_RCVBUF",
        RECEIVE_BUFFER_BYTES,
        RECEIVE_BUFFER_BYTES,
        || socket.recv_buffer_size(),
        |size| socket.set_recv_buffer_size(size),
    )?;
    // Send headroom is Linux-only. If the platform cannot report this
    // optional setting, keep the connection usable without inventing a grant.
    #[cfg(target_os = "linux")]
    let send = request_buffer(
        "SO_SNDBUF",
        SEND_BUFFER_BYTES,
        // wmem_default can exceed the current ceiling for explicit requests.
        // Keep the current grant if the ceiling is hidden or too low to raise it.
        std::fs::read_to_string("/proc/sys/net/core/wmem_max")
            .ok()
            .and_then(|value| value.trim().parse().ok())
            .unwrap_or_else(|| {
                log::warn!("Cannot read wmem_max, preserving the UDP send buffer");
                0
            }),
        || socket.send_buffer_size(),
        |size| socket.set_send_buffer_size(size),
    )
    .inspect_err(|error| log::warn!("Unable to read QUIC UDP SO_SNDBUF: {error}"))
    .ok();
    #[cfg(not(target_os = "linux"))]
    let send = None;
    let result = UdpSocketBuffers { receive, send };
    log::info!("QUIC UDP socket buffers: {result:?}");
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    use socket2::{Domain, Protocol, Type};

    #[test]
    fn reports_the_granted_limit_even_when_the_os_caps_the_request() {
        let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP)).unwrap();
        let before = socket.recv_buffer_size().unwrap();
        let send_before = socket.send_buffer_size().unwrap();
        let result = configure_socket_buffers(&socket).unwrap();
        assert_eq!(result.receive.requested_bytes, 4 * 1024 * 1024);
        assert_eq!(
            result.receive.reported_bytes,
            socket.recv_buffer_size().unwrap()
        );
        assert!(result.receive.reported_bytes >= before);
        let send_after = socket.send_buffer_size().unwrap();
        #[cfg(target_os = "linux")]
        {
            let send = result.send.unwrap();
            assert_eq!(send.requested_bytes, 2 * 1024 * 1024);
            assert_eq!(send.reported_bytes, send_after);
            assert!(send_after >= send_before);
        }
        #[cfg(not(target_os = "linux"))]
        {
            assert!(result.send.is_none());
            assert_eq!(send_after, send_before);
        }
        eprintln!(
            "quic_udp_socket_buffers={result:?} receive_before={before} send_before={send_before}"
        );
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn linux_send_request_preserves_larger_grants_and_reports_caps_or_denial() {
        use std::cell::Cell;
        for (grant, ceiling) in [
            (4_194_304, 2_097_152),
            (8_388_608, 16_777_216),
            (1_048_576, 212_992),
            (1_048_576, 0),
        ] {
            let result = request_buffer(
                "SO_SNDBUF",
                SEND_BUFFER_BYTES,
                ceiling,
                || Ok(grant),
                |_| panic!("should preserve existing grant"),
            )
            .unwrap();
            assert_eq!(result.reported_bytes, grant);
        }
        for granted in [None, Some(425_984), Some(4 * 1024 * 1024)] {
            let current = Cell::new(212_992);
            let result = request_buffer(
                "SO_SNDBUF",
                SEND_BUFFER_BYTES,
                SEND_BUFFER_BYTES,
                || Ok(current.get()),
                |size| {
                    assert_eq!(size, 2_097_152);
                    let Some(value) = granted else {
                        return Err(io::ErrorKind::PermissionDenied.into());
                    };
                    current.set(value);
                    Ok(())
                },
            )
            .unwrap();
            assert_eq!(result.reported_bytes, granted.unwrap_or(212_992));
        }
    }
}
