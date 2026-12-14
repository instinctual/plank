# Complete Relay installation

One installer includes management, Bluetooth and TCP drawing, and Setup-mediated
Client enrollment. Native Ubuntu 26.04 amd64 and Debian 13
arm64 package and installation checks qualify the supported userspaces; each
Armbian board, kernel and radio still needs hardware qualification.

Chris's paired development-device checks covered registration, Bluetooth and
network drawing, reconnect, sleep/wake and tablet/service recovery. The relay
network-isolation test used a USB tablet. Simultaneous wireless Wacom input and
an isolated Bluetooth drawing link remain unqualified. See the
[handoff guide](plank-drawing-handoff.md) for exact Client requirements.

## One package, two services

The managed `plank-avp-relay.deb` builds and installs both executables:

| Service | Account | Purpose |
| --- | --- | --- |
| `plank-avp-relay` | root, existing restricted capabilities | Setup management, tablet preview, approved USB keyboard and mouse input, and the L2CAP bridge |
| `plank-tablet-relay` | plank-relay | Authenticated drawing and input routing, reverse Host control, shared capture lease and public status |

The raw executable is package-owned at `/usr/libexec/plank-tablet-relay`.
The package creates its service account, installs scoped Wacom USB/Bluetooth
permissions, enables both services through debhelper and retains raw state in
`/var/lib/plank-tablet-relay` with mode 0700. It does not add a capability to the
managed service or consolidate the two daemons. Both implementations already
use the same exclusive capture lease.

An unconfigured installation listens on local IPv4 interfaces at TCP 28990.
Reachable clients can register for drawing over an encrypted setup connection.
Use trusted networks and devices. The existing `/etc/default/plank-tablet-relay` operator choice
is a conffile and remains authoritative on upgrade. Set `PLANK_RELAY_BIND` to a
specific local address or loopback to restrict TCP. Bluetooth drawing has its
own local socket and does not depend on this network bind. The drawing service
does not change firewall rules. The [USB appliance helper](linux-ble-package.md#usb-ethernet-appliance-040)
manages its own forwarding rules on supported boards.

## Check input across two Vision desktops

Keyboard and mouse access belongs to the paired headset. Device selection
belongs to the Vision bookmark. The management service supplies events over a local socket to the authenticated drawing
service. The same installer and ports serve all three device types.

1. Use a powered hub with a Wacom, USB keyboard and mouse. Follow
   [the headset setup steps](../README.md#usb-keyboard-and-mouse), verify
   that Keyboard takes USB input immediately without opening the visionOS
   keyboard. Try Shift, repeated letters, Backspace and Clear. Check cursor
   movement, clicks and both scroll axes in Mouse.
   Confirm Tablet shows pressure. Change tabs mid-press and verify the
   old display clears. Leave Keyboard and confirm its text clears.
   Check that Vision can take the Wacom while a preview is active. Use
   synthetic input and close Setup before the next test.
2. Open different Linux and Mac workstations on the same headset. Confirm
   that both videos update and that only the selected desktop plays audio.
   Try distinct bookmark device selections and a bookmark with all three off.
3. Hold Shift and a mouse button while switching. Check the old desktop for
   releases and the new one for an unintended click. Repeat during pen
   contact. Check tip pressure, both wheel directions and ordinary typing.
4. Move the keyboard and mouse to different USB ports. Test bookmark opt-out, backgrounding,
   an interrupted stream, a relay restart and closing the selected desktop.
   No other desktop should take over without a deliberate selection.
5. Repeat over the direct headset cable, LAN and Bluetooth. On an unclaimed
   test relay, check first setup with only a USB keyboard or mouse over the
   isolated cable. A drawing-only headset must have no keyboard or mouse
   access.

## Check a USB tablet with the headset on Wi-Fi

Use a USB data cable between the headset and the relay. The relay may
power on even if the cable cannot carry data. **Network → USB Ethernet**
shows the link to the headset. Seeing a keyboard, mouse or Wacom under
the matching tab confirms the accessory side of the connection. If the relay
gets power from the headset, shut it down before swapping that cable.

On a fresh headset, leave Setup closed, connect only the headset and one Wacom
to the two USB ports, enable **Use Wacom tablet** and connect. Verify automatic
registration, hover, pressure and tip clicks. Reconnect after a cold boot. On
a configured relay, verify Dev and TestFlight each work without losing the
other registration. Try another headset while drawing and check that it
cannot take the first headset’s active tablet lease.

For the saved relay and transport switching checks, use the following steps.

1. Start with an approved relay and a saved Vision bookmark. Use Automatic or
   Network for drawing. Leave the saved LAN addresses in place.
2. Plug the Wacom into the relay's USB host port and the headset into its
   USB device port. Disconnect Ethernet. The relay needs no Bluetooth adapter.
3. Confirm Setup discovers the relay and lists the USB tablet. Close Setup
   and keep it closed for the next two steps.
4. Leave **Use Wacom tablet** off. Connect in Vision. Sign-in should proceed
   without a relay check. Use **Pen → Connect Wacom**. Verify hover, pressure
   and tip clicks on the workstation. Disconnect.
5. Enable **Use Wacom tablet** on the bookmark. Reconnect and repeat the pen
   checks without opening Pen. Both sessions should use the headset's Wi-Fi
   for the desktop and the USB link for the tablet.
6. Reconnect Ethernet and check that the original network mode returns.
   Test both transitions and a cold boot with the installed package. Neither
   a pairing reset nor an address refresh in Setup should be necessary.

## Reproducible source

The PLANK checkout contains the raw drawing service in `apps/avp-relay/drawing/`.
The installer builds both services from the same PLANK commit. Its provenance
records that commit, the drawing source path and its Git archive digest. Both
Linux package architectures run the shared handoff fixtures. See
[import provenance](../ORIGINS.md) for the earlier release pin.

The raw build uses the same private, checked libsodium as the managed build.
Both CTest suites run with assertions enabled. Avahi is a required build input,
so automatic raw listener discovery cannot silently disappear. Package
provenance includes the drawing source digest. The drawing license and
[reader attribution](../drawing/vendor/plank-client/VENDOR.md) ship with the installer.

## Existing hand-installed raw service

The package refuses installation **before unpacking** if it sees a raw unit in
`/etc/systemd/system` or `/run/systemd/system`, or an executable in
`/usr/local/libexec/plank-tablet-relay`. Such a unit shadows the package unit.
The installer never stops or removes those unowned files automatically.

Migration is a separate, reviewed maintenance step while drawing and Setup
preview are stopped: retain a rollback bundle of the exact existing unit,
executable, operator configuration and private state; stop the old service;
move only the backed-up local unit/executable aside; reload systemd; then install
the candidate package. Keep the same `plank-relay` account and existing state.
Do not reset identities, approvals, bonds or configuration to make installation
pass. If any destination, ownership or symlink differs, inspect it before
migration. This source slice does not authorize that live maintenance step.

Removal stops/removes package-owned programs and services. Raw private state,
service account and approvals are retained, including on purge, so a later
installation does not silently create a different Relay identity.

## Verification scope

Focused source checks exercise exact source preparation, a wrong archive hash,
working-tree independence, Wacom-only permission refresh and refusal of an
unmanaged installation. The existing extracted-package smoke additionally
requires the raw executable, unit, permissions, bind conffile and provenance.
The Linux package workflow builds both suites, checks systemd units and installs
and removes the full package in disposable amd64/arm64 environments.

Use the [current package checks](https://github.com/instinctual/plank/actions/workflows/avp-relay.yml)
for each candidate. Validate physical capture and radio timing on paired
hardware. Preserve state and retain rollback packages when qualifying a
live relay. Do not reset pairing to make a test pass.
