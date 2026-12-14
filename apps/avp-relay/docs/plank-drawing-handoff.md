# Setup-to-PLANK drawing handoff

## Operator flow

1. Open PLANK AVP Relay and select your relay. The app recognizes the current
   tablet automatically. To pair a new Bluetooth Wacom, use the original setup
   app, put the tablet in pairing mode, tap **Find Tablets**, then **Pair**.
2. Stay in Relay. Pairing also starts drawing setup for PLANK Vision on
   this headset. If Vision is closed, choose **Open PLANK Vision** once
   and keep Relay open while the apps verify the connection.
3. Check the **PLANK** tab for **Selected in PLANK Vision**. You can now close
   Relay Setup. Open the desktop and choose **Pen → Connect Wacom**. For
   automatic attachment, enable **Use Wacom tablet** in the bookmark's
   **Connection** tab. **Test Tablet** is optional.

If both the headset and a single Wacom connect to the relay by USB, disconnect
Ethernet and keep the headset on Wi-Fi. On a first connection you can skip
Setup. Turn on **Use Wacom tablet** and connect in Vision. A saved relay or
an explicit **Off** selection takes precedence. See the
[direct USB protocol](../drawing/docs/setup-drawing-enrollment.md#direct-usb).

If you have a paired tablet from an earlier version, choose **Finish Setup**
on the PLANK tab. If the two-minute request expires, open Vision and choose
**Try Again** in Relay. The tablet stays paired. To renew a lost approval,
use **Connection Details → Verify Again**.
The first registered relay is selected automatically. Registering another
relay keeps the current selection, including **Off**. Finish any active
desktop session before changing the drawing setup.

PLANK Vision offers Automatic, Bluetooth or Network for each registered relay.
Automatic looks up the selected relay with Bonjour, then tries saved network
addresses and finally Bluetooth. Explicit Bluetooth
and Network selections do not fall back to the other transport. To add a
Bluetooth route, select the approved relay over Bluetooth in Setup. When
Setup verifies it, Vision learns the adapter automatically. If a desktop is
already open, the update waits until you disconnect.
A Bluetooth-only handoff can work without a relay network address.

The **Devices** tab shows how the Wacom connects to the Linux relay.
**Tests and Diagnostics** offers **Test Relay Connection** and **Check Drawing Access**.
The **PLANK** tab shows available drawing connections. During a session the
Vision **Pen** menu shows which connection actually authenticated.

Keyboard and mouse pairing is separate from drawing-only access. Follow
[the USB device steps](../README.md#usb-keyboard-and-mouse) on the
administrator headset. Relay Setup can stay closed while Vision switches
between workstations.

### Test a USB Wacom with Bluetooth drawing

1. If the relay has one USB host port, connect a powered USB data hub to it.
   Plug the Wacom and the Bluetooth adapter into the hub. Keep the headset on
   Wi-Fi for the desktop. The Wacom does not need Bluetooth pairing.
2. With the desktop disconnected, select the relay over Bluetooth in Setup.
   Verify that **Devices → Wacom tablet** shows USB. Stop **Test Tablet** if it is running.
3. Check that **PLANK** lists Bluetooth under **Relay → PLANK Vision**.
   Keep the existing pairing.
4. In Vision choose **Settings → Tablet Relay → Drawing connection → Bluetooth**.
   Close Setup. Connect to the desktop with Wacom enabled and check that
   **Pen** shows **Bluetooth**. Try hover, pressure and tip clicks. Disconnect
   and repeat to verify that the saved choice works without reopening Setup.

## Matching components and installation

PLANK AVP Relay installs both services in [one Debian package](complete-relay-installation.md).
The managed service
bridges opaque L2CAP channel 3 traffic to the raw daemon, which owns drawing
authentication, tablet capture and reverse controls. Both services use the
shared exclusive capture lease. Stop drawing before testing or changing the
tablet in Setup.

The [drawing service](../drawing/) and the Apple clients build the same drawing
code. The [PLANK Vision client](../../apple-client/visionos-native/) consumes the
same [handoff fixtures](../tests/fixtures/plank-drawing-handoff-v1/) as Setup and
both relay services. See [source history](../ORIGINS.md) for the matching
standalone release. Tablet loss and return can be tested without reconnecting
the desktop. Verify the installed Client on the headset after each migration.

Both signed apps need the same permitted
`la.instinctual.PLANK.DrawingRegistration` Keychain access group. Setup retains
`la.instinctual.PLANK.AVPrelay` and its existing private pairing namespace.
The shared group carries Vision’s public identity, a one-use drawing request
and display-only registration status. Private keys stay in each app’s own group. Updates do not reset current approvals.

## Trust and transport boundaries

Public identities, radio identifiers and addresses are route hints, not approval.
Setup verifies its saved management identity and fresh drawing status before
preparing a short-lived grant bound to the intended Client key and drawing
identity. Vision consumes the matching request once and proves possession of
its private key before the raw service commits enrollment. Only then does PLANK
store the verified drawing pin. Canceled, expired, replayed or mismatched grants
are refused; an ambiguous proof is not automatically replayed. Cancellation
cannot undo a grant already durably committed by the raw service.

The public status socket `plank-tablet-drawing-status-v1` remains read-only.
The separate root-only mutation socket is `plank-tablet-drawing-enrollment-v1`;
the active encrypted Setup session can request drawing access. Enrollment does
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
