# Using the desktop Client

## Workstations and bookmarks

Choose a workstation row to connect. The penguin identifies a Linux Host and the Apple outline identifies a Mac. When the Host is unavailable, the icon follows the saved capture source. Each row shows the address, status and Host version when known. An occupied Host can also show the active username beside **In Session**.

Open the three-dot menu or right-click the row to edit or remove a bookmark. Removing a bookmark leaves the workstation itself unchanged.

Choose **Add bookmark** (just **+** in a narrow window) to enter a hostname or IP address. You can save several bookmarks for the same address with different names and settings. Choose **Save bookmark** to keep your changes or **Cancel** to discard them.

Click **Internet** or **VPN** to see [live connectivity results](client-internet-connectivity.md).
The VPN indicator appears when your administrator enables it. Its dialog
shows separate DNS and ping results for each configured target.

The launcher opens at 775 × 730 logical pixels when the screen has room. More bookmark rows can increase its height up to 75% of the current screen’s usable height. The bookmark editor stays centered at its usual height, even when the list is long. On smaller screens, forms and lists scroll and the bookmark action buttons stay visible. You can resize the launcher by hand for the rest of that launch.

| Bookmark tab | Settings |
| --- | --- |
| Connection | Host address and bookmark name |
| Displays | Host display layout, individual resolutions, Client monitors, scaling and Borderless or Windowed mode |
| Video | Capture source, encoding profile and the startup bitrate for each profile. Type a target in Mbps or use the slider. |
| USB devices | Individual Tangent Element panels to forward from an Ubuntu Client to a Rocky Host |

The available choices follow the Host and Client capabilities. Set shared defaults under **Preferences**. Choose General, Video, Audio & camera, Keyboard, or Network in the sidebar. In a narrow window, use the category menu at the top.

In the **Displays** tab, **Session preview** draws each remote monitor where its picture will appear on the selected Client screens. Unused space around the picture stays empty. Two virtual monitors are arranged left to right with their top edges aligned. Each monitor shows its number and, when space permits, its encoded resolution. Hover over a monitor to compare its Host and stream dimensions.

Hover over **Client Displays** or **Scaling**, or focus either control with Tab, to see what it changes.

The fullscreen or initial window dimensions appear above the stream resolution. **Host → stream** is the percentage of the original image width sent over the network. **Stream → screen** is the percentage used to draw that stream in the Client view. A Linux Host using **Native** sends its original pixels. **Scaled-Span** can reduce the stream before transmission. Both can produce the same picture size on screen. Switching between NvFBC and Native X11 preserves the display layout and virtual resolutions. Mac Hosts stream their prepared desktop resolution.

**Match Host** shows the last known physical layout for that bookmark when available. A new bookmark can show the layout after its first authenticated connection. When a Linux Host is configured for virtual displays, **Match Host** stays in its usual position with a gray slashed monitor icon. Hover over it for an explanation. A previously saved Match Host selection opens on **Match Client** in this case. Choose **Save bookmark** to keep the change.

For help choosing a layout, see [Host display and video options](bookmark-host-options.md) and [using one or two local monitors](client-displays.md).

## Wake an offline workstation

If your administrator enabled **Wake PC**, choose it on an **Offline**
bookmark or in its three-dot menu.

Starting in 1.7.8, the Ubuntu and Mac desktop Clients show the bookmark name
while sending the request. The relay’s confirmation fades after five seconds.
You can close it sooner with **×**. If the workstation responds during those
five seconds, the message updates. The bookmark keeps checking after the
message disappears. Wait for **Online** before connecting.

If the request fails, the error stays open until you dismiss it. The PLANK
Relay wake service is separate from the Wacom tablet relay.

## Signing in and changing sessions

Use the workstation operating-system account to sign in. A declined sign-in lets you correct the password on the same form. If another PLANK client owns the session, **Take Over** disconnects that client and connects yours. **Cancel** leaves its session running.

In the takeover dialog, **Take Over** starts selected. Return or Enter activates the highlighted button.
Use Tab to change the selection or Escape to cancel.

If a Mac Host is still restoring its displays, **Preparing workstation display…**
appears. PLANK retries with your current sign-in for up to 30 seconds. An
in-progress request can finish later. Choose **Cancel** to stop waiting.

If the Host presents a different public key, **Cancel** starts selected. Open **Show details** and verify the replacement fingerprint with the workstation administrator. Selecting **Trust Replacement Host** authorizes the new identity for this bookmark address.

A desktop handoff shows **Opening your desktop** or **Returning to the sign-in screen** over the picture. During a network interruption the Client reconnects automatically under the default recovery policy. The notice clears when the stream recovers. **Disconnect** ends the session immediately.

## Viewing performance

In a fullscreen Mac session, pause the pointer for about a second at the top of the display or just inside the picture where the toolbar is docked. The top toolbar sits against the upper edge of the usable picture, below the camera notch on displays that have one. When the macOS bars cover the picture, the controls sit below them. Click the pin to keep the toolbar visible.

To dock the toolbar vertically, drag its dotted handle to the left or right edge and release when the outline appears. The side toolbar is 39 pixels wide. FPS, Video, Loss and RTT read upright. Under **Loss %**, `0.00` means zero measured loss and `<.01` means some loss below 0.01%. Open Performance statistics for the three-decimal before- and after-FEC measurements.

Drag the dotted handle up or down to park the toolbar anywhere along its side. PLANK remembers the edge and relative position for later sessions and when you resize the window. Drag the handle to another edge to change the dock. In a short window you can scroll the toolbar to reach every control.

If the toolbar is hidden, hover at its side or pause for one second at the top center of the session. Both gestures reveal it at its saved location. It stays visible while you hover there, giving you time to find it. In windowed mode, the top-center area is just below the title bar.

Drag the vertical bitrate slider up to increase the encoder target. Its value and Mbps unit appear below the slider.

Click **Video** in the session toolbar to confirm the capture source, stream format and encoder settings. **Video Details** stays attached to the toolbar and closes when you click outside it.

Click **FPS** to open **Performance statistics** beside the readout. Drag the panel by its heading to place it anywhere within the session window. It stays there as the toolbar hides and reopens. When spanning two monitors, click **FPS** on the monitor where you want the panel. Click **FPS** again or use the panel’s close button to hide it. The keyboard shortcut is **Ctrl+Alt+Shift+S** on Ubuntu and **Control+Option+Shift+S** on macOS. To start sessions with the panel visible, enable **Show performance stats while streaming** under **Preferences → Video**.

**Transport** shows incoming video Mbps and round-trip time. **Incoming video packet loss** follows. A nonzero before-FEC value and zero after FEC indicate that the receiver observed loss and reports no unrecovered loss in the displayed window. A dash means a measurement is unavailable. **Frame rate** shows received, decoded and rendered FPS, and **Frame time** breaks down the time spent in each playback stage. **More statistics** expands the panel to show the capture source, encoder, presentation precision, Host processing time, and Client queue drops. On a small window, scroll inside the panel to reach the remaining rows.
