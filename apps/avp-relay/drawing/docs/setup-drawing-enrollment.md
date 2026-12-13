# Setup-mediated drawing enrollment v1

Selecting a Linux relay in PLANK AVP Relay starts registration for Vision.
Dev and TestFlight can use the same tablet with different app identities.
An existing tablet bond stays in place. The drawing wire protocol and the
frozen `plank-drawing-handoff-v1+r3` fixtures are unchanged.

## Access on a configured relay

Linux advertises `drawingAccessVersion: 1` in the setup status envelope.
The public discovery channel is read-only. In a verified Noise session,
`headsetAuthorized: true` permits drawing. For a new app identity the relay
also reports `canManage: false`. This connection can read status, preview
the pen when free and prepare or cancel a drawing grant. All other
commands are denied. The management allowlist remains unchanged.
Only the first setup app that verified the tablet, or a previously saved
administrator, can change Wi-Fi, USB mode, tablet selection or bonds.

Any reachable headset can request pen access, including on Bluetooth.
Keep the relay on a trusted network. Only one reader may use the tablet at
a time. The drawing service retains up to 16 keys. A fresh proof for an
existing key uses no additional slot and never removes another key.

## Journey and trust

1. Vision publishes its public drawing key to the shared, device-local
   Keychain group when it opens. If Setup runs first, it waits for that key
   after pairing. The user can open Vision once without closing Setup.
2. After tablet verification, Setup releases management and reconnects
   over Noise. It checks the management pin, tablet availability,
   drawing identity and current routes. Browsing, discovery and passive status
   checks never request a grant. Existing registrations skip this step unless
   the user chooses **Verify Again**.
3. Setup creates a fresh UUID for the descriptor and uses its 16 bytes as
   the enrollment request id. It prepares a single grant for the matching
   public drawing key. Only the current encrypted Setup connection can
   prepare a grant through management.
   The raw daemon checks the target drawing identity against its own.
4. Setup writes the exact descriptor, request id, target identity, Client
   identity and deadline to the shared group. The grant lasts up to 120 seconds.
   A notification carries no data and only prompts a reread. The apps also
   reread on activation. Neither app needs an approval callback URL.
5. Vision validates the descriptor, both identities, request id, expiry and
   existing pins. Only the task that removes this request may start the proof.
   A live desktop defers changes. An expired request requires a new user action.
6. Vision proves possession of its private key using the dedicated Noise IK
   exchange. Only after the raw daemon acknowledges the committed approval
   does Vision save the pin and report the matching result to Setup. A saved
   status cannot approve another client or prove an active drawing connection.

Both apps sign with the same shared Keychain access group. Each app lists
its private group first and keeps its private keys there. Production and Dev
use separate access groups and launch schemes.

## Direct USB

The first Wacom-enabled connection can register a single active USB tablet
without Setup. The client requires a single wired drawing advertisement on
the isolated /30 link. Both connections use the same interface. Linux checks
the unbridged gadget, carrier, address and DHCP peer. An input rule rejects
traffic to the local USB address on other interfaces. A wired LAN, a tablet
merely plugged into USB and an ordinary status probe do not authorize this path.

TCP `PLTRTCP1` channel 4 accepts one 49-byte prepare request. Its first byte
is version 1, followed by a fresh 16-byte request ID and a 32-byte public
client key. The 55-byte reply echoes the version and request ID, then the
32-byte drawing key, four IPv4 octets and two little-endian port bytes.
The Linux helper prepares the same short-lived grant through the local
enrollment service. The client checks the advertised fingerprint and peer
address. Only a completed encrypted PLEN proof saves the pin and selection.
Missing or busy tablets, existing choices, cancellation and unsupported
relays leave the desktop sign-in path available.

## Root-only local mutation

The separate abstract UNIX socket is `plank-tablet-drawing-enrollment-v1`.
Production accepts peer uid 0 only; the managed service resolves `plank-relay`
explicitly and checks the server's `SO_PEERCRED` uid before sending. Test uid
substitutions exist only in the isolated test constructor. The public status
socket remains read-only. No unit restriction, capture lease or tablet node is
changed by enrollment.

All integers below are bytes unless otherwise stated. The request is 86 bytes:

| Field | Bytes |
| --- | --- |
| `PLEN` followed by version byte 1 | 5 |
| action: 1 prepare, 2 cancel | 1 |
| request id | 16 |
| Client public identity | 32 |
| target drawing public identity | 32 |

The reply is 22 bytes: the same five-byte prefix, one status byte and the exact
16-byte request id. Status 0 is accepted; 1 invalid; 2 target mismatch; 3 missing,
used or canceled; 4 capacity exhausted. The managed exchange has one 750 ms
deadline across connect, send and all partial reads. The raw service bounds four
local connections individually to 250 ms.

Grants exist only in RAM: at most 16, each with a 120-second lifetime. States are
pending, claimed and consumed/canceled. A wrong Client cannot claim a grant.
Claiming burns that attempt even if proof later fails. Duplicate ids are refused
through the grant lifetime, including consumed/canceled tombstones. Expired
slots may be reused only by another authenticated prepare; the apps always use
a fresh random id. Restart loses all provisional grants, not prior approvals.

## Dedicated network proof

Vision tries advertised network routes and then a verified Bluetooth route
when available. Drawing transport selection remains independent of this proof.

The dedicated prefix is `PLEN` plus version byte 1. Noise uses prologue
`PLANK-DRAWING-ENROLLMENT/1`, distinct from drawing, with the drawing identity as
the responder static key. Records use a two-byte little-endian length:

- Client first Noise record: 112 bytes, including the encrypted 16-byte request id.
- Server second Noise record: 48 bytes with no payload.
- Client encrypted confirmation: 37 bytes; plaintext is the five-byte prefix
  followed by the exact request id.
- Server encrypted committed acknowledgment: the same format.

The server's entire proof has one 10-second deadline, including partial reads and
writes. Existing listener classification is separately bounded to five seconds.
While awaiting confirmation it services local cancellation and process stop.
There is no capture worker, drawing data or desktop session during the proof.
PLANK retries alternate routes only before sending a proof. Ambiguous attempts
are not replayed against another address; start a fresh Setup approval instead.

## Cancellation and qualification

Cancel before confirmation, wrong identity, expiry or replay never creates an
allowlist entry. A cancel after the server's durable commit cannot undo that
approval; a lost acknowledgment is an ambiguous commit, not proof of rollback.
PLANK still saves no local pin on a canceled or incomplete exchange. Previously
saved pins and selection are retained. Vision consumes the ticket before the
proof. Expired tickets are discarded on the next read.

Focused checks exercise the real Linux socket/Noise exchange, authorization
binding, cancellation, replay, wrong target and explicit test-peer refusal. The
managed checks cover owner-only dispatch, strict envelopes, peer verification
and one absolute deadline. Shared app checks cover exact links, receipt state,
expiry and binding; original handoff and picker checks remain active.

Signed builds and source checks do not establish live Keychain sharing or user
acceptance. Check first-time pairing in both launch orders, drawing and
reconnect without ExpressKeys, cancellation, and an existing **Off** selection. Preserve existing pairing and pins;
do not reset the working installation to manufacture a first-time test.
