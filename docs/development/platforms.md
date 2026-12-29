# PLANK platforms

All products use the same [PLANK version](../../packaging/VERSION). Apple build
numbers advance separately. See the [handoff](../../HANDOFF.md) for verified
packages, delivery status and open hardware checks.

## Desktop

| Product | Platform | Installer | Source |
| --- | --- | --- | --- |
| Linux Host | Rocky Linux 9.7, x86-64, NVIDIA and X11 | RPM | [Linux Host](../../apps/host/linux/) |
| Mac Host | Apple Silicon, macOS 26.7 or later | Signed PKG | [Mac Host](../../apps/host/macos/) |
| Ubuntu Client | Ubuntu 26.04, x86-64, Wayland | DEB | [Qt Client](../../apps/client/) |
| Mac Client | Apple Silicon, macOS 26.7 or later | Signed PKG | [Qt Client](../../apps/client/) |

Use the [Linux Builder](build/local-linux.md) for Linux packages and the
[dedicated Mac](build/local-apple.md#signed-mac-installers) for desktop PKGs.
[GitHub-hosted builds](build/github-builds.md) cover public pull requests
and unsigned Mac checks.
Apple Silicon builds use SDK 27 or newer. For each Mac product, test the same
signed installer on macOS 26.7 and 27. Chris owns the 26.7 session checks.
Repeat beta OS checks on the final OS. See the [Mac Client runbook](build/macos-client-build-runbook.md)
and [Linux acceptance criteria](acceptance-criteria.md).

## Native Apple apps and Wacom accessory

| Product | Target | Delivery |
| --- | --- | --- |
| [PLANK Vision](../../apps/apple-client/visionos-native/) | visionOS 26+ | TestFlight |
| [Native Mac pilot](../../apps/apple-client/apple-native/) | Apple Silicon, macOS 26.7+ | Development ZIP |
| [iPad pilot](../../apps/apple-client/ios-native/) | iPadOS 26+ | Device archive |
| [PLANK AVP Relay Setup](../../apps/avp-relay/setup/) | Apple Vision Pro | Separate TestFlight app |
| [Linux tablet relay](../../apps/avp-relay/) | Ubuntu 26.04 AMD64 or Debian 13 ARM64 | DEB for each architecture |

The three native clients share session, input and media code. The standard
Mac desktop Client uses Qt. Follow the [native build guide](build/apple-native-builds.md)
for device builds and TestFlight. Hardware support on ARM boards depends
on the [relay platform and kernel](../../apps/avp-relay/docs/relay-platforms.md).

Root CMake builds qualification tools and tests. Use the [build runbooks](build/)
for product binaries. Windows has no qualified Host or Client.

## Product boundaries

- **Source ownership.** Only the Linux Host needs the external Git dependencies
  in `.gitmodules`. Preserve old component checkouts and public refs used for
  historical releases or contributor tests. If old submodule directories are
  populated, start the consolidated revision in a fresh worktree.
- **Transport and media.** Use the [shared wire definitions](../../protocol/plank-transport/include/)
  and [desktop streaming core](../../apps/client/streaming-core/). Follow
  the [integration baseline](../architecture/upstream-integration.md).
  Keep ENet, GameStream and nanors out of builds. Routing and firewall policy
  belong to administrators. Do not restore UPnP, automatic port mapping or
  IPv6 pinholes. Keep the Qt Client's PipeWire and Core Audio/Metal backends
  and the checks against SDL and SDL_ttf.
- **Linux input.** Support keyboard, absolute mouse positioning, buttons,
  scrolling, normalized pen fallback and [raw Wacom HID](../../protocol/wacom-hid.md),
  including the tablet's touch interfaces. Exclude gamepads, generic direct
  touchscreens, touchscreen-as-trackpad emulation and a mouse mode preference.
  Restrict [Tangent forwarding](../../protocol/tangent-panels.md) to the
  four qualified Element IDs and descriptor. Keep ownership with the first
  authenticated session until disconnect, even across focus changes. Forbid
  firmware commands. Test controls and feedback on real panels separately
  from enumeration. Provision a compatible driver explicitly and leave
  kernel selection to workstation policy.
- **Linux Host configuration.** Keep `/etc/plank/host.conf` as the single
  administrator-owned INI file. Store mutable identity in
  `/var/lib/plank/plank-state.json`. Leave `host.env` and Sunshine migration
  paths retired. Only the root supervisor connects to the [PAM broker](../security/pam-qualification.md).
  Pass the connected descriptor to the worker. Never proxy passwords through
  the supervisor or let the worker connect directly.
- **Wake PC.** Keep desktop and native Apple feedback consistent. Show the
  selected bookmark while sending. Relay acknowledgement starts one
  five-second confirmation. Only normal polling can mark a Host online.
  Status changes must preserve the original timer. Keep errors visible until
  dismissed. Test with a loopback relay and simulated bookmarks.
- **Mac qualification.** Keep the 26.7 deployment target through bootstrap,
  bundled libraries, executable and installer. Guard newer APIs at runtime.
  The Host's 27.0 override is for candidate comparisons only. Keep the
  [Mac Client](build/macos-client-build-runbook.md) and
  [Host](build/macos-build-runbook.md) regression checks on macOS 27.
  A full desktop candidate set includes both signed Mac installers.
