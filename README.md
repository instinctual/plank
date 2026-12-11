# PLANK

PLANK (Playa Connekt) provides open-source, low-latency remote access to Linux
and macOS workstations. It is built for color-sensitive creative work and everyday
desktop access, including physical workstations used both locally and remotely.

Install a **Host** on the workstation and a **Client** on the device you use
to access it. This repository brings together both products, their shared
transport, packaging, documentation and qualification tests.

[Downloads](https://github.com/instinctual/plank/releases) ·
[Documentation](docs/README.md) ·
[Build from source](docs/development/build/from-source.md) ·
[Contribute](CONTRIBUTING.md)

## Platforms

| Product | Platform | Package |
| --- | --- | --- |
| Linux Host | Rocky Linux 9.7 / RHEL 9 family, x86-64, NVIDIA graphics and X11 | RPM |
| Linux Client | Ubuntu 26.04, x86-64; Wayland is the qualified desktop path | DEB |
| macOS Host | macOS 26.7 or newer, Apple Silicon | One signed, notarized PKG |
| macOS Client | macOS 26.7 or newer, Apple Silicon | Signed, notarized PKG |

Rocky Linux 9.7 is the Linux Host build and qualification baseline. The Mac
Host and Client each ship one Apple Silicon package built with SDK 27 or newer
and a macOS 26.7 deployment target.
Windows and other platforms are not
currently qualified PLANK products.

From 1.2.00, the Ubuntu Client uses Qt-owned streaming windows and direct
PipeWire playback. It replaces the ordinary `plank-client` package, retaining
bookmarks, settings and trusted Hosts. Ubuntu and macOS share the Qt launcher and session controls.

PLANK is in late integration and production hardening. Use the
[release notes](https://github.com/instinctual/plank/releases) for the version
you install. Supported targets do not imply that every GPU, tablet, display
arrangement or OS update has passed qualification. See the
[platform boundaries](docs/development/platforms.md) and
[acceptance criteria](docs/development/acceptance-criteria.md).

## Apple Vision Pro development

[PLANK Vision](apps/apple-client/visionos-native/) is the native Vision Pro client.
With a Linux Host, it can present two virtual displays of different sizes side by
side in one spatial window. Develop and submit PRs here. The [native Apple client directory](apps/apple-client/)
includes the shared code and Mac and iPad pilots. The [Apple build guide](docs/development/build/apple-native-builds.md)
covers hosted device and simulator builds and internal TestFlight delivery. The
[AVP tablet relay](apps/avp-relay/) includes the headless Linux relay and the separate
[headset Setup app](apps/avp-relay/setup/).

## What PLANK provides

- **Video quality:** selectable H.264 and HEVC profiles, including 8/10-bit and
  4:4:4 workflows. Linux RGB-identity profiles preserve component mapping;
  available profiles and capture precision depend on the Host.
- **Workstation access:** operating-system account authentication, existing
  desktop access, session takeover and recovery across login/logout.
- **Display choices:** physical and virtual/headless layouts, Client display
  matching, and native-pixel or scaled presentation within each Host's limits.
- **Input and audio:** keyboard, mouse, Wacom/pen input, desktop audio and text
  clipboard synchronization. Tablet behavior is platform-specific; Linux
  raw-HID forwarding and macOS pen-pressure injection are different paths.
- **Connection controls:** per-bookmark capture, encoding and bitrate settings,
  plus an in-session toolbar with live statistics and session controls.
- **Native transport:** encrypted QUIC using Kyber/Kymux and Quinn, with RaptorQ
  forward error correction for media.

[Microphone forwarding](docs/user/microphone.md) is available from Linux and
macOS Clients to a compatible macOS Host, not to Linux Hosts. Optional media
features require their supported Client/Host combination and OS permissions.

Rocky Hosts encode video with NVIDIA NVENC. Linux bookmarks offer **NvFBC — 8-bit source**
and **Native X11 — 10-bit source**. With a current Client, Native X11 can use
8-bit NvFBC at the sign-in screen. On a depth-30 GNOME/Xorg desktop, the
Host switches to Mutter capture after verifying a 10-bit frame for HEVC NVENC.
XShm provides a fallback when compositor capture is unavailable. Click **Video**
in the session toolbar to see the active capture method and encoder.
The desktop Client checks hardware decoding against the selected stream format.
H.264 also supports exact-format software decoding. HEVC requires hardware decoding.
[Linux capture setup and measurements](docs/hardware/nvidia-595-desktop-capture.md)

PLANK is not a drop-in GameStream, Sunshine or Moonlight replacement on the wire.
Use PLANK Hosts and Clients with compatible release versions. Gamepads, generic
touchscreen forwarding, HDR and automatic UPnP port mapping are not current
product features.

## Install and connect

Download packages from [PLANK releases](https://github.com/instinctual/plank/releases).
Follow that release's upgrade notes; some transport changes require upgrading
Host and Client together. Candidate builds are not releases.

Install the downloaded package using its actual filename. Starting with Rocky
Host 1.6.7, ELRepo is optional. The kernel exclusion keeps the Host install on
the workstation's existing kernel.

```bash
# Rocky Linux Host
sudo dnf --exclude='kernel*' install ./plank-host-VERSION-RELEASE.el9.x86_64.rpm

# Ubuntu Client
sudo apt install ./plank-client_VERSION_amd64.deb
```

**Optional Tangent Element panels on Rocky.** Provision ELRepo once on Hosts
that forward panels. Select a `kmod-usbip` build compatible with the kernel
you intend to boot. If the enabled repository carries that build, run the
commands below. For a pinned kernel, use the matching signed RPM from your
approved repository or the ELRepo archive in the last command. The 1.5.03
through 1.6.6 Host RPMs require the driver as an installation dependency.
[Pinned-kernel example](packaging/README.md#tangent-element-panels) · [ELRepo setup and signing keys](https://www.elrepo.org/wiki/doku.php?id=start#get_started)

```bash
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-elrepo.org
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-v2-elrepo.org
sudo dnf install -y https://www.elrepo.org/elrepo-release-9.el9.elrepo.noarch.rpm
sudo dnf --exclude='kernel*' install kmod-usbip
```

Reboot the Rocky workstation after installing or upgrading PLANK Host.
If you add the panel driver later, restart `plank-host.service` between sessions.

On macOS, open the appropriate Host or Client PKG and complete the setup window.
macOS controls privacy approvals; installation does not silently grant them.
See [permission setup](docs/user/permissions.md). The macOS Host installer
requires FileVault to be disabled; remote FileVault preboot unlock is not
supported.

See the [desktop Client guide](docs/user/client-interface.md) for bookmark settings, session takeover, and the performance overlay.

Open PLANK Client, add a bookmark with the Host address and a nickname, and
choose the display layout and encoding profile. Bookmarks can be created while
a Host is offline. Reachable Hosts advertise their available options; check
manual selections when configuring an offline Host.

The default Host port is **28989 on TCP and UDP**. Provide a reachable path
through your LAN, VPN or administrator-managed forwarding/firewall rules.
PLANK does not supply a connection broker or configure your router.
Host identity uses [trust on first use](docs/security/host-identity-trust.md);
encryption does not independently verify an unknown Host on its first connection.

## Configuration and removal

Administrator policy lives in `/etc/plank/host.conf` and
`/etc/plank/client.conf` on both operating systems. Use the template for your
platform; Linux and macOS Host options are not interchangeable:

- [Linux Host configuration](packaging/host/linux/config/plank-host.conf).
- [macOS Host configuration](packaging/host/macos/config/plank-host.conf).
- [Client configuration](packaging/client/config/plank-client.conf).

Bookmarks and ordinary Client preferences are per-user. On the Linux Host,
`[display] startup_layout = physical` preserves a physical-first boot workflow;
`virtual` selects headless startup. Session display choices belong to bookmarks.

Remove Linux packages with `sudo dnf remove plank-host` or
`sudo apt remove plank-client`. On macOS, use the installed Host or Client
uninstall script described in [macOS configuration and removal](docs/user/macos-configuration.md).
Ordinary macOS uninstall retains configuration and user data; it is not a purge.

## Source and development

| Location | Role |
| --- | --- |
| [Linux Host](apps/host/linux/) | Sunshine-derived Host, Linux virtual input and multimedia build recipes |
| [Desktop Client](apps/client/) | Ubuntu/macOS Client and its C streaming core, derived from Moonlight |
| [Native Apple clients](apps/apple-client/) | PLANK Vision, native Mac and iPad pilots |
| [AVP tablet relay](apps/avp-relay/) | Linux Wacom management and drawing services and headset Setup app |
| [macOS Host](apps/host/macos/) | Native Apple Silicon Host |
| [Transport](protocol/plank-transport/), [Kymux](third_party/kyber-kymux/) and [protocols](protocol/) | Shared transport, wire constants, schemas and negotiation |
| [Packaging](packaging/) and [scripts](scripts/) | Platform installers, reproducible builds and validation |
| [Tests](tests/), [probes](probes/) and [documentation](docs/README.md) | Automated checks, hardware qualification and product contracts |

Start with [Building from source](docs/development/build/from-source.md), then
the appropriate platform runbook. A single PLANK commit identifies the Hosts,
desktop Client, native Apple clients and AVP tablet relay. External sources use the
revisions and patches recorded here. Hosted CI and documented local builders
use the same platform contracts. Root CMake builds qualification tools and tests,
not all product packages.

See [contributing](CONTRIBUTING.md) for changes spanning products and the shared protocol. [HANDOFF.md](HANDOFF.md) records development state and outstanding
tests; it is not a release announcement. Locally retained packages follow the
[artifact catalog layout](artifacts/README.md).

## Credits and licensing

PLANK builds on [Sunshine](https://github.com/LizardByte/Sunshine),
[Moonlight Qt](https://github.com/moonlight-stream/moonlight-qt),
[Kyber](https://gitlab.com/kyber), and other open-source projects.
Their histories, copyright notices and component licenses are retained.

PLANK contains multiple licenses; consult the license files in each component
and dependency. The PLANK transport boundary is AGPL-3.0-or-later.
