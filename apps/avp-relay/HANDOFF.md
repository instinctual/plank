# AVP relay handoff

## 1.8.4 build verification

The [December 24 record](../../HANDOFF.md#full-package-check-on-december-24)
lists the checksums and elapsed times for both Linux packages and the
[Setup 102.1 archive](https://github.com/instinctual/plank/actions/runs/51630550082).
The Ubuntu AMD64 and Debian ARM64 packages each passed 101 libsodium tests,
35 management tests, 27 drawing tests and the container install, upgrade
and removal checks. The ARM64 build used emulation. Hardware testing remains
separate.

Vision 147.1 and Setup 102.1 were unsigned archive checks. The last verified
internal builds remain [Vision 139.1](../../HANDOFF.md#internal-testflight-1714)
and [Setup 89.1](../../HANDOFF.md#internal-testflight-1710). The last installed
Linux relay was 1.7.13. Use Relay Dev 1.7.13 (26) for the live preview checks.

## Live device previews in 1.7.13

[Build and installation record](../../HANDOFF.md#live-usb-tests).
Use Relay Dev 1.7.13 (26), Vision Dev 1.7.14 (24) and Linux relay
1.7.13. The upgrade kept both registrations and all settings. The relay recognized
one USB Wacom, keyboard and mouse, with USB Ethernet and LAN connected.

The operator confirmed all three device tabs started immediately in
build 25. The native text field also summoned the visionOS keyboard.
The operator verified that build 26 displays USB typing directly on the
glass and keeps the visionOS keyboard closed.
The active Keyboard tab owns the temporary US layout text. Leaving the
tab or app clears it. Mouse shows movement, button presses and scroll
direction. Tablet shows pressure and pen position inline.

The [preview protocol](docs/linux-ble-package.md#sharing-a-linux-host-with-the-raw-plank-relay)
uses version 2. Tests with synthetic devices verify rapid presses and
modifiers, device removal, stale connections and the desktop reclaiming
the tablet. All 35 management and 27 drawing checks passed.

**Remaining hardware checks** · Change tabs mid-press and verify that
the previous display clears. Start a Vision desktop during the tablet
preview and verify normal pen, keyboard and mouse input.

## Automatic device selection in 1.7.11

See the [1.7.11 candidate record](../../HANDOFF.md#automatic-relay-input)
for package and source verification. Setup has inline device status and
activity tests. The administrator or an isolated cable pairs the Vision
identity. Drawing-only registrations over a shared network do not gain
keyboard or mouse access. Use one device of each kind. A session must
still enable each input in its own bookmark.

The operator confirmed keyboard and mouse input on Dev 22 after enabling
both switches. A cable change broke the old port-specific selections.
The previous pair was Dev 23 and Linux 1.7.11. The relay recognized
the existing input identity, a USB keyboard, a USB mouse and a USB Wacom.
All four services were active, all 75 files under `/usr` matched, and all
nine saved configuration and identity checksums were unchanged at upgrade.
The operator confirmed USB Ethernet recovery with a known data cable and
the hub present. The management service reported both links connected.
Physical input switching and a mouse smoothness comparison over the
restored USB data link still need verification. Build 23 uses Host cursor
feedback. It does not apply the headset mouse speed slider to USB counts.

## Relay input 1.7.10

[Vision 132.1 and Relay Setup 89.1](../../HANDOFF.md#internal-testflight-1710)
were verified in their internal groups. Both Dev apps were previously
verified as 1.7.10 (22). Test with one matching pair at a time.

The verified Debian 13 ARM64 package upgraded the test relay from 1.7.6
in place. All 75 packaged files checked under `/usr` matched. Eight
configuration and identity files were unchanged. Four services, the USB
broker, management status and the drawing listener were ready. Device
inventory reported a USB keyboard and mouse. No Wacom was attached.
The install preserved the administrator and both drawing registrations.
No input was captured and no device approval was granted during verification.

The [build record](../../HANDOFF.md#relay-devices-and-vision-sessions)
has the exact source, Actions runs, package catalog and checksums.
In 1.7.10, the administrator approved one USB keyboard and one mouse
separately in Setup. For later builds see [automatic device selection](#automatic-device-selection-in-1711). A drawing-only registration
does not authorize either device. The direct cable can commission an
unowned relay without a tablet. Both new bookmark options default off.

The [drawing protocol](drawing/README.md#active-desktop-routing) uses a
new encrypted selection and acknowledgement on the existing link. A
switch releases old input, discards old reports and starts a fresh Wacom
generation. A temporary tablet capture lease can delay Wacom attachment
while the other devices remain usable.

**Isolated verification** · All 35 management and 27 drawing tests passed.
The drawing suite also passed with address and undefined-behavior
sanitizers. A separate Linux test used synthetic evdev pipes and the
production local broker, drawing session and Noise codec in an isolated
network namespace. The TCP and Bluetooth stream modes each passed 100
route changes and 1,600 synthetic input records. The test did not use a
physical tablet, keyboard, mouse, headset or Bluetooth radio.

**Pending** · Use the [device test plan](docs/complete-relay-installation.md#check-input-across-two-vision-desktops)
with separate Linux and Mac Hosts. Verify hardware decode, active audio,
selection, held input, end-of-session cleanup, unplug, reconnect and
approval revocation.

## Internal TestFlight 1.7.9

[Vision 127.1](https://github.com/instinctual/plank/actions/runs/49202510569)
and [Relay Setup 85.2](https://github.com/instinctual/plank/actions/runs/49202513129)
are available to their respective internal groups. Apple confirmed both
builds are in beta testing. The [delivery record](../../HANDOFF.md#internal-testflight-179)
includes the source commit, archive checksums and receipt locations.

## PLANK 1.7.9 test builds

[Both Linux packages](https://github.com/instinctual/plank/actions/runs/49200007489)
passed clean installation and removal. [Relay Setup 84.1](https://github.com/instinctual/plank/actions/runs/49200007551)
and [Vision 126.1](https://github.com/instinctual/plank/actions/runs/49200007581)
passed unsigned checks. The [1.7.9 catalog](https://github.com/instinctual/plank/blob/86818c5372a95f5b95c3d34a5470e681b097a333/HANDOFF.md#current-desktop-packages)
records the downloads, source commit and hashes. The workstation browser
was removed. The relay still advertises setup and drawing services. Confirm
pairing and pen input on hardware before acceptance. The Linux packages remain unpublished.

## PLANK 1.7.8 release

The [GitHub release](https://github.com/instinctual/plank/releases/tag/v1.7.8) includes both
[Linux packages](https://github.com/instinctual/plank/actions/runs/49189785046) from `7282e5cb05c207a39fbf74ce1cab010e99bcd0c8`.
Fresh install and removal passed on Ubuntu 26.04 AMD64 and Debian 13
ARM64. The downloaded packages match the published checksums.

[Relay Setup 83.1](https://github.com/instinctual/plank/actions/runs/49189785142) and
[Vision 124.1](https://github.com/instinctual/plank/actions/runs/49189796570) passed unsigned build checks.
The [Wake PC update](../../HANDOFF.md#build-status-and-next-work) belongs to
the Qt desktop Clients. Tablet pairing and drawing are unchanged.

## Internal TestFlight and Linux relay 1.7.7

[Relay Setup 81.1](https://github.com/instinctual/plank/actions/runs/49157491863)
and [Vision 121.1](https://github.com/instinctual/plank/actions/runs/49157489352)
were the previous internal builds. Both used `main` at
`f67c740a7925bd8a98b174fdfe4fab8a664653a9`. The
[Linux packages](https://github.com/instinctual/plank/actions/runs/49157508128)
passed clean installations on both architectures. The new Mac display wait
is in the clients. Relay behavior and pairing are unchanged from 1.7.6.

## External TestFlight 1.7.5

On December 13, [Vision 115.1](https://github.com/instinctual/plank/actions/runs/49081855848)
and [Setup 76.1](https://github.com/instinctual/plank/actions/runs/49081858195)
were assigned to external groups and waiting for Apple review. Check both
groups before telling external testers the builds are available.

## Last installed evidence and next checks

The ARM64 candidate from [the 1.7.6 workflow](https://github.com/instinctual/plank/actions/runs/49145460257)
survived a reboot with all four services active, the USB Wacom detected,
and the existing identities, tablet bonds, drawing approvals and configuration
intact. The prior preview and registration checks do not establish live pen
delivery on a newer package.

[Vision Dev and Relay Dev 21](https://github.com/instinctual/plank/commit/914cb0172a7a645d58691b3dfeb824ccc3f79b4b)
were installed separately from TestFlight. Dev 19 delivered hover, pressure
and tip events with a USB tablet and a direct USB link while Setup was closed.
Repeat on the packaged relay after a cold boot. Keep existing registrations.

1. On a fresh headset, attach one USB Wacom and the headset to the relay.
   Leave Ethernet unplugged. Test **Use Wacom tablet** without launching
   Setup. Verify an explicit **Off** selection is respected.
2. Verify **Pen → Connect Wacom** works for one session and leaves the bookmark
   unchanged. Compare USB, [Bluetooth](docs/plank-drawing-handoff.md#test-a-usb-wacom-with-bluetooth-drawing)
   and network routes. The live route is shown in Vision.
3. Upgrade a paired relay without resetting either service identity. Confirm
   drawing with Dev and TestFlight, one at a time. Only the original
   administrator should be able to manage the tablet and network.
4. Check discovery with more than four relays and a changed Bonjour address.
   Query status while drawing. Confirm that competing capture requests and
   the Tablet preview cannot take control.
5. Disconnect during a stroke. Check that the tip releases and the matching
   tablet returns with working buttons and pressure. Repeat with Bluetooth
   loss, a relay restart, sleep and a new desktop takeover.

[Build and installation](README.md) · [Registration](drawing/docs/setup-drawing-enrollment.md)
· [Earlier test results](https://github.com/instinctual/plank/blob/cdceab45fd195487f2cb8ba14de63df4b03554d3/apps/avp-relay/HANDOFF.md)
