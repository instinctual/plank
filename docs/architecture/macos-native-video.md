# macOS native video submission

The macOS Host connects ScreenCaptureKit, hardware VideoToolbox and the shared
QUIC transport. See [the handoff](../../HANDOFF.md) for current package and
installed session qualification. The final checklist on this page records
the earlier video-only preview.

`apps/host/macos/media/native-video.m` accepts one ready HEVC sample with exact
negotiated even dimensions, no frame reordering and a numeric nonnegative PTS.
The converter prepends VPS/SPS/PPS to keyframes and replaces four-byte NAL
lengths with Annex-B start codes in one compressed-buffer copy. It validates
NAL bounds/header fields, VCL presence and sync/IRAP agreement. It rejects
malformed or oversized data (64 MiB, matching the transport ceiling).
This parsing does not independently prove SPS color/bit-depth semantics; the
encoder contract and exact-profile Client decoder gate remain required.

Pixel buffers are not mapped, scaled, converted or downloaded by this adapter.
There is one application compressed-data copy for conversion and another copy
owned by the native transport enqueue. Do not call this zero-copy networking.
The qualification test alone CPU-fills a synthetic x420 surface; that is not a
change to the qualified IOSurface-based capture/encoder input path.

The serial capture owner supplies an activated authentication lease and a
borrowed native endpoint. There is no additional thread or private frame queue.
PTS becomes 90-kHz ticks, matching the existing Linux sender and Client frame
assembler (the native transport does not convert units). Frame numbers start
at one, and host-processing
latency retains the existing ABI's tenths-of-millisecond unit. Duplicate or
decreasing timestamps are rejected. Native enqueue is ordered against explicit
lease revocation; no later submission succeeds after completed revocation.

The sender starts with a keyframe request. The serial owner coalesces recovery
requests while a forced picture is in flight. It withholds dependent frames but
counts their frame numbers. A native send returning DROPPED accepted the new
picture and evicted an older one. An accepted keyframe covers that eviction.
Eviction by a delta requires a fresh keyframe.

After 50 ms without another complete image, the existing session timer can
submit a requested keyframe from the most recent complete IOSurface once the
encoder drains. One retained surface suffices, with no CPU pixel copy. Idle
notifications preserve it. Blank, suspended, stopped and invalid samples
clear it, as does teardown. Idle submissions are at least a second apart.
Each uses elapsed monotonic time added to the last source timestamp. If a
real sample was already on its way, the next encoder timestamp advances by
at least one 90 kHz tick. Normal capture keeps its source timestamps.

The owner must stop submissions and release the adapter before destroying its
endpoint. The adapter also invokes the owner's topology-validity predicate before
conversion and enqueue. Session revocation alone does not stop SCK or destroy
sockets; the coordinator below owns that responsibility.

## Capture and stream owner

`preview-session.m` validates the exact launch tuple, claims authorization and
creates one native endpoint. A 20 ms timer (10 ms with microphone or camera)
checks authorization, topology and endpoint state and drains up to eight
control records per tick. A separate receiver handles input packets.
Only authenticated QUIC READY activates capture. Startup has a five-second
deadline. ScreenCaptureKit drives ordinary capture, including idle periods.

If the transport fails while an authorized packet or key repeat is being delivered,
the owner can park the active lease for the existing one-use reconnect flow.
An expired lease, changed desktop or missing input permission still denies delivery.
The Host revokes the lease before closing the native endpoint on explicit
disconnect, desktop or topology replacement, invalid controls, startup
failure or explicit revocation.
Capture/encoder callbacks drain before endpoint memory is released. If a
framework stop callback stalls, QUIC still closes; the owner remains Stopping
instead of claiming successful cleanup. Machine-service recovery for permanently
hung Apple APIs remains a release gate. Abandoning an owner also revokes and
queues capture drain without a dangling endpoint pointer.

`screen-capture.m` requires existing TCC consent, selects the exact display,
checks SCK's actual pixel geometry and retains at most three encoder submissions.
It requests full-range xf20 or xf44 IOSurfaces for the selected 10-bit HEVC
profile. Hardware encoding is required, reordering is disabled and encoding
speed is prioritized. The input matrix is BT.601 with sRGB transfer.
VideoToolbox produces full-range BT.709/sRGB output. Requalify both profiles
on the supported operating systems. ScreenCaptureKit embeds the cursor.

The bookmark supplies the initial bitrate. Live control updates both
VideoToolbox and native QUIC.
The owner coalesces slider requests and drains outstanding frames before
updating the existing encoder off the session queue. It reads back the average
and peak limits. If the encoder rejects either change or readback differs,
the Host rebuilds the selected profile and requests a keyframe. A busy reliable
queue delays the confirmation. Only the latest applied pair is retained and
retried, without reapplying the change.

VideoToolbox's one-second data-rate ceiling is twice the target, and the
transport uses the same peak budget. Quality and latency with this ceiling
need longer content tests. Host processing time runs from encoder submission
to the start of the send operation.

## Qualification

`scripts/test/build-macos-native-video.sh` uses SDK 27 or newer and defaults
to the Host deployment target of macOS 26.7. The hosted job uses
`--session-only` for synthetic capture and input with real QUIC loopback.
The full hardware run also tests HEVC Main10 at 1080p and 2160p. Each case
encodes 12 synthetic frames, deliberately withholds one dependent frame, then
receives 11 byte-identical payloads, including a forced recovery keyframe.
It checks timestamps, frame-number gaps, latency, malformed sample rejection,
pending-lease rejection, duplicate timestamps and desktop revocation.

Synthetic test authentication is linked only into this standalone binary; it
has no real desktop capture, external listener or product bypass. Ephemeral TLS
uses exact certificate pinning and the lease's random in-memory token. A 30-second
alarm bounds each case. Private keys are removed by the runner. Only synthetic
keyframes are retained for independent FFmpeg decoding/color inspection.

These checks prove integration and recovery ordering, not sustained 60-fps
performance, packet-loss tolerance, hardware Client decode/presentation, input,
audio or the required LoginWindow lifecycle.

The capture recovery fixture uses real pixel buffers with a simulated encoder
to check rate changes, fallback, still-frame recovery and blanking. The input
fixture delivers real QUIC packets and injects a failed endpoint at the
authorization checks for key delivery and repeat.
The additional lifecycle suite uses a synthetic capture implementation but actual
native QUIC. It covers invalid tuples, peer/replay rejection, live bitrate/PLD1
acknowledgement, disconnect, authority/topology loss, bad controls, startup
failure/timeout, launch-delivery cancellation, owner abandonment and delayed
capture drain. Authenticated HTTPS qualification checks launch validation and
replay too. The real Aqua variant has received live HEVC frames, applied a bitrate
change and disconnected cleanly, without storing any desktop pixels.

## Ordinary Client integration — remaining gates

**Paused by operator direction, September 7.** The checklist below is historical
preview integration work, not the current execution order. Complete normal Mac
Host services first per `macos-host.plan`; retain only reusable Client changes
when integrating the complete Host. Do not remove the existing readiness gate.

The Client has a typed schema-1 request/manifest helper and common-c now has
explicit service flags. The Linux PLS1 response still requires audio and local
cursor support; its caller selects audio/input/local-cursor. The Mac manifest
selects none of those services, while retaining the documented bitrate control.
Common-c skips absent audio/input workers and balances failure cleanup. The Qt
Client also skips the native audio receiver when audio was not negotiated.
These changes pass standalone state-machine/manifest tests and a full
uninstalled Ubuntu Client build. They do **not** remove the Mac readiness gate.

Complete these boundaries before making a testable Client candidate:

1. Add authenticated `NvHTTP` POST `/plank/launch`, keeping credentials/tokens out
   of URLs/logs and preserving the authenticated TLS leaf fingerprint for QUIC.
   Consume the HTTP token on launch; do not redirect or automatically retry the
   one-shot request. Validate the manifest before starting the native endpoint.
2. Feed the fixed capture's **pixel** dimensions into Session decode and
   presentation geometry, not its logical-point bounds or the Client monitor's
   resolution. Do not invoke Linux host-layout mutation for this capture.
3. Use the manifest's exact Main10 profile for decoder qualification and local
   SERVER_INFORMATION. Public discovery's zero capabilities remain honest;
   only authenticated launch establishes this experimental stream capability.
4. Skip the Linux PLS1 setup exchange for this typed preview only. Do not bypass
   Linux's response checks or local-cursor requirement globally. Avoid the
   current unconditional audio-device test for this explicit video-only launch.
5. Keep the compositor cursor and toolbar locally usable, disable remote input
   forwarding for the preview, and accept the cursor embedded in captured
   pixels without waiting for separate cursor events. Do not start raw-HID
   forwarding or hide the local pointer on the strength of a platform name.
6. Qualify failure/cancellation, disconnect, reconnect with fresh authorization,
   topology replacement, real decode/presentation and live bitrate control.
   The Mac runner is still loopback-only; expose only a deliberate authenticated
   development listener for the actual Client test, not public discovery flags.

Only then remove the early Mac Session gate, build a new versioned DEB on
linux-client-builder, and install that exact artifact on the authorized test target.
Audio, general input and LoginWindow transitions remain subsequent Mac product
gates, not capabilities supplied by this video-only preview.
