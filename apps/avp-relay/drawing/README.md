# PLANK AVP drawing service

The Linux drawing service reads a USB or bonded Bluetooth Wacom tablet.
PLANK Vision forwards its raw HID reports to the authenticated Linux Host
and sends Host replies back to the tablet. Only Vision connects to the
desktop. The relay never needs the workstation credentials.

Use the [combined Linux installer](../docs/complete-relay-installation.md).
The management service provides discovery, enrollment and tablet tests.
The drawing service owns the physical tablet while you draw. Both services
and the native apps use the [PLANK version](../../../packaging/VERSION).
The PLTR envelope remains at version 1. The encrypted HELLO range
negotiates routed input at version 2. Older peers keep the original Wacom
session. The workstation protocol is unchanged.

## Active desktop routing

The Linux drawing service and native client negotiate the same extension
over a direct cable, TCP or Bluetooth. Integers are little endian. Only
the authenticated, ordered stream carries the following messages.

| Message | Bytes | Meaning |
| --- | ---: | --- |
| ROUTE (13) | 5 | Device mask followed by a strictly increasing nonzero 32-bit selection number. Bits 0, 1 and 2 request Wacom, keyboard and mouse. Zero pauses all three. |
| ROUTE_ACK (14) | 5 | Echo the selection after stopping the old readers. The client ignores input until its latest selection is acknowledged. |
| INPUT (15) | 10 | Kind and value followed by four 16-bit words. Kind 0 reports the present USB mask. Kind 2 reports key up or down and a keyboard-page HID usage. Kind 4 reports left, middle and right button bits, signed X and Y motion and vertical and horizontal wheel units (120 per detent). Unused words are zero. |

The management service checks the drawing service’s Unix credentials
and the Noise client key against the paired headset identities. It opens
only the USB interfaces requested by the current route or an explicit
five-second local activity test. Unplug, lost synchronization, revocation
or loss of the local link clears the device state. The drawing service
never receives input from the activity test. No typed text or key history
is stored. The headset sends the ordinary PLANK keyboard, absolute pointer,
button and scroll events to one Host. Wacom retains its own raw HID
generation, descriptor exchange and Host acknowledgement.

## Drawing and recovery

- Direct TCP and Bluetooth use the same drawing session. The Bluetooth
  bridge moves opaque bytes on socket readiness, independently of Setup
  and Wi-Fi operations. The raw service performs identity verification.
- While drawing, Setup can still query status and cancel a pending approval.
  A new drawing registration returns busy. Retry it after disconnecting.
- The [reader](src/linuxrawwacom.cpp) waits for device or control events.
  It processes up to 32 reports per interface per turn. Its output queue
  holds up to 256 frames and 256 KiB. Overflow ends the affected drawing
  link so an input release cannot silently disappear.
- Unplugging the tablet, losing focus or reconnecting the relay suspends the
  current generation. The Host releases held contacts and can reuse a
  matching device. Changed descriptors or failed contact cleanup permit
  replacement. Input resumes after a new attachment and acknowledgement.
  A new desktop transport retains the separate
  [first-attachment reset](../../apple-client/visionos-native/README.md#tablet-session-lifecycle).

## Capture ownership

The raw worker and the separate managed Setup service coordinate tablet access
through one Linux abstract `AF_UNIX` datagram socket. Its address bytes are a
leading NUL followed by `plank-tablet-capture-v1`, with no trailing NUL. Each
service binds a nonblocking, close-on-exec socket before starting exclusive
tablet work and holds its descriptor until that work stops. A second bind fails
immediately; closing the descriptor or ending the process frees the address.
The Relay obtains this lease after authenticated `SESSION_READY`, before
constructing the Wacom worker, and releases it after the worker joins. When
Setup owns capture, the Relay logs the specific conflict and closes the new
session; the current wire format has no distinct busy message for the Client.
Explicit pairing and the five-second physical pairing window use the same
lease. The idle Pad reader remains read-only and nonexclusive; a pairing chord
cannot open a window while Setup owns capture. Both services must include this
guard before they run together on a NUC.

## Build and test

Run the two CTest suites from their own source directories. This directory
builds the drawing executable and tests. Its parent builds the management
library and tests. The Linux package runs both. For a local drawing check,
install the libudev, Avahi and libsodium development files, then run

```sh
cmake -S . -B build
cmake --build build
ctest --test-dir build --output-on-failure
```

The Noise test is built on Linux when `pkg-config` finds libsodium 1.0.19 or
newer. If libsodium is installed in a private prefix, set `PKG_CONFIG_PATH` to
its `lib/pkgconfig` directory before configuring. A missing or older version
disables the Noise target; it must be present for a Relay build that opens a
link. On the development NUC, libsodium 1.0.22 was built into a temporary
project-local prefix from its immutable source archive after verifying its
Minisign signature with the [publisher's documented key](https://doc.libsodium.org/installation).

The [native Apple clients](../../apple-client/) build this drawing library
alongside the Linux service. Both sides verify the same [handoff vectors](../tests/fixtures/plank-drawing-handoff-v1/).

The identity store requires an existing owner-only `0700` directory. It
creates `identity.key`, `paired-clients.json`, and `store.lock` as `0600` files.
The worker also reserves each raw-HID attachment generation in
`tablet-generation.bin` as an owner-only `0600` file before sending `DEVICE`.
That counter continues across Relay process restarts, so a reconnect does not
reuse the generation of the tablet still attached to the Host. Unsafe or
malformed counter files prevent attachment.
The allowlist is strict version-1 JSON with lowercase hexadecimal public keys:
`{"version":1,"clients":["<64 hex digits>"]}`. Existing files with unsafe
permissions, links, or malformed content fail closed. Keys enter that list
only after successful enrollment or physical pairing.

`tests/noise_vector.inc` is a subset of the public
[Noise-C test vectors](https://github.com/rweather/noise-c/tree/master/tests/vector)
(MIT licensed). The production Noise prologue is fixed to
`PLANK-TABLET-RELAY/1` plus a one-byte link type, so Bluetooth LE and TCP
sessions cannot be swapped.

The CPace suite is pinned to
[`draft-irtf-cfrg-cpace-21`](https://datatracker.ietf.org/doc/draft-irtf-cfrg-cpace/21/),
Appendix B.3. Its code-derived intermediate key must be confirmed in both
directions before pairing keys are stored. The confirmation construction is
specified in the PLANK plan and tested here; it is a PLANK protocol choice,
not a claim that the CFRG draft defines those tags.

Licensed under GPL-3.0-or-later. See the [reader attribution](vendor/plank-client/VENDOR.md).

Registered Relay transport selection is specified in
[Registered Relay drawing connections](docs/registered-relay-transports.md).
