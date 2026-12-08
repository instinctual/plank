# Independent media feature negotiation

The macOS Host and shared Client negotiate media features separately. This
contract uses the existing authenticated TLS control connection and native
`plank-native/2` QUIC transport. Linux Host PLS1 negotiation is unchanged.
Older transport protocols are not restored. Product version equality is not a
requirement for peers implementing this envelope.

After authentication and topology retrieval, before display preparation or
launch, the Client sends `POST /plank/negotiate` with its bearer token. The
request has `schema_version: 1`, `transport: "plank-native/2"`, a
`required_features` array and a `features` object. Each feature offers an array
of supported profiles in preference order. The Host selects the first common
profile for each feature. The response has envelope1, `launch_schema: 7`, the
same transport and required features, and a selected profile or null per feature.
The shared vector is [media-feature-negotiation-v1.json](../tests/protocol/media-feature-negotiation-v1.json).

| Feature | Schema | Contract |
| --- | --- | --- |
| desktop | 1 | Exact selected HEVC Main10 4:2:0 or Rext10 4:4:4 VideoToolbox profile |
| audio | 1 | Host output: Opus, 48 kHz, stereo, 5 ms packets |
| input | 1 | Keyboard, absolute mouse and normalized pen |
| clipboard | 1 | Existing clipboard transfer; macOS Client only |
| microphone | 3, 2 | Client input: Opus, 48 kHz, stereo, 10 ms packets; schema3 adds monotonic capture time |
| camera | 1 | Native H.264 Annex B and MJPEG reception; Ubuntu Client capture |

Ubuntu offers microphone3 (`capture_clock: "monotonic-ns"`) before microphone2.
The Host selects the first common profile and preserves it through launch. Schema2
has unchanged bytes and remains available to older Hosts/Clients; the macOS Client
currently offers2. All other feature schemas and the negotiation envelope remain
unchanged. See [the microphone wire and clock contract](microphone.md).

Desktop, audio and input are required. Unsupported optional features become
null or may be omitted; they do not prevent connection. Unknown optional
features and additional fields are ignored within the size limits. Unknown
required features, unsupported required profiles, incompatible transport or
envelope versions return HTTP426. Malformed fields return HTTP400. There are
at most 16 envelope fields, 32 features, 16 required names, eight offers per
feature and 32 fields per profile; existing HTTP body limits also apply.
Integers cannot be booleans or fractions. Feature schemas change only when
their semantics or wire format becomes incompatible; additive optional fields
do not require a new envelope or unrelated feature version.

Negotiation is read-only. It does not open devices, change displays, claim a
stream lease, grant capture consent or renew the setup token. Existing
owner/peer/expiry checks run before and after negotiation. Rejection or failed
reply delivery revokes the setup token. Successful negotiation retains it.
The Client binds its cached agreement to the authenticated context, selected
video profile and pinned certificate.

Launch7 contains `schema_version`, `transport`, `required_features`,
`capture_generation`, `capture_id`, `max_udp_payload_size` and `features`.
Its desktop feature adds exact `width`, `height`, `frame_rate` and `bitrate_kbps`.
Existing geometry, encoder, authorization and one-use launch checks still apply.
The Host validates this self-contained selection again; no prior negotiation
state grants authority. The reply contains schema7, state, transport token, UDP
port, MTU and capture descriptor, plus transport, required features and selected
features. It has no legacy `services` object. Runtime availability may disable
an optional feature at launch. An unavailable required feature prevents launch.
Camera/microphone activation still requires the separate acknowledgement and
device permission flows. The final launch reply governs device access.

## Compatibility boundary

The desktop Clients and macOS Host require launch envelope7. Schemas4–6 and
release-number lookup adapters are removed. A missing negotiation endpoint
fails clearly; the Client does not retry using an older launch format.
Feature versions remain independent: supported optional profiles can still be
selected explicitly without changing the selected desktop codec or precision.

Tests cover retired-envelope rejection, omitted/unknown optional features,
required-feature rejection, exact profiles and real TLS request sequences.
Installed streaming and camera/audio acceptance remain separate hardware gates.

## Live video details

The optional macOS `video_details` feature uses `{"schema_version":1}`.
The Rocky launch request offers `video.details_version = 1` and the Host
acknowledges `video_details_version = 1` in the launch response. Both Hosts
then use reliable PLE1 event type 6. The event follows successful encoder
initialization, capture reinitialization and applied bitrate changes. Each
session retains only the newest unsent snapshot during queue pressure.

The 28-byte payload records schema, active source, desktop stage, fallback
reason, catalog profile, preset, pass mode, lookahead, B-frames, full range,
two reserved zero bytes, width and height (16-bit), frames per second times
100, applied target in kbps and VBV size in bits (32-bit). Multibyte fields
are big-endian. Unknown optional encoder settings are omitted from the UI.
Both ends can stream without this feature. Capture and encoder details are
cleared when the transport ends. The bookmark and measured receive rate remain
available locally. [Wire definition](plank-transport/include/plank_video_details.h)
