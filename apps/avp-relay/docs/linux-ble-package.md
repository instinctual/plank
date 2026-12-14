# PLANK AVP Relay Linux package

Current targets: Ubuntu Server 26.04 on amd64 Intel hardware and Debian 13
arm64 for Armbian NanoPi Zero2/R28S. Zero2 uses the operator-selected 6.18.54
image. See the [platform/kernel matrix](relay-platforms.md); kernels/drivers
are board-specific, while the ARM relay package is shared.

The `plank-avp-relay` package includes two services. The management service
handles discovery, pairing and preview. The drawing service forwards raw
tablet reports to Vision. Both share one exclusive tablet capture lease.
A desktop Wacom request takes priority over the live preview.
See [installation and upgrades](complete-relay-installation.md) and the
[USB and wireless setup guide](../README.md).

## Automatic network discovery

`apt install ./plank-avp-relay_*.deb` installs Avahi and the other runtime
dependencies. The systemd unit starts Avahi with the relay at boot. The live
listener publishes `_plank-avp-relay._tcp` through an Avahi D-Bus entry group;
there is no hand-edited service XML file or static IP requirement. Publication
ends with the listener/process and is renewed after Avahi restarts. Removing
the package withdraws its service without removing other applications' Avahi
configuration or the shared daemon.

TCP is enabled by default, including upgrades that retain an older config:

```ini
[relay]
tcp_enabled = true
tcp_port = 28991
```

The listener supports IPv4 and IPv6. `tcp_enabled = false` keeps Bluetooth-only
operation. The app browses the LAN and Bluetooth concurrently, checks network
reachability, and prefers TCP. Allow Local Network access on the headset.
Bonjour needs multicast reachability on the local network; guest isolation or
VLAN boundaries can prevent discovery. An existing restrictive firewall must
allow the configured TCP port and mDNS UDP 5353 on the intended LAN. The
installer does not disable an administrator's firewall or create router rules.

Authenticated tablet status supplies up to eight usable local TCP listener
addresses. An approved headset can discover the relay over
Bluetooth, learn its current Ethernet/Wi-Fi addresses, then verify that same
relay identity over TCP for live readings. Public discovery status does not
include these addresses. This bypasses multicast discovery across subnets, not
network routing or firewall requirements. The addresses refresh after DHCP or
interface changes; no fixed IP is required.

The relay reads the kernel's read-only interface list without opening a
netlink socket, preserving the main service's existing address-family policy.
Unavailable address hints return an empty list rather than closing an
authenticated status connection. The app learns these hints through existing
status requests; tablet testing does not require an extra discovery exchange.

Names and discovery TXT records are hints. Noise proves the pinned relay key
and the headset identity before input or management. Existing Bluetooth
trust can be used over TCP; an IP change does not create a new relay identity.
As before, first setup pins a public identity on first use and permits only
restricted encrypted tablet setup until the selected tablet is verified.
Discovery alone never grants headset authorization.

Bluetooth registration retries without stopping the network listener. A lost
tablet reports offline over the active connection; a missing radio can defer
interrupted pairing cleanup using its durable journal. New tablet mutations
wait for that cleanup. Version 0.4.0 migrates the previous package namespace
while retaining the identity and saved approvals.

## Product and Linux names (0.4.0)

The product is **PLANK AVP Relay**; the companion app displays **PLANK AVP Relay
Setup**. The repository and Apple bundle identifier are unchanged.

| Purpose | Name or location |
| --- | --- |
| Debian package, main command and process | `plank-avp-relay` |
| Main service | `plank-avp-relay.service` |
| USB Ethernet service | `plank-avp-relay-usb.service` |
| USB process name (`ps`/`top`) | `plank-avp-usb` |
| Wi-Fi service / process | `plank-avp-relay-wifi.service` / `plank-avp-wifi` |
| SSH recovery command | `plank-avp-relay-admin` |
| Configuration | `/etc/plank-avp-relay/` |
| Persistent identity and state | `/var/lib/plank-avp-relay/` |
| USB controller state | `/var/lib/plank-avp-relay/usb/` |
| Private implementation and helpers | `/usr/lib/plank-avp-relay/` |
| Root-only USB control socket | `/run/plank-avp-relay/usb/control.sock` |
| Wi-Fi private state / socket | `/var/lib/plank-avp-relay/wifi/` / `/run/plank-avp-relay/wifi/control.sock` |
| LAN discovery type | `_plank-avp-relay._tcp` |

Install the new package normally with `apt`; it replaces
`plank-tablet-relay-ble`. Before startup, its installer copies the old private
state and configuration into the new locations, preserving the original
copies. It refuses conflicting identities rather than replacing them. A
migration marker prevents subsequent reinstalls from overwriting newer
configuration. BlueZ tablet bonds and the headset's saved Keychain identity
remain intact. Upgrade the Setup app as well to discover the renamed LAN
service; Bluetooth service UUIDs are unchanged.

The new TCP wire starts with eight ASCII bytes `PLTRTCP1` and one channel byte:
0 for current framed Noise traffic, 1 for one length-prefixed read-only setup
status request, 2 for a bounded byte echo, or 4 to prepare a
[direct USB drawing proof](../drawing/docs/setup-drawing-enrollment.md#direct-usb)
on the isolated gadget only. Noise uses transport domain 2;
BLE retains domain 1. Setup status cannot mutate or cancel an operation.
Connections, record sizes, send queues and timeouts are bounded. This path
does not start a raw-HID worker or implement the older TCP pairing protocol.

## USB Ethernet appliance (0.4.0)

Version 0.5.0 also adds [Wi-Fi client management](wifi-management.md) through
the authorized app. The package installs the helper and dependencies. This
does not change the USB wired-uplink policy below.

The dedicated relay can present its USB device port as an Ethernet adapter.
**Bridge is the default**, joining USB and wired Ethernet on `plankbr0`. Router
mode supplies a private /24 USB subnet with DHCP for the headset and IPv4 NAT through
the wired port. Neither mode checks Internet access. Router mode
still provides its local USB address when Ethernet has link but no upstream
DHCP lease yet. Upstream routing becomes usable when the wired network does.
No Wi-Fi interface is selected as an uplink. Router mode blocks forwarded IPv6;
bridge mode carries the LAN's IPv6 directly. The owned inet firewall also
prevents routing from the USB bridge through other interfaces.

With Ethernet unplugged, either saved mode automatically switches the USB
device to a local link. A separate /30 subnet has one address for the relay
and one DHCP lease for the headset. Both subnets are defined in
[gadget_config.py](../tools/avp_relay/gadget_config.py). This interface has a separate MAC address,
stays outside the bridge and blocks forwarding in both directions. It supplies
no default gateway or DNS server. The headset keeps using Wi-Fi for the desktop.
Reconnecting Ethernet switches USB back to the saved mode. The USB adapter
briefly reappears during either switch. An unknown carrier state, overlapping
local subnet or failed network configuration prevents attachment.

The package installs `iproute2`, `nftables`, `device-tree-compiler`, and the
separate `plank-avp-relay-usb.service`. Its default `enabled=auto` activates
only on Armbian NanoPi Zero2 hardware; x86 Ubuntu Server hosts are unaffected.
The board must use systemd-networkd. Explicit enablement on another board
requires USB peripheral support and hardware qualification. Settings are in
`/etc/plank-avp-relay/usb-network.conf`; ambiguous Ethernet/controller
selection requires explicit names there. The Router subnet has no override.
Overlapping connected networks prevent Router mode from being applied; use
Bridge mode or a different network. Package upgrades remove the retired
`router_address` setting while retaining other configuration and saved mode.
Customized configuration is backed up privately before that setting is removed.
DHCP uses the available addresses within the fixed /24 subnet.

If the supported board has no active USB device controller, the service can
install an Armbian peripheral-mode overlay. It reports that a relay restart is
required; it never reboots the host automatically. On first configuration it
saves the wired addressing/DNS/routes and forwarding setting privately under
`/var/lib/plank-avp-relay/usb/`. It writes only owned `04-plank-usb*`
networkd fragments and checks that networkd actually selects them. The service
is designed for the dedicated appliance, with routing table 155 and rule
priorities 31000–31002 reserved for it. Other networking managers and complex
pre-existing bridge arrangements are not supported.

The supplied standalone `install-usb-gadget.sh` is not used as a runtime
backend. A recognized installation is backed up to `standalone-before.json`,
its Bridge/Router selection is retained, and its service/configuration is
retired before the new controller takes over. Unknown gadget installations
are left untouched and reported as unavailable. The original supplied script
outside this repository is unchanged. Router mode uses the fixed
`<configured address>/24` subnet after migration.

The app's **Network** tab has an editable **Network mode** section and a
separate **Connection status** section. Ethernet/USB rows are read-only text
and icons. USB reports the UDC's actual configured/suspended state, so binding
the gadget does not falsely claim a connected headset. Visible status is
refreshed every four seconds when no other operation is active.

Only the already authorized headset can issue `network-status` or
`network-mode` commands through the encrypted management channel. Provisional
tablet setup and public discovery cannot change network settings. The relay
forwards these fixed commands to a root-only, bounded local socket; the app
cannot submit shell commands or configuration paths. The separate service
durably records a request UUID and mode before acknowledging it, delays apply
briefly to let the reply leave, and completes it independently of the app.
An interrupted helper resumes a pending request after restart. An apply error
attempts to restore the previous mode and leaves USB disabled if that fails.

The app prefers available Bluetooth control, then polls the same pinned
identity over available transports to confirm the exact request. A lost reply
does not cause mutation replay or a new pairing. **Stop waiting** cancels app
monitoring; an accepted change continues on the relay. Refresh status to learn
its result. Changes retain tablet bonds and headset ownership.

Uninstall withdraws the gadget, removes owned firewall/network configuration,
restores the original forwarding setting and reconfigures the wired port.
An overlay created by this package is removed from Armbian's boot settings;
its live device-tree effect lasts until reboot. Private backups and saved mode
remain available across removal/reinstallation. Physical AVP USB operation,
both modes, cable transitions and migration on the NanoPi require live testing.

## Hardware baseline

For new hardware, target **Bluetooth 5.0 or newer**, with both BR/EDR (Classic)
and Bluetooth LE, Linux firmware support, LE peripheral advertising, and
simultaneous tablet and headset connections. The version label alone does not
qualify an adapter. USB-connected tablets can use TCP without a Bluetooth radio.

The tested Intel Wireless-AC 7265 is Bluetooth 4.2
([Intel specifications](https://www.intel.com/content/www/us/en/products/sku/83635/intel-dual-band-wirelessac-7265/specifications.html)).
It has carried concurrent Bluetooth Wacom input and authenticated AVP readings
with the compatibility settings below. The current protocol does not require
Bluetooth 5's optional 2M PHY. Bluetooth 4.0 could carry its basic BLE traffic,
but has not been qualified; do not promise support based on the version alone.
Qualification includes repeated discovery, pairing, reconnect, sleep/wake,
reboot, concurrent input and sustained readings on the exact chipset/firmware.

Tablet discovery uses Wacom vendor ancestry and pen/pad input capabilities,
not a tablet model or product-ID allowlist. With multiple matching tablets,
input stays offline until a tablet is selected in configuration. Once attached,
the running service retains that physical identity across sleep/wake.

## Install and configure

Use the package matching `dpkg --print-architecture`: `arm64` for 64-bit ARM
Linux, or `amd64` for x86-64. **Ubuntu Server 26.04 is the x86-64 host OS**.
Ubuntu 26.04 is the amd64 build baseline; Debian 13 is the arm64 baseline for
the selected Armbian images. Automated builds use matching userspace containers
on native runners. Bluetooth operation still requires
qualification on the board's kernel, radio and firmware. The existing physical
qualification is Ubuntu 26.04 amd64 with Intel 7265. There is no 32-bit `armhf`
build. The `.deb` format does not imply other Debian or older Ubuntu compatibility;
OpenWrt/FriendlyWrt cannot install this package.

```sh
sudo apt install ./plank-avp-relay_*.deb
sudo editor /etc/plank-avp-relay/relay.conf
sudo plank-avp-relay --check-config
sudo systemctl restart plank-avp-relay
systemctl status plank-avp-relay
journalctl -u plank-avp-relay -b
```

On Armbian (detected by `/etc/armbian-release`), installation and upgrades set
`GOVERNOR="schedutil"` and `ENABLED="true"` in `/etc/default/cpufrequtils`.
Other settings, including minimum/maximum frequency and boost, are preserved.
The first changed file is backed up to
`/var/backups/plank-avp-relay/cpufrequtils.before-schedutil`; any older
`cpufrequtils.before-powersave` backup is retained. Armbian applies
the governor at boot; the installer does not restart its broader hardware
optimization service. Package removal retains this host setting and backup.
Non-Armbian hosts are unaffected. The scheduler-based governor lets supported
Armbian kernels raise CPU frequency for relay work and reduce it while idle.

### USB radio preparation

The package installs `usb-modeswitch` and its udev rules. The dongle may be
present during installation or plugged in later. Realtek `0bda:1a2b` driver
CD-ROM devices switch into radio mode at installation/boot, and udev handles
later hotplug. Bluetooth firmware is prepared before switching or starting the
relay; no manual eject command or firmware download is needed.

The package includes the unmodified RTL8851BU Bluetooth firmware and config
and `rtw89/rtw8851b_fw.bin` / `rtw89/rtw8851b_fw-1.bin` Wi-Fi firmware
from a pinned linux-firmware commit, with SHA-256 checks and its Realtek
redistribution license. When the OS lacks a file, preparation creates a fallback
link under `/lib/firmware/updates/rtl_bt/` or `/lib/firmware/updates/rtw89/`
to the bundled copy. Existing OS or
administrator firmware, including compressed files, takes precedence. If an OS
update later supplies a file, the next preparation removes its fallback link.
Removal deletes only links still owned by this package; bonds, identities and
other firmware remain untouched. It never downloads firmware during install.

On the tested `3625:010b` RTL8851BU (and the Realtek `0bda:b851` identity), a
previously failed firmware probe can be retried by rebinding just the Bluetooth
interface. Initialized controllers are never rebound, even when powered off.
Other Bluetooth adapters are not reset. Version 0.5.2 also retries a failed
Wi-Fi probe on the supported dongle's WLAN interface after installing its
missing firmware. A working WLAN interface and the parent USB device are not
rebound; the Bluetooth interface is untouched by this Wi-Fi recovery. This
requires an existing kernel `btusb`/`btrtl` driver supporting the chipset; the
package does not install a replacement kernel or USB Wi-Fi driver.

The helper runs as `plank-avp-relay-hardware.service` before the relay. Inspect
its journal if hardware preparation fails. Dedicated-adapter management also
supports Python before 3.14 by using Linux's native HCI control-channel address.
Targets are Ubuntu 26.04 amd64 and Debian 13 arm64; hardware behavior on each
Armbian board/kernel still requires separate qualification.

By default, discovery uses the relay hostname (shortened with a distinguishing
suffix if it exceeds 26 UTF-8 bytes). Omit `name` in configuration to use that
default; an explicit `name` remains an override, including in an older retained
configuration. Renaming does not change Bluetooth identity or saved approval.

Installation enables and starts the service. Defaults do not take ownership
of the adapter or apply chipset workarounds. Power the adapter on before use,
or explicitly set `exclusive_adapter = true` on a dedicated relay. That option
powers on the adapter, disables new OS-level bonding, and removes orphan kernel
advertisements only when BlueZ reports no active advertisements or discovery.
It retains existing tablet bonds. Do not run another advertising service on
an adapter configured as exclusive.

To pair a tablet, use **Find tablets to pair** in the headset app. See
[headless tablet pairing and SSH recovery](bluetooth-tablet-pairing.md).
Headset approval happens inside the app; it does not need OS-level Bluetooth
pairing to the relay. The tablet can sleep without forgetting its bond or the
headset's saved approval. Wake it to resume input.

### Sharing a Linux host with the raw PLANK relay

When both relay services use the shared capture protocol, the managed service
on TCP 28991 can remain available alongside the raw PLANK service on TCP 28990.
Idle USB/Bluetooth inventory reads sysfs and BlueZ metadata without opening
`/dev/input/event*`. The managed service binds the Linux abstract AF_UNIX
datagram address `\0plank-tablet-capture-v1` before any evdev read. The raw
service uses the same address; only one service can hold it. Its socket stays
open through a live tablet preview, physical button confirmation, or
tablet scan/pair/selection operation, and closes when that work stops or the
process exits. The address creates no filesystem lock to clean up.

The drawing worker signals a verified Wacom route over the existing local
input socket. Setup yields a live preview without interrupting enrollment
or management. The drawing worker retries the lease before starting its
reader. USB keyboard and mouse previews use the encrypted management
connection. The device list advertises `previewVersion=2`. Each
`usb-preview` command includes this version, and only the connection
that started the preview can read it. A keyboard reply carries up to 128
ordered USB positions with Shift in bit 8. Only the headset turns them
into text for the visible preview. A mouse reply contains buttons and relative motion since the last
poll. The relay closes the device on disconnect, desktop takeover or
two seconds without a read.

Setup status still reports physically detected tablets. `attached` and a USB
row's `active` mean the hardware is present or selected; `captureActive` means
the managed service currently has input nodes open, and `captureBusy` means
another service owns the shared capture address. The busy indication is
advisory because ownership can change after a status response. Tablet scan,
pair, connect, select, remove, and USB setup acquire the lease atomically before
changing tablet state and return a busy error when PLANK owns it. Network and
status requests remain available. Stop the current tablet session, then retry
the requested operation. Both installed service revisions must support this
protocol before they are run together on a host.

The service retries missing adapters and re-registers after BlueZ restarts.
`active (running)` means the TCP listener is open, or Bluetooth advertising is
ready when TCP is disabled. It does not claim a tablet or headset is connected,
nor that a firewall permits access or Avahi publication has finished.

## AVP Bluetooth compatibility

The package disables BlueZ's optional `battery` plugin. Its unsolicited read
of the headset's Battery Level characteristic can trigger OS-level pairing,
authentication failure and a local disconnect, interrupting the relay app's
independent approval/Noise connection. This was observed on both the Intel
7265/BlueZ 5.85 host and the RTL8851BU/BlueZ 5.82 Armbian host.

Starting with revision 13, installation includes this vendor systemd drop-in:

```ini
# /usr/lib/systemd/system/bluetooth.service.d/10-plank-avp-relay.conf
[Service]
ExecStart=
ExecStart=/usr/libexec/bluetooth/bluetoothd --noplugin=battery
```

It uses the stock BlueZ executable on the supported Ubuntu Server 26.04 and
tested Armbian image. Installation/upgrades reload systemd and restart an
already-running Bluetooth service, honoring `policy-rc.d`; connected devices
briefly disconnect. The relay restarts automatically, retaining saved bonds.
This policy disables optional GATT battery reporting for all devices on that
BlueZ instance. Package removal removes the vendor drop-in and restarts an
active BlueZ instance with the remaining host policy. Administrator overrides
under `/etc/systemd/system/bluetooth.service.d/` remain administrator-owned;
if they replace `ExecStart`, retain `--noplugin=battery` alongside custom
arguments/plugin exclusions. Inspect `systemctl cat bluetooth.service`.

The older Intel 7265 also requires a separate opt-in controller workaround:
`disable_controller_address_resolution = true` in `relay.conf`. It is applied
before advertising and reapplied when the relay restarts. This does not remove
BlueZ bonds or change saved-key authentication. The Realtek radio established
an AVP link with this option disabled; do not infer that every adapter needs it.

## Saved state, updates and removal

The root-owned `0700` directory `/var/lib/plank-avp-relay` stores the
relay identity, approved headset public keys and pairing attempt budget.
Systemd and package updates retain it. Package removal and purge also retain
it deliberately. Back it up securely; deleting it changes the relay identity
and requires enrolling headsets again. BlueZ tablet bonds are stored separately
by BlueZ and are never removed by this package.

When migrating a foreground lab, stop it before copying its state into this
directory. Preserve ownership and `0600` file permissions; do not copy keys
into the source checkout. Never run two processes against the same state.
The native store locks itself and refuses unsafe ownership/permissions.

Use `sudo apt remove plank-avp-relay` to stop and remove the service.
The packaged BlueZ battery-policy drop-in is removed automatically. Explicit
administrator BlueZ overrides remain under administrator control.

## Build and validation

All PLANK products use [packaging/VERSION](../../../packaging/VERSION).
The builder generates the top Debian changelog entry in the build directory
from that version and the Git commit date. The relay package and installed
service report the same numeric version. Apple build numbers remain separate.

Install `build-essential cmake ninja-build pkg-config libudev-dev python3
python3-dbus python3-gi debhelper dh-python curl ca-certificates git wpasupplicant
dbus iproute2` in an Ubuntu 26.04 amd64 or Debian 13 arm64 builder.
From a clean committed checkout run `scripts/build-relay-deb.sh`.
The script snapshots that commit, verifies the [shared libsodium archive](../shared/archives/libsodium.json),
builds it statically with PIC, runs its tests and the relay's assertions-enabled
tests, and creates `.deb`, `.buildinfo`, `.changes` and SHA-256 artifacts in
`artifacts/deb/<software-version>/<distribution>-<version>/<architecture>/`,
for example `artifacts/deb/0.5.0/debian-13/arm64/`.
Installers, debug-symbol packages, `SHA256SUMS` and build metadata stay in that
versioned directory; the builder does not create top-level convenience copies.
The exact Git commit is
retained in `source-commit.txt` and `provenance.json` with compiler/OS metadata.
Build natively on the target architecture; the script
rejects cross-builds because the packaged library and its tests must execute.
The prepared source remains under `build/deb`
for inspection. The package includes the libsodium license.

The `Linux relay packages` GitHub Actions workflow builds Ubuntu 26.04 amd64
and Debian 13 arm64 natively, runs the tests, checks the binary with lintian, and
installs it for a configuration/native-library smoke check.
The same binaries are installed, smoke-tested and removed in fresh matching
containers, including Python bytecode cleanup and private Wi-Fi state retention.
Download the
matching `relay-debian-13-arm64-<commit>` or `relay-ubuntu-26.04-amd64-<commit>` artifact
from the workflow run, then check `sha256sum -c SHA256SUMS` inside its package
directory. CI does not exercise a physical Bluetooth controller or systemd
reboot/recovery; those checks remain part of hardware qualification.

The service runs as root for BlueZ administration, raw controller setup and
read-only input access, with only `CAP_NET_ADMIN` and `CAP_NET_RAW`, restricted
device/address-family access and filesystem protections. It opens no TCP port.
Setup and tablet data use Noise. Initial relay identity pinning is trust on
first use, not out-of-band authentication against a nearby active impersonator.
Existing pins are checked. Provisional setup sessions cannot read input.
On a configured relay additional headsets can use the selected tablet and
register a Vision drawing key. Only the original administrator can change
pairings or network settings. Limit relay reachability to trusted devices.

USB interface preparation on newer kernels requests `plankusb%d` through the
function's configfs `ifname` (the kernel requires a numeric pattern), checking
that `plankusb0` is free before controller binding. Networkd configuration
and the forwarding guard are installed first. The carrier state selects the
saved mode or the local USB profile. Binding creates the netdev and the helper
checks which networkd configuration took effect. Ethernet carrier is still
reported when USB setup fails or USB networking is disabled for the board.
