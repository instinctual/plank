/* SPDX-License-Identifier: AGPL-3.0-or-later */

#ifndef PLANK_TRANSPORT_H
#define PLANK_TRANSPORT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PLANK_TRANSPORT_ABI_VERSION 14u

typedef struct PlankTransportNativeEndpoint PlankTransportNativeEndpoint;

typedef enum PlankTransportMode {
    PLANK_TRANSPORT_MODE_SERVER = 1,
    PLANK_TRANSPORT_MODE_CLIENT = 2,
} PlankTransportMode;

typedef enum PlankTransportState {
    PLANK_TRANSPORT_STATE_INVALID = 0,
    PLANK_TRANSPORT_STATE_IDLE = 1,
    PLANK_TRANSPORT_STATE_STARTING = 2,
    PLANK_TRANSPORT_STATE_PEER_VALIDATION = 3,
    PLANK_TRANSPORT_STATE_READY = 5,
    PLANK_TRANSPORT_STATE_STOPPING = 6,
    PLANK_TRANSPORT_STATE_STOPPED = 7,
    PLANK_TRANSPORT_STATE_FAILED = 8,
} PlankTransportState;

typedef enum PlankTransportResult {
    PLANK_TRANSPORT_OK = 0,
    PLANK_TRANSPORT_TIMEOUT = 1,
    PLANK_TRANSPORT_DROPPED = 2,
    PLANK_TRANSPORT_ERROR_INVALID_ARGUMENT = -1,
    PLANK_TRANSPORT_ERROR_INVALID_STATE = -2,
    PLANK_TRANSPORT_ERROR_RUNTIME = -3,
    PLANK_TRANSPORT_ERROR_PANIC = -4,
    PLANK_TRANSPORT_ERROR_BUFFER_TOO_SMALL = -5,
} PlankTransportResult;

/*
 * Strings are copied during plank_transport_native_endpoint_create() and need only
 * remain valid for that call. Server mode requires bind_address,
 * certificate_path, private_key_path, and session_token. Client mode requires
 * remote_address, server_name, and session_token. A non-NULL
 * certificate_sha256 selects exact-fingerprint validation. NULL selects the
 * explicit PLANK certificate-profile validation workflow documented
 * with plank_transport_native_endpoint_peer_certificate().
 */
typedef struct PlankTransportConfig {
    uint32_t struct_size;
    uint32_t abi_version;
    uint32_t mode;
    uint32_t handshake_timeout_ms;
    uint32_t idle_timeout_ms;
    uint32_t keep_alive_interval_ms;
    /*
     * Maximum complete QUIC UDP payload, excluding outer IP/UDP headers.
     * Zero retains Quinn's default path policy. A nonzero value also limits
     * the peer through QUIC's max_udp_payload_size transport parameter.
     */
    uint32_t max_udp_payload_size;
    /*
     * Initial server-side video encoder target in kilobits per second. This
     * drives the FEC-inclusive native transport budget. Zero is valid for a
     * receive-only client endpoint.
     */
    uint32_t initial_video_bitrate_kbps;
    const char *bind_address;
    const char *remote_address;
    const char *server_name;
    const char *certificate_path;
    const char *private_key_path;
    const char *certificate_sha256;
    const char *session_token;
} PlankTransportConfig;

#define PLANK_TRANSPORT_NATIVE_VIDEO_CODEC_H264 0x48323634u
#define PLANK_TRANSPORT_NATIVE_VIDEO_CODEC_HEVC 0x48455643u
#define PLANK_TRANSPORT_NATIVE_VIDEO_FLAG_KEY 0x00000001u

typedef struct PlankTransportNativeVideoFrameInfo {
    uint32_t struct_size;
    uint32_t codec;
    uint32_t flags;
    uint32_t reserved;
    uint64_t frame_number;
    uint64_t pts;
    uint16_t host_processing_latency;
    uint8_t reserved2[6];
} PlankTransportNativeVideoFrameInfo;

typedef struct PlankTransportNativeAudioPacketInfo {
    uint32_t struct_size;
    uint16_t frame_samples;
    uint16_t reserved;
    uint32_t missing_samples;
    uint32_t reserved2;
    uint64_t pts;
} PlankTransportNativeAudioPacketInfo;

typedef struct PlankTransportNativeStats {
    uint32_t struct_size;
    uint64_t video_frames_sent;
    uint64_t video_bytes_sent;
    uint64_t video_frames_received;
    uint64_t video_bytes_received;
    uint64_t video_send_drops;
    uint64_t video_receive_drops;
    uint64_t audio_packets_sent;
    uint64_t audio_bytes_sent;
    uint64_t audio_packets_received;
    uint64_t audio_bytes_received;
    uint64_t audio_send_drops;
    uint64_t audio_receive_drops;
    uint64_t input_packets_sent;
    uint64_t input_packets_received;
    uint64_t data_packets_sent;
    uint64_t data_packets_received;
    uint64_t quic_rtt_us;
    uint64_t quic_packets_lost;
    uint64_t kyproto_packets_dropped;
    uint64_t video_fec_source_symbols;
    uint64_t video_fec_source_symbols_missing;
    /* Missing originals in expired, unreconstructed FEC objects; not frame gaps. */
    uint64_t video_fec_source_symbols_unrecovered;
} PlankTransportNativeStats;

uint32_t plank_transport_abi_version(void);

/*
 * KyProto-native complete-frame API. This deliberately bypasses the legacy
 * GameStream RTP, AES, Reed-Solomon, packetization, and depacketization path.
 * The Host submits complete encoded Annex-B frames and raw Opus packets;
 * KyProto owns packetization, RaptorQ, ordering, and reconstruction.
 */
int32_t plank_transport_native_endpoint_create(
        const PlankTransportConfig *config,
        PlankTransportNativeEndpoint **endpoint_out);
int32_t plank_transport_native_endpoint_start(
        PlankTransportNativeEndpoint *endpoint);
int32_t plank_transport_native_endpoint_wait_ready(
        PlankTransportNativeEndpoint *endpoint, uint32_t timeout_ms);
uint32_t plank_transport_native_endpoint_state(
        const PlankTransportNativeEndpoint *endpoint);
/* Per-socket kernel receive limit, available once READY. Values are bytes;
 * OS-reported SO_RCVBUF includes Linux's doubled bookkeeping allowance.
 * Does not change the wire protocol or any existing ABI structure. */
int32_t plank_transport_native_endpoint_udp_receive_buffer(
        const PlankTransportNativeEndpoint *endpoint,
        uint64_t *requested_bytes, uint64_t *os_reported_bytes);
#ifdef __linux__
/* Linux SO_SNDBUF target and readback, in bytes. The readback includes
 * kernel accounting. Returns TIMEOUT if no reading is available. */
int32_t plank_transport_native_endpoint_udp_send_buffer(
        const PlankTransportNativeEndpoint *endpoint,
        uint64_t *requested_bytes, uint64_t *os_reported_bytes);
#endif

/*
 * A Client config with certificate_sha256 == NULL pauses in PEER_VALIDATION.
 * The caller must validate this DER leaf certificate against the
 * PLANK certificate profile, then explicitly approve it. No native
 * application queue is active before approval. Exact-fingerprint Client
 * configs retain automatic validation and proceed directly to READY.
 */
int32_t plank_transport_native_endpoint_peer_certificate(
        const PlankTransportNativeEndpoint *endpoint,
        uint8_t *certificate, size_t certificate_capacity,
        size_t *certificate_size_out);
int32_t plank_transport_native_endpoint_approve_peer_certificate(
        PlankTransportNativeEndpoint *endpoint);

int32_t plank_transport_native_video_send(
        PlankTransportNativeEndpoint *endpoint,
        const PlankTransportNativeVideoFrameInfo *info,
        const uint8_t *payload, size_t payload_size);
/* Update the live video target and peak-inclusive native transport budget. */
int32_t plank_transport_native_set_video_bitrate(
        PlankTransportNativeEndpoint *endpoint, uint32_t bitrate_kbps,
        uint32_t peak_bitrate_kbps);
/* Native video/audio/input receives validate output storage and claim exactly
 * one queued item atomically, then copy its payload outside the queue lock.
 * BUFFER_TOO_SMALL reports the required size without consuming the item;
 * metadata is written only on OK. A later video/audio overflow may still
 * evict an unclaimed item before a caller retries with a larger buffer. */
int32_t plank_transport_native_video_receive(
        PlankTransportNativeEndpoint *endpoint,
        PlankTransportNativeVideoFrameInfo *info,
        uint8_t *payload, size_t payload_capacity,
        size_t *payload_size_out, uint32_t timeout_ms);

/* Only linked by receiver-timing builds. A single video reader passes
 * NULL to turn off timing. The regular receive ABI remains unchanged. */
#if defined(PLANK_TRANSPORT_RECEIVER_TIMING) && PLANK_TRANSPORT_RECEIVER_TIMING
#include "plank_transport_video_timing.h"
int32_t plank_transport_native_video_receive_timed(
        PlankTransportNativeEndpoint *endpoint,
        PlankTransportNativeVideoFrameInfo *info,
        uint8_t *payload, size_t payload_capacity,
        size_t *payload_size_out, uint32_t timeout_ms,
        PlankTransportVideoTiming *timing);
#endif

int32_t plank_transport_native_audio_send(
        PlankTransportNativeEndpoint *endpoint,
        const PlankTransportNativeAudioPacketInfo *info,
        const uint8_t *payload, size_t payload_size);
/* Audio hole notifications have size zero; payload may be NULL in that case. */
int32_t plank_transport_native_audio_receive(
        PlankTransportNativeEndpoint *endpoint,
        PlankTransportNativeAudioPacketInfo *info,
        uint8_t *payload, size_t payload_capacity,
        size_t *payload_size_out, uint32_t timeout_ms);

/* Optional Client -> Host stereo 48 kHz/480-frame Opus lane. Enable on BOTH
 * peers only after authenticated capability agreement; never for a Linux
 * Host lacking microphone injection. Capture waits for Host activation ACK.
 * State: 0 unavailable, 1 opening, 2 ready, 3 failed. Microphone lane failure
 * does not terminate ordinary video/output-audio/input. No new socket.
 * Activation generations increase per connection. Zero mutes and flushes;
 * prior generations can never be reactivated. Maximum Opus packet: 1275 bytes.
 * Send queue: 6 packets; receive queue: 8; queued packets expire after 100 ms.
 * Receive is nonblocking; BUFFER_TOO_SMALL preserves the queued packet.
 * Owner must still reject stale generations at its final decode/inject boundary.
 */
int32_t plank_transport_native_microphone_enable(PlankTransportNativeEndpoint *endpoint);
uint32_t plank_transport_native_microphone_state(const PlankTransportNativeEndpoint *endpoint);
int32_t plank_transport_native_microphone_activate(PlankTransportNativeEndpoint *endpoint, uint64_t generation);
/* Schema3 is negotiated independently; schema2 remains the legacy default.
 * Capture time is Client CLOCK_MONOTONIC nanoseconds for the first decoded sample. */
int32_t plank_transport_native_microphone_enable_version(PlankTransportNativeEndpoint *endpoint, uint32_t version);
int32_t plank_transport_native_microphone_send_timed(PlankTransportNativeEndpoint *endpoint,
    uint64_t generation, uint64_t sample_time, uint64_t capture_time_ns, const uint8_t *data, size_t length);
int32_t plank_transport_native_microphone_receive_timed(PlankTransportNativeEndpoint *endpoint,
    uint64_t *generation, uint64_t *sample_time, uint64_t *capture_time_ns, uint8_t *data, size_t capacity, size_t *length);
int32_t plank_transport_native_microphone_send(PlankTransportNativeEndpoint *endpoint,
        uint64_t generation, uint64_t sample_time, const uint8_t *payload, size_t payload_size);
int32_t plank_transport_native_microphone_receive(PlankTransportNativeEndpoint *endpoint,
        uint64_t *generation, uint64_t *sample_time, uint8_t *payload, size_t capacity, size_t *size_out);

/* Optional Client -> Host camera lane, using bounded PCAM v1 records.
 * Enable on BOTH peers after authenticated capability agreement, AFTER enabling
 * the microphone if negotiated. microphone_negotiated must be exactly 0 or 1
 * and match that fixed session capability; microphone allocation precedes camera.
 * Availability/generation rules match microphone. Capture waits for Host ACK.
 * Native payload maximum: 4 MiB. Source/receiver queues: 2/3 frames; 150 ms age.
 * H.264 gaps/overflow discard dependent frames until an independent frame arrives.
 * keyframe_needed returns the activation requiring recovery, or zero. The
 * caller rate-limits requests; this level stays set until a keyframe is queued.
 * Camera failure leaves desktop video, audio, microphone and input available.
 * Receive is nonblocking; BUFFER_TOO_SMALL preserves the unclaimed record.
 */
int32_t plank_transport_native_camera_enable(PlankTransportNativeEndpoint *endpoint,
                                             uint32_t microphone_negotiated);
/* Additive API: agree on camera feature 1 (native) or 2 (encoded) through the
 * authenticated product handshake first. Old enable() always selects 1.
 * Version is fixed for this endpoint; this call grants no capture authority. */
int32_t plank_transport_native_camera_enable_version(PlankTransportNativeEndpoint *endpoint,
                                                     uint32_t microphone_negotiated,
                                                     uint32_t camera_version);
uint32_t plank_transport_native_camera_state(const PlankTransportNativeEndpoint *endpoint);
int32_t plank_transport_native_camera_activate(PlankTransportNativeEndpoint *endpoint, uint64_t generation);
uint64_t plank_transport_native_camera_keyframe_needed(const PlankTransportNativeEndpoint *endpoint);
int32_t plank_transport_native_camera_send(PlankTransportNativeEndpoint *endpoint,
        const uint8_t *record, size_t length);
int32_t plank_transport_native_camera_receive(PlankTransportNativeEndpoint *endpoint,
        uint8_t *record, size_t capacity, size_t *length);

int32_t plank_transport_native_input_send(
        PlankTransportNativeEndpoint *endpoint, uint8_t type,
        const uint8_t *payload, size_t payload_size);
int32_t plank_transport_native_input_receive(
        PlankTransportNativeEndpoint *endpoint, uint8_t *type_out,
        uint8_t *payload, size_t payload_capacity,
        size_t *payload_size_out, uint32_t timeout_ms);

/* Reliable data payloads are 1..1048576 bytes. Each direction is bounded to
 * 64 queued packets AND 8 MiB of payload. Send pressure returns TIMEOUT without
 * enqueueing; incoming overflow fails the endpoint without evicting records.
 * A short receive buffer leaves the pending record queued for a retry. */
int32_t plank_transport_native_data_send(
        PlankTransportNativeEndpoint *endpoint,
        const uint8_t *payload, size_t payload_size);
int32_t plank_transport_native_data_receive(
        PlankTransportNativeEndpoint *endpoint,
        uint8_t *payload, size_t payload_capacity,
        size_t *payload_size_out, uint32_t timeout_ms);

/* Optional Tangent schema1 data lane, enabled only after authenticated capability
 * agreement. Shares the QUIC connection, with separate bounded reliable queues.
 * Status: 0 disabled, 1 starting, 2 ready, 3 failed. Failure is peripheral-only.
 * TIMEOUT on send accepts nothing; retain/retry that same record in order.
 * A short receive buffer leaves the record queued and reports its required size.
 * Local USB access/validation/session ownership are separate responsibilities. */
int32_t plank_transport_native_tangent_enable(
        PlankTransportNativeEndpoint *endpoint, uint32_t version);
/* Linux Host USB boundary; availability never loads a module or attaches a device. */
int32_t plank_transport_native_tangent_host_available(void);
/* Synchronous diagnostic callback. Message storage is valid only for the call;
 * callback must not throw. Called outside transport and device queue locks. */
typedef void (*PlankTransportTangentLog)(const char *message);
/* Negotiated USB product set for the Linux device backends. Both use wire version 1. */
enum {
    PLANK_TANGENT_PROFILE_MF = 1,
    PLANK_TANGENT_PROFILE_ELEMENT = 2
};
int32_t plank_transport_native_tangent_host_enable(
    PlankTransportNativeEndpoint *endpoint, uint32_t profile, PlankTransportTangentLog log);
typedef struct PlankTransportTangentClient PlankTransportTangentClient;
/* Read-only local inventory. Keys identify individual panels; raw serials stay local. */
typedef struct PlankTangentChoice {
    uint8_t key[32], port_key[32];
    uint16_t product;
    uint8_t knob;
    char port[32];
} PlankTangentChoice;
int32_t plank_transport_tangent_choices(PlankTangentChoice *output, size_t capacity);
/* Count is 1..8; keys are packed 32-byte digests. Retain ownership across transport recovery. */
int32_t plank_transport_tangent_client_create_selected(const uint8_t *keys, size_t count,
                                               PlankTransportTangentClient **output);
void plank_transport_tangent_client_destroy(PlankTransportTangentClient *owner);
int32_t plank_transport_native_tangent_client_enable(
    PlankTransportNativeEndpoint *endpoint, const PlankTransportTangentClient *owner, uint32_t profile,
    PlankTransportTangentLog log);
int32_t plank_transport_native_tangent_status(
        const PlankTransportNativeEndpoint *endpoint);
int32_t plank_transport_native_tangent_send(
        PlankTransportNativeEndpoint *endpoint, const uint8_t *payload, size_t size);
int32_t plank_transport_native_tangent_receive(
        PlankTransportNativeEndpoint *endpoint, uint8_t *payload, size_t capacity,
        size_t *size_out, uint32_t timeout_ms);

int32_t plank_transport_native_endpoint_stats(
        const PlankTransportNativeEndpoint *endpoint,
        PlankTransportNativeStats *stats);
/* Stop cancels establishment, setup/promotion and streaming, then joins the
 * worker. It does not wait for the handshake timeout. Hosts retain a bounded
 * (up to one second) QUIC close drain. Repeated stop calls are safe; failure
 * state and its original error are preserved. */
int32_t plank_transport_native_endpoint_stop(
        PlankTransportNativeEndpoint *endpoint);
/* Destroy includes stop. No other call may use this pointer during/after it. */
void plank_transport_native_endpoint_destroy(
        PlankTransportNativeEndpoint *endpoint);
size_t plank_transport_native_endpoint_last_error(
        const PlankTransportNativeEndpoint *endpoint,
        char *buffer, size_t buffer_size);

#ifdef __cplusplus
}
#endif

#endif
