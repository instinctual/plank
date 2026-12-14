# AVP relay handoff

## PLANK 1.7.8 builds

The [Linux packages](https://github.com/instinctual/plank/actions/runs/49185412731) passed clean installation
and removal on both architectures at `9b5ef84e637e87bf344473a958054c60dc837c5e`.
[Relay Setup 82.1](https://github.com/instinctual/plank/actions/runs/49185412674) and
[Vision 123.1](https://github.com/instinctual/plank/actions/runs/49185412615) passed unsigned build checks.
The [desktop Wake PC update](../../HANDOFF.md#build-status-and-next-work)
leaves tablet pairing and drawing unchanged. Internal TestFlight remains
on 1.7.7.

## Internal TestFlight and Linux relay 1.7.7

[Relay Setup 81.1](https://github.com/instinctual/plank/actions/runs/49157491863)
and [Vision 121.1](https://github.com/instinctual/plank/actions/runs/49157489352)
are available to internal testers. Both use `main` at
`f67c740a7925bd8a98b174fdfe4fab8a664653a9`. The
[Linux packages](https://github.com/instinctual/plank/actions/runs/49157508128)
passed clean installations on both architectures. The new Mac display wait
is in the clients. Relay behavior and pairing are unchanged from 1.7.6.

## Automatic drawing and internal TestFlight 1.7.6

[Relay Setup 79.1](https://github.com/instinctual/plank/actions/runs/49150320352)
is available to internal testers. It was built on `main` at
[`cdaf08632dbca73d4e4e465ac61b2671752cb446`](https://github.com/instinctual/plank/commit/cdaf08632dbca73d4e4e465ac61b2671752cb446).
Apple confirmed group membership and active beta testing. The
[root handoff](../../HANDOFF.md#build-status-and-next-work) records both app builds.

The 1.7.6 relay packages on `relay-automatic-drawing` use
`6aecf64374a973b0b817dcdd69c9062931c5cc9e`.
[Both Linux packages and clean install checks](https://github.com/instinctual/plank/actions/runs/49145460257)
passed. The ARM64 package was installed over the earlier 1.7.5 candidate.
After reboot all four services were active and the USB Wacom was detected.
Service identities, tablet bonds, drawing approvals and configuration matched
the pre-upgrade state. Keep the main and candidate 1.7.5 packages separate.

[Relay Setup 78.1](https://github.com/instinctual/plank/actions/runs/49145460185) and
[Vision and the native pilots 117.1](https://github.com/instinctual/plank/actions/runs/49145460228)
passed unsigned checks. The archived apps and both relay packages report 1.7.6.
The [updated native clients 118.1](https://github.com/instinctual/plank/actions/runs/49149262829)
passed with the MTU display correction. Earlier TestFlight apps on 1.7.5
may still require **Finish Setup** on the PLANK tab.

With the previous branch package, TestFlight Relay showed the USB Wacom
and delivered preview samples. Vision reported ready. A saved registration
and preview do not establish pen delivery in a desktop session.

On-device validation is still open. Test the new apps on a fresh
headset with one USB Wacom, a direct USB link and no Ethernet. Test automatic
registration on the first Wacom-enabled session without launching Setup,
then check Bluetooth and network selection from a second app identity.
Keep existing selection, Off and busy-pen checks separate. See
[drawing access](drawing/docs/setup-drawing-enrollment.md).

## Earlier releases

Development, builds and internal headset deliveries are maintained in
[PLANK](../../README.md). The [root handoff](../../HANDOFF.md) records current
qualification. [Setup](setup/) owns the headset setup UI. [Drawing](drawing/)
owns the tablet protocol and Linux drawing service. Both services use the
[shared handoff fixtures](tests/fixtures/plank-drawing-handoff-v1/).

The [standalone handoff at import](https://github.com/instinctual/plank-avp-relay/blob/6ae1fb11544e71c4f586e683f94e97609d8c2aef/HANDOFF.md)
records the previous Linux 0.6.8 release and Setup build 41. The original Git
history and [attribution](ORIGINS.md) are preserved here.

The relay reads the [shared PLANK version](../../packaging/VERSION).
The package builder generates its Debian changelog in a clean Git snapshot.
The management and drawing handshakes report the same software version.

For 1.7.5 external testing, [Relay Setup 76.1](https://github.com/instinctual/plank/actions/runs/49081858195)
and [Vision 115.1](https://github.com/instinctual/plank/actions/runs/49081855848)
were assigned to their external groups and submitted to Apple. Both were
waiting for beta review on 2026-12-12. These builds use
`94f42fce4f7cffe1393ac3f13c22552a2e5d4128` and are available internally.

The [Linux packages](https://github.com/instinctual/plank/actions/runs/49078725300)
passed installation and upgrade checks at
`22e08b0d08e1046ef308f6662ea301fd4338ade5`. Keep the saved pairing when
testing a package upgrade.

The relay uses one Linux drawing reader and daemon. The CMake
project here builds the management library and its tests. Build the
[drawing project](drawing/README.md) as well for the daemon. The package
workflow does both. Protocol versions and the two service identities are
unchanged. Setup checks up to four network relays concurrently. Reading
status or canceling a pending registration remains possible while drawing.
New registrations must wait until drawing has stopped.

The [USB-only check](docs/complete-relay-installation.md#check-a-usb-tablet-with-the-headset-on-wi-fi)
passed through step 5 with Dev pair 1.7.2 (19) at
`bcb09946eac0f20b64829f28426d241556d968eb` and temporary Linux service
overrides. The relay had neither Ethernet nor a Bluetooth adapter. Setup
discovered the USB tablet, then stayed closed. With the original LAN hints
unchanged, both manual and automatic attachment delivered movement, balanced
tip events and pressure. Repeat after a cold boot with both saved wired modes.

[Linux relay 1.7.3](https://github.com/instinctual/plank/actions/runs/49074343287)
at `d4d08c564d358f6c7ef1fba0824c07d02244001a` passed both installation
jobs and the ARM64 hardware upgrade. All 50 deployed program files and units
checked against the package matched. Both service identities and approval
stores survived. The Bluetooth bridge now waits up to five seconds for the
opening byte. The drawing and enrollment parsers handle the full record.
Tests cover delayed and split input, cancellation, timeout and peer closure.
The operator reported that the pen appeared to work with Dev 21 after the
upgrade. Confirm the route and reconnect behavior on the current candidate using the
[Bluetooth drawing procedure](docs/plank-drawing-handoff.md#test-a-usb-wacom-with-bluetooth-drawing).

On paired hardware, upgrade without resetting either service identity.
Verify Setup sees the existing enrollment, pen and pressure work through
Bluetooth and the network, and drawing recovers after reconnecting the tablet.

1. Check more than four visible relays, then rename and rediscover one.
2. Read status from Setup while drawing over each transport. Verify that
   pairing and tablet tests cannot steal capture.
3. Unplug the tablet mid-stroke. Confirm that the Host releases the tip
   and the matching tablet returns with working pressure and buttons.
4. Repeat with Bluetooth loss, a relay restart, sleep and a different
   tablet. Check the first pen click after moving the Performance window.
5. Check a new desktop takeover separately. A new desktop transport still
   performs its initial tablet reset.
