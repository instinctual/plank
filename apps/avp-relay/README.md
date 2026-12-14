# PLANK AVP Relay

Use a Wacom tablet with [PLANK Vision](../apple-client/visionos-native/README.md)
on Apple Vision Pro. A small Linux computer connects the tablet to the
headset. Vision connects to the workstation. The relay never needs your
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
   **Selected in PLANK Vision**. Stop **Test Tablet** if you used it.
   You can now close Setup.
3. Enable **Use Wacom tablet** in the bookmark for automatic connection,
   or leave it off and choose **Pen → Connect Wacom** for a single session.

The **Tablet** tab describes the Wacom’s link to the Linux relay. The
**PLANK** tab shows available routes to Vision. During a session, Vision’s
**Pen** menu shows the active drawing connection. A USB tablet can send
input to Vision over Bluetooth. See the [connection and recovery guide](docs/plank-drawing-handoff.md).

## Development

| Component | Source or guide |
| --- | --- |
| Management and Bluetooth bridge | [C sources](src/), [Linux tools](tools/avp_relay/) |
| Authenticated raw tablet input and reconnects | [Drawing service](drawing/) |
| Headset app | [Setup](setup/), [RelaySetupKit](apple/RelaySetupKit/) |
| Enrollment and transport | [Shared code](shared/), [protocol fixtures](tests/fixtures/plank-drawing-handoff-v1/) |
| Builds | [Linux packages](https://github.com/instinctual/plank/actions/workflows/avp-relay.yml), [Apple builds and TestFlight](../../docs/development/build/apple-native-builds.md) |

Use this PLANK checkout for the clients, Setup and both Linux services.
The [package script](scripts/build-relay-deb.sh) uses the shared
[version](../../packaging/VERSION) and [libsodium pin](shared/archives/libsodium.json).
The [relay handoff](HANDOFF.md) tracks build results and device checks.

See [source history](ORIGINS.md), [reader attribution](drawing/vendor/plank-client/VENDOR.md)
and [GPL-3.0 licensing](LICENSE). The [Noise-C vectors](https://github.com/rweather/noise-c/tree/master/tests/vector)
retain their MIT license. The pairing code uses the
[CPace draft 21 vectors](https://datatracker.ietf.org/doc/draft-irtf-cfrg-cpace/21/).
