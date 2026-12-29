## 1.9.2 — VPN status

### Client

- VPN shows OK only when every target replies. If some reply, the launcher shows how many, such as 4/5. Click VPN to see each DNS and ping result.

## 1.9.1 — VPN connectivity

### Client

- The launcher shows Internet: OK and, when configured, VPN: OK.
- Click VPN for live DNS and ping results for each configured target. The Client reports DNS failures separately from unanswered pings.

## 1.9.0 — Desktop Client interface

### Client

- Ubuntu and Mac Clients share a new look for bookmarks, preferences, sign-in and session controls.
- Penguin and Apple icons identify the workstation platform. Status text stays neutral, with a colored dot beside it.
- Sign In and Take Over show the workstation and active user when available. Offline bookmarks show Wake PC when your administrator has enabled it.

## 1.8.6 — Desktop Client builds

### Client

- Ubuntu and Mac builds now check that the displayed version matches the package. Small version changes require less recompilation.

## 1.8.5 — Linux Host configuration

### Host

- The Rocky Linux Host installer includes a clean copy of the default settings at `/usr/share/plank/host.conf.default`. Upgrades preserve your customized `/etc/plank/host.conf`.

## 1.8.4 — Linux streaming

### Client

- Ubuntu Clients request more room for outgoing bursts on each PLANK connection.

### Host

- Rocky Linux Hosts request a larger UDP send buffer for high-bitrate video. The Host log shows how much Linux granted.

## 1.8.3 — Mac sign-in

### Client

- A failed connection can close the session window safely while macOS changes keyboard focus.

### Host

- With a monitor attached, the Mac Host shows the main macOS login screen and fits it to the session window. Headless sign-in still uses PLANK's virtual display.

## 1.8.2 — Desktop playback and session recovery

### Client

- The statistics panel stays steady as readings change. Hidden readings no longer trigger redraws.
- Open a saved bookmark or click **+** to add a workstation by name or IP address. Automatic workstation discovery has been removed.

### Host

- Mac Hosts can refresh a still picture after packet loss and adjust bitrate without restarting the encoder when supported.
- A network interruption during keyboard or mouse input on a Mac can now use automatic reconnect.
- Linux Hosts use less CPU while waiting for a display during startup.

## 1.8.1 — Desktop playback

### Client

- Refresh toolbar and performance readings with video frames on Ubuntu and macOS. Hidden readouts no longer trigger redraws.

## 1.8.0 — Desktop streaming

### Client

- Disconnect promptly while waiting for a video refresh.
- Reduce repeated memory allocations during playback and wake queued input as soon as space opens.

### Host

- Simplify the Linux NVENC pipeline while keeping existing capture and quality settings.

## 1.7.14 — Session takeover

### Client

- After signing in from PLANK Vision or the native iPad and Mac pilots, choose Take Over to move an active session from another client. Your desktop and apps stay open.
- Cancel leaves the other client connected. Automatic reconnects never approve a transfer.

## 1.7.13 — Live device previews

### Client

- Open Tablet, Keyboard or Mouse in PLANK AVP Relay to try the device immediately.
- Type in a temporary field on Keyboard. Mouse shows movement, button presses and scrolling.

## 1.7.12 — Relay input tests

### Client

- PLANK AVP Relay now has separate Tablet, Keyboard and Mouse tabs.
- Test the keyboard with live key highlights and shortcuts. Move the test cursor, click buttons and turn the scroll wheel to see them respond.

## 1.7.11 — USB input

### Client

- Connect a USB keyboard or mouse to your paired AVP relay without approving each device or USB port.
- Choose devices per bookmark in Vision. The toolbar shows which devices are ready, disconnected or off in the bookmark.
- Headset Mouse Speed affects only a mouse connected directly to Vision Pro. A USB relay mouse uses its original movement.

## 1.7.10 — Relay devices

### Client

- In PLANK AVP Relay, use Devices to manage your Wacom and approve a USB keyboard or mouse for this headset.
- In PLANK Vision, open workstations in separate windows. Choose the relay devices for each bookmark. Only the active desktop receives input.

## 1.7.9 — Workstation bookmarks

### Client

- On Ubuntu, macOS and PLANK Vision, use Add Bookmark to enter a workstation's hostname or IP address. The Client checks saved bookmarks directly and no longer searches the local network for workstations.
- PLANK Vision still finds nearby tablet relays.

### Host

- The Linux Host no longer advertises itself on the local network. The discovery section has been removed from the default host.conf.

## 1.7.8 — Wake PC

### Client

- On Ubuntu and macOS, Wake PC now shows a five-second confirmation when the relay accepts your request. If the workstation comes online during that time, the message updates.

## 1.7.7 — Connecting to a Mac

### Client

- If a Mac needs a moment to restore its display, PLANK waits and retries with your existing sign-in. You can cancel the wait.

## 1.7.6 — Wacom setup in PLANK Vision

### Client

- Use the same tablet relay on another headset without resetting its pairing.
- With one USB Wacom and the headset plugged directly into the relay, leave Ethernet unplugged and turn on **Use Wacom tablet** in the bookmark. Vision can make the first connection without opening Relay Setup.

## 1.7.5 — Bluetooth tablet connections

### Client

- PLANK Vision can start drawing over Bluetooth even when the relay receives the first message in several pieces.

## 1.7.3 — Wacom setup in PLANK Vision

### Client

- Choose **Use Wacom tablet** in a bookmark or connect it from the Pen menu for one session.
- Connect the headset and Wacom directly to a supported USB relay while using Wi-Fi for the desktop.
- Vision can find an approved relay after its network address changes and learn a Bluetooth adapter through Relay Setup.

## 1.7.2 — Shared PLANK version

### Client

- PLANK Vision, the native Apple pilots and the tablet relay now use the same release number as the desktop Hosts and Clients.
- In PLANK Vision, tap FPS to open performance statistics in a movable window.

## 1.7.1 — Vision Pro session recovery

### Host

- Linux and Mac Hosts can let PLANK Vision reconnect without another sign-in when you put the headset back on within five minutes. Closing the session or switching to another Client ends that option.

## 1.6.16 — Mac display recovery

### Host

- Headless Macs keep their virtual display available for reconnects. Macs with a local display restore its saved layout after the last session ends. A stalled restoration now has a time limit.

## 1.6.15 — Video delivery

### Client

- Large video refreshes are less likely to break up. The Client can now receive a burst of video packets while it reconstructs the frame.

## 1.6.13 — Linux Host startup

### Host

- If the GPU or desktop starts late after a reboot, the Host retries automatically. The Client can sign in while video is starting.

## 1.6.12 — Mac fullscreen toolbar

### Client

- On a Mac, the top toolbar sits against the upper edge of the session. It moves below the system bars when they cover the picture.

## 1.6.11 — Toolbar placement

### Client

- Hovering at top center reveals a side toolbar at its saved position.

## 1.6.10 — Bookmark displays and session statistics

### Client

- Switching between NvFBC and Native X11 keeps the selected Host display layout and both virtual display resolutions.
- The larger Session preview draws each monitor with its stream resolution. It shows the window or fullscreen size, the stream size and how much scaling happens at the Host and Client.
- Click **FPS** to open live Performance statistics. Drag the heading to move the panel within the session. **More statistics** expands it to fit the extra rows.
- Drag the toolbar handle to either side for a thin vertical toolbar. The text turns sideways, the icons stay upright, and sliding up raises the bitrate. Hover at top center to reveal the toolbar there temporarily.
- An idle Wacom tablet on Ubuntu leaves the mouse cursor alone. Using the pen selects the tablet cursor.

## 1.6.9 — Launcher and bookmark displays

### Client

- The launcher opens at 775 × 730. More bookmarks can grow the list up to 75% of the screen while the bookmark editor keeps its own height.
- The Displays tab now has one Session preview showing how the picture fits your selected screens.

## 1.6.6 — Bookmark editor

### Client

- The launcher opens at the height of the tallest complete bookmark or Preferences panel. More bookmarks can grow the list up to 75% of the display.
- On a headless Linux Host, Match Host stays in place with a muted, slashed monitor icon. Hover over it to see why it is unavailable.

## 1.6.4 — Client window sizing

### Client

- The launcher reserves room for bookmark settings and Preferences, up to 75% of your display’s usable height. Switching tabs keeps Save and Cancel in place. Long forms scroll.

## 1.6.2 — Bookmark display preview

### Client

- The Displays tab shows the Host desktop and how its picture fits on your selected Client screens. Change a resolution, Scaling, or Window Mode to update the preview.
- Match Client on macOS now requests the monitors selected in the bookmark, including their Retina and fullscreen dimensions.

## 1.6.1 — Bookmark list

### Client

- Bookmarks start directly below the PLANK bar, leaving more room for the list.

## 1.6.0 — Desktop Client interface

### Client

- Workstations show their connection status and, when the Host shares it, the in-session username. Open a bookmark’s actions with the three-dot button or a right-click.
- The Workstations window grows to fit bookmarks up to 66% of the current display’s usable height. Longer lists scroll. You can also resize the window yourself.
- Bookmark settings are grouped under Connection, Displays, Video and USB devices. Enter the startup bitrate in Mbps or adjust the slider for each profile. Preferences are grouped by task.
- Sign-in, takeover and Host identity prompts show the workstation you chose, with the action buttons inside the dialog. A declined sign-in lets you correct the password in place.
- On a fullscreen Mac, pause at the top of the display or just inside the picture to reveal the PLANK toolbar below the system bars.
- Open **Video → Show performance statistics** during a session to compare packet loss before and after FEC, frame rates and frame times. The existing keyboard shortcut still works.
- Desktop handoffs and automatic reconnection use a compact notice over the picture.
- The Apple Silicon Client now requires macOS 26.7 or newer, matching the Host.

## 1.5.10 — 10-bit capture, live video controls and bookmark window mode

### Client

- Each bookmark can open Borderless or Windowed. New and existing bookmarks default to Borderless until you choose Windowed.
- Click **Video** in the session toolbar to see the active capture source, source precision, encoder settings and bitrate target on Linux and macOS Hosts.
- Native X11 bookmarks select H.265 NVENC 10-bit 4:4:4. NvFBC bookmarks offer three NVIDIA encoding profiles.
- On Ubuntu, choose which Tangent Element panels or KnobX1 to forward in each bookmark. Panels start unselected. Wacom pen input stays automatic.

### Host

- On a supported GNOME/Xorg desktop, Native X11 captures complete 10-bit frames from the compositor. With an updated Client, the Host can use NvFBC at sign-in and switch to 10-bit capture after login.
- The Rocky Host uses NVIDIA hardware encoding. Adjusting bitrate during playback keeps the encoder running on both Native X11 and NvFBC.
- Fixed a crash when closing or replacing a CUDA encoder.
- Tangent forwarding on Rocky uses ELRepo’s USB/IP driver. Enable ELRepo before installing the Host RPM.

## 1.5.01 — Linux Host encoding

### Host

- NVENC gives complex pictures more bitrate headroom by default. Existing custom Host settings still take precedence.

## 1.5.00 — Linux capture and encoding

### Client

- The 10-bit Linux capture option is now called **Native X11 — 10-bit source**. Existing bookmarks keep their selection.

### Host

- Native X11 can capture 10-bit frames directly from the GNOME compositor when the Host extension is enabled.
- HEVC defaults to single-pass NVENC for NvFBC and Native X11. An explicit multipass setting in the Host configuration takes precedence.

## 1.4.27 — Window resizing

### Client

- Fixed a black picture at certain window sizes when resizing a remote desktop session.

## 1.4.22 — Tangent Element panels and network receive buffers

### Client

- Forward Tangent Element Tk, Mf, Kb and Bt panels, including the KnobX1 Mf emulator, from Ubuntu to a Rocky Linux Host. Panels stay with the first session until it disconnects.
- Retry a busy panel automatically so you can keep working with the others.
- Request a larger QUIC receive buffer to absorb short packet bursts. The Client log shows the size granted by the operating system.

### Host

- The Rocky Linux installer includes the driver TangentHub uses to see forwarded panels. A panel can rejoin after unplugging while the others stay connected.
- The Host also requests a larger QUIC receive buffer and logs the size granted by the operating system.

## 1.4.18 — macOS display wake and recovery

### Host

- Wake the macOS display before setting the remote desktop resolution.
- Keep the display awake during a remote session and release that protection when it ends.
- Recover from a sleeping display or an interrupted first resolution setup without restarting the desktop.

## 1.4.16 — macOS Host startup reliability

### Host

- Keep the macOS Host online when another application changes the shared Application Support folder to administrator-writable permissions.
- Preserve PLANK's protected files and report the specific directory when unsafe permissions prevent startup or installation.

## 1.4.15 — macOS Host startup

### Host

- Fix the macOS Host appearing offline because optional metrics settings prevented startup.
- Keep metrics disabled by default on macOS Host and Client.

## 1.4.14 — Native X11 capture buffers

### Host

- Reuse Native X11 capture buffers to reduce repeated allocation and GPU-registration stalls.
- Add capture-buffer timing to Linux Host logs for performance diagnosis.

## 1.4.12 — Wacom activity metrics

### Client

- Add optional pen-movement and tip-contact counts during Ubuntu sessions for Telegraf/Grafana.
- Report activity without recording pen coordinates, strokes or pressure values.

## 1.4.11 — Optional application metrics

### Client

- Send session, network, decoding and rendering statistics to a local Telegraf agent.
- Preserve administrator settings when adding the new disabled-by-default metrics options.

### Host

- Add the same optional Telegraf integration on Linux and macOS.
- Report transport queues, drops, bitrate and processing timing for Grafana troubleshooting.

## 1.4.10 — Reliability and cleanup

### Client

- Make session shutdown and reconnection safer when multiple failures arrive together.
- Prevent one stalled media stream from blocking the other streams.
- Remove obsolete application-artwork handling and misleading audio telemetry.

### Host

- Bound incoming control requests before allocating memory.
- Release all mouse buttons and mapped keys correctly after disconnecting.
- Make Linux audio capture and shutdown recover from an unresponsive audio server.
- Reduce shared video/FEC copying while preserving the stream format and repair data.

## 1.4.09 — Video transmission improvements

### Client
- Add sending headroom for webcam and microphone traffic.

### Host
- Start sending Linux video before its packet-loss recovery data is prepared.
- Give large video frames more room during short sending stalls on Linux and macOS.

## 1.4.05 — Bookmark page repair

### Client
- Restore the bookmark list, Add button and Back navigation after the 1.4.04 UI regression.
- Compact the Internet Connectivity dialog and remove its Live timestamp line.

## 1.4.04 — Live connectivity checks

### Client
- Update Internet ping results automatically while the connectivity dialog is open.
- Stop Internet pings when the main window is hidden or minimized; resume when it returns.
- Keep Add and Edit bookmark dialogs open when clicking outside them.

## 1.4.03 — macOS login and mouse fixes

### Host
- Keep the session reconnecting through the macOS login-to-desktop handoff.
- Allow moving and resizing QuickTime's screen-recording area with the mouse.

## 1.4.01 — Video recovery

### Client
- Recover from stale queued video when stream configuration updates arrive late.
- Keep packet-loss statistics accurate when stale video is discarded.

## 1.4.00 — Headless bookmarks and recovery

### Client
- Hide Match Host for workstations configured for virtual displays.
- Keep one- and two-display settings intact when bookmark choices change.
- Continue reconnecting while the previous Host session finishes closing.

### Host
- Report the configured display policy before login so new bookmarks show suitable choices.
- Give video bursts more sending headroom during brief acknowledgment delays.
- Keep reliable-data queue pressure from unnecessarily ending a session.

## 1.3.15 — Video decoding and recovery candidate

### Client
- Restore hardware decoding for HEVC RGB identity streams.
- Require hardware decoding for HEVC and explain when it is unavailable.
- Keep software decoding for supported H.264 profiles.

### Host
- Preserve Linux NVENC refresh requests so decoder recovery can resume playback.

## 1.3.14 — Multiple bookmarks per Host candidate

### Client
- Save several bookmarks for the same Host, each with its own name and settings.
- Edit or remove one bookmark without replacing another for the same address.
- Preserve existing bookmarks and shared Host certificate trust.

## 1.3.13 — Native input and media cleanup candidate

### Client
- Send input through the native transport without rebuilding legacy packets.
- Preserve the Host's H.264 parameter sets and avoid copying owned keyframes.
- Reuse unchanged Ubuntu color-conversion descriptions between frames.
- Remove unused decoder, HDR and controller paths while keeping exact-format checks.

### Host
- Inject native input directly while preserving tablet identity and release ordering.
- Remove unused KMS capture and encoding fallbacks; retain NvFBC, Native X11, x264 and direct NVENC.

## 1.3.06 — Transport and decoder simplification candidate

### Client
- Handle decoder backpressure without discarding the waiting frame.
- Retire stale frame metadata together with decoder recovery.
- Reduce idle bookmark polling and bound queued video memory.
- Remove unused AV1 decoder paths and duplicate build entries.

### Host
- Remove the retired transport prototype and an extra encoded-video copy.
- Bound queued video memory while preserving existing frame-size support.
- Run focused Linux input, crypto and UTF-8 logging checks without rebuilding the entire Host.

## 1.3.05 — Desktop simplification candidate

### Client
- Reduce copies of encoded video frames before decoding.
- Keep cancelled connections stopped when delayed recovery responses arrive.
- Share encoding-profile definitions with both Hosts while retaining exact-format decoder checks.

### Host
- Keep Mac shutdown and session takeover responsive during display changes, with restoration after failure.
- Remove unused Windows Host code, dependencies and settings from the Linux Host.

## 1.3.04 — Desktop cleanup candidate

### Client
- Remove unused connection preflights, old encryption helpers, renderer assets and inherited packaging tools.
- Use current Mac media negotiation, with a clear error when an older Host needs updating.
- Test packed ten-bit color against the shader used by the Qt renderer.

### Host
- Remove inactive Linux capture, encoder and display-control backends and their build dependencies.
- Require current Mac media negotiation while retaining optional audio, clipboard, microphone and camera features.
- Keep the standard Mac installer with its FileVault safety check.

## 1.3.01 — Client dependency cleanup candidate

### Client
- Remove an unused video-scaling library dependency; video continues to scale on the GPU.

## 1.3.00 — Native Client audio candidate

### Client
- Use Qt for both desktop Clients without the old SDL runtime.
- Use native Core Audio for Mac playback and microphone capture, keeping the OS-selected devices and audio synchronization controls.
- Preserve Ubuntu PipeWire playback, hardware decoding, ten-bit presentation and tablet forwarding.

## 1.2.13 — macOS Qt session candidate

### Client
- Bring the Ubuntu toolbar, display controls and automatic connection recovery to the Mac streaming window.
- Present video and controls together through Metal, preserving ten-bit color and smooth windowed scaling.
- Keep native Mac fullscreen Spaces, keyboard shortcuts, clipboard and existing audio playback.

## 1.2.12 — Internet ping details

### Client
- Click the Internet indicator to check every configured address and see its status and response time.
- Refresh the results on demand, with the last check shown in local time.

## 1.2.11 — Connection status and Mac displays

### Client
- Make the Internet status easier to read with larger text and clear status colors.

### Host
- Allow optional mirroring of physical Mac screens to the PLANK workspace.
- Wait for macOS to finish creating a virtual display before preparing mirroring.

## 1.2.10 — Internet connectivity

### Client
- Show Internet reachability in the main window, separately from each Host's status.
- Check configurable addresses in order at startup and every 15 seconds, without blocking connections.

## 1.2.05 — Display choices and macOS input

### Client
- Choose one monitor or span both for Ubuntu fullscreen sessions, including separate sessions on separate monitors.
- Switch fullscreen displays from the toolbar without changing the Host's desktop resolution.
- Default new bookmarks to Native (1:1 pixels), while preserving existing scaling preferences.

### Host
- Improve first-click application switching on macOS by keeping mouse press, drag and release events paired.
- Provide one Apple Silicon Host package for macOS 26.7 and newer, retaining newer macOS capabilities.

## 1.2.04 — Ubuntu fullscreen displays

### Client
- Choose a Client monitor per bookmark, or span one session across both monitors.
- Match the Host desktop to the selected Client displays when using Match Client.
- Switch between one-monitor fullscreen and spanning from the toolbar without resizing the Host.
- Move between independent fullscreen sessions on different monitors.

## 1.2.02 — Idle desktop status

### Client
- Stop showing “Waiting for workstation” just because the remote desktop is unchanged.
- Keep automatic recovery for connection failures, Host restarts and login/logout transitions.

## 1.2.01 — Ubuntu scrolling

### Client
- Fix mouse-wheel scrolling being ignored by Linux desktop applications.
- Keep correct pointer positioning when changing windows or returning from tablet input.

## 1.2.00 — Qt becomes the Ubuntu Client

### Client
- Use Qt for Ubuntu streaming windows, the toolbar, input and cursor handling.
- Play Ubuntu audio directly through PipeWire, with the existing synchronization controls.
- Improve window sizing, toolbar access and automatic recovery after network interruptions.
- Preserve the Host's virtual Wacom tablet when the same USB tablet disconnects and returns.
- Keep existing PLANK bookmarks, settings and trusted Hosts when upgrading.
- Leave the macOS Client's window, audio and presentation implementation unchanged.

### Host
- Build the Linux Host with CUDA 13.2 Update 2 for the qualified NVIDIA driver baseline.
- Retain the existing codec profiles and full supported GPU architecture set.

## 1.1.052 — Ubuntu Qt window sizing

### Client
- Start windowed sessions at a larger size that fits the screen and matches the remote desktop's proportions.
- Keep your manually resized window size when switching out of fullscreen.
- Wait for the configured window size before showing the video surface at startup.
- Keep the remote picture proportional during resizing, without changing the Host resolution.

## 1.1.051 — Ubuntu Qt toolbar spacing

### Client
- Bring microphone, camera and window controls closer together, without shrinking their icons or click targets.
- Make the RTT column narrower and show whole milliseconds, with an indication for delays above 999 ms.
- Keep the Encoder Target slider and existing toolbar behavior unchanged.

### Host
- No changes; no Host update is needed.

## 1.1.050 — Ubuntu Qt connection recovery

### Client
- Fix video startup stopping when Wayland considers the covered parent window hidden.
- Keep hardware-decoder checks, ten-bit presentation and native PipeWire playback.
- Preserve ordinary window hiding, minimizing and restoring.

## 1.1.049 — Ubuntu Qt native audio candidate

### Client
- Use PipeWire directly for Qt audio playback, following the system's selected output and volume.
- Measure output timing and protect audio headroom while smoothly correcting synchronization.
- Recover a depleted audio queue with a short refill instead of repeated fragments of sound.
- Keep the ordinary Client and microphone/camera forwarding unchanged.

### Host
- No changes; no Host update is needed.

## 1.1.048 — Ubuntu Qt connection appearance

### Client
- Keep the screen black while checking the decoder, instead of briefly showing its test image.
- Keep the connecting message until the first real Host frame is displayed.
- Apply the same protection when a reconnect needs to restart the decoder.
- Retain exact-format decoder checks and the accepted toolbar improvements.

### Host
- No changes; no Host update is needed.

## 1.1.047 — Ubuntu Qt toolbar icons

### Client
- Give toolbar icons consistent size and line weight, including minimize and close.
- Remove the permanent button boxes; show a subtle highlight only while hovering or pressing.
- Keep larger invisible click targets, without increasing toolbar height.
- Retain stacked stats, windowed toolbar access and automatic network recovery.

### Host
- No changes; no Host update is needed.

## 1.1.046 — Ubuntu Qt toolbar and recovery

### Client
- Restore the pin icon and the fullscreen/restore corner icons in the Qt toolbar.
- Put FPS, Video Mbps, Loss and RTT labels above their values, matching the regular client.
- Keep the toolbar and controls steady as numbers change, without increasing its height.
- Retain the accepted windowed toolbar reveal behavior.
- Recover automatically after network interruptions, without needing to click Keep Waiting.
- Keep Disconnect available while waiting and retain the optional automatic-disconnect setting.

### Host
- No changes; no Host update is needed.

## 1.1.045 — Ubuntu Qt window controls

### Client
- Make the toolbar easier to reveal in windowed mode with a wider hover area below the title bar.
- Keep the one-second reveal delay, five-second hide delay and your Pin preference unchanged.
- Retain the recent fixes for hardware video presentation and Wacom cursor updates.

### Host
- No changes; no Host update is needed.

## 1.1.042 — Ubuntu Qt client candidate

### Client
- Add a separate PLANK Client Qt app for testing, without replacing your installed client or sharing its settings.
- Let Qt manage streaming windows, the toolbar, cursors and input on Ubuntu.
- Preserve the existing encoding profiles, audio synchronization, microphone, camera and Wacom forwarding.
- Keep the interface responsive during connection, recovery and disconnect.
- Keep the Disconnect shortcut available while remote input is released or the Host is unreachable.

### Host
- No changes; use the same Host as the ordinary client.

## 1.1.037 — Client session recovery candidate

### Client
- Fix tablet-cursor cleanup that could crash the Linux client on Wayland.
- Prevent late input callbacks from using a destroyed session input handler.
- Handle failed toolbar/cursor allocations safely and improve stalled-callback diagnostics.
- Retain all Wacom recovery changes from the previous candidate.

### Host
- No additional Host changes; retains the previous candidate's Wacom recovery fixes.

## 1.1.036 — Wacom recovery candidate

### Client
- Improve Linux tablet handling during focus changes and reconnects.
- Keep tablet control requests from blocking pen input.
- Distribute the Mac Client directly as a signed PKG, without a disk-image wrapper.

### Host
- Release held pen and button state reliably when a Linux session ends or is replaced.
- Recover unhealthy forwarded tablet devices while preserving healthy device identities.
- Handle short input bursts without immediately ending the connection.

## 1.1.035 — Consolidated mainline build

### Client
- Combine the Mac window-scaling improvements and Linux Wacom recovery fixes in one build.
- Preserve fine detail in smaller Mac windows and keep the original stream size when leaving fullscreen.
- Keep Linux pen input and cursor updates responsive during tablet queries and temporary connection congestion.

### Host
- Improve Linux GPU downscaling while preserving color precision.
- Improve tablet reply, suspend and reconnect handling.

## 1.1.034 — Scaling quality candidate

### Client
- Use the Mac's current display resolution when choosing the stream size.
- Smoothly reduce video in smaller Mac windows without skipping fine lines.
- Keep the stream resolution unchanged when switching between fullscreen and windowed mode.

### Host
- Improve Linux NvFBC/NVENC downscaling with GPU area averaging, preserving RGB identity and 10-bit conversion.
- Keep exact-size capture conversion unchanged.

## 1.1.033 — Wacom recovery candidate

### Client
- Preserve clicks and releases when the connection temporarily cannot accept more input.
- Keep Linux tablet queries from blocking pen input and cursor updates.
- Update the Wayland tablet cursor independently of video playback.

### Host
- Preserve tablet replies through temporary connection congestion.
- Improve Linux tablet suspend and reconnect handling without changing a healthy tablet's identity.
- Keep pen pressure and contact intact when pressing pen buttons.

## 1.1.030 — Audio synchronization and mainline release

### Client
- Keep audio aligned to Mac Host timestamps using smooth, bounded resampling.
- Protect playback from excessive catch-up when the audio device needs more data.
- Restore video-clock tracking on the Linux hardware-rendering path.
- Include microphone and camera forwarding, Mac permission setup, and the recent connection and tablet fixes.

### Host
- Include PLANK Output, microphone and camera support on macOS, plus the recent login and display recovery fixes.
- Upgrade Host and Client together: network recovery is incompatible with the previous published 1.0.143 release.

## 1.1.029 — Protect audio playback during synchronization

### Client
- Use actual audio-output requests to avoid draining playback while correcting sync.
- Resume catch-up gradually after the output has recovered, without adding a new playback buffer.
- Recover low audio headroom through smooth resampling, including when the device clock runs faster.
- Record output shortfalls separately from network loss for real-world qualification.

### Host
- No changes.

## 1.1.027 — Correct sustained audio drift

### Client
- Use Host audio/video timestamps to correct drifting sound when connected to a macOS Host.
- Stop stale timing corrections during video interruptions and protect against audio-buffer starvation.
- Keep the existing Linux Host synchronization policy; no Host update is required.

## 1.1.026 — Restore hardware-rendered video timing

### Client
- Keep the video clock available to audio correction when hardware rendering consumes a frame.
- Record source audio/video timing to help verify sustained synchronization.

### Host
- No changes.

## 1.1.025 — Audio synchronization diagnostics

### Client
- Preserve Host audio timestamps through decoding and record estimated audio/video alignment for investigation.
- Playback timing is unchanged; this candidate measures the reported drift before a synchronization correction is applied.

### Host
- No changes.

## 1.1.024 — Wacom focus and contact recovery

### Client

- macOS: follow the active stream window when switching Spaces, windows or applications, so tablet input can resume on focus return.

### Host

- Linux: release held tablet contact when forwarding pauses, without recreating the tablet or changing its identity.
- Handle interrupted contact reads and partial release writes, and verify cleanup before reporting success.

## 1.1.023 — Host setup opens in front

### Host

- Bring macOS setup in front of Installer when it opens, without keeping it always-on-top.
- Preserve the accepted centering behavior as the desktop resolution changes.

## 1.1.022 — Host setup follows display changes

### Host

- Keep macOS setup centered when the desktop resolution changes after installation.
- Stop automatic centering once you drag the setup window yourself.

## 1.1.021 — Consistent Mac setup windows

### Client

- Give installer permission setup native macOS styling and the same clear columns as Host setup.
- Keep Refresh and Close together at the lower right.

### Host

- Open setup centered on the usable desktop.
- Move Refresh and Close to the lower right.

## 1.1.020 — Permission setup after installation

### Client

- macOS: open permission setup automatically after installation, without connecting or opening bookmarks.
- Keep launch-time permission checks for new users and changed approvals.

### Host

- macOS: retain automatic installer setup and clearly defer approval when nobody is logged in.
- Remove the unverifiable System Audio status indicator while retaining consent setup and a Settings shortcut.

## 1.1.019 — Clearer Mac setup and uninstall

### Client

- macOS: review permission status and open the relevant system settings from Configuration.
- macOS: include an uninstaller, with optional cleanup of your saved Client data.

### Host

- macOS: show permissions and optional devices in an aligned status panel with clear actions.
- macOS: remove PLANK Camera safely during uninstall; leave the Host intact if approval or a restart is needed.

## 1.1.018 — Distinct Mac app icons

### Client

- macOS: use the approved monitor-framed artwork to distinguish Client from Host.

### Host

- macOS: use the approved open-landscape artwork, keeping the shared warm PLANK style.

## 1.1.017 — Mac workstation names

### Host

- macOS: use the operating-system hostname by default, matching Linux; custom names remain configurable.
- Upgrade the old installer-generated name to the automatic default without changing machine identity or other settings.

## 1.1.016 — Permission setup and Mac Host settings

### Client

- macOS: request microphone and attached USB Wacom permissions at app launch instead of during a session.
- Keep sessions usable without microphone permission; enabling it no longer opens a permission prompt over the stream.

### Host

- macOS: include system-audio consent in the Host app's permission setup before remote use.
- macOS: optionally show the desktop username beside In Session; publication is off by default.
- macOS: make the connection inactivity timeout configurable, with fully documented settings.

## 1.1.015 — Workstation session indicator

### Client

- Show In Session when a workstation has a logged-in desktop or a remote session.
- Show the desktop username only when the Linux Host administrator enables it.
- Optionally remember the last successful sign-in username for each bookmark; passwords are never saved.
- Rename the physical-display layout option to Match Host; display behavior is unchanged.
- macOS: center the toolbar below the camera-notch area instead of shifting it sideways.
- macOS: install the Client and its administrator configuration together with a PKG installer.

### Host

- Report session status without account lookups or session cleanup during discovery.
- Include connections to the Mac login screen. Same-user access and takeover rules are unchanged.
- macOS: use /etc/plank/host.conf for administrator settings, preserving existing settings and machine identity on upgrade.

## 1.1.014 — Mac virtual audio clock correction

### Host

- Correct the clock timestamp period advertised by PLANK Output and PLANK Microphone to meet Core Audio requirements.
- Keep microphone packets at 10 ms and support larger bounded Core Audio reads.

## 1.1.013 — Mac capture clock

### Host

- Use PLANK Output as the explicit clock for remote audio capture.
- Add bounded capture-timing diagnostics for intermittent audio gaps during camera use.

## 1.1.012 — Lower overhead for Mac session checks

### Host

- Check desktop ownership in the background every 500 ms while keeping user-switch and sleep notifications responsive.
- Expire stale session information after one second without blocking audio or typing.

## 1.1.011 — Mac audio and input scheduling

### Host

- Move repeated macOS session checks off the media queue to reduce audio dropouts and typing delays during application startup and camera use.
- Retain session revocation and enforce a freshness limit when system checks stall.

## 1.1.010 — Camera and microphone timing

### Client

- Default microphone activation to Manual for new configurations; preserve saved preferences.
- Ubuntu: retain capture timing with stereo Opus audio when supported by the Host.
- Preserve microphone compatibility with Hosts using the previous stereo format.

### Host

- Request a recovery frame when another application joins PLANK Camera.
- Use timestamped microphone playback to align camera presentation when both are active.
- Preserve camera-only operation and compatibility with previous Clients.

## 1.1.009 — Remote output routing

### Host

- Forward audio sent to PLANK Output while physical speakers retain normal local playback.
- Fix automatic PLANK Output selection when a session connects.
- Keep remote volume and mute tied to PLANK Output when another device is selected locally.

## 1.1.008 — Camera setup status

### Host

- Recognize an enabled PLANK Camera during macOS setup and stop offering Enable Camera again.
- Update an already-enabled camera extension while retaining the existing approval when macOS permits.

## 1.1.007 — Mac remote audio output

### Host

- Add PLANK Output as the macOS playback destination during remote sessions.
- Restore previous playback and alert devices after disconnect, with routing recovery after Host failures.
- Keep remote volume and mute independent of the physical output after selection.
- Recommend restarting after installation to load updated PLANK audio devices; allow restarting later.

## 1.1.006 — Microphone queue recovery

### Host

- Discard stale microphone audio after scheduling stalls and re-prime with fresh samples.
- Improve stereo microphone clock correction when capture delivers packets in batches.

## 1.1.005 — Mac Client display discovery

### Client

- Start sessions when macOS omits the native display-mode flag, using the current backing-pixel dimensions.
- Show a connection error if the display layout cannot be read.
- Retain independent media negotiation; the 1.1.004 Host can remain installed.

## 1.1.004 — Media compatibility candidate

### Client

- Negotiate each Mac media feature independently, preserving desktop connections when optional features are unavailable.
- Connect to supported older Mac Hosts; disable incompatible microphone or camera forwarding.
- Ubuntu: select a native H.264/MJPEG webcam and enable it from the session toolbar. Camera starts off on each connection.

### Host

- Accept Mac launch schemas 4, 5 and 6 alongside independently versioned media features.
- Keep desktop audio and input available to schema-4 Clients, with their incompatible mono microphone disabled.
- macOS: offer native compressed camera output and decoded NV12 through the PLANK Camera extension.

## 1.1.002 — Stereo microphone candidate

Update Host and Client together for this candidate's microphone protocol.

### Client

- Forward microphone audio in stereo using 192 kbps variable-bitrate Opus.

### Host

- macOS: expose a 48 kHz stereo PLANK Microphone input and preserve both channels through decoding.
- Require the matching stereo driver before offering microphone forwarding.

## 1.1.001

Update Host and Client together. This version is not compatible with the previous release's transport.

### Client

- Add microphone forwarding to macOS Hosts, with automatic/manual selection and a toolbar mute switch.
- Remember Host identity before sending login credentials, and ask before trusting a replacement Host.
- Improve connection cancellation, rendering shutdown and audio/video startup reliability.

### Host

- Upgrade loss recovery to RaptorQ 2.0.1 and remove the application datagram pacer.
- macOS: add the PLANK Microphone sound input and improve first-login startup after reboot.
- Bound malformed network data and stalled authentication work.

## 1.0.157

### Host

- macOS: allow certificate preparation to finish during a slow first login after reboot, while keeping stalled operations bounded.

## 1.0.156 — Microphone candidate

### Client

- Add automatic or manual microphone forwarding to macOS Hosts.
- Add a toolbar microphone switch and recording status; muting closes local capture.
- Remember the microphone switch during session reconnection.
- Deliver already-decoded audio/video promptly when setup packets arrive late.

### Host

- macOS: add the PLANK Microphone virtual sound input for remote applications.
- Offer automatic input selection with restoration of the previous device after disconnect.
- Keep microphone failure isolated from video and speaker audio.
- Prevent a startup identity reply from racing connection cleanup.

## 1.0.154

### Client

- Upgrade loss recovery to RaptorQ 2.0.1; requires a matching updated Host.
- Reject malformed or oversized incoming transport messages safely.
- Cancel connection startup promptly and prevent a render-thread shutdown hang.
- Preserve the correct audio/video packet when receive queues overflow.
- Remove the Experimental label from macOS capture.

### Host

- Upgrade loss recovery to RaptorQ 2.0.1; update Host and Client together.
- Remove the unused application datagram pacer; retain Quinn scheduling and transport headroom.
- Bound malformed incoming data and cancel stalled connection setup.
- Linux: keep stalled operating-system authentication from blocking other requests.

## 1.0.153

### Client

- Remember each Host's identity before sending login credentials.
- Ask before trusting a replacement Host; cancelling keeps the previous identity.
- Keep Host trust when bookmarks are deleted or recreated.

### Host

- macOS: keep one machine identity across the login screen and different desktop users.
- Preserve machine identity when renewing Host certificates.

## 1.0.152

### Client

- Match the primary client monitor when ordering a Linux Host's virtual displays.
- Keep the existing image proportions when host and client monitor sizes differ.
- Allow manual two-display bookmarks when the client has a different monitor layout.

### Host

- Linux: place the first virtual connector on the client's primary side for applications that choose the first monitor.

## 1.0.151

### Client

- Offer Take Over or Cancel when another client is connected to the same Mac account.
- Use the new client's display size after an approved takeover.
- Preserve valid packets when the connection adjusts its network packet size.
- Ubuntu: include the image plugin needed to display dialog icons.

### Host

- macOS: transfer an active session to another client after explicit confirmation, including while locked.
- macOS: avoid a temporary loss of connectivity when switching between the login screen and desktop.
- Preserve valid packets during network packet-size recovery on Linux and macOS.
- Reduce diagnostic logging overhead during streaming.

## 1.0.146

### Client

- Click the version number to see what's new, even when offline.

### Host

- macOS: retry failed desktop-service startup after login or user switching.

## 1.0.143

### Client

- Fix mouse positioning at the right and bottom edges of the remote screen.

### Host

- Linux: deliver mouse clicks immediately and improve high-bitrate sending.
- macOS: keep the connection open when the screen locks.
- macOS: let administrators read the Host's system logs.

## 1.0.137

### Client

- Copy and paste plain text between Mac Clients and Mac Hosts.
- Improve clipboard transfers when the connection is busy.

### Host

- macOS: add plain-text clipboard sharing with Mac Clients.
- macOS and Linux: limit shared text to 512 KiB and reject invalid text safely.

## 1.0.135

### Client

- macOS: send Command-Tab and Command-Space to the Host, including after switching Spaces.
- macOS: request keyboard-capture permission before starting a session.
- macOS: improve multi-monitor and Wacom support; support macOS 15 and newer.
- Add network round-trip time to the toolbar and reduce toolbar flicker on macOS.
- Copy and paste plain text between Mac Clients and Linux Hosts.

### Host

- Linux: add plain-text clipboard sharing with Mac Clients.
- Improve mouse-button ordering and keyboard release handling.
