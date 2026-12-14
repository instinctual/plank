# PLANK Client

PLANK Client is the desktop application for connecting to PLANK workstations
from Ubuntu or macOS. It provides low-latency video, audio and input for creative
work and general remote desktop use, with attention to color precision, tablets
and multi-display workflows.

Ubuntu and macOS use the same [Qt desktop Client](app/). Either Client can
connect to a Linux or Mac Host. The [native Mac pilot, iPad pilot and PLANK
Vision](../apple-client/) share a separate implementation.

[Downloads](https://github.com/instinctual/plank/releases) ·
[Desktop Client guide](../../docs/user/client-interface.md) ·
[Build from source](../../docs/development/build/from-source.md)

## Platforms

| Client platform | Architecture | Distribution |
| --- | --- | --- |
| Ubuntu 26.04 | x86-64 | DEB |
| macOS 26.7 or newer | Apple Silicon | Signed, notarized PKG |

Wayland is the qualified Linux desktop path. One Mac Client package targets
macOS 26.7 and newer, matching the Host. Both build with SDK 27 or newer
and use runtime checks when adopting newer APIs.

Both platforms share the launcher, bookmarks, streaming controls and
session recovery. Ubuntu uses PipeWire for audio. macOS uses Metal for
presentation and Core Audio for playback and microphone capture.
See the [platform matrix](../../docs/development/platforms.md) for
qualification requirements.

## Features

- Save multiple [bookmarks](../../docs/user/bookmark-host-options.md) for
  one Host. Each remembers its window mode, display choices, capture source,
  encoding profile and per-profile bitrate.
- Use [Wake PC](../../docs/user/client-interface.md#wake-an-offline-workstation)
  on an offline manual bookmark when enabled by your administrator. The
  confirmation fades after five seconds. Wait for **Online** before signing in.
- Run fullscreen on [one or two monitors](../../docs/user/client-displays.md)
  or use a resizable window. Dock the session toolbar at the top or either side.
  Open **Video** for stream details and **FPS** for live performance statistics.
- Use the keyboard, mouse or Wacom pen, listen to desktop audio and share
  text through the clipboard. A compatible Mac Host can also receive your
  [microphone](../../docs/user/microphone.md).
- Select individual [Tangent Element panels](../../packaging/README.md#tangent-element-panels)
  in **USB devices** for Ubuntu Client to Rocky Host sessions.
- Reconnect automatically after a network interruption or explicitly take
  over an active session using your workstation account.

Hardware decoding is profile-specific. For example, the qualified Intel Linux
path can decode HEVC 10-bit 4:4:4 through VA-API/Y410, while H.264 8-bit 4:4:4
uses FFmpeg software decoding on that hardware. PLANK does not silently replace
a requested format with 8-bit or 4:2:0 to obtain hardware acceleration.

GameStream interoperability, gamepads, generic touchscreen forwarding, HDR and
automatic router port mapping are not part of the current PLANK Client.
Use compatible PLANK Host/Client releases, not stock Sunshine or Moonlight peers.

## Getting started

1. Download the Client package for your platform from
   [PLANK releases](https://github.com/instinctual/plank/releases).
2. On Ubuntu, install the downloaded DEB with `sudo apt install ./PACKAGE.deb`,
   replacing `PACKAGE.deb` with its filename. On macOS, open the PKG.
3. Complete any OS [permission setup](https://github.com/instinctual/plank/blob/main/docs/user/permissions.md).
   Quit the Client before upgrading.
4. Open PLANK Client and add a bookmark. Reachable Hosts advertise their
   supported capture and encoding options; offline bookmarks retain manual choices.
5. Connect using your workstation's OS account.

The application is interactive: packages do not install a Client service or
autostart entry. Administrator settings are in `/etc/plank/client.conf` on
both platforms; bookmarks and ordinary preferences remain per-user. See the
[configuration template](https://github.com/instinctual/plank/blob/main/packaging/client/config/plank-client.conf).

The default Host port is 28989 on TCP and UDP. Routing and firewall access
must be provided by the administrator. The Client remembers a Host's identity
on first explicit connection and requires confirmation for a changed identity;
read the [trust model](https://github.com/instinctual/plank/blob/main/docs/security/host-identity-trust.md)
before treating first-use trust as verified identity.

Remove the Ubuntu package with `sudo apt remove plank-client`. macOS removal
and optional data purge are documented in the
[uninstall guide](https://github.com/instinctual/plank/blob/main/docs/user/macos-configuration.md#client-uninstall).

## Building and contributing

Use the [PLANK checkout](../../README.md) and the
[hosted build guide](../../docs/development/build/github-builds.md). The
desktop app, [streaming core](streaming-core/), shared transport and
packaging are tracked in this repository. The Client's external Git
dependency is qmdnsengine. Commit related changes together in PLANK.

Follow the [contributor guide](../../CONTRIBUTING.md) and preserve the
pinned FFmpeg patches and exact-format decoder checks.

## Credits and licensing

PLANK Client is derived from
[Moonlight Qt](https://github.com/moonlight-stream/moonlight-qt).
We retain its Git history and thank the Moonlight contributors for the foundation.

See [LICENSE](LICENSE) and the notices in individual files and dependencies.
The parent project's linked native transport is AGPL-3.0-or-later; it has its own
license and is not covered solely by this repository's license file.
