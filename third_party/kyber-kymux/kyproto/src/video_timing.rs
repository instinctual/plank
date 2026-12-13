// SPDX-License-Identifier: AGPL-3.0-or-later
//! Bounded per-video-endpoint timing. No datagram or media bytes retained.
use std::{
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
    time::Instant,
};

const SLOTS: usize = 256;

#[derive(Clone, Debug, Default)]
pub struct VideoTiming(Arc<Inner>);

#[derive(Debug, Default)]
struct Inner {
    active: AtomicBool,
    drops: AtomicU64,
    first: Mutex<Vec<Option<(u32, Instant)>>>,
}

impl VideoTiming {
    // Called from the single video reader. Counters are connection totals.
    pub fn set_active(&self, active: bool) {
        if self.active() != active {
            let mut first = self.0.first.lock().unwrap();
            first.clear();
            if active {
                first.resize(SLOTS, None);
            }
            self.0.active.store(active, Ordering::Release);
        }
    }

    pub(crate) fn active(&self) -> bool {
        self.0.active.load(Ordering::Acquire)
    }

    pub(crate) fn observe(&self, datagram: &[u8]) {
        if !self.active() {
            return;
        }
        // Two-byte router endpoint followed by the raw KyPacket sequence.
        let Some(raw) = datagram.get(2..6) else {
            return;
        };
        let seq = u32::from_be_bytes(raw.try_into().unwrap());
        let mut first = self.0.first.lock().unwrap();
        if let Some(slot) = first.get_mut(seq as usize % SLOTS) {
            if let Some((old, _)) = *slot {
                // Keep the earliest stamp and ignore stale repairs after wrap.
                if seq.wrapping_sub(old) as i32 <= 0 {
                    return;
                }
            }
            *slot = Some((seq, Instant::now()));
        }
    }

    pub(crate) fn first(&self, seq: u64) -> Option<Instant> {
        let first = self.0.first.lock().unwrap();
        let (id, at) = (*first.get(seq as usize % SLOTS)?)?;
        (id == seq as u32).then_some(at)
    }

    pub(crate) fn dropped(&self) {
        self.0.drops.fetch_add(1, Ordering::Relaxed);
    }

    pub(crate) fn drops(&self) -> u64 {
        self.0.drops.load(Ordering::Relaxed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn first_stamp_is_bounded_and_session_local() {
        let t = VideoTiming::default();
        let push = |seq: u32| t.observe(&[&[0u8, 0][..], &seq.to_be_bytes()].concat());
        push(1);
        assert!(t.first(1).is_none());
        t.set_active(true);
        t.observe(&[0; 5]);
        push(1);
        let at = t.first(1).unwrap();
        push(1);
        assert_eq!(t.first(1), Some(at));
        push(257);
        push(1);
        assert!(t.first(1).is_none());
        assert!(t.first(257).is_some());
        t.set_active(false);
        t.set_active(true);
        assert!(t.first(257).is_none());
    }
}
