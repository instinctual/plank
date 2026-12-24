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
