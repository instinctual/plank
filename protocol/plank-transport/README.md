# PLANK native transport library

This AGPL-3.0-or-later Rust library is the PLANK-owned boundary around
the pinned Kyber/Kynet and Quinn transport, shared by Linux and macOS products.

The public C ABI is
`include/plank_transport.h`. A caller supplies copied endpoint
configuration, starts one opaque endpoint, waits or polls its state, and stops
and destroys it. Rust owns its Tokio runtime and worker threads; it does not
call back into Host or Client C++ while a C++ lock is held. Error text remains
owned by the endpoint and is copied into caller-provided storage.

The shipping Host exposes HTTPS authentication, ownership, topology and desktop
reservation on the configured port, alongside native QUIC on UDP at that port.
The Client establishes Host trust before credentials are sent over HTTPS, then
uses the issued session token to authenticate QUIC. Native launch negotiation
travels over the connection's reliable data endpoint before media starts.
There is one endpoint lifecycle; the unused alternative pre-session/PAM-over-QUIC
mode has been removed. The native C ABI is version14; its structure/API changes
require rebuilding consumers, but the shipping media and launch wire formats
are unchanged.

A Client without an exact certificate fingerprint can still pause its native
application queues for explicit certificate-profile validation. This is a
transport qualification facility, not a replacement for HTTPS credential trust.

The version-1 `LAUNCH_RESPONSE` JSON payload carries the exact accepted
`video_format`, `host_feature_flags`, and
`reference_frame_invalidation` capability, plus the Opus sample rate, channel
count, stream counts, packet duration, and channel mapping. The Client must
install those host capabilities together with the codec/audio values before it
starts common-c. Missing local-cursor support or malformed capability values
fail the connection; there is no legacy setup fallback.

Complete Annex-B
frames use `VideoProtocol::UnreliableFec`, raw Opus uses
`AudioProtocol::UnreliableFec`, input uses KyProto's reliable input protocol,
and non-input control uses its reliable data protocol. Kyber owns media
packetization, RaptorQ, ordering, QUIC, and protocol statistics; PLANK
does not add GameStream RTP, media AES, or Reed-Solomon on this path.
KyProto currently emits repair symbols equal to 30% of each video or audio
object's source-symbol count, rounded up, with a minimum of two repair symbols.
This is fixed transport policy rather than a host configuration setting.

Each outbound lane has an independent wake-up and bounded queue, preventing a
notification for one protocol from being consumed by another. Complete video
metadata is carried in a small PLANK prefix inside the RaptorQ object
and removed after reconstruction. The native product path uses the same QUIC
connection for all registered protocol lanes.

## One sender policy

There is no application-level datagram pacer, optional pacer object, timer wait,
or paced-baseline build. KyProto submits each prepared datagram to Quinn;
Quinn's own congestion window, packet scheduling and bounded queue remain.
The Host's shared rate policy uses a 1 Gbps budget floor on every platform,
retains the existing RTT-derived upper bounds and permits larger derived budgets.
Its minimum in-flight window is 2MiB so a low LAN RTT does not reduce allowance
to approximately one frame and make brief acknowledgment delays overflow the
outgoing queue. Both native QUIC endpoints use one shared **4MiB** outgoing
datagram queue policy. This accommodates a measured 1.6 MB keyframe plus its
repair burst without relying on the network worker draining the 1MiB upstream
default fast enough. Quinn still submits immediately and evicts old unsent
datagrams at capacity; no wait-for-space policy or application pacer is added.
The larger capacity is used on demand, not a playback buffering target. A
sustained stall can still fill it; the stall gate checks bounded memory and
prompt recovery without a lasting backlog. This is transport headroom, not an encoder bitrate
or guaranteed link speed. Quinn derives packet pacing from its window and RTT;
the reported budget is not an independent hard wire-rate limiter. A larger
minimum window can therefore also allow larger/faster transmission bursts.
The Client's existing default Quinn controller is unchanged.

The Linux Host and Ubuntu Client request 2 MiB of kernel send space and
4 MiB of receive space per native QUIC socket. Linux includes bookkeeping
in the reported limits, normally 4 MiB for send and 8 MiB for receive.
The connection log shows each target and OS grant. Smaller grants do not
block startup. [Linux packaging](../../docs/development/build/release-build-runbook.md#native-transport-lifecycle-qualification)
sets ceilings for explicit requests and leaves system defaults alone.
The send limit is separate from Quinn's outgoing datagram queue, congestion
window and pacing. Apple send-buffer settings are unchanged.

The [sender-window investigation](../../docs/development/investigations/sender-window-recovery.md)
records measured comparisons, the bounded-stall regression and live-test limits.

Every video sender uses source-first FEC: submit all original symbols, then
calculate and submit RaptorQ repair symbols. Linux and macOS share this one
implementation, including the reverse camera video lane. Source symbols are
generated lazily without a padded frame copy or a frame-sized packet list.
The first datagram does not wait for repair-matrix construction; repairs are
still completed before the next video object. The wire format, symbol IDs,
repair budget, receivers, and audio FEC path are unchanged. Existing matching
`plank-native/2` Clients do not require an update for a Host using this order.

Linux Host packaging selects `quinn-telemetry`; macOS enables `sender-timing`
for its existing bounded opt-in diagnostics. Neither feature changes FEC or
the sender policy. The platform-specific `macos-source-first`/`source-first-fec`
features and `PLANK_MACOS_SOURCE_FIRST` build switch are removed. Removed
`linux-fast-send`, `macos-fast-send` and `PLANK_MACOS_FAST_SEND` switches must
not be restored for comparisons. Sender traces report FEC and Quinn work, not
the deleted pacer/sleep counters. Both Host builds run shared source/repair
equivalence and functional transport gates. Linux also runs the strict loss/
performance matrices on its hosted builder; Mac performance uses the exact
hosted test executable on the authorized development Mac, with unchanged limits.
See the release runbook for provenance and execution requirements.

In a `sender-timing` trace, `dequeue_ns + source_submit_ns` marks the end
of local submission of the original video symbols. This includes any codec
or keyframe configuration work since dequeue. At that boundary,
`source_datagrams` and `source_quinn_ns` snapshot the datagram count and
time spent in Quinn calls. Both are included in the full-frame totals.
`send_ns - source_submit_ns` includes repair generation, submission and
return overhead. No field measures socket departure, ACK or receiver readiness.

`scripts/test/analyze-sender-timing.py` accepts older traces and reports
the split when available. It compares intervals at enqueue, original
submission and final submission for consecutive IDs, grouped by the second
frame. Failed frames and rows with zero original datagrams do not contribute
to those comparisons. Match the same IDs on the receiver and compare elapsed
intervals within each clock.

### Optional packet timing

The Host adds the raw KyPacket sequence in `video_seq`. Config records use
sequence numbers too. Add `first_release_ns` or `source_release_ns` to
`dequeue_ns` to locate the last reference release of the first or last
original symbol. Zero means no mark at flush. Quinn can release bytes while
packing an outgoing packet or discarding it. These marks do not establish
UDP egress or delivery. `quinn_queued` is connection depth after the last
original. `quinn_evictions` and `quinn_mtu_drops` are cumulative connection
counts at that point. A snapshot costs one extra connection stats call.
The first successful Host read of an empty REQUEST_IDR after a video
dequeue is recorded at the next dequeue as `idr_age_ns` before that dequeue.
`idr_requests` includes repeats. Requests outside those boundaries are absent.

The optional `receiver-timing` Cargo feature adds a single-reader timed
receive entry point. Define `PLANK_TRANSPORT_RECEIVER_TIMING=1` to use it.
Passing a null timing pointer turns collection off. Each successful read
returns local ages at copy completion. Subtract the later age from the
earlier one to measure a stage.

| Field | Event |
| --- | --- |
| `first_age_ns` | First observed video datagram at router dispatch after Quinn, before bounded queue admission |
| `assembled_age_ns` | Frame reconstruction complete |
| `released_age_ns` | Ordered delivery to the protocol channel begins |
| `native_age_ns` | Native queue insertion begins, including any subsequent wait and payload copy in this age |

Zero sources indicates an untimed frame. The analyzer accepts a zeroed
timing record or empty transport columns and still counts the presentation.
Use zero or an empty field for a missing first mark. This can happen at
activation or after collision in the 256-entry sequence ring. The receiver
counts original symbols missing at successful reconstruction separately
from unrecovered symbols on discarded objects. Cumulative counts include
skipped KyPackets, unrecovered sources, budget retirements, video router
datagram drops and native frame queue drops. A wholly absent object adds
no known symbol count. Samples contain no packet contents or addresses.
Neither trace changes wire data, queue limits, recovery deadlines or pacing.

Compare a completed Host trace and the iPad CSV from the same connection
with the following command.

```sh
python3 scripts/test/analyze-sender-timing.py sender.log --receiver timing.csv
```

`longest_presentation_gaps` includes gaps across absent or filtered frames.
`compared_stalls` counts consecutive frame pairs with both marks at each
stage among presentation gaps over 40 ms. Compare `also_over_40ms` with
those counts. A missing receiver entry alone cannot establish packet loss.
Quinn may release a buffer before the submission snapshot, producing a
negative release-minus-submit interval. For the timed native loopback,
build the library with `--features sender-timing,receiver-timing` and compile
the C probe with `-DPLANK_TRANSPORT_RECEIVER_TIMING=1`.

## Native wire generation and RaptorQ

The native QUIC ALPN is **`plank-native/2`**. This generation pins RaptorQ
**2.0.1** in the production library's lockfile, also used by the native probes. Its
RFC 6330 repair-symbol numbering is incompatible with the RaptorQ 1.x builds
that used the `kymux` ALPN. Source symbols still have ESIs `0..K`; repairs
start at `K`, not the extended internal block size `K'`. The library handles
the conversion to internal symbol IDs. The source-first sender uses the same
systematic bytes and the library's repair encoder.

Both peers offer only the current ALPN. Old/new pairs fail TLS negotiation
before KyProto authentication, setup data or media endpoints become available.
There is no fallback, dual decoder, or extra negotiation round trip. Update
Host and Client together; a reconnect cannot repair a version mismatch. An
upgraded Client reports a matching-build requirement on a TLS protocol mismatch;
an older Client retains its existing TLS error reporting. Other certificate/TLS
failures are not relabeled as version errors. The C ABI and setup-envelope
version are unchanged; neither is the native FEC compatibility gate.

`native_version_tests.rs` exercises rejection in both directions before launch
or media registration, plus unknown/missing ALPN rejection. The native
loopback runner requires these checks, matching-peer media byte equality and
three controlled-loss matrices. KyProto's FEC tests include fixed repair-byte
vectors, small-object repair-only recovery and multi-block/sub-block recovery.
No legacy RaptorQ crate is added to the product to perform compatibility tests.

## Cancellation and shutdown

Native endpoint stop/destroy cancels the entire asynchronous lifecycle, not
just active streaming: listener accept, QUIC/TLS handshake, KyProto
authentication, endpoint-ready waits and certificate approval all observe the
same durable stop predicate.
Stop issued before a phase begins is retained; unrelated notifications do not
cancel a live endpoint. A recorded failure also cancels pending work while
preserving its original error. Completed connection establishment cannot revive a stopping,
stopped or failed endpoint.

Cancellation drops the pending lifecycle future instead of waiting for its
configured handshake timeout. The Host then closes its QUIC endpoint and
retains the existing **one-second maximum** connection-close drain, outside
the cancelled operation, including on establishment errors. This lets the
peer observe teardown without giving an unreachable peer an unbounded wait.
Stop joins the worker before returning; start and stop serialize publication
of its join handle. Destroy includes stop and still requires exclusive ownership
of the endpoint pointer, as with any C ABI object destruction.

`native_cancellation_tests.rs` covers retained/spurious notifications, dropped
operations, failure preservation, concurrent start/stop, and real silent QUIC
handshakes. The native loopback runner additionally stalls both peers at
authentication/endpoint setup and during promotion, checks prompt stop with
30-second handshake deadlines, and verifies Host close delivery/socket release.
Wire format, ABI, authentication policy and streaming rate policy are unchanged.

## FEC receive validation and bounds

The audio and video FEC receivers validate the complete lane-specific datagram
header before reading fields. A shared validation boundary checks object length,
nonzero symbol/block/sub-block/alignment values, divisibility and partition
bounds, source-block IDs and exact symbol length before constructing or feeding
RaptorQ. Every 24-bit repair ESI at or above `K` is valid, including `K..K'`;
unique-symbol budgets still bound retained state. An object's OTI cannot change
between symbols, including while its reconstructed packet awaits delivery;
video packet sequences cannot move between pending config groups.
Reconstructed media must have a complete media header and a matching payload
length. Codec/config records on the companion reliable stream are also checked
before payload allocation; holes are generated locally, not accepted from peers.

Limits preserve the existing 64 MiB encoded-video frame plus its 16-byte native
metadata envelope, and 64 KiB audio packet, with an additional 12-byte KyProto
media header. Config payloads are limited to 1 MiB video / 64 KiB audio (PLANK
currently sends empty config payloads). RaptorQ accepts at most 131072 source
symbols per object, 56403 per source block, and twice the source-symbol count
plus 32 distinct received symbols per block. Repeated IDs do not grow memory.

Each lane admits at most 128 pending objects; video also permits at most 32
pending config groups. Admission reserves three padded object buffers plus
128 bytes per source symbol and 4096 bytes per source block, against 256 MiB
video / 8 MiB audio budgets. Completed but not yet forwarded objects retain
their charge; consuming or retiring them releases it. These are conservative
admission budgets, **not measured RSS caps**: RaptorQ solver scratch is bounded
separately by the symbol/block limits, and channel, output and Quinn buffers
remain separately bounded. A budget violation fails explicitly rather than
silently dropping arbitrary media, except for the bounded video retirement
described below.

When pending video reaches its object or byte budget, admission can retire
the oldest media whose sequence is lowest and which has already waited at
least the existing 50 ms reorder window. This permits recovery when a reliable
configuration packet is delayed while its video datagrams continue arriving.
Retirement frees only the space needed for the next object; it does not enlarge
the budgets or add a playback delay. Configuration packets are never evicted,
and a burst of fresh media alone exceeding the budget still fails explicitly.
Group identity is resolved after eviction, since retirement may remove groups
and change their vector indices. Late symbols cannot recreate retired frames.

Retired objects contribute their FEC source/missing/unrecovered counts exactly
once with the next delivered packet. A reconstructed but undelivered frame
has zero after-FEC packet loss; its missing frame is accounted separately by
the existing sequence-gap counter. Delayed configs still precede their media,
and completed packets drain without waiting for another network arrival.
The regression suite covers delayed-config stalls and bursts, object/byte
limits, fresh-media rejection, group identity and exact loss accounting.

Parser and processor failures propagate through the public receive result and
cancel companion readers, rather than panicking or merely logging an error
while leaving the endpoint waiting. Receive validation does not change the
ABI, 30% repair policy, 50 ms reorder policy or MTU selection. The current
wire generation and sender policy are documented above. QUIC integrity
protection means ordinary network loss is not malformed media.

The native loopback runner explicitly tests KyProto's real parsers, decoder
boundary and receive state machines through the product lockfile, in addition
to the existing encrypted round trips and three required 150 Mbps loss matrices.

## Receive queue ownership

Video/audio receive queues retain 16 frames / 64 packets respectively and
evict the oldest **unclaimed** item on overflow. Their existing drop counters
count those evictions. The synchronous receiver validates its output capacity
and removes that same front item while holding the queue mutex, then copies
the owned payload and matching metadata after unlocking. A producer cannot
evict an in-flight receive or cause that receive to remove its successor.
Input uses the same claim-before-copy rule, without changing its fail-on-full
receive policy. Concurrent readers cannot claim the same item; completion order
between independent calling threads is not guaranteed.

Insufficient output capacity reports the required size without consuming the
item. An invalid destination likewise leaves it queued. A later producer
overflow can still evict a video/audio item between that error and the caller's
retry; querying the size does not reserve an item. Zero-payload audio hole
notifications remain valid with a null buffer and zero capacity. Queue limits,
wire metadata, FEC and timeout/error codes are unchanged.

`native_receive_tests.rs` exercises the actual C entry points with forced
producer overflow and nested receivers at the unlocked copy boundary, plus
multithreaded FIFO claims, short/invalid buffers, audio holes and failure drain.
The one-shot test hook is thread-local and absent from production builds.

## Reliable-data memory limits

The shared KyProto parser rejects lengths outside 1–1048576 bytes **before**
allocating or reading the payload. The writer uses that same limit; the C ABI
imports it rather than maintaining a separate value. The four-byte big-endian
wire prefix, endpoint IDs, ABI and feature negotiation are unchanged. This
enforces the existing PLANK outgoing contract on incoming traffic as well;
there is no compatibility fallback for oversized packets. EOF is clean only
between records, not inside a length prefix or payload.

The PLANK reliable-data send and receive queues each retain at most 64 records
and 8 MiB of payload, whichever limit is reached first. Both limits apply to
launch negotiation and active sessions on both Host and Client platforms.
At most one additional record (1 MiB) per direction is being read/written by
the serial data task. These are application-payload bounds, not a claim about
total RSS or Quinn's separately bounded stream/socket buffers.

Send pressure returns the existing retryable `TIMEOUT` before making a copy.
Receive pressure pauses the serial reliable-data reader until the consumer
frees space, propagating backpressure through QUIC without ending the session.
The wait is cancellable and retains only the one additional bounded record;
reliable records are never silently evicted. Invalid sizes still fail before
allocation. Successful dequeue releases its byte charge and wakes the reader;
a short output buffer leaves the record and charge intact. FIFO copy and
removal share one lock, including concurrent C ABI readers. The other media
lanes remain independent. Video/audio datagrams, RaptorQ, Wacom input and the
512 KiB clipboard limit are unchanged.

`tests/reliable-data.rs` runs the maintained parser regression tests through
the product lockfile. Native queue tests cover byte/count limits, retry and
variable-size accounting, spurious wakes and cancellation while full. The
native loopback runner also bursts data through the actual encrypted receiver
in both directions, pauses consumption beyond two seconds, then requires FIFO
recovery with every record intact under both the packet and byte limits.

Run the Rust and real C ABI checks with the pinned toolchain and offline Cargo
cache:

```bash
cargo test --locked --offline \
  --manifest-path protocol/plank-transport/Cargo.toml
cargo clippy --locked --offline \
  --manifest-path protocol/plank-transport/Cargo.toml \
  --all-targets -- -D warnings
scripts/test/run-plank-transport-native-loopback.sh
scripts/test/run-plank-transport-native-ffi-loopback.sh
```

The native C loopback verifies exact-fingerprint and certificate-profile trust,
active endpoint registration, large key frames and metadata, raw Opus,
Wacom-like input, and reliable data
in both directions through real encrypted KyProto endpoints. The retired
two-connection transport and its historical probes are no longer build inputs.


Video submissions assemble the 16-byte PLANK metadata prefix and encoded bytes
once. The queue and KyProto sender move that same immutable allocation. The
caller still owns its C input; one initial copy remains necessary. This does
not change wire bytes, frame ordering, RaptorQ or codec/profile negotiation.
Video send/receive queues retain at most 4/16 records respectively and at most
64 MiB plus 16 bytes each. A maximum-sized valid frame still fits. Overflow
evicts oldest records and counts every eviction, including multiple records
removed for one larger frame. Frame-number gaps preserve decoder recovery.
Validation and dequeue remain atomic; an undersized destination does not release
a byte charge. Decoder/FEC work in flight and other lane/QUIC buffers are separate
from these queue limits.
