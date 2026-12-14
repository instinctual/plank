# Host display and video options

## Multiple bookmarks for one Host

Choose **+** again, enter the same workstation address and give the new
bookmark a different name. For example, use one bookmark for a laptop and
another for a two-monitor desk. Each remembers its display layout, scaling,
local monitors, window mode, capture source, encoding profile and starting
bitrate for each profile.

Change one bookmark from its three-dot menu. Deleting it leaves other
bookmarks and the Host’s saved identity intact. Bookmarks for the same
address and port share that identity. The usual session ownership and
takeover rules apply to every bookmark.

## Displays

Choose **Host Display Layout** to set the remote workspace. Then choose
[Client Displays](client-displays.md) to decide where to show it locally.
**Session preview** reflects the layout, local screens, window mode and
scaling.

| Host | Choice | Result |
| --- | --- | --- |
| Linux or Mac | Match client displays | Requests a workspace based on the selected local screens. A Mac Host presents one virtual desktop. |
| Linux | Match Host | Uses the Host’s physical display layout. This choice is disabled when the Host reports a virtual startup layout. |
| Linux | One virtual display | Uses the resolution you select. |
| Linux | Two virtual displays (horizontal) | Places the first display on the left and the second on the right. The resolutions can differ. |
| Mac | One Mac virtual display | Uses a fixed resolution independent of your local screens. |

If a Mac cannot match the selected screens, choose a supported fixed
resolution. **Borderless** opens fullscreen by default. **Windowed** opens
a movable, resizable window. The toolbar fullscreen control changes only
the current session. A command-line launch can also override the bookmark
with `--display-mode windowed` or `--display-mode borderless`.

## Video

When the Host answers, the editor offers the capture and encoding options
for that platform. If you create a bookmark offline, select them manually.

| Capture source | Encoding options |
| --- | --- |
| Linux · NvFBC | H.265 10-bit or 8-bit and H.264 8-bit, all 4:4:4. Capture starts at 8 bits even with a 10-bit stream. |
| Linux · Native X11 | H.265 NVENC 10-bit 4:4:4. Use this for a 10-bit Linux desktop. |
| Mac · ScreenCaptureKit | H.265 VideoToolbox 10-bit 4:4:4 or 4:2:0. |

H.264 supports up to 4096 × 2160 across the whole workspace. H.265 requires
hardware decoding of the selected profile. Choose another profile if your
Client reports that it cannot decode the requested format.

During a session, open **Video** on the toolbar to see the active capture
and encoding details. Adjust **Encoder Target** for that session. Edit
the bookmark to change the starting bitrate for future connections.
