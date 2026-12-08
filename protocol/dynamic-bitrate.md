# Active-Session Video Bitrate

PLANK clients may change the running video encoder bitrate without
disconnecting. Sunshine advertises support with host feature flag `0x08`
(`LI_FF_DYNAMIC_VIDEO_BITRATE`) in `x-ss-general.featureFlags`. Clients must
leave the in-stream control disabled when that bit is absent.

The synchronized PLANK protocol also advertises feature flag `0x10`
(`LI_FF_ENCODER_TARGET_ACK`) and accepts
`encoder_target_kbps` in the native QUIC launch request. This value is the
exact video encoder target and is not reduced for audio, packet overhead, or
FEC. It uses the same 500 through 500000 Kbps validation range. Providing the
target during setup ensures the first encoder starts at the selected bookmark
value, before the live control stream is ready.

The client persists one startup encoder target for every encoding profile in
each workstation bookmark. Each H.264 profile initially defaults to 80000 Kbps
and each HEVC profile initially defaults to 50000 Kbps, but the values remain
independent after initialization. Switching profiles in the bookmark editor
restores that exact profile's saved value. The editor permits 10000 through
150000 Kbps in 500 Kbps steps. The session snapshots the selected profile's
value during connection setup. Toolbar changes affect only the active session
and are never written to the bookmark or a global client preference, so
reconnecting starts from the bookmark/profile target again.

The client sends reliable encrypted control type `0x5505` with one unsigned
32-bit little-endian bitrate in kilobits per second. The valid protocol range
is 500 through 500000 Kbps. Sunshine rejects any other payload length or value.
The host's configured `max_bitrate` remains an authoritative ceiling.

After accepting a `0x5505` request, the host replies on the
reliable encrypted control stream with type `0x5506`. Its 12-byte payload is
three unsigned 32-bit little-endian values: the requested target, the target
as applied by the Host, and the transport peak bitrate. The client
retries an unconfirmed current target no more often than once per second. An
acknowledgement for an older slider position never suppresses the latest
position. This response confirms host acceptance and scheduled application at
the next encoder frame boundary; a subsequent encoder failure still terminates
the stream normally.

The Linux Host updates the transport when it accepts a target. At the next frame
boundary the encoder takes the newest pending target and restarts NVENC while
keeping the authenticated stream, capture and input active. The replacement
encoder starts with an IDR frame and fresh parameter sets. The Host's
`[network] transport_peak_percentage` setting supplies transport headroom at
startup and after toolbar changes. Its default is 150.

While the slider is moving, the client waits for 250 ms of inactivity before
sending the latest snapped value. Releasing the slider sends its final value
immediately. This prevents a separate encoder replacement for every pointer
motion event while preserving interactive control.

`tests/protocol/dynamic-bitrate-v1.json` contains the canonical 100 Mbps test
vector. Host validation covers correct little-endian decoding, malformed
lengths, and both range boundaries.
