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

The three apps use the same [session and media code](shared/) and
[tablet drawing implementation](../avp-relay/drawing/). Each keeps its
own bookmarks, settings and trusted workstations.

Enter the address or hostname first when adding a workstation. The first
part of the hostname becomes the suggested bookmark name. You can edit it
or enter a name yourself when using an IP address.

The browser checks saved workstations while it is open. **Wake PC** starts
off and requires a PLANK Relay with wake support. Turn it on in Vision’s
**Settings → General**, the native Mac pilot’s **Settings** or the iPad
pilot’s **Client Options**. Select a manually saved offline bookmark and
choose **Wake PC**. The confirmation fades after five seconds. Errors stay
visible until dismissed. Wait for **Online** before connecting.

To delete a saved entry, choose **Remove Bookmark** and confirm the name
and address. Disconnect first if you are using that bookmark. Other
bookmarks and the workstation's trusted key stay on the device.

All three apps remember a workstation's key on the first connection you
start. Each app keeps its own keys on that device. Bookmarks with the same
address and port share a key. If you see **Workstation identity changed**,
cancel and verify the new fingerprint with your administrator before choosing
**Trust New Key**. See [Host identity](../../docs/security/host-identity-trust.md#native-apple-clients).

Choose a [capture source, encoding profile](visionos-native/README.md#capture-and-encoding)
and starting bitrate in each bookmark. The app checks the selected format
with a real test frame before sign-in. All three clients use VideoToolbox
hardware decoding, Metal for display and Opus for audio. Network settings
apply to all bookmarks in that app. Leave automatic MTU on unless you have
a specific network requirement.

When a Mac is restoring its displays, **Preparing workstation display…**
appears. The app retries temporary display failures for up to 30 seconds
using the current sign-in. Choose **Cancel** to stop waiting.

When Password AutoFill fills both empty fields in one update, the desktop
opens after successful sign-in. If the fields fill separately or you enter
them yourself, choose **Sign In** or press Return in the password field.

If another client is connected, sign in with the account that owns the
session. Choose **Take Over** to move the session here and leave the
workstation's apps running. **Cancel** leaves the existing client connected.
A saved password can sign you in, but it cannot confirm a transfer.

During a network outage, leave the session window open. On a Host that
supports session recovery, the app can reconnect for up to five minutes.
**Disconnect** ends the wait.

Develop and submit changes in `instinctual/plank`. The native GitHub workflow
builds with SDK 27 or newer and runs the existing component tests. Use the
[build and TestFlight guide](../../docs/development/build/apple-native-builds.md)
for device and simulator builds and protected Vision delivery.
The [Linux/macOS desktop Client](../client/) has its own packaging and release process.
