# Native Apple session recovery v1

PLANK Vision, the native Mac pilot and the iPad pilot share this optional
HTTPS extension. A running app can resume an interrupted desktop after a
network failure or sleep. The QUIC protocol, idle timeout and desktop
ownership rules are unchanged. A Host without this extension accepts the
usual launch and requires sign-in again after the transport times out.

## Launch

The Host advertises `<PlankSleepResume>1</PlankSleepResume>` in server
information. The client creates a fresh random 32-byte verifier for each
opted-in launch. It encodes the verifier as 64 lowercase hexadecimal
characters and computes SHA-256 over those **ASCII characters**. The
challenge is the lowercase hex digest.

| Host | Challenge sent with the authenticated launch | Ticket in the successful reply |
| --- | --- | --- |
| Linux | `plankSleepResumeV1` query parameter on `/launch` | `PlankWakeTicket` XML element, 32 bytes as lowercase hex |
| macOS | `sleep_resume_v1` JSON field on `/plank/launch` schema 7 | `wake_ticket` JSON field, 32 bytes as padded Base64 |

Only the digest can appear in a launch URL. Keep the ticket and verifier
in process memory and out of logs, bookmarks and scene restoration. A
missing or malformed ticket disables recovery for this launch.

## Returning to the desktop

1. When an established stream loses its connection during active use,
   The client starts a five-minute wait in the same window. On headset lock
   or backgrounding, the five minutes start when the user leaves. A failure
   reported while away or within 12 seconds of returning uses that original
   deadline. A later, unrelated network failure starts a new wait. Repeated
   notifications never extend a wait already in progress.
2. The client waits for the desktop to become active. Vision also waits for
   protected data to become available.
   A surviving connection only needs a fresh picture after unlock.
   The Host releases the failed media stream and may retain its authenticated
   account for up to five minutes from teardown. Linux retains the PAM session.
   macOS restores the display and checks the graphical account before reuse.
3. The client sends `POST /plank/auth/wake` to the same pinned HTTPS endpoint.
   The JSON object contains exactly `version` (integer 1), `ticket` (the
   returned string) and `verifier` (the original 64 characters).
4. The Host checks the peer, ticket and proof. A successful exchange
   consumes the ticket and returns `state=authenticated` and a fresh
   `session_token`. The setup token expires in at most 30 seconds or at the
   Host's original deadline, whichever comes first. It cannot take over
   another stream. The Client repeats display setup and launch in the same
   window, with a new challenge. If the app becomes inactive during the
   exchange, it holds the successful response only until that deadline.
   Returning in time continues setup without redeeming the ticket twice.

The client retries a `busy` reply, HTTP 503 or temporary network unavailability
with delays from 250 ms to five seconds until the deadline. A denial,
expired proof, changed Host identity or malformed reply ends the attempt.
An explicit disconnect, window close or app relaunch discards the proof.
Another stream taking ownership invalidates any previous ticket and pending
setup token. Session recovery never submits a password.

## Linux login screen

Opening the Linux user desktop is a separate step during initial sign-in.
The greeter revokes its ticket when it exits. The native Apple clients accept
the [desktop handoff notice](output-topology.md#expected-desktop-handoff-status)
only on a negotiated Linux connection. A valid notice leaves the stream
running. A close within five seconds allows the Client to show **Opening
your desktop…**. Takeover ends the session.

Preparing a display layout can replace a worker before the login screen
opens. This can renew sign-in once. A repeated challenge to renew that
step ends startup. Only an authenticated greeter launch with a worker UUID can carry the
original startup sign-in across this step. The Client checks for a different
nonzero worker UUID using credential-free HTTPS on the same workstation.
It requires the existing machine pin, the original QUIC certificate and
the same workstation ID. Readiness checks can repeat until the replacement
also advertises video readiness. A single fresh PAM
exchange must confirm the user desktop before the Client requests a new
topology and launch. The original 45-second startup limit includes time
at the Linux login screen. Discard the in-memory sign-in on use, expiry,
backgrounding, disconnect or failure. An ordinary desktop interruption
or wake uses only the ticket described above.

## Interoperability checks

For a verifier of 64 ASCII zeroes the challenge is
`60e05bd1b195af2f94112fa7197a5c88289058840ce7c6df9693756bc6250f55`.
The shared client and both Host suites use this vector. Check wrong peer, wrong
proof, replay, expiry and competing launches. With both Host platforms, drop
the active network route for longer than the QUIC timeout, restore it and
verify live video and input in the original window. Repeat with Disconnect
while waiting. Compare a brief removal, a sleep longer than the QUIC timeout
and a sleep over five minutes.
Verify that manual disconnect and a new owner prevent automatic recovery.
