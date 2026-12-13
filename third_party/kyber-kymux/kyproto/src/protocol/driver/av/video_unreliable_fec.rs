// Project Kyber: video_unreliable_fec.rs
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

//! This protocol, tailored for video streaming, transmits config packets
//! (SPS/PPS) over a kynet stream (QUIC or WebTransport stream), and media data
//! over kynet datagrams (QUIC or WebTransport datagrams).
//!
//! The _sender_ receives packets from a client. It sends to the other kyproto
//! peer the initial codec packet and all config packets (SPS/PPS) over a single
//! kynet stream, in sequence. It generates RaptorQ packets from media packets
//! to add forward error correction, and sends them over datagrams having size
//! max_datagram_size() (exposed by kynet) including some additional headers.
//!
//! The _receiver_ listens for 3 events:
//!  - accept a kynet uni-stream
//!  - receive kypackets over a previously accepted kynet uni-stream
//!  - receive datagrams
//!
//! and exposes them in a single queue (MPSC).
//!
//! It then re-assembles datagrams using a RaptorQ decoder and reorder
//! kypackets, and sends them to the receiving client. Since datagrams may be
//! reordered or lost, it bufferizes when necessary to wait some time for
//! missing packets, but after some timeout it considers a packet as lost, and
//! continue sending the following ones.
//!
//!
//! ## Protocol and implementation details
//!
//! ### Sender
//!
//! The Kymux sender receives 3 types of packets from the client:
//!  - `AVPacket::Codec(packet)`: a codec packet (it indicates the codec used),
//!    it is assumed that a codec packet is sent exactly once, as the first
//!    packet of the stream. No more codec packets should be sent.
//!  - `AVPacket::Media(packet)` if `packet.header.is_config`: a config packet
//!    (SPS/PPS).
//!  - `AVPacket::Media(packet)` if `!packet.header.is_config`: a media packet.
//!
//! It initially opens a single unidirectional kynet stream to the kynet
//! receiver. It sends the initial codec packet and config packets over this
//! kynet stream in sequence, prefixed with a small header containing sequence
//! numbers (described later). On the wire, each packet has the following
//! format:
//!
//!  - kypacket_seq: 32 bits
//!  - group_seq: 32 bits
//!  - kypacket headers: 12 bytes
//!  - kypacket payload: (payload length)
//!
//! The sequence numbers are set to 0 for codec packets, since they are
//! meaningless here.
//!
//! Media packets (where `is_config` is false) are used to generate RaptorQ
//! packets (source and repair packets, to add forward error correction) and
//! sent in kynet datagrams:
//!
//! ```notrust
//!                    +-------------------------+ +----+ +------------------+
//!      video packets |            P0           | | P1 | |       P2         |
//!                    +-------------------------+ +----+ +------------------+
//!          | RaptorQ |                         | |    | |                  |
//!          v encoder v                         v v    v v                  v
//!                    +----+ +----+ +----+ +----+ +----+ +----+ +----+ +----+
//!    kynet datagrams |P0D0| |P0D1| |P0D2| |P0D3| |P1D0| |P2D0| |P2D1| |P2D2|
//!                    +----+ +----+ +----+ +----+ +----+ +----+ +----+ +----+
//!                    +----+ +----+ +----+        +----+ +----+ +----+ +----+
//!                    |P0D4| |P0D5| |P0D6|        |P1D1| |P2D3| |P2D4| |P2D5|
//!                    +----+ +----+ +----+        +----+ +----+ +----+ +----+
//!                                                +----+
//!                                                |P0D2|
//!                                                +----+
//! ```
//!
//! The number of additional repair symbols is a percentage (currently 30%) of
//! the number of source symbols required for a single kypacket (with a minimum
//! of at least a certain number of repair packets, currently 2):
//!
//! ```notrust
//!  ----------------+-------------------------------------------------------
//!   source symbols |  1  2  3  4  5  6  7  8  9 10 11 12 13 14 15 16 17 18
//!  ----------------+-------------------------------------------------------
//!   repair symbols |  2  2  2  2  2  2  3  3  3  3  4  4  4  5  5  5  6  6
//!  ----------------+-------------------------------------------------------
//!    total symbols |  3  4  5  6  7  8 10 11 12 13 15 16 17 19 20 21 23 24
//!  ----------------+-------------------------------------------------------
//! ```
//!
//! Here is the format of the kynet datagram payload:
//!
//!  - endpoint id: 16 bits (necessary for routing)
//!  - kypacket_seq: 32 bits
//!  - group_seq: 32 bits
//!  - RaptorQ Object Transmission Information: 96 bits (RFC6330 §3.3)
//!  - RaptorQ Payload ID: 32 bits (RFC6330 §3.2)
//!  - kypacket segment: chunk of kypacket "as is" (the first one includes
//!    the kypacket header)
//!
//!
//! ### Sequence numbers
//!
//! The `kypacket_seq` sequence number is incremented for each kypacket (config
//! packet or not), and wraps around (see [Sequencer] documentation to know how
//! overflow is handled by the receiver side). It allows to detect missing
//! packets and reorder them.
//!
//! `group_seq` is an additional sequence number incremented on each config
//! packet. Its purpose is to group packets in relation to a config packet. A
//! media packet is only meaningful after its previous config packet (it may
//! reference SPS/PPS). Concretely, this allows to ignore packets associated to
//! a config packet which is not received yet.
//!
//!
//! ### Receiver
//!
//! The receiver aggregates events from different sources (uni-stream opening,
//! kypackets over QUIC streams, QUIC datagrams) into an intermediate queue of
//! re-constructed packets (stream packets and datagram messages).
//!
//! In parallel, it consumes this queue (it may also be waken up by a timeout)
//! to send packets to a client queue, ready to be consumed by the kyproto
//! client. Some packets may be missing (if not received on time).
//!
//! The received packets are stored in a way which facilitates processing and
//! decision to send data to the client. Kynet datagrams pass through an
//! additional layer to be reordered and re-assembled.
//!
//! ```notrust
//!          QUIC stream         QUIC datagrams
//!              |                     |
//!              |                     v
//!              |           +------------------+
//!              |           | DatagramSegments |
//!              |           +------------------+
//!              |                     |
//!              | StreamPacket        | DatagramPacket
//!              v                     v
//!           +---------------------------+
//!           |       PendingGroups       |
//!           +---------------------------+
//! ```
//!
//! This first layer is responsible to re-assemble kypackets from RaptorQ
//! packets. Concretely, a struct `DatagramSegments` feeds a RaptorQ decoder
//! for each kypacket, until the full original packet is recovered:
//!
//!
//! ```notrust
//!                    DatagramSegments
//!                    +----+ +----+ +----+ +----+
//!     kypacket 37:   | D0 | | D5 | | D2 | | D3 | // a sufficient set of
//!                    +----+ +----+ +----+ +----+ // RaptorQ encoding symbols
//!                    |                         |
//!                    v     RaptorQ decoder     v
//!                    +-------------------------+
//!                    | Original packet decoded |
//!                    +-------------------------+
//!                           +----+ +----+
//!     kypacket 39:    None  | D1 | | D2 |  // insufficient to decode kypacket
//!                           +----+ +----+
//!
//!                    +----+
//!     kypacket 42:   | D0 |  // insufficient to decode kypacket
//!                    +----+
//! ```
//!
//! Once complete, this layer produces a full kypacket (`DatagramPacket`), via
//! the method [`DatagramSegments::assemble()`].
//!
//! The packets received from the kynet stream or reassembled from kynet
//! datagrams are stored in a [`PendingGroup`] associated with their
//! `group_seq`. This struct embeds:
//!   - the config packet for this group (if already received)
//!   - the pending kypackets already re-assembled from datagrams
//!   - the pending datagram segments (parts of datagram packets not
//!     re-assembled yet)
//!
//! Here is a schema for illustrating the config packet and the kypackets
//! reassembled from datagrams (the pending datagram segments are described
//! above) associated to groups:
//!
//! ```notrust
//!             config packet    pending
//!               (SPS/PPS)      media packets
//!              +---------+           +---+       +---+ +---+             +---+
//!     group 0: | CFG P00 |      ___  |P01|  ___  |P03| |P04|  ___   ___  |P07|
//!              +---------+           +---+       +---+ +---+             +---+
//!                              +---+       +---+       +---+
//!     group 1:  _________      |P09|  ___  |P11|  ___  |P13|
//!                              +---+       +---+       +---+
//!
//!     group 2:  ...
//! ```
//!
//! ### Processing
//!
//! When a new event occurs (new kypacket over a kynet stream, new datagram or
//! deadline reached), the receiver analyzes the current state to decide whether
//! to send new packets to the client.
//!
//! Here is an overview of the strategy to find the next packet to send (see
//! [`Forwarder::next_packet()`]).
//!
//! Firstly, the obvious case, if the packet with the expected next
//! `kypacket_seq` is available (whether it's a config packet or not), it is
//! sent immediately.
//!
//! The interesting case is when a packet is available, but not the next one (it
//! has a higher `kypacket_seq`), meaning that the packets to send before are
//! not available yet. Clearly, we want to bufferize a bit to compensate for
//! packet reordering, but we don't want to wait indefinitely because the packet
//! may be lost.
//!
//! Also, it makes sense to "drop" (i.e. not wait for) "lost" packets only if
//! the next available packet may contribute to a frame. For example, if the
//! receiver only knows the next config packet but has no media packet depending
//! on it, it should not send it immediately, so that if it receives missing
//! packets from a previous group beforehand, it has a chance to transmit them
//! to the client instead of dropping them.
//!
//! The obvious solution is to send the next available packet after some
//! arbitrary timeout ([`Forwarder::MAX_BUFFERING`] currently set to 50ms). The
//! less obvious problem is to decide when to start this timeout (i.e. from
//! which starting point should the deadline be computed).
//!
//! We could consider starting the timeout when this available packet is
//! received, but this is a poor choice: the packets may be received out of
//! order, and some more recent packets may have already been received. With
//! this strategy, receiving an additional packet may delay the time the
//! receiver would forward data to the client, which is undesirable.
//!
//! Therefore, the strategy implemented in this protocol is to use the
//! assemble() date of the oldest re-assembled datagram packet. In other words,
//! for each kypacket, the receiver stores the reception date of the last
//! datagram that completed it; over all re-assembled kypackets not sent (or
//! dropped) yet, it considers the minimum (it received a full kypacket at this
//! date, so the next kypacket was expected to be received at least as early),
//! and adds a buffering delay (20ms). This is the new deadline to send the next
//! packet (that may be immediately).
//!
//! There is no need to timestamp config packets (i.e. kynet stream packets): as
//! mentioned earlier, a config packet will never be sent alone on a timeout
//! basis (at least one datagram packet from the same group must be available).
//!
//! Note: Currently, the implementation does not take keyframes into account. It
//! may be interesting to add yet another sequence level (gop_seq) to send media
//! packets only after the GOP keyframe is sent. It will depend if we use an
//! intra-refresh strategy or if we send keyframes often.

use super::fec;
use crate::ProtocolStats;
use crate::protocol::driver::util::seq::Sequencer;
use crate::protocol::{ProtocolError, ProtocolRecvDriver, ProtocolSendDriver};
use crate::router::KyChannel;
use crate::runtime::{self, Instant};
use crate::task::Task;

use std::{collections::VecDeque, time::Duration};

use async_trait::async_trait;
use byteorder::{BigEndian, ByteOrder};
use bytes::{BufMut, Bytes, BytesMut};
use kymux_types::av::*;
use kymux_util::*;
use kynet::{RecvStream, SendStream};
#[allow(unused)]
use log::{debug, error, info, warn};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::mpsc;

const KYPACKET_HEADER_SIZE: usize = AVPacketHeader::SERIALIZED_SIZE;

// Datagram header:
//  - endpoint id (to be written explicitly): 16 bits
//  - kypacket_seq: 32 bits
//  - group_seq: 32 bits (incremented on each config packet)
//  - RaptorQ Object Transmission Information: 96 bits
//  - RaptorQ payload id: 32 bits
const DATAGRAM_HEADER_SIZE: usize = 26;

pub(crate) struct VideoUnreliableFecProtocolSendDriver {
    ky_channel: KyChannel,
    stream: SendStream,
    kypacket_seq: u32,
    group_seq: u32,
}

impl VideoUnreliableFecProtocolSendDriver {
    pub(crate) async fn start(
        ky_channel: KyChannel,
        _protocol_stats: &KyArc<KyMutex<ProtocolStats>>,
    ) -> Result<Self, ProtocolError> {
        let stream = ky_channel.open_uni().await.map_err(ProtocolError::new)?;
        Ok(Self {
            ky_channel,
            stream,
            kypacket_seq: 0,
            group_seq: 0,
        })
    }

    async fn send_datagrams(&mut self, packet: MediaPacket) -> Result<(), ProtocolError> {
        #[cfg(feature = "sender-timing")]
        let timing = kynet::sender_timing::active().then(std::time::Instant::now);
        let max_datagram_size = self
            .ky_channel
            .max_datagram_size()
            .ok_or_else(|| ProtocolError("Datagram not supported".to_string()))?;
        assert!(max_datagram_size > DATAGRAM_HEADER_SIZE);
        assert!(max_datagram_size < 0x10000);

        let max_payload_size = (max_datagram_size - DATAGRAM_HEADER_SIZE) as u16;

        let data = packet.into_serialized();

        let config = raptorq::ObjectTransmissionInformation::with_defaults(
            data.len() as u64,
            max_payload_size,
        );
        let source_symbols = data.len().div_ceil(config.symbol_size() as usize);
        let repairs = ((source_symbols as f32 * 0.3).ceil() as u32).max(2);
        let oti = config.serialize();
        #[cfg(feature = "sender-timing")]
        if let Some(start) = timing {
            kynet::sender_timing::update(|m| {
                m.video_seq = self.kypacket_seq;
                m.expected_sources = source_symbols as u64;
                m.fec_copy_ns += kynet::sender_timing::ns(start.elapsed())
            });
        }

        // Every platform submits all originals before solving the repair
        // matrix. Packet IDs, OTI, repair count and repair bytes are unchanged.
        // Generate one symbol at a time so the first packet does not wait for
        // frame-sized source-packet allocation and copying.
        let mut sources = super::source_first::source_packets(&data, &config);
        loop {
            #[cfg(feature = "sender-timing")]
            let prepare = timing.map(|_| std::time::Instant::now());
            let source = sources.next();
            #[cfg(feature = "sender-timing")]
            if let Some(start) = prepare {
                kynet::sender_timing::update(|m| {
                    m.fec_copy_ns += kynet::sender_timing::ns(start.elapsed())
                });
            }
            let Some(source) = source else { break };
            self.send_fec_packet(oti, source).await?;
        }

        #[cfg(feature = "sender-timing")]
        let prepare = timing.map(|_| std::time::Instant::now());
        let encoder = raptorq::Encoder::new(&data, config);
        #[cfg(feature = "sender-timing")]
        if let Some(start) = prepare {
            kynet::sender_timing::update(|m| {
                m.fec_encoder_ns += kynet::sender_timing::ns(start.elapsed());
                // The encoder start is the end of original submission. No
                // repair datagram has entered Quinn yet.
                m.sources_submitted_at = Some(start);
                m.source_datagrams = m.datagrams;
                m.source_quinn_ns = m.quinn_ns;
            });
        }
        for block in encoder.get_block_encoders() {
            #[cfg(feature = "sender-timing")]
            let prepare = timing.map(|_| std::time::Instant::now());
            let packets = block.repair_packets(0, repairs);
            #[cfg(feature = "sender-timing")]
            if let Some(start) = prepare {
                kynet::sender_timing::update(|m| {
                    m.fec_repair_ns += kynet::sender_timing::ns(start.elapsed())
                });
            }
            for packet in packets {
                self.send_fec_packet(oti, packet).await?;
            }
        }
        #[cfg(feature = "sender-timing")]
        if let Some(start) = timing {
            kynet::sender_timing::update(|m| {
                m.fec_total_ns += kynet::sender_timing::ns(start.elapsed())
            });
        }
        Ok(())
    }

    async fn send_fec_packet(
        &self,
        oti: [u8; 12],
        packet: raptorq::EncodingPacket,
    ) -> Result<(), ProtocolError> {
        let (id, data) = packet.split();
        let mut buf = BytesMut::with_capacity(DATAGRAM_HEADER_SIZE + data.len());
        self.ky_channel.write_datagram_header(&mut buf);
        buf.put_u32(self.kypacket_seq);
        buf.put_u32(self.group_seq);
        buf.put_slice(&oti);
        buf.put_slice(&id.serialize());
        buf.put_slice(&data);
        self.ky_channel
            .send_datagram(buf.freeze())
            .await
            .map_err(ProtocolError::new)
    }
}

#[cfg_attr(target_family = "wasm", async_trait(?Send))]
#[cfg_attr(not(target_family = "wasm"), async_trait)]
impl ProtocolSendDriver for VideoUnreliableFecProtocolSendDriver {
    type Packet = AVPacket;

    async fn send(&mut self, packet: AVPacket) -> Result<(), ProtocolError> {
        match packet {
            AVPacket::Codec(packet) => {
                // Send over kynet stream:
                //  - kypacket_seq: 32 bits (meaningless)
                //  - group_seq: 32 bits (meaningless)
                // - kypacket: 12 bytes (no payload)
                let mut buf = BytesMut::with_capacity(8 + KYPACKET_HEADER_SIZE);
                buf.put_u64(0); // meaningless
                buf.put(&packet.header.serialize()[..]);
                info!("WRITE codec packet");
                self.stream
                    .write_all(&buf)
                    .await
                    .map_err(ProtocolError::new)?;
                self.stream.flush().await.map_err(ProtocolError::new)?;
            }
            AVPacket::Media(packet) => {
                if packet.header.is_config {
                    // Send over kynet stream
                    //  - kypacket_seq: 32 bits
                    //  - group_seq: 32 bits
                    //  - kypacket: 12 bytes + payload
                    self.group_seq = self.group_seq.wrapping_add(1);
                    let mut buf =
                        BytesMut::with_capacity(8 + KYPACKET_HEADER_SIZE + packet.payload.len());
                    buf.put_u32(self.kypacket_seq);
                    buf.put_u32(self.group_seq);
                    buf.put(&packet.header.serialize()[..]);
                    buf.put(&packet.payload[..]);
                    self.stream
                        .write_all(&buf)
                        .await
                        .map_err(ProtocolError::new)?;
                    self.stream.flush().await.map_err(ProtocolError::new)?;
                } else {
                    self.send_datagrams(packet).await?;
                }

                self.kypacket_seq = self.kypacket_seq.wrapping_add(1);
            }
            AVPacket::Hole(_) => panic!("Unexpected input hole packet"),
        }

        Ok(())
    }
}

#[derive(Debug)]
enum RecvMsg {
    Stream(StreamMsg),
    Datagram(DatagramMsg),
}

#[derive(Debug)]
struct StreamMsg {
    packet: AVPacket,
    raw_kypacket_seq: u32,
    raw_group_seq: u32,
}

#[derive(Debug)]
struct DatagramMsg {
    data: Bytes,
    raw_kypacket_seq: u32,
    raw_group_seq: u32,
    oti: raptorq::ObjectTransmissionInformation,
    payload_id: raptorq::PayloadId,
}

impl DatagramMsg {
    fn parse(datagram: Bytes) -> Result<Self, ProtocolError> {
        let (data, oti, payload_id) = fec::parse_datagram(
            datagram.clone(),
            DATAGRAM_HEADER_SIZE,
            fec::MAX_VIDEO_PAYLOAD,
        )?;
        Ok(Self {
            raw_kypacket_seq: BigEndian::read_u32(&datagram[2..6]),
            raw_group_seq: BigEndian::read_u32(&datagram[6..10]),
            data,
            oti,
            payload_id,
        })
    }
}

pub(crate) struct VideoUnreliableFecProtocolRecvDriver {
    rx_client: mpsc::Receiver<Result<AVPacket, ProtocolError>>,
    recv_stream_packets_task: Option<Task>,
    recv_datagrams_task: Option<Task>,
    process_task: Option<Task>,
}

impl VideoUnreliableFecProtocolRecvDriver {
    const MAX_BUFFERING: Duration = Duration::from_millis(50);

    pub(crate) async fn start(
        mut ky_channel: KyChannel,
        protocol_stats: &KyArc<KyMutex<ProtocolStats>>,
    ) -> Result<Self, ProtocolError> {
        #[cfg(feature = "receiver-timing")]
        let timing = ky_channel.video_timing();
        let stream = ky_channel.accept_uni().await.map_err(ProtocolError::new)?;

        let (tx, rx) = mpsc::channel(16);
        let (tx_client, rx_client) = mpsc::channel(16);

        let tx2 = tx.clone();
        let recv_stream_packets_task = Task::spawn_task(
            async move {
                let ret = Self::recv_stream_packets(stream, tx2.clone()).await;
                if let Err(err) = ret {
                    let _ = tx2.send(Err(err)).await;
                }
            },
            "recv_stream_packets",
        );
        let recv_datagrams_task = Task::spawn_task(
            async move {
                let ret = Self::recv_datagrams(ky_channel, tx.clone()).await;
                if let Err(err) = ret {
                    let _ = tx.send(Err(err)).await;
                }
            },
            "recv_datagrams",
        );

        let protocol_stats = protocol_stats.clone();
        let process_task = Task::spawn_task(
            async move {
                let ret = Self::process(
                    rx,
                    tx_client.clone(),
                    protocol_stats,
                    #[cfg(feature = "receiver-timing")]
                    timing,
                )
                .await;
                if let Err(err) = ret {
                    let _ = tx_client.send(Err(err)).await;
                }
            },
            "process",
        );

        Ok(Self {
            rx_client,
            recv_stream_packets_task: Some(recv_stream_packets_task),
            recv_datagrams_task: Some(recv_datagrams_task),
            process_task: Some(process_task),
        })
    }

    async fn recv_stream_packets(
        mut stream: RecvStream,
        tx: mpsc::Sender<Result<RecvMsg, ProtocolError>>,
    ) -> Result<(), ProtocolError> {
        loop {
            let mut seqs = [0; 8];
            stream
                .read_exact(&mut seqs)
                .await
                .map_err(ProtocolError::new)?;
            let raw_kypacket_seq = BigEndian::read_u32(&seqs[..4]);
            let raw_group_seq = BigEndian::read_u32(&seqs[4..]);

            let packet = fec::read_stream_packet(&mut stream, fec::MAX_VIDEO_PAYLOAD).await?;

            tx.send(Ok(RecvMsg::Stream(StreamMsg {
                packet,
                raw_kypacket_seq,
                raw_group_seq,
            })))
            .await
            .map_err(ProtocolError::new)?;
        }
    }

    async fn recv_datagrams(
        mut ky_channel: KyChannel,
        tx: mpsc::Sender<Result<RecvMsg, ProtocolError>>,
    ) -> Result<(), ProtocolError> {
        loop {
            let datagram = ky_channel
                .recv_datagram()
                .await
                .map_err(ProtocolError::new)?;
            tx.send(Ok(RecvMsg::Datagram(DatagramMsg::parse(datagram)?)))
                .await
                .map_err(ProtocolError::new)?;
        }
    }

    async fn process(
        mut rx: mpsc::Receiver<Result<RecvMsg, ProtocolError>>,
        tx_client: mpsc::Sender<Result<AVPacket, ProtocolError>>,
        protocol_stats: KyArc<KyMutex<ProtocolStats>>,
        #[cfg(feature = "receiver-timing")] timing: Option<crate::video_timing::VideoTiming>,
    ) -> Result<(), ProtocolError> {
        let mut group_sequencer = Sequencer::<u32>::new();
        let mut kypacket_sequencer = Sequencer::<u32>::new();
        let mut pending_groups = PendingGroups::new();
        #[cfg(feature = "receiver-timing")]
        let (mut skipped, mut unrecovered) = (0u64, 0u64);
        #[cfg(feature = "receiver-timing")]
        {
            pending_groups.timing = timing;
        }
        let mut next_kypacket_seq = 0u64;
        let mut deadline = None;

        loop {
            tokio::select! {
                msg = rx.recv() => {
                    match msg.transpose()? {
                        Some(RecvMsg::Stream(msg)) => {
                            if let AVPacket::Codec(_packet) = &msg.packet {
                                debug!("===== SEND codec packet to client");
                                tx_client.send(Ok(msg.packet)).await.map_err(ProtocolError::new)?;
                                continue;
                            }

                            let kypacket_seq = kypacket_sequencer.seq(msg.raw_kypacket_seq);
                            let group_seq = group_sequencer.seq(msg.raw_group_seq);

                            if kypacket_seq >= next_kypacket_seq {
                                pending_groups.insert_stream_packet(group_seq, kypacket_seq, msg.packet)?;
                            }
                        }
                        Some(RecvMsg::Datagram(msg)) => {
                            let kypacket_seq = kypacket_sequencer.seq(msg.raw_kypacket_seq);
                            let group_seq = group_sequencer.seq(msg.raw_group_seq);

                            if kypacket_seq < next_kypacket_seq {
                                debug!("===== DROP datagram {kypacket_seq}:{:?}", msg.payload_id);
                                // ignore
                                continue;
                            }

                            debug!("===== RECV datagram {}:{:?}", kypacket_seq, msg.payload_id);
                            pending_groups.insert_datagram(group_seq, kypacket_seq, msg.oti, msg.payload_id, msg.data)?;
                        }
                        None => return Ok(()), // No more data
                    }
                }
                Some(_) = async move {
                    match deadline {
                        Some(instant) => {
                            runtime::sleep_until(instant).await;
                            Some(())
                        },
                        None => None,
                    }
                } => {}
            }

            // Drain all completed packets before waiting for more network
            // input. In particular, a late reliable config can unlock media
            // whose datagrams have already all arrived.
            loop {
                match pending_groups.take_next_packet(next_kypacket_seq) {
                    Action::None => {
                        deadline = None;
                        break;
                    }
                    Action::Deadline(instant) => {
                        deadline = Some(instant);
                        break;
                    }
                    Action::Packet {
                        kypacket_seq,
                        packet,
                        fec_stats,
                    } => {
                        debug!("===== SEND kypacket {kypacket_seq} to client");
                        if fec_stats.source_symbols != 0 {
                            let mut protocol_stats = protocol_stats.lock();
                            protocol_stats.video_fec_source_symbols = Some(
                                protocol_stats.video_fec_source_symbols.unwrap_or_default()
                                    + fec_stats.source_symbols,
                            );
                            protocol_stats.video_fec_source_symbols_missing = Some(
                                protocol_stats
                                    .video_fec_source_symbols_missing
                                    .unwrap_or_default()
                                    + fec_stats.missing_source_symbols,
                            );
                            protocol_stats.video_fec_source_symbols_unrecovered = Some(
                                protocol_stats
                                    .video_fec_source_symbols_unrecovered
                                    .unwrap_or_default()
                                    + fec_stats.unrecovered_source_symbols,
                            );
                        }
                        if kypacket_seq > next_kypacket_seq {
                            let missing_packets = kypacket_seq - next_kypacket_seq;
                            {
                                let mut protocol_stats = protocol_stats.lock();
                                let dropped_packets =
                                    protocol_stats.dropped_packets.unwrap_or_default();
                                protocol_stats.dropped_packets =
                                    Some(dropped_packets + missing_packets);
                            }
                            if kypacket_seq == next_kypacket_seq + 1 {
                                warn!("Missing packet {next_kypacket_seq}");
                            } else {
                                warn!(
                                    "Missing packets {next_kypacket_seq} to {}",
                                    kypacket_seq - 1
                                );
                            }
                        }
                        #[cfg(feature = "receiver-timing")]
                        let packet = {
                            skipped += kypacket_seq.saturating_sub(next_kypacket_seq);
                            unrecovered += fec_stats.unrecovered_source_symbols;
                            let mut packet = packet;
                            if let AVPacket::Media(media) = &mut packet
                                && let Some(sample) = &mut media.reception
                            {
                                sample.skipped_total = skipped;
                                sample.unrecovered_total = unrecovered;
                                sample.released = std::time::Instant::now();
                            }
                            packet
                        };
                        next_kypacket_seq = kypacket_seq + 1;
                        tx_client
                            .send(Ok(packet))
                            .await
                            .map_err(ProtocolError::new)?;
                    }
                }
            }
        }
    }
}

impl Drop for VideoUnreliableFecProtocolRecvDriver {
    fn drop(&mut self) {
        if let Some(recv_stream_packets_task) = self.recv_stream_packets_task.take() {
            recv_stream_packets_task.cancel();
        }
        if let Some(recv_datagrams_task) = self.recv_datagrams_task.take() {
            recv_datagrams_task.cancel();
        }
        if let Some(process_task) = self.process_task.take() {
            process_task.cancel();
        }
    }
}

#[cfg_attr(target_family = "wasm", async_trait(?Send))]
#[cfg_attr(not(target_family = "wasm"), async_trait)]
impl ProtocolRecvDriver for VideoUnreliableFecProtocolRecvDriver {
    type Packet = AVPacket;

    async fn recv(&mut self) -> Result<Option<AVPacket>, ProtocolError> {
        let result = self.rx_client.recv().await.transpose();
        if result.is_err() {
            // A malformed peer must not leave companion readers half alive.
            if let Some(task) = self.recv_stream_packets_task.take() {
                task.cancel();
            }
            if let Some(task) = self.recv_datagrams_task.take() {
                task.cancel();
            }
            if let Some(task) = self.process_task.take() {
                task.cancel();
            }
        }
        result
    }
}

#[derive(Debug)]
struct DatagramPacket {
    oti: raptorq::ObjectTransmissionInformation,
    packet: AVPacket,
    kypacket_seq: u64,
    instant: Instant, // assemble() timestamp
    fec_stats: VideoFecStats,
}

#[derive(Debug)]
struct StreamPacket {
    packet: AVPacket,
    kypacket_seq: u64,
}

#[derive(Debug)]
enum NextPacket {
    None,
    Ready(PacketRef),
    Deadline(Instant),
}

#[derive(Debug)]
struct PacketRef {
    pending_group_index: usize,
    config_packet: bool,
}

#[derive(Debug)]
enum Action {
    Packet {
        kypacket_seq: u64,
        packet: AVPacket,
        fec_stats: VideoFecStats,
    },
    Deadline(Instant),
    None,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct VideoFecStats {
    source_symbols: u64,
    missing_source_symbols: u64,
    unrecovered_source_symbols: u64,
}

impl VideoFecStats {
    fn accumulate(&mut self, other: Self) {
        self.source_symbols += other.source_symbols;
        self.missing_source_symbols += other.missing_source_symbols;
        self.unrecovered_source_symbols += other.unrecovered_source_symbols;
    }
}

#[derive(Debug)]
enum ConfigPacket {
    None,
    Ready(StreamPacket),
    Sent,
}

impl ConfigPacket {
    fn is_ready(&self) -> bool {
        matches!(self, Self::Ready(_))
    }

    fn is_none(&self) -> bool {
        matches!(self, Self::None)
    }

    #[allow(dead_code)]
    fn is_sent(&self) -> bool {
        matches!(self, Self::Sent)
    }

    fn consume(&mut self) -> StreamPacket {
        assert!(self.is_ready());
        let ready_state = std::mem::replace(self, Self::Sent);
        if let Self::Ready(packet) = ready_state {
            packet
        } else {
            panic!("Attempting to consume a non-ready config packet");
        }
    }
}

#[derive(Debug)]
struct PendingGroups {
    #[cfg(feature = "receiver-timing")]
    timing: Option<crate::video_timing::VideoTiming>,
    #[cfg(feature = "receiver-timing")]
    retired_total: u64,
    pending_groups: Vec<PendingGroup>,
    /// The highest sequence retired at the budget; later symbols for it or
    /// anything older are ignored.
    retired_through: Option<u64>,
    /// FEC accounting for retired objects, reported with the next packet.
    retired_stats: VideoFecStats,
}

impl PendingGroups {
    fn new() -> Self {
        Self {
            pending_groups: Vec::new(),
            #[cfg(feature = "receiver-timing")]
            timing: None,
            #[cfg(feature = "receiver-timing")]
            retired_total: 0,
            retired_through: None,
            retired_stats: VideoFecStats::default(),
        }
    }

    fn prepare_pending_group(&mut self, group_seq: u64) -> Result<usize, ProtocolError> {
        let index = self
            .pending_groups
            .binary_search_by_key(&group_seq, |pending_group| pending_group.group_seq);

        match index {
            Ok(index) => Ok(index),
            Err(index) => {
                if self.pending_groups.len() >= fec::MAX_PENDING_GROUPS {
                    return Err(fec::invalid("too many pending video groups"));
                }
                let pending_group = PendingGroup::new(group_seq);
                self.pending_groups.insert(index, pending_group);
                Ok(index)
            }
        }
    }

    /// Admits one more pending object. While nothing can be forwarded (for
    /// example, a group's config is delayed on the reliable stream) pending
    /// video otherwise grows until the budget ends the stream. At the budget,
    /// media that has waited longer than the reorder window is obsolete: the
    /// oldest is retired as lost, oldest first, so the stream can recover. A
    /// burst of fresh objects that alone exceeds the budget is still rejected.
    fn admit(&mut self, additional: usize) -> Result<(), ProtocolError> {
        let now = Instant::now();
        loop {
            let error = match self.check_capacity(additional) {
                Ok(()) => return Ok(()),
                Err(error) => error,
            };
            if !self.retire_oldest_media(now) {
                return Err(error);
            }
        }
    }

    /// Retires the pending media object with the lowest sequence if it is
    /// stale. Configs are never retired, so media still cannot be forwarded
    /// before its config.
    fn retire_oldest_media(&mut self, now: Instant) -> bool {
        let mut oldest: Option<(usize, bool, u64, Instant)> = None;
        for (index, group) in self.pending_groups.iter().enumerate() {
            let segment = group
                .segments
                .first()
                .map(|s| (false, s.kypacket_seq, s.created));
            let datagram = group
                .datagrams
                .front()
                .map(|d| (true, d.kypacket_seq, d.instant));
            for (is_datagram, seq, instant) in segment.into_iter().chain(datagram) {
                if oldest.is_none_or(|(_, _, oldest_seq, _)| seq < oldest_seq) {
                    oldest = Some((index, is_datagram, seq, instant));
                }
            }
        }
        let Some((index, is_datagram, seq, instant)) = oldest else {
            return false;
        };
        if instant + VideoUnreliableFecProtocolRecvDriver::MAX_BUFFERING > now {
            return false;
        }
        let group = &mut self.pending_groups[index];
        let stats = if is_datagram {
            group.datagrams.pop_front().map(|d| d.fec_stats)
        } else {
            Some(group.segments.remove(0).fec_stats())
        };
        #[cfg(feature = "receiver-timing")]
        {
            self.retired_total += 1;
        }
        self.retired_stats.accumulate(stats.unwrap_or_default());
        self.retired_through = Some(self.retired_through.map_or(seq, |retired| retired.max(seq)));
        if group.config_packet.is_none() && group.segments.is_empty() && group.datagrams.is_empty()
        {
            self.pending_groups.remove(index);
        }
        true
    }

    fn check_capacity(&self, additional: usize) -> Result<(), ProtocolError> {
        let (objects, bytes) = self.pending_groups.iter().fold((0, 0), |(n, b), group| {
            let (count, charge) = group.usage();
            (n + count, b + charge)
        });
        fec::check_pending(objects, bytes, additional, fec::MAX_VIDEO_PAYLOAD)
    }

    fn insert_stream_packet(
        &mut self,
        group_seq: u64,
        kypacket_seq: u64,
        packet: AVPacket,
    ) -> Result<(), ProtocolError> {
        let AVPacket::Media(media) = &packet else {
            return Err(fec::invalid("expected video config"));
        };
        if !media.header.is_config {
            return Err(fec::invalid("expected video config"));
        }
        self.admit(media.payload.len())?;
        let index = self.prepare_pending_group(group_seq)?;

        let pending_group = &mut self.pending_groups[index];
        if !pending_group.config_packet.is_none() {
            return Err(fec::invalid("duplicate video group config"));
        }
        pending_group.config_packet = ConfigPacket::Ready(StreamPacket {
            packet,
            kypacket_seq,
        });
        Ok(())
    }

    fn insert_datagram(
        &mut self,
        group_seq: u64,
        kypacket_seq: u64,
        oti: raptorq::ObjectTransmissionInformation,
        payload_id: raptorq::PayloadId,
        data: Bytes,
    ) -> Result<(), ProtocolError> {
        fec::validate_oti(&oti, fec::MAX_VIDEO_PAYLOAD)?;
        if self
            .retired_through
            .is_some_and(|retired| kypacket_seq <= retired)
        {
            // Late symbols of video already accounted as lost.
            return Ok(());
        }
        // The packet sequence cannot migrate between video config groups.
        for group in &self.pending_groups {
            if group.group_seq != group_seq && group.contains(kypacket_seq) {
                return Err(fec::invalid("object changed video group"));
            }
        }
        let already_pending = self
            .pending_groups
            .iter()
            .any(|group| group.group_seq == group_seq && group.contains(kypacket_seq));
        if !already_pending {
            self.admit(fec::reservation(&oti))?;
            // Admission can remove groups and advance the retirement boundary.
            // Do not recreate media that became obsolete during that eviction.
            if self
                .retired_through
                .is_some_and(|retired| kypacket_seq <= retired)
            {
                return Ok(());
            }
        }
        // Resolve by identity only after admission has finished mutating the
        // group vector; an earlier index could now select a different group.
        let index = self.prepare_pending_group(group_seq)?;
        let pending_group = &mut self.pending_groups[index];
        pending_group.insert_datagram(kypacket_seq, oti, payload_id, data)
    }

    fn next_packet(&self, next_kypacket_seq: u64) -> NextPacket {
        let mut cached_min_instant = None;

        for (pending_group_index, pending_group) in self.pending_groups.iter().enumerate() {
            // Ignore pending groups without config packet
            if !pending_group.config_packet.is_none() {
                if let ConfigPacket::Ready(packet) = &pending_group.config_packet
                    && packet.kypacket_seq == next_kypacket_seq
                {
                    // The config packet is the next expected packet
                    return NextPacket::Ready(PacketRef {
                        pending_group_index,
                        config_packet: true,
                    });
                }

                let datagrams = &pending_group.datagrams;
                if !datagrams.is_empty() {
                    let mut ready = false;
                    if datagrams[0].kypacket_seq == next_kypacket_seq {
                        ready = true;
                    } else {
                        // cached_min_instant is an Option<Option<Instant>>:
                        //  - the first Option indicates if the value is cached
                        //  - the second Option is there is a min instant at
                        //    all (if there are no items at all, there is no min)
                        let min_instant = if let Some(cached) = cached_min_instant {
                            cached
                        } else {
                            let min_instant = self.min_instant();
                            cached_min_instant = Some(min_instant);
                            min_instant
                        };
                        if let Some(min_instant) = min_instant {
                            let deadline =
                                min_instant + VideoUnreliableFecProtocolRecvDriver::MAX_BUFFERING;
                            if deadline <= Instant::now() {
                                ready = true;
                            } else {
                                return NextPacket::Deadline(deadline);
                            }
                        }
                    }
                    if ready {
                        // Send either the datagram or the previous config packet if not sent yet
                        return NextPacket::Ready(PacketRef {
                            pending_group_index,
                            config_packet: pending_group.config_packet.is_ready(),
                        });
                    }
                }
            }
        }

        NextPacket::None
    }

    fn min_instant(&self) -> Option<Instant> {
        // Minimum of all datagrams instants across all pending groups
        self.pending_groups
            .iter()
            .filter_map(|pending_group| {
                pending_group
                    .datagrams
                    .iter()
                    .map(|datagram| datagram.instant)
                    .min()
            })
            .min()
    }

    fn take_next_packet(&mut self, next_kypacket_seq: u64) -> Action {
        match self.next_packet(next_kypacket_seq) {
            NextPacket::None => Action::None,
            NextPacket::Deadline(instant) => Action::Deadline(instant),
            NextPacket::Ready(packet_ref) => {
                let mut fec_stats = std::mem::take(&mut self.retired_stats);
                if packet_ref.pending_group_index > 0 {
                    for pending_group in self.pending_groups.drain(..packet_ref.pending_group_index)
                    {
                        fec_stats.accumulate(pending_group.discarded_fec_stats());
                    }
                }

                let pending_group = &mut self.pending_groups[0];

                assert!(!pending_group.config_packet.is_none());

                if packet_ref.config_packet {
                    assert!(pending_group.config_packet.is_ready());
                    let config_packet = pending_group.config_packet.consume();
                    Action::Packet {
                        kypacket_seq: config_packet.kypacket_seq,
                        packet: config_packet.packet,
                        fec_stats,
                    }
                } else {
                    let datagram = pending_group
                        .datagrams
                        .pop_front()
                        .expect("Expected a pending datagram");
                    fec_stats
                        .accumulate(pending_group.drop_expired_segments(datagram.kypacket_seq));
                    fec_stats.accumulate(datagram.fec_stats);
                    #[cfg(feature = "receiver-timing")]
                    let datagram = {
                        let mut d = datagram;
                        if let Some(timing) = self.timing.as_ref().filter(|t| t.active())
                            && let AVPacket::Media(media) = &mut d.packet
                        {
                            let assembled = d.instant.into_std();
                            media.reception = Some(Box::new(kymux_types::av::VideoReception {
                                sequence: d.kypacket_seq,
                                first: timing.first(d.kypacket_seq).filter(|t| *t <= assembled),
                                assembled,
                                released: assembled,
                                sources: d.fec_stats.source_symbols,
                                missing: d.fec_stats.missing_source_symbols,
                                skipped_total: 0,
                                unrecovered_total: 0,
                                retired_total: self.retired_total,
                                router_drops: timing.drops(),
                            }));
                        }
                        d
                    };
                    Action::Packet {
                        kypacket_seq: datagram.kypacket_seq,
                        packet: datagram.packet,
                        fec_stats,
                    }
                }
            }
        }
    }
}

#[derive(Debug)]
struct PendingGroup {
    group_seq: u64,
    config_packet: ConfigPacket,
    datagrams: VecDeque<DatagramPacket>,
    segments: Vec<DatagramSegments>,
}

impl PendingGroup {
    fn contains(&self, seq: u64) -> bool {
        self.segments
            .binary_search_by_key(&seq, |s| s.kypacket_seq)
            .is_ok()
            || self
                .datagrams
                .binary_search_by_key(&seq, |d| d.kypacket_seq)
                .is_ok()
    }

    fn usage(&self) -> (usize, usize) {
        let mut objects = self.segments.len() + self.datagrams.len();
        let mut bytes = self
            .segments
            .iter()
            .map(|s| fec::reservation(&s.decoder.oti))
            .sum::<usize>()
            + self
                .datagrams
                .iter()
                .map(|d| fec::reservation(&d.oti))
                .sum::<usize>();
        if let ConfigPacket::Ready(StreamPacket {
            packet: AVPacket::Media(media),
            ..
        }) = &self.config_packet
        {
            objects += 1;
            bytes += media.payload.len();
        }
        (objects, bytes)
    }
    fn new(group_seq: u64) -> Self {
        Self {
            group_seq,
            config_packet: ConfigPacket::None,
            datagrams: VecDeque::new(),
            segments: Vec::new(),
        }
    }

    fn insert_datagram(
        &mut self,
        kypacket_seq: u64,
        oti: raptorq::ObjectTransmissionInformation,
        payload_id: raptorq::PayloadId,
        data: Bytes,
    ) -> Result<(), ProtocolError> {
        let index = self
            .datagrams
            .binary_search_by_key(&kypacket_seq, |datagram| datagram.kypacket_seq);
        // If the kypacket having this kypacket_seq is not already re-assembled
        if index.is_err() {
            let index = self.prepare_datagram_segments(kypacket_seq, oti)?;

            let is_complete = {
                let segments = &mut self.segments[index];
                segments.add_packet(oti, payload_id, data)?;
                segments.is_complete()
            };

            if is_complete {
                let segments = self.segments.remove(index);
                let datagram_packet = segments.assemble()?;
                self.insert_datagram_packet(datagram_packet);
            }
        } else if self.datagrams[index.unwrap()].oti != oti {
            return Err(fec::invalid("OTI changed for completed video object"));
        }
        Ok(())
    }

    fn prepare_datagram_segments(
        &mut self,
        kypacket_seq: u64,
        oti: raptorq::ObjectTransmissionInformation,
    ) -> Result<usize, ProtocolError> {
        let index = self
            .segments
            .binary_search_by_key(&kypacket_seq, |segments| segments.kypacket_seq);
        match index {
            Ok(index) => Ok(index),
            Err(index) => {
                let segments = DatagramSegments::new(kypacket_seq, oti)?;
                self.segments.insert(index, segments);
                Ok(index)
            }
        }
    }

    fn drop_expired_segments(&mut self, until_kypacket_seq: u64) -> VideoFecStats {
        let index = self
            .segments
            .binary_search_by_key(&until_kypacket_seq, |segments| segments.kypacket_seq);
        let index = index.unwrap_or_else(|index| index);
        let mut stats = VideoFecStats::default();
        for segments in self.segments.drain(..index) {
            stats.accumulate(segments.fec_stats());
        }
        stats
    }

    fn insert_datagram_packet(&mut self, packet: DatagramPacket) {
        let datagram_index = self
            .datagrams
            .binary_search_by_key(&packet.kypacket_seq, |datagram| datagram.kypacket_seq);
        if let Err(datagram_index) = datagram_index {
            self.datagrams.insert(datagram_index, packet);
        }
        // else it is a duplicate, ignore
    }

    fn discarded_fec_stats(self) -> VideoFecStats {
        let mut stats = VideoFecStats::default();
        for datagram in self.datagrams {
            stats.accumulate(datagram.fec_stats);
        }
        for segments in self.segments {
            stats.accumulate(segments.fec_stats());
        }
        stats
    }
}

#[derive(Debug)]
struct DatagramSegments {
    kypacket_seq: u64,
    decoder: fec::ObjectDecoder,
    assembled: Option<Vec<u8>>,
    created: Instant, // first symbol received
}

impl DatagramSegments {
    fn new(
        kypacket_seq: u64,
        oti: raptorq::ObjectTransmissionInformation,
    ) -> Result<Self, ProtocolError> {
        Ok(Self {
            kypacket_seq,
            decoder: fec::ObjectDecoder::new(oti, fec::MAX_VIDEO_PAYLOAD)?,
            assembled: None,
            created: Instant::now(),
        })
    }

    fn add_packet(
        &mut self,
        oti: raptorq::ObjectTransmissionInformation,
        payload_id: raptorq::PayloadId,
        data: Bytes,
    ) -> Result<(), ProtocolError> {
        self.assembled = self.decoder.decode(oti, payload_id, data)?;
        Ok(())
    }

    fn is_complete(&self) -> bool {
        self.assembled.is_some()
    }

    fn fec_stats(&self) -> VideoFecStats {
        let source_symbols = self
            .decoder
            .oti
            .transfer_length()
            .div_ceil(u64::from(self.decoder.oti.symbol_size()));
        let received_source_symbols = self.decoder.received_sources;
        let missing_source_symbols = source_symbols.saturating_sub(received_source_symbols);
        VideoFecStats {
            source_symbols,
            missing_source_symbols,
            // Count only missing originals, never repair packets or all packets
            // in a failed object. An object reconstructed by RaptorQ has no
            // residual loss regardless of how many originals arrived.
            unrecovered_source_symbols: if self.is_complete() {
                0
            } else {
                missing_source_symbols
            },
        }
    }

    fn assemble(self) -> Result<DatagramPacket, ProtocolError> {
        let fec_stats = self.fec_stats();
        let data = self
            .assembled
            .ok_or_else(|| fec::invalid("incomplete video object"))?;
        let packet = fec::media_packet(data)?;

        Ok(DatagramPacket {
            oti: self.decoder.oti,
            packet,
            kypacket_seq: self.kypacket_seq,
            instant: Instant::now(),
            fec_stats,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn evenly_drop_packet(index: usize, loss_percent: usize) -> bool {
        ((index + 1) * loss_percent) / 100 != (index * loss_percent) / 100
    }

    fn run_raptorq_loss_case(loss_percent: usize) -> (bool, VideoFecStats) {
        let data: Vec<u8> = (0..512 * 1024)
            .map(|index| ((index * 31 + 17) & 0xff) as u8)
            .collect();
        let encoder = raptorq::Encoder::with_defaults(&data, 1280);
        let oti = encoder.get_config();
        let source_symbols = data.len().div_ceil(usize::from(oti.symbol_size()));
        let repair_symbols = ((source_symbols as f32 * 0.3).ceil() as u32).max(2);
        let packets = encoder.get_encoded_packets(repair_symbols);
        let mut segments = DatagramSegments::new(7, oti).unwrap();

        for (index, packet) in packets.into_iter().enumerate() {
            if evenly_drop_packet(index, loss_percent) {
                continue;
            }
            let (payload_id, data) = packet.split();
            segments
                .add_packet(oti, payload_id, Bytes::from(data))
                .unwrap();
            if segments.is_complete() {
                break;
            }
        }

        (segments.is_complete(), segments.fec_stats())
    }

    #[test]
    fn identifies_source_symbols_in_each_raptorq_block() {
        let oti = raptorq::ObjectTransmissionInformation::new(10 * 1280, 1280, 3, 1, 8);

        assert_eq!(fec::source_symbols_for_block(&oti, 0), 4);
        assert_eq!(fec::source_symbols_for_block(&oti, 1), 3);
        assert_eq!(fec::source_symbols_for_block(&oti, 2), 3);
    }

    #[test]
    fn expired_originals_are_counted_once_and_duplicates_do_not_hide_loss() {
        let data = vec![17; 1280 * 20];
        let encoder = raptorq::Encoder::with_defaults(&data, 1280);
        let oti = encoder.get_config();
        let packet = encoder.get_encoded_packets(0).remove(0);
        let (id, bytes) = packet.split();
        let mut group = PendingGroup::new(1);
        for _ in 0..3 {
            group
                .insert_datagram(7, oti, id.clone(), Bytes::copy_from_slice(&bytes))
                .unwrap();
        }
        assert_eq!(group.drop_expired_segments(7).source_symbols, 0);
        let expired = group.drop_expired_segments(8);
        assert_eq!(expired.source_symbols, 20);
        assert_eq!(expired.missing_source_symbols, 19);
        assert_eq!(expired.unrecovered_source_symbols, 19);
        assert_eq!(group.drop_expired_segments(9).source_symbols, 0);
        assert_eq!(group.discarded_fec_stats().unrecovered_source_symbols, 0);
    }

    #[test]
    fn retiring_group_counts_incomplete_objects_without_inventing_wholly_missing_ones() {
        let data = vec![23; 1280 * 20];
        let encoder = raptorq::Encoder::with_defaults(&data, 1280);
        let oti = encoder.get_config();
        let mut group = PendingGroup::new(1);
        for packet in encoder.get_encoded_packets(0).into_iter().take(5) {
            let (id, bytes) = packet.split();
            group
                .insert_datagram(42, oti, id, Bytes::from(bytes))
                .unwrap();
        }
        let stats = group.discarded_fec_stats();
        assert_eq!(stats.source_symbols, 20); // No guessed sizes for sequence gaps.
        assert_eq!(stats.missing_source_symbols, 15);
        assert_eq!(stats.unrecovered_source_symbols, 15);
    }

    #[test]
    fn raptorq_recovers_deterministic_loss_up_to_its_repair_budget() {
        for loss_percent in [0, 5, 10, 15, 20] {
            let (complete, stats) = run_raptorq_loss_case(loss_percent);
            assert!(complete, "RaptorQ did not recover {loss_percent}% loss");
            assert!(stats.source_symbols > 0);
            assert_eq!(stats.unrecovered_source_symbols, 0);
            let measured_percent = stats.missing_source_symbols * 100 / stats.source_symbols;
            assert!(
                measured_percent.abs_diff(loss_percent as u64) <= 1,
                "reported {measured_percent}% for injected {loss_percent}% loss",
            );
        }

        let (complete, stats) = run_raptorq_loss_case(25);
        assert!(
            !complete,
            "25% loss unexpectedly fit within 30% repair overhead"
        );
        assert!(stats.missing_source_symbols > 0);
        assert_eq!(
            stats.unrecovered_source_symbols,
            stats.missing_source_symbols
        );
    }

    /// Valid frame bytes whose pts is its kypacket sequence, so the client side
    /// of the test can tell exactly which frames were forwarded.
    fn frame_bytes(seq: u32) -> Vec<u8> {
        let size = 4000;
        let header = MediaPacketHeader {
            is_config: false,
            is_key: false,
            pts: u64::from(seq),
            size,
        };
        let mut data = header.serialize().to_vec();
        data.extend((0..size).map(|i| (i % 251) as u8));
        data
    }

    fn incomplete_symbol() -> (
        raptorq::ObjectTransmissionInformation,
        raptorq::PayloadId,
        Bytes,
    ) {
        let encoder = raptorq::Encoder::with_defaults(&frame_bytes(1), 1200);
        let (id, data) = encoder.get_encoded_packets(0).remove(0).split();
        (encoder.get_config(), id, Bytes::from(data))
    }

    #[test]
    fn eviction_of_earlier_group_preserves_incoming_group() {
        let (oti, id, data) = incomplete_symbol();
        let mut pending = PendingGroups::new();
        pending
            .insert_datagram(1, 1, oti, id.clone(), data.clone())
            .unwrap();
        for seq in 2..=fec::MAX_PENDING_OBJECTS as u64 {
            pending
                .insert_datagram(2, seq, oti, id.clone(), data.clone())
                .unwrap();
        }
        pending.pending_groups[0].segments[0].created = Instant::now() - Duration::from_millis(100);

        let seq = fec::MAX_PENDING_OBJECTS as u64 + 1;
        pending.insert_datagram(2, seq, oti, id, data).unwrap();
        assert_eq!(pending.pending_groups.len(), 1);
        assert_eq!(pending.pending_groups[0].group_seq, 2);
        assert!(pending.pending_groups[0].contains(seq));
        assert!(
            pending
                .pending_groups
                .iter()
                .map(|group| group.usage().0)
                .sum::<usize>()
                <= fec::MAX_PENDING_OBJECTS
        );
    }

    #[test]
    fn eviction_cannot_insert_into_another_group_at_shifted_index() {
        let (oti, id, data) = incomplete_symbol();
        let mut pending = PendingGroups::new();
        pending
            .insert_datagram(1, 1, oti, id.clone(), data.clone())
            .unwrap();
        for seq in 2..fec::MAX_PENDING_OBJECTS as u64 {
            pending
                .insert_datagram(2, seq, oti, id.clone(), data.clone())
                .unwrap();
        }
        pending
            .insert_datagram(
                3,
                fec::MAX_PENDING_OBJECTS as u64,
                oti,
                id.clone(),
                data.clone(),
            )
            .unwrap();
        pending.pending_groups[0].segments[0].created = Instant::now() - Duration::from_millis(100);

        let seq = fec::MAX_PENDING_OBJECTS as u64 + 1;
        pending.insert_datagram(2, seq, oti, id, data).unwrap();
        assert_eq!(pending.pending_groups.len(), 2);
        assert_eq!(pending.pending_groups[0].group_seq, 2);
        assert!(pending.pending_groups[0].contains(seq));
        assert_eq!(pending.pending_groups[1].group_seq, 3);
        assert!(!pending.pending_groups[1].contains(seq));
        assert!(
            pending
                .pending_groups
                .iter()
                .map(|group| group.usage().0)
                .sum::<usize>()
                <= fec::MAX_PENDING_OBJECTS
        );
    }

    #[test]
    fn admission_does_not_reintroduce_a_sequence_retired_during_eviction() {
        let (oti, id, data) = incomplete_symbol();
        let mut pending = PendingGroups::new();
        for seq in 2..=fec::MAX_PENDING_OBJECTS as u64 + 1 {
            pending
                .insert_datagram(2, seq, oti, id.clone(), data.clone())
                .unwrap();
        }
        pending.pending_groups[0].segments[0].created = Instant::now() - Duration::from_millis(100);

        pending.insert_datagram(1, 1, oti, id, data).unwrap();
        assert_eq!(pending.retired_through, Some(2));
        assert_eq!(pending.pending_groups.len(), 1);
        assert_eq!(pending.pending_groups[0].group_seq, 2);
        assert!(!pending.pending_groups[0].contains(1));
        assert!(!pending.pending_groups[0].contains(2));
        assert!(
            pending
                .pending_groups
                .iter()
                .map(|group| group.usage().0)
                .sum::<usize>()
                <= fec::MAX_PENDING_OBJECTS
        );
    }

    async fn send_frame(
        tx: &mpsc::Sender<Result<RecvMsg, ProtocolError>>,
        group: u32,
        seq: u32,
    ) -> bool {
        let encoder = raptorq::Encoder::with_defaults(&frame_bytes(seq), 1200);
        let oti = encoder.get_config();
        for packet in encoder.get_encoded_packets(2) {
            let mut datagram = vec![0u8; 2];
            datagram.extend(seq.to_be_bytes());
            datagram.extend(group.to_be_bytes());
            datagram.extend(oti.serialize());
            datagram.extend(packet.serialize());
            let msg = DatagramMsg::parse(Bytes::from(datagram)).unwrap();
            if tx.send(Ok(RecvMsg::Datagram(msg))).await.is_err() {
                return false;
            }
        }
        true
    }

    async fn send_config(
        tx: &mpsc::Sender<Result<RecvMsg, ProtocolError>>,
        group: u32,
        seq: u32,
    ) -> bool {
        let packet = AVPacket::Media(MediaPacket::new(
            MediaPacketHeader {
                is_config: true,
                is_key: true,
                pts: u64::from(seq),
                size: 0,
            },
            Bytes::new(),
        ));
        tx.send(Ok(RecvMsg::Stream(StreamMsg {
            packet,
            raw_kypacket_seq: seq,
            raw_group_seq: group,
        })))
        .await
        .is_ok()
    }

    #[tokio::test]
    async fn delayed_config_stall_then_burst_recovers_within_pending_budget() {
        // A keyframe request starts group 2. Its config waits on the reliable
        // stream behind loss recovery while its frames keep arriving as valid
        // FEC datagrams; then the config and a burst arrive together.
        let (tx, rx) = mpsc::channel(16);
        let (client_tx, mut client_rx) = mpsc::channel(16);
        let stats = KyArc::new(KyMutex::new(ProtocolStats::default()));
        let process = tokio::spawn(VideoUnreliableFecProtocolRecvDriver::process(
            rx,
            client_tx,
            stats.clone(),
            #[cfg(feature = "receiver-timing")]
            None,
        ));
        let client = tokio::spawn(async move {
            let mut forwarded = Vec::new();
            while let Some(Ok(AVPacket::Media(media))) = client_rx.recv().await {
                forwarded.push((media.header.is_config, media.header.pts));
            }
            forwarded
        });

        let mut open = send_config(&tx, 1, 0).await;
        for seq in 1..=4 {
            open &= send_frame(&tx, 1, seq).await;
        }
        // The stall: 200 frames of group 2 over about 200 ms, without its config.
        for seq in 6..=205 {
            if !open {
                break;
            }
            open &= send_frame(&tx, 2, seq).await;
            if seq % 20 == 0 {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
        }
        // The burst: the delayed config, then 60 frames back to back.
        open &= send_config(&tx, 2, 5).await;
        for seq in 206..=265 {
            if !open {
                break;
            }
            open &= send_frame(&tx, 2, seq).await;
        }
        drop(tx);

        let result = tokio::time::timeout(Duration::from_secs(10), process)
            .await
            .expect("the receiver must not hang")
            .unwrap();
        let forwarded = client.await.unwrap();
        assert!(
            open,
            "the receiver stopped reading during the stall: {result:?}"
        );
        result.expect("a stall with a delayed config must not end the stream");

        // Config ordering and strictly increasing order are preserved.
        let configs: Vec<u64> = forwarded.iter().filter(|f| f.0).map(|f| f.1).collect();
        assert_eq!(configs, vec![0, 5]);
        assert!(forwarded.windows(2).all(|pair| pair[0].1 < pair[1].1));
        let after_config = forwarded.iter().position(|f| *f == (true, 5)).unwrap();
        assert!(forwarded[..after_config].iter().all(|f| f.1 <= 4));
        assert_eq!(
            forwarded.last(),
            Some(&(false, 265)),
            "the stream recovered"
        );

        // Every kypacket was either forwarded or accounted as lost, and no more
        // than the pending budget was ever held while the config was missing.
        let dropped = stats.lock().dropped_packets.unwrap_or_default();
        assert_eq!(forwarded.len() as u64 + dropped, 266);
        let first_held = forwarded[after_config + 1].1;
        assert!(dropped > 0 && first_held > 6);
        assert!(265 - first_held + 1 < fec::MAX_PENDING_OBJECTS as u64 + 60);
    }
}

#[cfg(test)]
#[path = "video_fec_validation_tests.rs"]
mod validation_tests;
