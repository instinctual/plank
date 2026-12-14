# PLANK for Apple Vision Pro

This target is PLANK's native visionOS client. It owns the host browser,
bookmarks, settings, pairing and session presentation using SwiftUI, with
transport, decoding and input managed through `PlankCoreClient`.

Use the [native build and TestFlight guide](../../../docs/development/build/apple-native-builds.md)
to build from this checkout. The [input recipe](../scripts/apple-native/README.md)
covers dependencies and the [import notes](../docs/development/apple-native-integration.md)
record earlier versions.

## Connecting

Use **+ (Add Bookmark)** to enter the workstation's hostname or IP address
and port. PLANK remembers
the public key for each address and port on your first connection. If you
see **Workstation identity changed**, cancel and verify the new fingerprint
with your administrator. Only choose **Trust New Key** after verification.
Deleting a bookmark keeps this protection for other bookmarks on that Host.

Choose **Connect** below the workstation status and select a saved login in
Passwords. If AutoFill fills
both empty fields together, PLANK signs in immediately. If you type the
credentials or the system fills each field separately, select **Sign In**
or press Return in the password field. A successful sign-in opens the desktop.
Switching bookmarks during sign-in cancels that request.

If another client has the workstation open, sign in as the same user.
In the desktop window, choose **Take Over** to disconnect the previous
client and continue working, or **Cancel** to leave it connected.
The prompt expires after two minutes. If the Mac session changes while
you are deciding, connect again to confirm the new session. An automatic
reconnect never transfers another client's session.

While the session is active, **Disconnect** replaces **Connect**.
Choose **Show Desktop** at the top right to bring the existing session
back into view. These controls belong to the bookmark that opened it.

If you see the Linux login screen, sign in as usual. **Opening your desktop…**
appears as the Host switches to your desktop. PLANK can renew sign-in once
to set up your displays and once to open your Linux desktop. Both steps
share the first 45 seconds. PLANK never saves your password to disk.
If sign-in expires, close the window and connect from your bookmark again.

## Work with two desktops

1. Connect to the first workstation. In its toolbar choose **Show Bookmarks**.
2. Select a different workstation and connect. Each live bookmark owns a
   desktop window, size, toolbar, performance window and reconnect state.
3. Tap a desktop or choose **Control** above it to direct input and sound
   there. The selection tap stays local. Looking at a window or moving the
   pointer across it leaves the selection alone.

Other desktops keep playing video. Switching releases held keys, mouse
buttons and pen contact. Signing into another workstation pauses remote
input. Closing the selected session leaves other windows open. Choose one
to resume control. Two bookmarks for the same address and port share a
**Show Desktop** action while one is connected.

### USB keyboard and mouse

Use [the Keyboard and Mouse tabs in Relay Setup](../../avp-relay/README.md#usb-keyboard-and-mouse)
to check the connected keyboard or mouse. For each bookmark open
**Connection → Relay Devices** and turn on the devices you want. Both
USB options start off. They are independent of **Use Wacom tablet**.
The relay keyboard controls the remote desktop, including its OS login
screen. Use visionOS input for PLANK sign-in and local apps. Check the
pen icon to see **Devices** and check each device’s status. Setup can stay closed during use.

## Workstation bookmarks

The saved list checks each Host when the browser opens and refreshes while
it is active. **Checking** means the first reply is pending. **Online** means
PLANK answered. **Offline** means the check failed. **In Session** means a
desktop user or stream is present. The name appears only when the Host
[publishes it](../../../protocol/host-version.md). You can still choose
**Connect**. If the saved key no longer matches, **Verify Identity** appears
until you verify the workstation through the normal connection dialog.
**Certificate Error** means the secure connection failed verification before
sign-in. Check the address and ask your administrator to verify the Host.
Neither identity warning offers Wake PC.

Under **Connection**, enter the address or hostname first. For a hostname
such as `edit01.example.org`, Vision suggests `edit01` as the bookmark name.
You can change it at any time. With an IP address, enter a name yourself.
Use the separate **Port** field for a nonstandard port. **Displays** previews the
desktop at the selected proportions. **Video** sets the capture source,
encoding profile, frame rate and starting encoder target. Two bookmarks for
the same address can use different settings. Changing the live encoder
target in the toolbar leaves the bookmark intact.

Open the **…** menu at the top right of the selected bookmark to choose
**Edit Bookmark** or **Remove Bookmark**. You can also press and hold the
saved row to see both actions. Confirm the name and address to remove
the bookmark and its saved window size.
Disconnect a live or reconnecting session before removing its bookmark.

Vision defaults to **60 fps**. For Linux Hosts, choose a lower preset or
enter a whole number from 1 to 60. Bookmarks saved above 60 fps open at
60 fps. Mac Hosts require 60 fps.

### Wake PC

If your workstation uses a PLANK Relay with wake support, enable **Settings →
General → Wake PC**. This switch starts off. Select an offline bookmark and
choose **Wake PC** below the connection button, or press and hold its row
to open the menu. The relay's confirmation fades after five seconds.
The bookmark keeps checking the workstation. Wait for **Online** before
connecting. If the request fails, the error stays visible until dismissed.

The workstation relay handles wake requests on TCP port 28988. The AVP
tablet relay operates independently.

### Capture and encoding

| Capture source | Encoding profiles | Display limits |
| --- | --- | --- |
| NvFBC on Linux | H.265 10-bit or 8-bit, H.264 8-bit, all 4:4:4 | H.264 up to 4096 × 2160 combined |
| Native X11 on Linux | H.265 10-bit 4:4:4 | One or two virtual displays |
| ScreenCaptureKit on macOS | H.265 10-bit 4:4:4 or 4:2:0 | One virtual display at 60 fps |

Vision uses the Host type to narrow the choices when reachable. You can
also edit a bookmark offline. Automatic and older bookmarks use H.265
10-bit 4:4:4 with NvFBC on Linux or ScreenCaptureKit on macOS. NvFBC
starts with an 8-bit source. Choose Native X11 for a 10-bit Linux source.
Vision uses full-range RGB identity for Linux and full-range BT.709 for Mac.

## Video and audio

Vision checks the selected profile with a real test frame before prompting
for credentials. The headset must decode that exact profile in VideoToolbox
hardware. If that fails, select a different profile under **Video**.
**Video** on the toolbar shows the decoder and frame counts. The simulator
may lack suitable hardware. For a stutter investigation, enable **Settings →
General → Logging → Log video performance**. Each session writes up to 900
one-second summaries of frame delivery, decoding and display to the system
log. No picture or sound is recorded.

A damaged frame triggers a request for a clean picture. A quiet desktop
that already has a good image needs no refresh. If the hardware decoder
itself fails, PLANK can restart it twice. A successful frame restores both
attempts. If neither restart works, PLANK displays the failure and keeps
the window available for a retry.

If audio stops while the picture continues, the desktop shows an audio warning.
A temporary output error clears when the audio device recovers.

## Settings

**General** covers Wake PC, workstation audio, keyboard type and video performance
logging. It also shows the app version and build number.
**Tablet Relay** shows drawing connection status and links to Relay Setup.
Expand **Connection details** to investigate an attachment problem.
**Apple Pencil** connects an iPad. Each section opens separately.

## Network settings

**Settings → Network** applies to every workstation bookmark. Leave
**Determine QUIC MTU automatically** on to calculate the maximum UDP payload
for each new connection. The Client checks the interface used to reach the
workstation, subtracts the IP and UDP headers and reserves 20 extra bytes.
On ordinary IPv4 Wi-Fi with an MTU of 1500, the result is 1452 bytes.
The selection stays fixed through display setup and streaming.

Recognized ZeroTier and Apple packet tunnel routes have a 1344-byte automatic
ceiling. Smaller link limits still apply. **Tunnel** in Video Details includes
Tether and other VPNs using a numbered `utun` interface. Only traffic routed
through the tunnel uses that ceiling. Vision cannot identify the VPN provider
or see a tunnel beyond a gateway. If the interface MTU is unknown, Vision uses
1200 bytes, or 1344 on a recognized ZeroTier link.

For a manual limit, turn off Automatic and enter the UDP payload in bytes,
excluding IP and UDP headers. Known interface limits still apply. The Client
rejects a link too small to carry the 1200-byte minimum with overhead.
In **Video** on the toolbar, **PLANK QUIC MTU** shows the maximum UDP
payload agreed with the Host. A tunnel with an interface MTU of 2800 can
show **1344 bytes** and **Automatic · Tunnel IPv4**. These settings apply
to the workstation stream only.

## Session toolbar

Look at the small glass button above the desktop and pinch to open the
toolbar. Pin it to keep it visible. Unpin to collapse it. An unpinned bar
folds after six seconds with no open panel. The bar stays attached to the
window, including when you move it. A pinned bar leaves desktop input active.

| Control | What it does |
| --- | --- |
| FPS | Opens Performance with received video rate, round-trip time, packet loss before and after FEC, decoded fps and decode time. |
| Video | Shows the active capture source, encoder, profile, color, decoder, desktop dimensions and PLANK QUIC MTU. |
| Encoder Target | Changes the live bitrate from 10 to 150 Mbps when supported. The bookmark retains its starting target. |
| Speaker | Adjusts volume or mutes workstation audio in the headset. |
| Pen | Opens Devices with Wacom, USB keyboard and mouse status, and iPad image sharing. |
| Sliders | Adjusts mouse speed, shows window controls or opens the bookmark browser. |

Choose **FPS → Open in Window** to keep Performance beside the session.
Move it with its own window bar. You can close it without interrupting
the stream. It closes automatically when the session ends.

**FPS** counts distinct video frames that Metal finishes rendering each
second. **Decoded** counts frames produced by the decoder. Repainting an
unchanged picture does not increase FPS. The optional video log records
display timestamps separately when available. **Video** shows the received video payload
rate. **Loss** shows the peak incoming video loss before FEC over the last
ten seconds, using the same calculation as the desktop Client. **RTT** is
the QUIC round trip. A dash means no measurement is available.

### Mouse speed

Open the sliders button on the session toolbar. **Headset mouse speed** defaults
to 100% and ranges from 25% to 150%. Vision remembers one value across
bookmarks. After closing the controls, move the mouse over the active
desktop. The setting scales raw movement from a mouse connected to the
headset for both Linux and Mac Hosts. A USB mouse on the relay uses one
desktop pixel per movement count. Wacom pen movement, scroll and Host
mouse preferences are unchanged. If visionOS supplies only pointer positions,
the slider has no effect.

## Session window

If the bottom bar is visible when you connect, you can drag it to position
the desktop. To hide the bar and close button without changing the window
size, choose **Session controls → Move or Resize Window**, then **Done**.
Choose **Move or Resize Window** again to bring the controls back.

- To move the window, pinch and drag the bottom bar, then choose **Done**.
- To resize, pinch and drag a corner. Releasing it saves the width for this
  bookmark and returns to the desktop. The window keeps the desktop aspect
  ratio across one or two displays. The Host resolution stays the same.
- To close the window and end the session, use the system close button.

If visionOS declines resizing, the bar stays available until you choose
**Done**. Pinning the toolbar has no effect on the bottom bar.
**Show Bookmarks** opens the browser without ending the stream.

If the network drops during a session, leave the desktop window open.
With a [compatible Host](../../../protocol/vision-sleep-resume.md), Vision
shows **Waiting for Workstation** and tries to reconnect automatically for
up to five minutes. **Disconnect** stops the attempts. If you take off the
headset, time away counts toward this limit. A connection that survives
sleep only needs a fresh picture when you return.

The app must still be running and the Host must recognize the same Client
and account. If the Host cannot resume the session or the wait expires,
open the bookmark and sign in again.

**Disconnect** ends the session and leaves the window in place. Choose
**Close Window** to dismiss it without opening the bookmark list. When it is
the last window, use the visionOS close button below it. After an
interruption, **Reconnect** is available only while sign-in is still valid.
Closing the window ends the stream. A restored window never signs in by itself.
Use visionOS **Lock in Place** to keep the window in a particular room.
The system controls placement when you close a window and open it again.

## Virtual displays

When adding or editing a bookmark, open **Displays** and choose **One Virtual
Display** or **Two Virtual Displays**. Each display has its own resolution. Display 1 is left,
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

For a first connection with one USB Wacom and the headset cabled directly to
the relay, leave Ethernet unplugged. Enable **Use Wacom tablet** and connect.
Vision checks the private cable and registers automatically. You can leave
PLANK AVP Relay closed. Existing relay selections take priority.

For a wireless connection or to choose another relay, use the setup app.
Choose **Settings → Tablet Relay → Open PLANK AVP Relay**. If the other
window is out of view, open PLANK AVP Relay from Home View. Select your
relay. Pair a Bluetooth tablet if necessary. Vision verifies the relay automatically. If you
started in Relay with Vision closed, choose **Open PLANK Vision** once.
The **PLANK** tab in Relay shows **Selected in PLANK Vision** when verification
succeeds. Pen testing is optional.

The picker lists saved drawing relays and **Off**. It appears once there is
a relay to select. Changing the selection during a session takes effect
after disconnect.

Turn on **Use Wacom tablet** in a bookmark's **Connection** tab to have Vision
check the selected relay before sign-in. It starts off for both existing and
new bookmarks. With it off, the desktop opens without a relay check. Choose
**Pen → Connect Wacom** to attach the selected relay just for that session.
Closing the desktop leaves the bookmark unchanged. Relay Setup can stay closed
after approval. The Linux relay must be running.

If the bookmark requests Wacom and the paired tablet is asleep, wake it
and sign-in will open automatically. If the tablet
is in use, leave the Tablet tab in Relay Setup or end the other drawing session. Choose **Continue
without Wacom** to skip the tablet for this desktop, or **Cancel** to stop
connecting. **Off** skips the check entirely.

For Automatic or Network, Vision looks up the approved relay's current
Bonjour service before the check, attachment and retries. It also keeps the
saved addresses for networks where Bonjour is unavailable. The drawing key
is verified on every connection. Bluetooth-only selection skips Bonjour.
The check reads status on TCP 28991 or over Bluetooth. It never reserves the tablet. The Mac
relay keeps its USB inventory private until authentication, so its tablet is
checked during attachment instead. A status reply cannot authorize drawing.

During startup, Vision shows progress until the authenticated relay owns
the Wacom and the Host confirms attachment. Only then does the Pen indicator
turn green. If the Wacom sleeps during sign-in, the countdown releases mouse
and keyboard input while the authenticated link waits for the tablet to wake.
After a timeout or a skipped check, use **Pen → Check Again** to retry without
closing the desktop. Mouse and keyboard remain available during the search.
PLANK guards input during attachment until the new Host confirmation arrives.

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
