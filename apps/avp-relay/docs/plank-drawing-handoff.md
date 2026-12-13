# Setup-to-PLANK drawing handoff

## Operator flow

1. In PLANK AVP Relay, select a relay and pair a tablet. Testing the pen is optional.
2. When prompted, choose **Allow PLANK Vision**. Vision verifies the relay and
   saves its drawing approval. The first registered relay is selected automatically.
3. Open a PLANK desktop. Future sessions use the saved registration.

The PLANK tab shows the registration saved by Vision. If Vision was unavailable,
choose **Register PLANK Vision** there. Use **Connection Details → Register Again**
only to renew a lost approval. A failed attempt leaves existing approvals intact.
Registering another relay keeps the current selection, including **Off**.
An active desktop defers changes until disconnect.

PLANK Vision offers Automatic, Bluetooth or Network for each registered relay.
Automatic tries saved network routes and then Bluetooth. Explicit Bluetooth
and Network selections do not fall back to the other transport. To add a
Bluetooth route, open the relay over Bluetooth in Setup and choose
**PLANK → Connection Details → Refresh Connection**.
A Bluetooth-only handoff can work without a relay network address.

The labels distinguish three links:

- Setup connection: the verified Bluetooth or network management connection.
- Tablet connection: USB or Bluetooth between the Wacom and Linux.
- Drawing connection: authenticated Bluetooth or network between the relay and
  PLANK Vision, carrying raw HID and reverse workstation controls.

## Matching components and installation

PLANK AVP Relay 0.6.8 installs both services in one `.deb`; see
[complete installation](complete-relay-installation.md). The managed service
bridges opaque L2CAP channel 3 traffic to the raw daemon, which owns drawing
authentication, tablet capture and reverse controls. Both services use the
shared exclusive capture lease. Setup and PLANK cannot capture the tablet
simultaneously; stop drawing before changing tablet configuration.

The [drawing service](../drawing/) and the Apple clients build the same drawing
code. The [PLANK Vision client](../../apple-client/visionos-native/) consumes the
same [handoff fixtures](../tests/fixtures/plank-drawing-handoff-v1/) as Setup and
both relay services. See [source history](../ORIGINS.md) for the matching
standalone release. Tablet loss and return can be tested without reconnecting
the desktop. Verify the installed Client on the headset after each migration.

Both signed apps need the same permitted
`la.instinctual.PLANK.DrawingRegistration` Keychain access group. Setup retains
`la.instinctual.PLANK.AVPrelay` and its existing private pairing namespace.
The shared group carries a short-lived offer digest, approval receipts and
display-only registration status. Private keys
remain in the original app-local groups. Updates do not reset current approvals.

## Trust and transport boundaries

Public identities, radio identifiers and addresses are route hints, not approval.
Setup verifies its saved management identity and fresh drawing status before
preparing a short-lived grant bound to the intended Client key and drawing
identity. PLANK requires the exact approved receipt and proves possession of its
private key before the raw service commits enrollment. Only then does PLANK
store the verified drawing pin. Canceled, expired, replayed or mismatched grants
are refused; an ambiguous proof is not automatically replayed. Cancellation
cannot undo a grant already durably committed by the raw service.

The public status socket `plank-tablet-drawing-status-v1` remains read-only.
The separate root-only mutation socket is `plank-tablet-drawing-enrollment-v1`;
management requests require the authenticated current owner. Enrollment does
not acquire tablet capture or open pairing windows. Missing or invalid drawing
metadata reports unavailable while normal Setup management remains usable.

The frozen `plank-drawing-handoff-v1+r3` contract remains TCP-only for V1 callers.
Current Setup opts into V2 to include verified Bluetooth capability and a
peripheral route. See [drawing enrollment](../drawing/docs/setup-drawing-enrollment.md)
and [registered relay transports](../drawing/docs/registered-relay-transports.md).

## Verification and remaining qualification

Run Apple Setup tests, macOS/simulator/device builds, bundle/signing validation,
and both native Linux package and independent installation jobs. Regression
checks cover identity/receipt validation, grant handling, bounded bridges,
status failures, exclusive capture, transport selection and package provenance.

Chris reports successful development-device registration, explicit Bluetooth
and Network drawing with pen controls/reconnect, package migration, sleep/wake,
USB/Bluetooth tablet switching, tablet disappearance/return and service restart
recovery. These results are recorded in the Client build 46 preflight notes.

The Bluetooth drawing test with every relay non-loopback network interface
disabled used a USB tablet. The fully wireless Wacom → relay → Bluetooth AVP
chain still needs separate confirmation, including drawing, pen controls and
reconnect with no TCP fallback. Preserve identities and pairing when deploying
for that test. Periodic video stutters and Host input-queue overflow are separate
Client/Host issues and are not claimed fixed by this release.
