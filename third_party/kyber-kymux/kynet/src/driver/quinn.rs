// Project Kyber: quinn.rs
// Copyright © 2022-2026 Kyber SAS
// SPDX-License-Identifier: LicenseRef-Kyber-Commercial OR AGPL-3.0-or-later
//
// This file is both under dual license: AGPLv3 and a Commercial one.
//
// ----
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.

use crate::error::*;
use crate::{
    Connection, ConnectionDriver, ConnectionStats, RecvStream, RecvStreamDriver, SendStream,
    SendStreamDriver,
};

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use std::time::Duration;

use async_trait::async_trait;
use bytes::Bytes;
use rustls_platform_verifier::ConfigVerifierExt;
use socket2::{Domain, Protocol, Socket, Type};
use tokio::io::{AsyncRead, AsyncWrite, ReadBuf};

/// PLANK's native KyProto wire generation. RaptorQ 2 uses RFC 6330 repair
/// symbol IDs, incompatible with the 1.x IDs used under the old `kymux` ALPN.
/// Offer only this generation: mismatched peers must fail TLS before auth or
/// media, not silently corrupt frames when the first repair is needed.
pub const KYMUX_ALPN: &[u8] = b"plank-native/2";

/// Bounded burst capacity shared by native QUIC senders. A 1.6 MB keyframe
/// plus its RaptorQ repairs exceeds Quinn's 1 MiB default before the network
/// worker necessarily drains it. This does not defer transmission or change
/// the congestion window, and the buffer is allocated as needed.
pub const DATAGRAM_SEND_BUFFER_BYTES: usize = 4 * 1024 * 1024;

pub(super) fn handshake_error(error: quinn::ConnectionError) -> ConnectionError {
    // TLS no_application_protocol (120), carried in QUIC's crypto error space
    // (0x100). Quinn distinguishes a locally detected error from a peer close.
    let incompatible = match &error {
        quinn::ConnectionError::TransportError(error) => u64::from(error.code) == 0x178,
        quinn::ConnectionError::ConnectionClosed(close) => u64::from(close.error_code) == 0x178,
        _ => false,
    };
    if incompatible {
        ConnectionError(
            "Incompatible PLANK transport protocol; update both Host and Client to matching builds"
                .into(),
        )
    } else {
        error.into()
    }
}

/// Quinn congestion-controller factory accepted by the generic Kynet driver.
pub type CongestionControllerFactory =
    Arc<dyn quinn::congestion::ControllerFactory + Send + Sync + 'static>;

#[cfg(test)]
mod tests {

    #[test]
    fn native_wire_generation_is_explicit() {
        assert_eq!(super::KYMUX_ALPN, b"plank-native/2");
    }

    #[test]
    fn unrelated_handshake_errors_keep_their_diagnosis() {
        let error = quinn::ConnectionError::TimedOut;
        assert_eq!(
            super::handshake_error(error.clone()).to_string(),
            super::ConnectionError::from(error).to_string()
        );
    }
}

impl From<quinn::Connection> for Connection {
    fn from(value: quinn::Connection) -> Self {
        Self::new(QuinnConnectionDriver::wrap(value))
    }
}

#[derive(Default)]
pub struct QuinnClientOptions {
    pub max_idle_timeout: Option<Duration>,
    pub keep_alive_interval: Option<Duration>,
    /// Fixed complete UDP payload supported by the resolved path, excluding
    /// the outer IP and UDP headers. When set, QUIC uses this as its initial,
    /// minimum, and advertised payload size and disables independent path-MTU
    /// discovery. This keeps a real-time datagram protocol's packetization
    /// contract stable for the lifetime of the connection.
    pub max_udp_payload_size: Option<u16>,
    /// SHA-256 hash of the expected server certificate (hex encoded).
    /// If provided, the server certificate will be validated by comparing its hash
    /// instead of using CA chain validation. This is similar to WebTransport's
    /// serverCertificateHashes option.
    pub certificate_hash: Option<String>,
    /// Optional application-selected Quinn congestion controller.
    pub congestion_controller_factory: Option<CongestionControllerFactory>,
}

#[derive(Debug)]
pub(crate) struct QuinnConnectionDriver {
    conn: quinn::Connection,
    socket_buffers: Option<crate::UdpSocketBuffers>,
}

impl QuinnConnectionDriver {
    pub(crate) fn wrap(conn: quinn::Connection) -> Self {
        Self {
            conn,
            socket_buffers: None,
        }
    }

    pub(crate) fn with_socket_buffers(
        conn: quinn::Connection,
        socket_buffers: crate::UdpSocketBuffers,
    ) -> Self {
        Self {
            conn,
            socket_buffers: Some(socket_buffers),
        }
    }

    pub async fn connect(
        addr: SocketAddr,
        server_name: &str,
        tls_config: Option<rustls::ClientConfig>,
        options: &QuinnClientOptions,
    ) -> Result<Connection, ConnectionError> {
        let mut tls_config = if let Some(ref hash) = options.certificate_hash {
            let verifier = kymux_util::cert::HashCertVerifier::new_from_hex(hash)?;
            rustls::ClientConfig::builder()
                .dangerous()
                .with_custom_certificate_verifier(Arc::new(verifier))
                .with_no_client_auth()
        } else if let Some(tls_config) = tls_config {
            tls_config
        } else {
            rustls::ClientConfig::with_platform_verifier()
                .map_err(|e| ConnectionError(format!("Platform verifier error: {e}")))?
        };

        tls_config.alpn_protocols = vec![KYMUX_ALPN.to_vec()];

        // Create Quinn client config
        let mut config = quinn::ClientConfig::new(Arc::new(
            quinn::crypto::rustls::QuicClientConfig::try_from(tls_config)
                .map_err(|e| ConnectionError(format!("QUIC config error: {e}")))?,
        ));

        // Configure transport options
        let mut transport_config = quinn::TransportConfig::default();
        transport_config.datagram_send_buffer_size(DATAGRAM_SEND_BUFFER_BYTES);
        transport_config.max_idle_timeout(
            options
                .max_idle_timeout
                .map(quinn::IdleTimeout::try_from)
                .transpose()
                .map_err(|_| ConnectionError("Invalid max_idle_timeout".to_string()))?,
        );
        transport_config.keep_alive_interval(options.keep_alive_interval);
        if let Some(factory) = &options.congestion_controller_factory {
            transport_config.congestion_controller_factory(factory.clone());
        }
        if let Some(max_udp_payload_size) = options.max_udp_payload_size {
            transport_config
                .initial_mtu(max_udp_payload_size)
                .min_mtu(max_udp_payload_size)
                .mtu_discovery_config(None);
        }
        config.transport_config(Arc::new(transport_config));

        let bind_ip_addr = match &addr {
            SocketAddr::V4(_) => IpAddr::V4(Ipv4Addr::UNSPECIFIED),
            SocketAddr::V6(_) => IpAddr::V6(Ipv6Addr::UNSPECIFIED),
        };

        let bind_addr = SocketAddr::new(bind_ip_addr, 0);
        let socket = Socket::new(
            Domain::for_address(bind_addr),
            Type::DGRAM,
            Some(Protocol::UDP),
        )?;
        let socket_buffers = super::udp_socket::configure_socket_buffers(&socket)?;
        if bind_addr.is_ipv6()
            && let Err(error) = socket.set_only_v6(false)
        {
            log::debug!("Unable to make QUIC client socket dual-stack: {error}");
        }
        socket.bind(&bind_addr.into())?;

        let mut endpoint_config = quinn::EndpointConfig::default();
        if let Some(max_udp_payload_size) = options.max_udp_payload_size {
            endpoint_config
                .max_udp_payload_size(max_udp_payload_size)
                .map_err(|error| {
                    ConnectionError(format!("Invalid maximum UDP payload size: {error}"))
                })?;
        }
        let endpoint = quinn::Endpoint::new(
            endpoint_config,
            None,
            socket.into(),
            Arc::new(quinn::TokioRuntime),
        )?;
        let conn = endpoint
            .connect_with(config, addr, server_name)?
            .await
            .map_err(handshake_error)?;
        Ok(Connection::new(Self::with_socket_buffers(
            conn,
            socket_buffers,
        )))
    }
}

#[async_trait]
impl ConnectionDriver for QuinnConnectionDriver {
    async fn open_uni(&self) -> Result<SendStream, ConnectionError> {
        let quinn_send = self.conn.open_uni().await?;
        let send_driver = QuinnSendStreamDriver::new(quinn_send);
        let send = SendStream::new(send_driver);
        Ok(send)
    }

    async fn open_bi(&self) -> Result<(SendStream, RecvStream), ConnectionError> {
        let (quinn_send, quinn_recv) = self.conn.open_bi().await?;
        let send_driver = QuinnSendStreamDriver::new(quinn_send);
        let recv_driver = QuinnRecvStreamDriver::new(quinn_recv);
        let send = SendStream::new(send_driver);
        let recv = RecvStream::new(recv_driver);
        Ok((send, recv))
    }

    async fn accept_uni(&self) -> Result<RecvStream, ConnectionError> {
        let quinn_recv = self.conn.accept_uni().await?;
        let recv_driver = QuinnRecvStreamDriver::new(quinn_recv);
        let recv = RecvStream::new(recv_driver);
        Ok(recv)
    }

    async fn accept_bi(&self) -> Result<(SendStream, RecvStream), ConnectionError> {
        let (quinn_send, quinn_recv) = self.conn.accept_bi().await?;
        let send_driver = QuinnSendStreamDriver::new(quinn_send);
        let recv_driver = QuinnRecvStreamDriver::new(quinn_recv);
        let send = SendStream::new(send_driver);
        let recv = RecvStream::new(recv_driver);
        Ok((send, recv))
    }

    async fn read_datagram(&self) -> Result<Bytes, ConnectionError> {
        let datagram = self.conn.read_datagram().await?;
        Ok(datagram)
    }

    async fn send_datagram(&self, data: Bytes) -> Result<(), SendDatagramError> {
        #[cfg(feature = "sender-timing")]
        let data = crate::sender_timing::mark(data);
        #[cfg(feature = "sender-timing")]
        let timing = crate::sender_timing::active().then(std::time::Instant::now);
        #[cfg(feature = "sender-timing")]
        let bytes = data.len();
        let result = self.conn.send_datagram(data);
        #[cfg(feature = "sender-timing")]
        if let Some(start) = timing {
            let elapsed = crate::sender_timing::ns(start.elapsed());
            crate::sender_timing::update(|m| {
                m.quinn_ns += elapsed;
                m.quinn_max_ns = m.quinn_max_ns.max(elapsed);
                m.datagrams += 1;
                m.datagram_bytes += bytes as u64;
                // One connection snapshot at the end of the originals, before repairs.
                if m.datagrams == m.expected_sources
                    && let Some(stats) = self.conn.stats().plank_telemetry
                {
                    m.queued = stats.queue_datagrams as u64;
                    m.evictions = stats.queue_evicted_datagrams;
                    m.mtu_drops = stats.mtu_dropped_datagrams;
                }
            });
        }
        result?;
        Ok(())
    }

    async fn closed(&self) -> Result<(), ConnectionError> {
        match self.conn.closed().await {
            quinn::ConnectionError::LocallyClosed
            | quinn::ConnectionError::ApplicationClosed(_) => Ok(()),
            err => Err(err.into()),
        }
    }

    fn close(&self, error_code: u32, reason: &str) {
        let var_int = quinn::VarInt::from_u32(error_code);
        self.conn.close(var_int, reason.as_bytes());
    }

    fn max_datagram_size(&self) -> Option<usize> {
        self.conn.max_datagram_size()
    }

    async fn stats(&self) -> ConnectionStats {
        let stats = self.conn.stats();
        // Quinn's connection guard has been dropped before any logging work.
        #[cfg(feature = "quinn-telemetry")]
        super::quinn_telemetry::record(stats);
        ConnectionStats {
            rtt: Some(stats.path.rtt),
            packets_lost: Some(stats.path.lost_packets),
            udp_socket_buffers: self.socket_buffers,
        }
    }
}

#[derive(Debug)]
struct QuinnSendStreamDriver {
    send: quinn::SendStream,
}

impl QuinnSendStreamDriver {
    fn new(send: quinn::SendStream) -> Self {
        Self { send }
    }
}

#[async_trait]
impl SendStreamDriver for QuinnSendStreamDriver {
    async fn finish(&mut self) -> Result<(), ClosedStreamError> {
        self.send.finish()?;
        self.send.stopped().await.map_err(|_| ClosedStreamError)?;
        Ok(())
    }

    fn reset(&mut self) {
        // ignore error if the stream is already closed
        let _ = self.send.reset(quinn::VarInt::from_u32(0));
    }

    async fn closed(&mut self) -> Result<(), ConnectionError> {
        // stopped() requires a &mut self
        self.send
            .stopped()
            .await
            .map_err(|e| ConnectionError(format!("Stopped error: {e}")))?;
        Ok(())
    }
}

impl AsyncWrite for QuinnSendStreamDriver {
    fn poll_write(
        mut self: Pin<&mut Self>,
        cx: &mut Context<'_>,
        buf: &[u8],
    ) -> Poll<std::io::Result<usize>> {
        AsyncWrite::poll_write(Pin::new(&mut self.send), cx, buf)
    }

    fn poll_flush(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
        Pin::new(&mut self.send).poll_flush(cx)
    }

    fn poll_shutdown(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
        Pin::new(&mut self.send).poll_shutdown(cx)
    }

    fn poll_write_vectored(
        mut self: Pin<&mut Self>,
        cx: &mut Context<'_>,
        bufs: &[std::io::IoSlice<'_>],
    ) -> Poll<std::io::Result<usize>> {
        Pin::new(&mut self.send).poll_write_vectored(cx, bufs)
    }

    fn is_write_vectored(&self) -> bool {
        Pin::new(&self.send).is_write_vectored()
    }
}

#[derive(Debug)]
struct QuinnRecvStreamDriver {
    recv: quinn::RecvStream,
}

impl QuinnRecvStreamDriver {
    fn new(recv: quinn::RecvStream) -> Self {
        Self { recv }
    }
}

#[async_trait]
impl RecvStreamDriver for QuinnRecvStreamDriver {
    fn stop(&mut self) {
        // ignore error if the stream is already closed
        let _ = self.recv.stop(quinn::VarInt::from_u32(0));
    }

    async fn closed(&mut self) -> Result<(), ConnectionError> {
        // received_reset() requires a &mut self
        self.recv
            .received_reset()
            .await
            .map_err(|e| ConnectionError(format!("Stopped error: {e}")))?;
        Ok(())
    }
}

impl AsyncRead for QuinnRecvStreamDriver {
    fn poll_read(
        mut self: Pin<&mut Self>,
        cx: &mut Context<'_>,
        buf: &mut ReadBuf<'_>,
    ) -> Poll<std::io::Result<()>> {
        Pin::new(&mut self.recv).poll_read(cx, buf)
    }
}

impl From<quinn::ConnectionError> for ConnectionError {
    fn from(value: quinn::ConnectionError) -> Self {
        Self(value.to_string())
    }
}

impl From<quinn::ConnectError> for ConnectionError {
    fn from(value: quinn::ConnectError) -> Self {
        Self(value.to_string())
    }
}

impl From<quinn::SendDatagramError> for SendDatagramError {
    fn from(value: quinn::SendDatagramError) -> Self {
        Self(value.to_string())
    }
}

impl From<quinn::ClosedStream> for ClosedStreamError {
    fn from(_: quinn::ClosedStream) -> Self {
        Self
    }
}
