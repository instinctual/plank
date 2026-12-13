// SPDX-License-Identifier: AGPL-3.0-or-later
//! Opt-in, numeric-only diagnostic context. No logging, wire or pacing changes.
//! Scoped to a polled send future, not a worker thread: other streams cannot
//! contribute while this future is suspended. Disabled in ordinary builds.
use bytes::Bytes;
use std::{
    cell::RefCell,
    future::Future,
    sync::{Arc, OnceLock},
    time::{Duration, Instant},
};

// These marks mean Quinn released the original Bytes. Packing into a QUIC
// packet and discarding a datagram both release it. Neither proves UDP egress.
#[derive(Debug, Default)]
pub struct Release {
    pub first: OnceLock<Instant>,
    pub last: OnceLock<Instant>,
}

struct Marked {
    data: Bytes,
    marks: Arc<Release>,
    first: bool,
    last: bool,
}

impl AsRef<[u8]> for Marked {
    fn as_ref(&self) -> &[u8] {
        &self.data
    }
}

impl Drop for Marked {
    fn drop(&mut self) {
        let at = Instant::now();
        if self.first {
            let _ = self.marks.first.set(at);
        }
        if self.last {
            let _ = self.marks.last.set(at);
        }
    }
}

pub fn mark(data: Bytes) -> Bytes {
    let mut marker = None;
    update(|m| {
        if m.expected_sources != 0 {
            let first = m.datagrams == 0;
            let last = m.datagrams + 1 == m.expected_sources;
            if first || last {
                marker = Some((m.release.clone(), first, last));
            }
        }
    });
    match marker {
        Some((marks, first, last)) => Bytes::from_owner(Marked {
            data,
            marks,
            first,
            last,
        }),
        None => data,
    }
}

#[derive(Clone, Debug, Default)]
pub struct Measurements {
    pub video_seq: u32,
    pub expected_sources: u64,
    pub release: Arc<Release>,
    pub queued: u64,
    pub evictions: u64,
    pub mtu_drops: u64,
    pub fec_total_ns: u64,
    pub fec_copy_ns: u64,
    pub fec_encoder_ns: u64,
    pub fec_repair_ns: u64,
    pub quinn_ns: u64,
    pub quinn_max_ns: u64,
    pub datagrams: u64,
    pub datagram_bytes: u64,
    /// One video object per measurement. Snapshot before building repairs.
    pub sources_submitted_at: Option<Instant>,
    pub source_datagrams: u64,
    pub source_quinn_ns: u64,
}

tokio::task_local! {
    static CURRENT: RefCell<Measurements>;
}

pub fn ns(duration: Duration) -> u64 {
    duration.as_nanos().min(u64::MAX as u128) as u64
}

pub fn active() -> bool {
    CURRENT.try_with(|_| ()).is_ok()
}

pub fn update(f: impl FnOnce(&mut Measurements)) {
    let _ = CURRENT.try_with(|value| f(&mut value.borrow_mut()));
}

pub async fn measure<F: Future>(future: F) -> (F::Output, Measurements) {
    CURRENT
        .scope(RefCell::new(Measurements::default()), async {
            let output = future.await;
            (output, CURRENT.with(|value| value.take()))
        })
        .await
}
