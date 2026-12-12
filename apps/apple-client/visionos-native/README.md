# PLANK for Apple Vision Pro

This target is PLANK's native visionOS client. It owns the host browser,
bookmarks, settings, pairing and session presentation using SwiftUI, with
transport, decoding and input managed through `PlankCoreClient`.

For a complete unsigned build, use the
[pinned public input recipe](../scripts/apple-native/README.md). The
[integration guide](../docs/development/apple-native-integration.md) distinguishes
the accepted checkpoint from the refreshed upstream dependency combination and
lists the production reconciliation gates. The commands below are the original
project-generation example, not a complete dependency bootstrap.

## Connecting

Choose a nearby workstation or save its address and port. PLANK remembers
the public key for each address and port on your first connection. If you
see **Workstation identity changed**, cancel and verify the new fingerprint
with your administrator. Only choose **Trust New Key** after verification.
Deleting a bookmark keeps this protection for other bookmarks on that Host.

Choose **Connect**, enter your username and password, then select **Sign In**
or press Return in the password field. Successful sign-in starts the stream
and opens the desktop window immediately. **Open Session** brings an existing
session back into view. Switching bookmarks during sign-in cancels that request.

A display change can require PLANK to renew sign-in during startup. PLANK
tries once. If the Host rejects the login or the saved session has expired,
open **Workstations** to sign in again. PLANK never saves your password to disk.

## Video and audio

PLANK Vision uses hardware HEVC 10-bit 4:4:4 decoding and Metal. Select
**Settings → Debug Overlays → Show video decoding statistics** to see
the decoder and frame counts. The simulator may lack the required hardware.

For a Linux Host, Vision uses the full-range RGB identity profile. For a
Mac Host, choose **One Virtual Display** and **60 fps**. Vision checks the
full-range BT.709 profile and converts the picture to RGB for display.

A damaged frame triggers a request for a clean picture. A quiet desktop
that already has a good image needs no refresh. If the hardware decoder
itself fails, PLANK can restart it twice. A successful frame restores both
attempts. If neither restart works, PLANK displays the failure and keeps
the window available for a retry.

If audio stops while the picture continues, the desktop shows an audio warning.
A temporary output error clears when the audio device recovers.

## Network settings

**Settings → Network** applies to every workstation bookmark. Leave
**Determine QUIC MTU automatically** on to calculate the maximum UDP payload
for each new connection. The Client checks the interface used to reach the
workstation, subtracts the IP and UDP headers and reserves 20 extra bytes.
On ordinary IPv4 Wi-Fi with an MTU of 1500, the result is 1452 bytes.
The selection stays fixed through display setup and streaming.

Recognized ZeroTier links have a 1344-byte automatic ceiling. A smaller link
still takes precedence. A generic VPN name cannot identify ZeroTier, and a
gateway can hide an overlay from the headset. Automatic selection cannot
measure downstream links. If the interface MTU is unknown, the Client uses
1200 bytes, or 1344 on a recognized ZeroTier link.

For a manual limit, turn off Automatic and enter the UDP payload in bytes,
excluding IP and UDP headers. Known interface limits still apply. The Client
rejects a link too small to carry the 1200-byte minimum with overhead.
**Show video decoding statistics** displays the active size, address family
and interface MTU. These settings apply to the workstation stream only.

## Session window

Open **Session controls → Allow resizing**, then drag a corner. PLANK remembers
the width for each bookmark even after you turn resizing off. Height follows
the current desktop layout, including both monitors when you use two displays.
**Reset Window Size** returns that bookmark to 1280 points wide. Resizing
the window leaves the workstation resolution and tablet coordinates alone.

If you take off the headset, leave the session window open. When you unlock
it, Vision asks for a fresh picture if the connection survived. If it timed
out, a [compatible Host](../../../protocol/vision-sleep-resume.md) can resume
the same session for up to five minutes. The app must still be running and
the Host must still recognize the same Client and account.

**Disconnect** ends the session and leaves the window in place. Choose
**Show Workstations** to sign in again or switch bookmarks. After an
interruption, **Reconnect** is available only while sign-in is still valid.
Closing the window ends the stream. A restored window never signs in by itself.
Use visionOS **Lock in Place** to keep the window in a particular room.
The system controls placement when you close a window and open it again.

## Virtual displays

In Add/Edit Workstation, choose **One Virtual Display** or **Two Virtual
Displays**. Each display has an independent resolution. Display 1 is left,
Display 2 is right, with top edges aligned. Both appear together in one spatial
window, using one composite stream and decoder. Window resizing preserves the
combined desktop's aspect ratio; unused space below a shorter display belongs
to the Host canvas. There is no separate-window option in this implementation.

The combined width must not exceed 8192 pixels. Examples include
3840x2160 + 1280x2160, two 2560x2160 displays, and two 3840x2160 displays.
The editor shows the combined size and prevents saving an oversized layout.
Changing either resolution uses the existing session-close confirmation and
applies on the next connection. Retries keep both display settings.

This uses the Linux Host's existing virtual-display support. It does not add
multiple virtual displays to a macOS Host. Actual headset decoding, visual
quality, Wacom and session acceptance remain required for each tested canvas;
an allowed size is not a hardware performance guarantee.

## Tablet session lifecycle

Once a tablet has passed attachment checks in a desktop session, a later
tablet outage retains Relay recovery even after the availability grace
expires. Mouse and keyboard input become available during that wait. When
tablet ownership returns, input is guarded until fresh descriptors and the
Host acknowledgement pass. An explicit choice to continue without the tablet
still disables it for that session; the initial absent-tablet startup policy
is unchanged.

The first raw tablet attachment on a new desktop transport queues DEVICE,
DETACH, and the identical DEVICE on the ordered input lane, before forwarding
the original descriptors. The preparatory DEVICE establishes the generation
required by the Host's existing DETACH handler; it creates no tablet interfaces.
DETACH destroys any retained Host tablet endpoints so the real attachment can
create a fresh group. Identity, descriptors, reports and control replies remain
unchanged. Focus suspension and Relay reconnects inside the same desktop
transport retain their existing behavior.

If the input sender is busy, PLANK briefly retries only the packet that was
refused. When the Relay fills the input queue, PLANK suspends that tablet
generation and reconnects the Relay. This leaves room for key and pen releases.
If the transport remains blocked, the desktop session ends to release held input.

This reset uses the existing protocol. Focused bridge checks cover ordering,
a new transport, and failures at every reset stage. The current field checks
and their limits are recorded in [the build 46 release checkpoint](TestFlight/0.1.0-46-preflight.md).
The reset does not address the separately observed native input receive queue
overflow. The tested Host also has the separately qualified packaged Wacom
pressure policy; do not infer that policy is present on older Hosts.

Generate the Xcode project:

```bash
cmake -G Xcode \
  -S visionos-native \
  -B build/visionos-native \
  -DCMAKE_SYSTEM_NAME=visionOS \
  -DCMAKE_OSX_SYSROOT=xros \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0
```

Build for a paired Apple Vision Pro:

```bash
xcodebuild \
  -project build/visionos-native/PlankVision.xcodeproj \
  -scheme PlankVision \
  -destination 'platform=visionOS,id=<YOUR_DEVICE_ID>' \
  -configuration Debug build
```
