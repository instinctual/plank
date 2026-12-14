# PLANK Linux Host

PLANK Linux Host makes a Linux workstation available to PLANK Clients on Ubuntu
and macOS. It is designed for low-latency remote desktop and color-sensitive
creative applications, including workstations used both at a physical desk and
remotely.

This directory contains the Linux Host. The [macOS Host](../macos/) has
its own implementation. Both live in [PLANK](../../../README.md) alongside
the Clients, shared transport, packaging and tests.

[Downloads](https://github.com/instinctual/plank/releases) ·
[Documentation](https://github.com/instinctual/plank/blob/main/docs/README.md) ·
[Build from source](https://github.com/instinctual/plank/blob/main/docs/development/build/from-source.md)

## Platform and capabilities

The Linux build and hardware qualification baseline is **Rocky Linux 9.7,
x86-64, with NVIDIA graphics and an X11 desktop**, packaged for the RHEL 9 family.
Other operating systems, capture stacks and GPU vendors present in inherited
source are not automatically supported PLANK configurations.

- **Capture.** NvFBC supplies an 8-bit source. On a depth-30 X11 desktop,
  Native X11 uses completed 10-bit Mutter frames on the GPU when the GNOME
  extension is available. XShm provides the 10-bit fallback. At a confirmed
  sign-in screen, a Native X11 session can use NvFBC when the Client supports
  reporting the actual source. After login, check **Video** on the toolbar
  to see which desktop source is active.
  [Capture setup and qualification](../../../docs/hardware/nvidia-595-desktop-capture.md)
- **Encoding:** NVIDIA NVENC provides H.264 8-bit 4:4:4 and HEVC 8- or 10-bit 4:4:4. Native X11 uses 10-bit HEVC.
- **Color:** all three profiles preserve full-range RGB identity. NvFBC supplies 8-bit pixels. Native X11 supports a 10-bit desktop source.
- **Displays:** physical and virtual/headless layouts, supported multi-display
  canvases, and authenticated layout changes for remote sessions.
- **Input:** keyboard, absolute mouse positioning, buttons, scrolling,
  normalized pen input and raw-HID Wacom forwarding. The Linux tablet path
  supports pressure and application features such as Flame Tablet Margins on
  qualified devices.
- **Desktop access:** OS-account authentication through PAM, desktop ownership
  checks, session takeover, and login/logout recovery.
- **Audio and clipboard:** Host audio streaming and bidirectional text clipboard
  synchronization.
- **Transport:** PLANK's native encrypted QUIC connection, with Kyber/Kymux
  media transport and RaptorQ forward error correction.

Features require a compatible PLANK Client and qualified hardware. Consult the
[acceptance criteria](https://github.com/instinctual/plank/blob/main/docs/development/acceptance-criteria.md)
rather than assuming every NVIDIA GPU or Wacom model behaves identically.

## Install and configure

Download the RPM from [PLANK releases](https://github.com/instinctual/plank/releases).
Use the [Rocky installation instructions](../../../README.md#install-and-connect)
to keep the workstation’s existing kernel. Reboot after installation or upgrade.
Starting in 1.6.7, only workstations that forward Tangent Element panels need
the separately provisioned [USB/IP driver](../../../packaging/README.md#tangent-element-panels).

Administrator configuration is `/etc/plank/host.conf`. The
[documented Linux template](https://github.com/instinctual/plank/blob/main/packaging/host/linux/config/plank-host.conf)
lists supported settings. Capture source, encoding profile, session display
layout and bitrate are chosen in the Client bookmark, not through a Sunshine
WebUI.

For a hybrid physical/remote workstation, retain
`[display] startup_layout = physical`. For headless startup, use `virtual`.
These select the startup display policy, not a permanent restriction on the
Client's session layout.

The default Host port is **28989 on TCP and UDP**. Provide the required LAN,
VPN or forwarding path and firewall policy yourself. PLANK does not configure
UPnP, provide NAT traversal, or require a private broker/relay product.

Users authenticate with their workstation accounts through `/etc/pam.d/plank-host`.
PAM/SSSD and administrator policy determine account access; root login is disabled
by default. Authorization does not bypass ownership of an existing desktop.
Privileged authentication and system integration are separated from the media
worker; see the parent security documentation for the exact boundaries.

Runtime identity/state lives separately from configuration under `/var/lib/plank/`.
Product logs are under `/var/log/plank/` and require elevated access. Remove the
package with `sudo dnf remove plank-host`; ordinary removal is not a purge of
retained configuration and state.

## Building and contributing

Work from the root of [PLANK](../../../README.md). The Host is tracked
directly in `apps/host/linux/`. The [source guide](../../../docs/development/build/from-source.md)
covers external dependencies. Use the [Rocky build procedure](../../../docs/development/build/release-build-runbook.md#host-rpm--linux-host-builder-only)
for the RPM and hardware checks.

Submit changes here with any matching protocol, packaging and test changes.
Follow the [contributor guide](../../../CONTRIBUTING.md).

## Relationship to Sunshine

PLANK retains Sunshine's history and credits, but no longer uses its GameStream
transport, PIN pairing, WebUI, gamepad support or UPnP workflow. A stock Moonlight
Client is not a supported peer for this Host.

Thanks to [Sunshine](https://github.com/LizardByte/Sunshine) and its contributors.
See [LICENSE](LICENSE) and the notices in individual files and dependencies.
The parent project's native transport is AGPL-3.0-or-later and retains its own
license.
