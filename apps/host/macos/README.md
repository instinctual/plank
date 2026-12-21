# PLANK macOS Host

This is the native **macOS Host** implementation in the main PLANK repository.
It provides remote workstation access from PLANK Clients on Ubuntu and macOS.
The [Linux Host](../linux/) and [desktop Client](../../client/) are in
the same repository. [PLANK Vision](../../apple-client/visionos-native/)
can also connect to a Mac Host.

The Host uses one signed, notarized PKG for **macOS 26.7 or newer on Apple
Silicon**, built with SDK27 or newer. Newer APIs remain guarded at runtime.
The Mac Client shares the 26.7 minimum.

Chris (cnoellert) owns macOS 26.7 hardware and session validation. Compiler and
component checks are recorded separately from installed streaming and
login-screen results; see the [26.7 build and validation plan](../../../docs/development/plans/macos26-host-backport.md).

[Downloads](https://github.com/instinctual/plank/releases) ·
[Project overview](../../../README.md) ·
[macOS configuration](../../../docs/user/macos-configuration.md)

## Capabilities

- ScreenCaptureKit desktop capture and hardware VideoToolbox encoding, with
  full-range HEVC 10-bit 4:2:0 and 4:4:4 profiles where supported.
- Login-screen and desktop access, authenticated session ownership, takeover,
  and recovery across login/logout.
- Headless virtual-display management, fixed-size and Match Client requests,
  with macOS-specific logical/backing-pixel handling.
- Keyboard, mouse, scrolling, custom cursor display and pen-pressure input.
  macOS pen injection is distinct from Linux raw-HID tablet forwarding;
  Linux application features such as Flame Tablet Margins are not implied.
- Desktop audio through PLANK Output, optional Client microphone input through
  PLANK Microphone, and an optional PLANK Camera extension for supported senders.
- Bidirectional text clipboard and the shared native QUIC/RaptorQ transport.

The Host is packaged and connects through the ordinary PLANK Client. Remaining
hardware, long-session and OS-version gates are tracked in
[HANDOFF](../../../HANDOFF.md) and the
[acceptance documentation](../../../docs/development/acceptance-criteria.md);
component tests alone are not functional acceptance.

## Install, permissions and removal

Open the Host PKG and complete the installed app's setup window.
Screen/input and audio access remain subject to macOS permission policy.
PLANK does not silently edit the privacy database, and a new user or OS update
may require renewed approval. See [permission setup](../../../docs/user/permissions.md).

The Host installer requires FileVault to be disabled. Remote FileVault preboot
unlock is not supported.

Configuration lives in `/etc/plank/host.conf`; use the
[macOS template](../../../packaging/host/macos/config/plank-host.conf), not the Linux
Host template. The default port is 28989 on TCP and UDP, and firewall/routing
remain administrator-managed. Machine identity and mutable state are separate
from configuration.

The installed app contains `Contents/Resources/uninstall.sh`. Follow the
[uninstall procedure](../../../docs/user/macos-configuration.md) so services,
audio drivers and any enabled camera extension are removed safely. Normal
uninstall retains configuration, identity and logs.

## Source map

| Directory | Responsibility |
| --- | --- |
| `session/` | Machine/desktop roles, lifecycle, permissions, configuration and ownership |
| `auth/` | OS-account verification, authorization and session identity |
| `control/` | Discovery/control requests and display management |
| `media/` | Capture, encoding, audio/video submission and stream lifetime |
| `input/` | Remote keyboard, mouse and pen events |
| `audio-device/` | PLANK Output and PLANK Microphone integration |
| `camera-device/` | Optional virtual-camera extension and producer/broker boundary |

Packaging is in [`packaging/host/macos/`](../../../packaging/host/macos/).
The shared transport is in [`protocol/plank-transport/`](../../../protocol/plank-transport/).
Neither is duplicated in a separate Mac Host repository.

## Development

Use [Building from source](../../../docs/development/build/from-source.md) and
the [macOS Host build runbook](../../../docs/development/build/macos-build-runbook.md).
Host builds require SDK 27 or newer and a macOS 26.7 deployment target.
The optional 27.0 target is for candidate regression comparisons only.
Developer compilation and signed/notarized distribution have different
requirements; maintainer signing credentials are never source dependencies.

Contributions follow the parent [contributor guide](../../../CONTRIBUTING.md).
Preserve the license notices in this source and all linked dependencies;
see [project licensing](../../../README.md#credits-and-licensing).

## Display mirroring and reconnects

At the macOS login screen, PLANK captures the main display where macOS
puts the sign-in controls. On a headless Mac this is normally the PLANK
virtual display. If the screen and bookmark have different proportions,
the login picture has black bars. Mouse and pen input follow the picture.
After login, PLANK switches to the usual desktop layout.

A Mac Host presents one virtual desktop. The optional
`[general] mirror_host_displays=true` setting makes connected physical
screens show the same workspace during a session. It defaults to off.
Physical screens stay visible. The login screen keeps its own layout.

After the session ends, the Host restores the previous physical display
layout. When a local display is restored, the graphical worker exits to
remove its virtual display. A headless Mac keeps its sole virtual display.
If restoration stalls for 30 seconds, the service replaces the worker.
Open Mac applications stay running.

During restoration the Client may show **Preparing workstation display…**.
It retries temporary display errors using the same sign-in. A replacement
worker can require another sign-in. See [Mac configuration](../../../docs/user/macos-configuration.md)
and the [remaining hardware checks](../../../HANDOFF.md#hardware-checks-still-open).
