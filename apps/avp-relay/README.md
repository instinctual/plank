# PLANK AVP Relay

Use a Wacom tablet, USB keyboard or USB mouse with
[PLANK Vision](../apple-client/visionos-native/README.md) on Apple Vision Pro.
A small Linux computer connects these devices to the headset. Vision connects to the workstation. The relay never needs your
workstation password.

## Install the relay

Use the [Linux package](docs/complete-relay-installation.md) for your
[hardware](docs/relay-platforms.md). Choose AMD64 for Ubuntu 26.04 or
ARM64 for Debian 13 on a supported board. One DEB installs both the
management and drawing services. Keep your existing tablet bonds and relay
identity when upgrading.

Use a trusted network. A nearby headset with access to the relay over
Bluetooth or the network can register for drawing and use an available
tablet. One session at a time owns the tablet. Pairing new tablets and
changing network settings require the original administrator’s Setup app.

## Connect by USB

1. On a [supported appliance](docs/linux-ble-package.md#usb-ethernet-appliance-040),
   plug one USB Wacom into the host port and the headset into the USB device
   port. Leave the relay’s Ethernet unplugged. The headset uses Wi-Fi for
   the remote desktop.
2. In Vision, edit the workstation bookmark. Under **Connection**, enable
   **Use Wacom tablet**, save and connect.
3. On a fresh setup Vision can register the wired relay automatically.
   You can leave the Setup app closed. A saved relay or an explicit **Off**
   selection takes priority.

The headset uses a private network over the USB cable. No Bluetooth adapter
is needed. Reconnecting Ethernet restores the saved Bridge or Router mode.

## Connect over a network or Bluetooth

1. Open **PLANK AVP Relay** on the headset and select the relay. A single
   connected USB Wacom is detected automatically. To pair a wireless Wacom,
   follow the [pairing instructions](docs/bluetooth-tablet-pairing.md#pair-using-the-headset-app)
   and choose **Find Tablets** and **Pair**.
2. If prompted, open **PLANK Vision** once. Check the **PLANK** tab for
   **Selected in PLANK Vision**.
   You can now close Setup.
3. Enable **Use Wacom tablet** in the bookmark for automatic connection,
   or leave it off and choose **Pen → Connect Wacom** for a single session.

The **Tablet** tab shows the Wacom connection and a live pressure preview. The
**PLANK** tab shows available routes to Vision. During a session, Vision’s
**Pen** menu shows the active drawing connection. A USB tablet can send
input to Vision over Bluetooth. See the [connection and recovery guide](docs/plank-drawing-handoff.md).

## USB keyboard and mouse

Use PLANK AVP Relay 1.7.13 or later on the headset and Linux relay for live previews.
Plug one USB keyboard and one USB mouse into the relay. A powered hub
lets you keep the Wacom connected too. Moving the hub or replacing the
mouse keeps your settings.

1. Open Vision once. In **PLANK AVP Relay**, select your relay on the
   headset that set it up. You can also connect the headset directly
   to the relay’s USB device port with Ethernet unplugged. For first
   setup without a Wacom, choose **Set Up Relay** if prompted.
2. Before connecting a desktop, open **Keyboard** and type a few words.
   Open **Mouse** to see the cursor, buttons and scroll wheel respond.
   You can close Setup after checking your devices.
3. In **Vision → Edit Bookmark → Connection**, enable **USB Keyboard**
   and **USB Mouse** as needed. Both start off. Save and reconnect.
4. To change workstations, select the other desktop. Open the pen icon
   to check each device. **Off in bookmark** means the device is disabled
   for this workstation. **Ready** means Vision has the device.

Only the active tab previews input. Keyboard shows text from the USB
keyboard using a US layout. Leaving the tab clears the text. Avoid
typing passwords. The app does not save your typing.

Pairing for drawing alone over a shared network does not grant access
to the keyboard or mouse. Use the original Setup app or connect the
headset directly by USB to establish the input pairing. Dev and TestFlight
use separate app identities.

## Development

| Component | Source or guide |
| --- | --- |
| Management and Bluetooth bridge | [C sources](src/), [Linux tools](tools/avp_relay/) |
| Authenticated raw tablet input and reconnects | [Drawing service](drawing/) |
| Headset app | [Setup](setup/), [RelaySetupKit](apple/RelaySetupKit/) |
| Enrollment and transport | [Shared code](shared/), [protocol fixtures](tests/fixtures/plank-drawing-handoff-v1/) |
| Linux builds | [Local packages](../../docs/development/build/local-linux.md#installable-builds), [hosted checks](https://github.com/instinctual/plank/actions/workflows/avp-relay.yml) |
| Headset builds | [Local development](../../docs/development/build/local-apple.md#development-builds), [archives and TestFlight](../../docs/development/build/apple-native-builds.md) |

Use this PLANK checkout for the clients, Setup and both Linux services.
The [package script](scripts/build-relay-deb.sh) uses the shared
[version](../../packaging/VERSION) and [libsodium pin](shared/archives/libsodium.json).
The [relay handoff](HANDOFF.md) tracks build results and device checks.

See [source history](ORIGINS.md), [reader attribution](drawing/vendor/plank-client/VENDOR.md)
and [GPL-3.0 licensing](LICENSE). The [Noise-C vectors](https://github.com/rweather/noise-c/tree/master/tests/vector)
retain their MIT license. The pairing code uses the
[CPace draft 21 vectors](https://datatracker.ietf.org/doc/draft-irtf-cfrg-cpace/21/).
