# Active-Session Video Bitrate

PLANK clients may change the running video encoder bitrate without
disconnecting. The Client checks feature flag `0x08`
(`LI_FF_DYNAMIC_VIDEO_BITRATE`) before enabling the in-stream control.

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

The client sends reliable encrypted PLD1 control type `5` with one unsigned
32-bit network-order bitrate in kilobits per second. The valid protocol range
is 500 through 500000 Kbps. The Host rejects any other payload length or value.

After processing a request, the host replies on the
reliable encrypted control stream with type `6`. Its 12-byte payload contains
three unsigned 32-bit network-order values conveying the requested target, the target
as applied by the Host, and the transport peak bitrate. The client
retries an unconfirmed current target no more often than once per second. An
acknowledgement for an older slider position never suppresses the latest
position.

On Linux, the encode thread applies the newest target between frames on the
running NVENC session. Native X11 and NvFBC both keep their capture resources,
reference pictures and frame sequence. The Host updates custom VBV capacity
using the same setting as at startup. On success it publishes the new encoder
settings in Video Details. If the driver declines the change, the stream
continues at its previous rate and the acknowledgement reports that rate.
Repeated requests for the applied rate only need an acknowledgement.

The control thread sends the acknowledgement after receiving the encoder's
result. A busy reliable queue retains the latest reply for the next send.
Transport headroom follows the applied rate at startup and on live changes.
The Linux setting is `[network] transport_peak_percentage` (default 150).
The transport scheduling target has a 10 Mbps floor and the peak has a 1 Gbps
ceiling. These bounds leave the negotiated encoder target intact.

While the slider is moving, the client waits for 250 ms of inactivity before
sending the latest snapped value. Releasing the slider sends its final value
immediately. Intermediate slider positions can be coalesced.

`tests/protocol/dynamic-bitrate-v1.json` contains the canonical 100 Mbps test
vector. Host validation covers correct network-order decoding, malformed
lengths, and both range boundaries.
