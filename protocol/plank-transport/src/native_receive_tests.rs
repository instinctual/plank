// SPDX-License-Identifier: AGPL-3.0-or-later

use super::*;
use std::cell::RefCell;
use std::sync::Barrier;
use std::task::{Context as TaskContext, Poll, Waker};

#[tokio::test]
async fn reliable_input_bursts_wait_for_capacity_without_losing_transitions() {
    let endpoint = endpoint(Lane::Input);
    for tag in 0..INPUT_RECEIVE_CAPACITY as u64 {
        push(Lane::Input, &endpoint.shared, tag);
    }
    let packet = InputPacket {
        type_: 42,
        payload: payload(INPUT_RECEIVE_CAPACITY as u64),
    };
    let mut pending = std::pin::pin!(push_input_receive(&endpoint.shared, packet));
    let mut cx = TaskContext::from_waker(Waker::noop());
    assert!(matches!(pending.as_mut().poll(&mut cx), Poll::Pending));
    assert_eq!(endpoint.shared.state(), EndpointState::Ready);

    // A size query must not free a slot or discard a held tip/button report.
    let mut size = 0;
    assert_eq!(
        receive(Lane::Input, &endpoint, ptr::null_mut(), 0, &mut size, 0),
        PLANK_TRANSPORT_ERROR_BUFFER_TOO_SMALL
    );
    assert!(matches!(pending.as_mut().poll(&mut cx), Poll::Pending));
    assert_eq!(read_tag(Lane::Input, &endpoint).unwrap(), 0);
    pending.await.unwrap();
    for tag in 1..=INPUT_RECEIVE_CAPACITY as u64 {
        assert_eq!(read_tag(Lane::Input, &endpoint).unwrap(), tag);
    }
    assert_eq!(
        endpoint
            .shared
            .stats
            .input_packets_received
            .load(Ordering::Relaxed),
        1
    );
}

#[tokio::test]
async fn full_input_queue_wait_is_cancelled_on_shutdown() {
    let endpoint = endpoint(Lane::Input);
    for tag in 0..INPUT_RECEIVE_CAPACITY as u64 {
        push(Lane::Input, &endpoint.shared, tag);
    }
    let mut pending = std::pin::pin!(push_input_receive(
        &endpoint.shared,
        InputPacket {
            type_: 42,
            payload: payload(999)
        }
    ));
    let mut cx = TaskContext::from_waker(Waker::noop());
    assert!(matches!(pending.as_mut().poll(&mut cx), Poll::Pending));
    endpoint.shared.stop.store(true, Ordering::Release);
    endpoint.shared.notify_all();
    assert!(matches!(
        pending.as_mut().poll(&mut cx),
        Poll::Ready(Ok(()))
    ));
    assert_eq!(
        endpoint.shared.queues.lock().unwrap().input_receive.len(),
        INPUT_RECEIVE_CAPACITY
    );
}

#[tokio::test]
async fn permanently_stalled_input_consumer_has_a_deadline() {
    let endpoint = endpoint(Lane::Input);
    for tag in 0..INPUT_RECEIVE_CAPACITY as u64 {
        push(Lane::Input, &endpoint.shared, tag);
    }
    let result = tokio::time::timeout(
        Duration::from_secs(4),
        push_input_receive(
            &endpoint.shared,
            InputPacket {
                type_: 42,
                payload: payload(999),
            },
        ),
    )
    .await
    .unwrap();
    assert!(result.unwrap_err().to_string().contains("consumer stalled"));
    assert_eq!(
        endpoint.shared.queues.lock().unwrap().input_receive.len(),
        INPUT_RECEIVE_CAPACITY
    );
}

thread_local! {
    // Per-thread, one-shot injection; other tests and nested receives cannot
    // accidentally run this callback. Compiled out of the production library.
    static BEFORE_COPY: RefCell<Option<Box<dyn FnOnce()>>> = const { RefCell::new(None) };
}

pub(super) fn before_copy() {
    let hook = BEFORE_COPY.with_borrow_mut(Option::take);
    if let Some(hook) = hook {
        hook();
    }
}

fn interleave_before_copy(hook: impl FnOnce() + 'static, receive: impl FnOnce()) {
    struct ResetHook;
    impl Drop for ResetHook {
        fn drop(&mut self) {
            BEFORE_COPY.with_borrow_mut(|hook| *hook = None);
        }
    }
    let _reset = ResetHook;
    BEFORE_COPY.with_borrow_mut(|slot| {
        assert!(slot.is_none());
        *slot = Some(Box::new(hook));
    });
    receive();
    assert!(
        BEFORE_COPY.with_borrow(|slot| slot.is_none()),
        "copy hook did not run"
    );
}

#[derive(Clone, Copy, Debug)]
enum Lane {
    Video,
    Audio,
    Input,
}

const PAYLOAD_SIZE: usize = 4096;
const SENTINEL: u32 = 0xfeed;

fn endpoint(lane: Lane) -> PlankTransportNativeEndpoint {
    let shared = Arc::new(NativeShared::new(false, 150_000_000));
    shared.set_state(EndpointState::Ready);
    // No worker/network is started: use the real synchronous C receive entry
    // points with queues filled by the production video/audio producer helpers.
    PlankTransportNativeEndpoint {
        config: EndpointConfig::Client {
            remote_address: "127.0.0.1:28989".parse().unwrap(),
            server_name: "localhost".into(),
            certificate_sha256: None,
            session_token: "test-only".into(),

            options: super::super::RuntimeOptions {
                handshake_timeout: Duration::from_secs(5),
                idle_timeout: Duration::from_secs(5),
                keep_alive_interval: Duration::from_secs(1),
                max_udp_payload_size: None,
                initial_video_bitrate_bps: 150_000_000,
            },
        },
        mode: if matches!(lane, Lane::Input) { 1 } else { 2 },
        shared,
        worker: Mutex::new(None),
    }
}

#[cfg(feature = "receiver-timing")]
#[test]
fn timed_copy_preserves_metadata_on_retry_and_clears_stale_samples() {
    let mut endpoint = endpoint(Lane::Video);
    let state = kyproto::video_timing::VideoTiming::default();
    endpoint.shared.video_timing.set(state).unwrap();
    let now = Instant::now();
    push_video_receive(
        &endpoint.shared,
        NativeVideoFrame {
            codec: VIDEO_CODEC_HEVC,
            flags: VIDEO_FLAG_KEY,
            frame_number: 42,
            pts: 1000,
            host_processing_latency: 10,
            payload: payload(42),
            timing: Some((
                Box::new(kymux_types::av::VideoReception {
                    sequence: 43,
                    first: Some(now - Duration::from_millis(12)),
                    assembled: now - Duration::from_millis(8),
                    released: now - Duration::from_millis(2),
                    sources: 18,
                    missing: 2,
                    skipped_total: 3,
                    unrecovered_total: 5,
                    retired_total: 1,
                    router_drops: 4,
                }),
                now,
            )),
        },
    );
    let mut bytes = [0u8; PAYLOAD_SIZE];
    let mut info = unsafe { std::mem::zeroed() };
    let mut timing = PlankTransportVideoTiming {
        sources: 99,
        ..Default::default()
    };
    let mut size = 0;
    let mut read = |cap, out| unsafe {
        plank_transport_native_video_receive_timed(
            &mut endpoint,
            &mut info,
            bytes.as_mut_ptr(),
            cap,
            &mut size,
            0,
            out,
        )
    };
    assert_eq!(read(1, &mut timing), PLANK_TRANSPORT_ERROR_BUFFER_TOO_SMALL);
    assert_eq!(timing.sources, 99);
    assert_eq!(read(PAYLOAD_SIZE, &mut timing), PLANK_TRANSPORT_OK);
    assert_eq!(
        (timing.video_seq, timing.sources, timing.missing),
        (43, 18, 2)
    );
    assert_eq!(timing.first_age_ns - timing.assembled_age_ns, 4_000_000);
    assert_eq!(timing.assembled_age_ns - timing.released_age_ns, 6_000_000);
    assert_eq!(timing.released_age_ns - timing.native_age_ns, 2_000_000);
    assert_eq!(info.frame_number, 42);
    push(Lane::Video, &endpoint.shared, 43);
    let result = unsafe {
        plank_transport_native_video_receive_timed(
            &mut endpoint,
            &mut info,
            bytes.as_mut_ptr(),
            PAYLOAD_SIZE,
            &mut size,
            0,
            &mut timing,
        )
    };
    assert_eq!(result, PLANK_TRANSPORT_OK);
    assert_eq!(timing.sources, 0);
    assert_eq!(timing.video_seq, 0);
}

fn payload(tag: u64) -> Bytes {
    let mut bytes = vec![tag as u8; PAYLOAD_SIZE];
    bytes[..8].copy_from_slice(&tag.to_be_bytes());
    bytes.into()
}

fn push(lane: Lane, shared: &NativeShared, tag: u64) {
    match lane {
        Lane::Video => push_video_receive(
            shared,
            NativeVideoFrame {
                #[cfg(feature = "receiver-timing")]
                timing: None,
                codec: VIDEO_CODEC_HEVC,
                flags: VIDEO_FLAG_KEY,
                frame_number: tag,
                pts: tag * 1000,
                host_processing_latency: 123,
                payload: payload(tag),
            },
        ),
        Lane::Audio => push_audio_receive(
            shared,
            NativeAudioPacket {
                pts: tag * 1000,
                frame_samples: 960,
                missing_samples: 0,
                payload: payload(tag),
            },
        ),
        Lane::Input => {
            let mut queues = shared.queues.lock().unwrap();
            assert!(queues.input_receive.len() < INPUT_RECEIVE_CAPACITY);
            queues.input_receive.push_back(NativeInputPacket {
                type_: 42,
                payload: payload(tag),
            });
            drop(queues);
            shared.input_receive_changed.notify_one();
        }
    }
}

fn receive(
    lane: Lane,
    endpoint: &PlankTransportNativeEndpoint,
    output: *mut u8,
    capacity: usize,
    size: &mut usize,
    timeout_ms: u32,
) -> i32 {
    let endpoint = ptr::from_ref(endpoint).cast_mut();
    match lane {
        Lane::Video => {
            let mut info: PlankTransportNativeVideoFrameInfo = unsafe { std::mem::zeroed() };
            info.struct_size = SENTINEL;
            let result = unsafe {
                plank_transport_native_video_receive(
                    endpoint, &mut info, output, capacity, size, timeout_ms,
                )
            };
            if result == PLANK_TRANSPORT_OK {
                let tag = u64::from_be_bytes(
                    unsafe { std::slice::from_raw_parts(output, 8) }
                        .try_into()
                        .unwrap(),
                );
                assert_eq!(info.struct_size as usize, std::mem::size_of_val(&info));
                assert_eq!(info.codec, VIDEO_CODEC_HEVC);
                assert_eq!(info.flags, VIDEO_FLAG_KEY);
                assert_eq!(info.frame_number, tag);
                assert_eq!(info.pts, tag * 1000);
                assert_eq!(info.host_processing_latency, 123);
                assert_eq!(info.reserved, 0);
                assert_eq!(info.reserved2, [0; 6]);
            } else {
                assert_eq!(info.struct_size, SENTINEL);
            }
            result
        }
        Lane::Audio => {
            let mut info: PlankTransportNativeAudioPacketInfo = unsafe { std::mem::zeroed() };
            info.struct_size = SENTINEL;
            let result = unsafe {
                plank_transport_native_audio_receive(
                    endpoint, &mut info, output, capacity, size, timeout_ms,
                )
            };
            if result == PLANK_TRANSPORT_OK {
                let tag = u64::from_be_bytes(
                    unsafe { std::slice::from_raw_parts(output, 8) }
                        .try_into()
                        .unwrap(),
                );
                assert_eq!(info.struct_size as usize, std::mem::size_of_val(&info));
                assert_eq!(info.pts, tag * 1000);
                assert_eq!(info.frame_samples, 960);
                assert_eq!(info.missing_samples, 0);
                assert_eq!(info.reserved, 0);
                assert_eq!(info.reserved2, 0);
            } else {
                assert_eq!(info.struct_size, SENTINEL);
            }
            result
        }
        Lane::Input => {
            let mut type_ = 255;
            let result = unsafe {
                plank_transport_native_input_receive(
                    endpoint, &mut type_, output, capacity, size, timeout_ms,
                )
            };
            assert_eq!(
                type_,
                if result == PLANK_TRANSPORT_OK {
                    42
                } else {
                    255
                }
            );
            result
        }
    }
}

fn read_tag(lane: Lane, endpoint: &PlankTransportNativeEndpoint) -> Result<u64, i32> {
    // Canary bytes after the exact advertised capacity must remain untouched.
    let mut output = vec![0x5a; PAYLOAD_SIZE + 16];
    let mut size = 0;
    let result = receive(
        lane,
        endpoint,
        output.as_mut_ptr(),
        PAYLOAD_SIZE,
        &mut size,
        0,
    );
    if result != PLANK_TRANSPORT_OK {
        return Err(result);
    }
    assert_eq!(size, PAYLOAD_SIZE);
    assert_eq!(&output[PAYLOAD_SIZE..], &[0x5a; 16]);
    let tag = u64::from_be_bytes(output[..8].try_into().unwrap());
    assert!(output[8..size].iter().all(|&value| value == tag as u8));
    Ok(tag)
}

fn capacity(lane: Lane) -> usize {
    match lane {
        Lane::Video => VIDEO_RECEIVE_CAPACITY,
        Lane::Audio => AUDIO_RECEIVE_CAPACITY,
        Lane::Input => INPUT_RECEIVE_CAPACITY,
    }
}

fn check_overflow_during_copy(lane: Lane) {
    let endpoint = endpoint(lane);
    let capacity = capacity(lane) as u64;
    for tag in 0..capacity {
        push(lane, &endpoint.shared, tag);
    }
    let shared = endpoint.shared.clone();
    interleave_before_copy(
        move || {
            // This is the actual C ABI call after claiming, before payload copy.
            // Prove it is not holding the shared lock during the large copy.
            drop(
                shared
                    .queues
                    .try_lock()
                    .expect("copy must run outside queue lock"),
            );
            push(lane, &shared, capacity);
            push(lane, &shared, capacity + 1);
        },
        || assert_eq!(read_tag(lane, &endpoint), Ok(0)),
    );

    let drops = match lane {
        Lane::Video => endpoint
            .shared
            .stats
            .video_receive_drops
            .load(Ordering::Relaxed),
        Lane::Audio => endpoint
            .shared
            .stats
            .audio_receive_drops
            .load(Ordering::Relaxed),
        Lane::Input => unreachable!(),
    };
    // 0 belongs to the receiver; only 1 was overflow-evicted. Nothing may
    // remove 2 after the copy, and all remaining payloads/metadata stay paired.
    assert_eq!(drops, 1);
    for tag in 2..capacity + 2 {
        assert_eq!(read_tag(lane, &endpoint), Ok(tag));
    }
    assert_eq!(read_tag(lane, &endpoint), Err(PLANK_TRANSPORT_TIMEOUT));
}

#[test]
fn video_overflow_during_copy_does_not_evict_another_frame() {
    check_overflow_during_copy(Lane::Video);
}

#[test]
fn audio_overflow_during_copy_does_not_evict_another_packet() {
    check_overflow_during_copy(Lane::Audio);
}

#[test]
fn short_and_invalid_receive_buffers_leave_the_item_queued() {
    for lane in [Lane::Video, Lane::Audio, Lane::Input] {
        let endpoint = endpoint(lane);
        push(lane, &endpoint.shared, 7);
        push(lane, &endpoint.shared, 8);
        let mut output = [0x5a; 32];
        let mut size = 0;
        for capacity in [0, output.len()] {
            assert_eq!(
                receive(lane, &endpoint, output.as_mut_ptr(), capacity, &mut size, 0),
                PLANK_TRANSPORT_ERROR_BUFFER_TOO_SMALL
            );
            assert_eq!(size, PAYLOAD_SIZE);
            assert_eq!(output, [0x5a; 32]);
        }
        assert_eq!(
            receive(lane, &endpoint, ptr::null_mut(), 0, &mut size, 0),
            PLANK_TRANSPORT_ERROR_BUFFER_TOO_SMALL
        );
        assert_eq!(size, PAYLOAD_SIZE);
        assert_eq!(
            receive(lane, &endpoint, ptr::null_mut(), PAYLOAD_SIZE, &mut size, 0),
            PLANK_TRANSPORT_ERROR_INVALID_ARGUMENT
        );
        assert_eq!(size, PAYLOAD_SIZE);
        assert_eq!(read_tag(lane, &endpoint), Ok(7));
        assert_eq!(read_tag(lane, &endpoint), Ok(8));
        assert_eq!(read_tag(lane, &endpoint), Err(PLANK_TRANSPORT_TIMEOUT));
    }
}

#[test]
fn overlapping_receivers_claim_distinct_items_before_copying() {
    for lane in [Lane::Video, Lane::Audio, Lane::Input] {
        let endpoint = Arc::new(endpoint(lane));
        push(lane, &endpoint.shared, 0);
        push(lane, &endpoint.shared, 1);
        push(lane, &endpoint.shared, 2);
        let other_reader = endpoint.clone();
        interleave_before_copy(
            move || {
                assert_eq!(read_tag(lane, &other_reader), Ok(1));
            },
            || assert_eq!(read_tag(lane, &endpoint), Ok(0)),
        );
        assert_eq!(read_tag(lane, &endpoint), Ok(2));
        assert_eq!(read_tag(lane, &endpoint), Err(PLANK_TRANSPORT_TIMEOUT));
    }
}

#[test]
fn concurrent_readers_return_every_queued_item_exactly_once() {
    for lane in [Lane::Video, Lane::Audio, Lane::Input] {
        for _ in 0..20 {
            let endpoint = Arc::new(endpoint(lane));
            for tag in 0..capacity(lane) as u64 {
                push(lane, &endpoint.shared, tag);
            }
            let start = Arc::new(Barrier::new(4));
            let mut readers = Vec::new();
            for _ in 0..4 {
                let endpoint = endpoint.clone();
                let start = start.clone();
                readers.push(std::thread::spawn(move || {
                    start.wait();
                    let mut tags = Vec::new();
                    loop {
                        match read_tag(lane, &endpoint) {
                            Ok(tag) => tags.push(tag),
                            Err(PLANK_TRANSPORT_TIMEOUT) => break,
                            Err(result) => panic!("receive failed: {result}"),
                        }
                    }
                    tags
                }));
            }
            let mut tags: Vec<u64> = readers
                .into_iter()
                .flat_map(|reader| reader.join().unwrap())
                .collect();
            tags.sort_unstable();
            assert_eq!(tags, (0..capacity(lane) as u64).collect::<Vec<_>>());
        }
    }
}

#[test]
fn audio_hole_can_be_claimed_without_a_payload_buffer() {
    let mut endpoint = endpoint(Lane::Audio);
    push_audio_receive(
        &endpoint.shared,
        NativeAudioPacket {
            pts: 0,
            frame_samples: 960,
            missing_samples: 1920,
            payload: Bytes::new(),
        },
    );
    push(Lane::Audio, &endpoint.shared, 3);
    let mut info: PlankTransportNativeAudioPacketInfo = unsafe { std::mem::zeroed() };
    let mut size = usize::MAX;
    assert_eq!(
        unsafe {
            plank_transport_native_audio_receive(
                &mut endpoint,
                &mut info,
                ptr::null_mut(),
                0,
                &mut size,
                0,
            )
        },
        PLANK_TRANSPORT_OK
    );
    assert_eq!(size, 0);
    assert_eq!(info.frame_samples, 960);
    assert_eq!(info.missing_samples, 1920);
    assert_eq!(info.pts, 0);
    assert_eq!(read_tag(Lane::Audio, &endpoint), Ok(3));
    assert_eq!(
        read_tag(Lane::Audio, &endpoint),
        Err(PLANK_TRANSPORT_TIMEOUT)
    );
}

#[test]
fn empty_receive_timeout_and_failed_queue_drain_are_preserved() {
    for lane in [Lane::Video, Lane::Audio, Lane::Input] {
        let endpoint = endpoint(lane);
        let mut output = [0x5a; 32];
        let mut size = SENTINEL as usize;
        assert_eq!(
            receive(
                lane,
                &endpoint,
                output.as_mut_ptr(),
                output.len(),
                &mut size,
                2
            ),
            PLANK_TRANSPORT_TIMEOUT
        );
        assert_eq!(output, [0x5a; 32]);
        assert_eq!(size, SENTINEL as usize);
        push(lane, &endpoint.shared, 1);
        endpoint.shared.fail("test peer closed");
        assert_eq!(read_tag(lane, &endpoint), Ok(1));
        assert_eq!(
            read_tag(lane, &endpoint),
            Err(PLANK_TRANSPORT_ERROR_RUNTIME)
        );
    }
}
