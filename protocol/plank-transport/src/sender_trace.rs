// SPDX-License-Identifier: AGPL-3.0-or-later
//! Bounded sender diagnostic, flushed once after worker join, never per frame.
use kynet::sender_timing::{Measurements, ns};
use std::{
    io::{BufWriter, Write},
    sync::Mutex,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

const CAPACITY: usize = 8192;
const WINDOW: Duration = Duration::from_secs(120);

#[derive(Default)]
pub(super) struct Trace(Mutex<Option<Buffer>>);

struct Buffer {
    origin: Instant,
    wall_ns: u128,
    rows: Vec<Row>,
    flushed: bool,
    requests: u64,
    first_request: Option<Instant>,
}

pub(super) struct Start {
    at: Instant,
    offset_ns: u64,
    queue_ns: u64,
    requests: u64,
    request_age_ns: u64,
}

pub(super) struct Frame {
    pub number: u64,
    pub key: bool,
    pub bytes: usize,
    pub depth: usize,
    pub wire_bps: u64,
    pub drops: u64,
}

struct Row {
    start: Start,
    frame: Frame,
    send_ns: u64,
    failed: bool,
    measurements: Measurements,
}

impl Trace {
    // Called only after a Host control read succeeds. Match the complete
    // empty PLD1 REQUEST_IDR record from plank_transport_control.h. Never
    // retain a control record or inspect variable-length payloads.
    pub(super) fn control(&self, packet: &[u8]) {
        if packet != b"PLD1\x00\x03\x00\x00" {
            return;
        }
        let mut guard = self.0.lock().unwrap();
        if let Some(buffer) = guard.as_mut()
            && !buffer.flushed
            && buffer.rows.len() < CAPACITY
            && buffer.origin.elapsed() <= WINDOW
        {
            buffer.requests += 1;
            buffer.first_request.get_or_insert_with(Instant::now);
        }
    }

    pub(super) fn begin(&self, enqueued: Instant) -> Option<Start> {
        let mut guard = self.0.lock().unwrap();
        let buffer = guard.get_or_insert_with(|| Buffer {
            origin: Instant::now(),
            wall_ns: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_nanos(),
            rows: Vec::with_capacity(CAPACITY),
            flushed: false,
            requests: 0,
            first_request: None,
        });
        let at = Instant::now();
        if buffer.flushed || buffer.rows.len() == CAPACITY || at - buffer.origin > WINDOW {
            return None;
        }
        Some(Start {
            at,
            offset_ns: ns(at - buffer.origin),
            queue_ns: ns(at - enqueued),
            requests: std::mem::take(&mut buffer.requests),
            request_age_ns: buffer.first_request.take().map_or(0, |t| ns(at - t)),
        })
    }

    pub(super) fn finish(
        &self,
        start: Start,
        frame: Frame,
        failed: bool,
        measurements: Measurements,
    ) {
        let send_ns = ns(start.at.elapsed());
        let mut guard = self.0.lock().unwrap();
        if let Some(buffer) = guard.as_mut()
            && !buffer.flushed
            && buffer.rows.len() < CAPACITY
        {
            buffer.rows.push(Row {
                start,
                frame,
                send_ns,
                failed,
                measurements,
            });
        }
    }

    pub(super) fn flush(&self) {
        let mut guard = self.0.lock().unwrap();
        let Some(buffer) = guard.as_mut() else { return };
        if buffer.flushed {
            return;
        }
        buffer.flushed = true;
        let mut out = BufWriter::new(std::io::stderr().lock());
        let _ = writeln!(
            out,
            "PLANK sender-timing begin wall_unix_ns={} rows={} capacity={} window_s=120 units=ns",
            buffer.wall_ns,
            buffer.rows.len(),
            CAPACITY
        );
        let _ = writeln!(
            out,
            "PLANK sender-timing columns=frame,key,bytes,dequeue_ns,queue_ns,depth,wire_bps,queue_drops,send_ns,fec_total_ns,fec_copy_ns,fec_encoder_ns,fec_repair_ns,quinn_ns,quinn_max_ns,datagrams,datagram_bytes,failed,source_submit_ns,source_datagrams,source_quinn_ns,video_seq,first_release_ns,source_release_ns,quinn_queued,quinn_evictions,quinn_mtu_drops,idr_requests,idr_age_ns"
        );
        for row in buffer.rows.drain(..) {
            let f = row.frame;
            let m = row.measurements;
            let _ = writeln!(
                out,
                "PLANK sender-timing {},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{}",
                f.number,
                u8::from(f.key),
                f.bytes,
                row.start.offset_ns,
                row.start.queue_ns,
                f.depth,
                f.wire_bps,
                f.drops,
                row.send_ns,
                m.fec_total_ns,
                m.fec_copy_ns,
                m.fec_encoder_ns,
                m.fec_repair_ns,
                m.quinn_ns,
                m.quinn_max_ns,
                m.datagrams,
                m.datagram_bytes,
                u8::from(row.failed),
                m.sources_submitted_at.map_or(0, |at| ns(at - row.start.at)),
                m.source_datagrams,
                m.source_quinn_ns,
                m.video_seq,
                m.release.first.get().map_or(0, |at| ns(*at - row.start.at)),
                m.release.last.get().map_or(0, |at| ns(*at - row.start.at)),
                m.queued,
                m.evictions,
                m.mtu_drops,
                row.start.requests,
                row.start.request_age_ns
            );
        }
        let _ = writeln!(out, "PLANK sender-timing end");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn requests_are_counted_once_at_the_next_dequeue() {
        let trace = Trace::default();
        trace.begin(Instant::now()).unwrap();
        trace.control(b"PLD1\x00\x03\x00\x00extra");
        trace.control(b"PLD1\x00\x01\x00\x00");
        trace.control(b"PLD1\x00\x03\x00\x00");
        trace.control(b"PLD1\x00\x03\x00\x00");
        assert_eq!(trace.begin(Instant::now()).unwrap().requests, 2);
        assert_eq!(trace.begin(Instant::now()).unwrap().requests, 0);
    }

    #[test]
    fn bounded_and_expiring() {
        let trace = Trace::default();
        for number in 0..CAPACITY {
            let start = trace.begin(Instant::now()).unwrap();
            trace.finish(
                start,
                Frame {
                    number: number as u64,
                    key: false,
                    bytes: 1,
                    depth: 0,
                    wire_bps: 1,
                    drops: 0,
                },
                false,
                Measurements::default(),
            );
        }
        assert!(trace.begin(Instant::now()).is_none());
        let mut guard = trace.0.lock().unwrap();
        let buffer = guard.as_mut().unwrap();
        buffer.rows.clear();
        buffer.origin -= WINDOW + Duration::from_secs(1);
        drop(guard);
        assert!(trace.begin(Instant::now()).is_none());
    }

    #[tokio::test]
    async fn release_follows_last_reference_even_after_send_returns() {
        use kynet::sender_timing::{mark, measure, update};
        let (held, m) = measure(async {
            update(|m| m.expected_sources = 1);
            let data = mark(bytes::Bytes::from_static(b"test"));
            assert_eq!(data.as_ref(), b"test");
            update(|m| m.datagrams = 1);
            let repair = mark(bytes::Bytes::from_static(b"other"));
            drop(repair);
            data.clone()
        })
        .await;
        assert!(m.release.first.get().is_none());
        drop(held);
        assert!(m.release.first.get().is_some());
        assert_eq!(m.release.first.get(), m.release.last.get());
    }

    #[tokio::test]
    async fn contexts_are_isolated_across_suspension() {
        let first = kynet::sender_timing::measure(async {
            kynet::sender_timing::update(|m| m.datagrams = 7);
            tokio::task::yield_now().await;
            kynet::sender_timing::update(|m| m.datagrams += 1);
            42
        });
        let second = kynet::sender_timing::measure(async {
            kynet::sender_timing::update(|m| m.datagrams = 3);
            tokio::task::yield_now().await;
        });
        let ((answer, a), (_, b)) = tokio::join!(first, second);
        assert_eq!(answer, 42);
        assert_eq!(a.datagrams, 8);
        assert_eq!(b.datagrams, 3);
        assert!(!kynet::sender_timing::active());
        kynet::sender_timing::update(|_| panic!("outside context"));
    }
}
