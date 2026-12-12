# PLANK native Apple clients

[PLANK Vision](visionos-native/) is the remote desktop client for Apple Vision Pro.
Its bookmark editor can arrange two virtual displays side by side in one spatial
window, including displays of different widths. Window and canvas behavior are
documented in the [Vision client guide](visionos-native/README.md).

| Target | Source | Runtime target |
| --- | --- | --- |
| PLANK Vision | [visionos-native](visionos-native/) | visionOS 26 or newer |
| Native Mac pilot | [apple-native](apple-native/) | Apple Silicon, macOS 26.7 or newer |
| iPad pilot | [ios-native](ios-native/) | iPadOS 26 or newer |

The native projects share [models, services, input and media bridges](shared/)
and the [tablet drawing implementation](../avp-relay/drawing/).

Enter the address or hostname first when adding a workstation. The first
part of the hostname becomes the suggested bookmark name. You can edit it
or enter a name yourself when using an IP address.

The browser checks saved workstations while it is open. **Wake PC** starts
off and requires a PLANK Relay with wake support. Turn it on in Vision’s
**Settings → General**, the native Mac pilot’s **Settings** or the iPad
pilot’s **Client Options**. Select a manually saved offline bookmark and
choose **Wake PC**. Wait for the status to change to **Online**.

All three apps remember a workstation's key on the first connection you
start. Each app keeps its own keys on that device. Bookmarks with the same
address and port share a key. If you see **Workstation identity changed**,
cancel and verify the new fingerprint with your administrator before choosing
**Trust New Key**. See [Host identity](../../docs/security/host-identity-trust.md#native-apple-clients).

All three native apps use VideoToolbox hardware decoding, Metal for display
and Opus for audio. Vision checks the [selected video profile](visionos-native/README.md#workstation-bookmarks)
before sign-in. The Mac and iPad pilots use H.265 10-bit 4:4:4.
Playback still needs testing on real hardware.

Develop and submit changes in `instinctual/plank`. The native GitHub workflow
builds with SDK 27 or newer and runs the existing component tests. Use the
[build and TestFlight guide](../../docs/development/build/apple-native-builds.md)
for device and simulator builds and protected Vision delivery.
The [Linux/macOS desktop Client](../client/) has its own packaging and release process.
