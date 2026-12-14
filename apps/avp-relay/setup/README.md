# PLANK AVP Relay app

The [native build and delivery guide](../../../docs/development/build/apple-native-builds.md)
covers unsigned GitHub builds and TestFlight delivery from PLANK main.

Use the PLANK AVP Relay app on Apple Vision Pro to configure a
[Linux relay](../README.md). PLANK Vision handles the remote desktop.
You can close Setup after registration. The Mac build is a UI preview.

On first launch, Setup requests Bluetooth access automatically, then starts
local network discovery after you answer. You can still find network relays
if Bluetooth is unavailable. If you denied Bluetooth, choose **Open Settings**
in Select Relay to turn it back on. The system controls the permission dialogs.

Network services appear after a read-only identity check. Setup checks up to four
services at once, rotating through up to 32 discovered services. It refreshes
the list every three seconds and expires unreachable entries after eight
seconds. Replaced services must pass a fresh check. Bluetooth entries expire five seconds after the last advertisement.
These are expiry bounds, not a fixed startup delay. Saved credentials are retained for reconnection, but offline
saved relays are not listed. There are no Local or Simulation tabs.

The app has six tabs.

- **Select Relay** finds a nearby relay over Bluetooth or the network.
- **Tablet** manages your Wacom. Expand **Tests and Diagnostics** to
  check the relay connection and drawing access.
- **Keyboard** shows key presses and shortcuts during **Test Keyboard**.
- **Mouse** shows a test cursor, button presses and wheel movement
  during **Test Mouse**. Choose **Recenter** to reset the display.
- **Network** manages USB networking and Wi-Fi after headset authorization.
- **PLANK** shows the saved Vision registration, drawing preference and
  available routes. Expand **Connection Details** to inspect addresses,
  then choose **Verify Again** to repair registration if needed. Vision
  follows the approved relay's Bonjour announcements across address changes.

Unknown Wi-Fi status is never rendered as an off switch, and an unknown USB
mode is not presented as a selected configuration.

For [USB input tests](../README.md#usb-keyboard-and-mouse) use Setup and
Linux relay 1.7.12 or later. Start one test at a time while disconnected
from Vision. The display uses physical USB key positions and US key labels.
It does not type into your apps. The test ends after one minute or as soon
as you leave the tab, stop testing or close Setup.

Leaving Tablet automatically stops an active or
connecting tablet test. The destination waits for its connection to close
before relay selection or network refresh becomes available. The same path handles
**Stop Testing**, including a test still connecting. Returning to Tablet does
not restart testing. Relay selection and saved authorization are retained.
Use the Select Relay tab to change relays; there is no duplicate footer button.
Network mode is an editable Bridge/Router selector with Apply changes. Its
separate Connection status group uses read-only Ethernet and USB labels/icons,
with a Refresh status action and automatic refresh ten seconds after each idle
refresh completes. Failed refreshes retain the last confirmed settings and show
that the app is reconnecting.
An authorized headset can change mode without another pairing step; finish
tablet setup first on a new relay. Stop readings/other tablet operations before
network management. Unsupported gadget hardware is reported without changing
its network configuration.

Bluetooth control is preferred when available. After Apply, the app confirms
the durable request UUID and saved mode on the same authenticated relay,
rediscovering changed network endpoints as needed. It never blindly retries a
mode mutation after a lost connection. Stop waiting only stops monitoring:
accepted changes finish on the relay and can be checked with Refresh status.
With Ethernet unplugged, supported relay appliances keep a local USB link to
the headset. Wi-Fi can carry the desktop session independently. Reconnecting
Ethernet restores the saved mode. The Setup app can stay closed while drawing.
See [USB appliance configuration](../docs/linux-ble-package.md#usb-ethernet-appliance-040).

Wi-Fi has one **Join Network…** action alongside its enable toggle. It opens
a picker and starts a fresh scan automatically; old results are cleared while
the scan runs. Nearby networks are selectable rows with signal strength and a
lock for secured networks. Saved networks reuse credentials; new networks open
a Join/password form. The picker contains a small Scan Again icon, pagination
and **Other Network…** for entering a hidden network. Back returns from the
password form without starting another scan. Passwords are cleared on Back,
Cancel, dismissal and submission; background polling stays paused throughout
the picker/form. Only a submitted Join/connect changes the selected network.
If Wi-Fi is off, unknown or unavailable, Join remains visible but disabled and
the current status/reason is shown. A missing adapter is not presented as an
off toggle. Saved-network menus omit Connect for the current network.

Wi-Fi supports on/off, scan/select/join, hidden networks, saved
networks, password updates and Forget in Network. Secured network rows show
only a lock; open rows have no security label. Wi-Fi connection/address status
is a separate read-only group. Profile passwords are cleared from the join
sheet when submitted/dismissed and are never saved in the app. Idle polling
pauses while entering network details. USB and Wi-Fi status share one
authenticated connection per poll; paginated lists refresh separately.
The same durable receipt/reconnection rules apply to Wi-Fi changes. See
[Wi-Fi configuration and acceptance](../docs/wifi-management.md).

The app displays the [PLANK version](../../../packaging/VERSION) and
the Apple build number. Feature builds also show their source branch.
The same PLANK version appears in the Linux relay and Client packages.

Setup checks the selected relay's authorization and tablet status
before enabling **Test Tablet**, then rechecks status before opening
input. A selected paired tablet may be asleep; an attached USB tablet also
qualifies. A saved headset record alone does not enable readings.
If an OS reinstall changes the relay identity at the same address, choose
**Forget saved relay** in the reported identity-change recovery, confirm the
replacement, then set up its tablet again. This clears the old relay's pending,
canonical and transport pins while retaining other relays and the headset key.

## USB tablets

Connect a supported Wacom tablet to a USB host port on the relay. Linux input
capabilities identify the pen, pressure and optional pad/touch interfaces; no
model or generation is hardcoded. A single USB tablet takes priority over the
saved Bluetooth selection. Its name, USB connection and serial number (or USB
port when no serial is available) appear in Manage Tablets. USB devices have
no invented Bluetooth MAC address or pairing/removal action: unplug to detach.
Multiple USB tablets require selection if none is already active. Explicit
administrator selection in relay.conf remains authoritative.

Selecting the relay automatically uses a single active USB Wacom on first
setup. Later app identities can verify the same relay and register for drawing
without changing its administrator. The discovery endpoint stays read-only.

No Bluetooth adapter is required for USB input over TCP. Bluetooth discovery
and saved-tablet actions are unavailable while the adapter is absent, without
resetting the relay identity, network connection or saved Bluetooth bonds.
Unplugging clears the current readings; replugging restores USB capture and
removing USB allows the saved Bluetooth tablet to resume when available.
After connecting a tablet, choose Manage Tablets or Check tablet status
in Tablet. Test Tablet detects new connections automatically.

On a host also running the raw PLANK tablet relay, discovery and tablet status
remain available while PLANK owns input. Setup reports capture as busy and
defers tablet scan, pairing, selection and live testing until that session
stops. Authorized network controls remain available from the Network tab.
The relay's `attached` status describes physically detected input while
idle; `captureActive` reports open managed input nodes, and `captureBusy`
reports a different service holding input. See the
[shared Linux capture behavior](../docs/linux-ble-package.md#sharing-a-linux-host-with-the-raw-plank-relay).

## Network and Bluetooth pairing and readings

Allow Local Network access to discover `_plank-avp-relay._tcp` services. A relay
on Ethernet and a headset on Wi-Fi can connect when the LAN permits discovery
and device-to-device traffic. The app prefers reachable TCP endpoints. A known
relay public key joins its network and Bluetooth entries; a unique matching
name can group unverified discovery candidates, but grants no trust. Ambiguous
names or known distinct identities stay separate. Any fallback must prove the
selected relay key before an operation is authorized.

Authenticated tablet status also returns the active TCP port and up to eight
local listener addresses to the authorized headset. The app learns these during
existing tablet management, status refresh and test status requests, including
over Bluetooth. Starting a tablet test adds no discovery probe or extra status
connection. Learned routes are available for subsequent connection selection;
they do not interrupt the current stream. Each new connection verifies the same
relay key. This permits discovery when Bonjour cannot cross subnets; the LAN
must still permit routed TCP traffic. Loopback, link-local, multicast and
nonliteral addresses are rejected.
New status replaces old literal routes after DHCP or interface changes. Older
relays retain the existing Bonjour and authenticated Wi-Fi status behavior.

Address enumeration respects the installed Linux service's restrictions.
Unavailable optional route hints leave authenticated status usable.

Changing addresses never creates new authorization. USB Ethernet still follows
the physical Ethernet cable; relay Wi-Fi is not forwarded to USB. Physical cable
handover needs device acceptance testing.

Ownership is shared across transports. Existing BLE Keychain records and the
headset private key are retained; authenticated enrollment also records the
relay key independently of its address. Discovery claims alone are never
written as approved keys. Network address/service-name changes retain trust.

Tablet startup allows at most four attempts. It prefers known working network
routes, but tries Bluetooth after at most two network candidates when available.
Bluetooth-only testing filters out network candidates before any connection.
After readings begin, up to three stream recoveries have their own bounded
startup attempts, first retrying the route that delivered readings. Initial
failures do not spend this recovery allowance. A working stream is kept; the
app does not switch it just because TCP appears later. Identity/protocol
failures stop recovery. Interrupted setup mutations are not replayed: reopen
Manage tablets to inspect saved state. A read-only preflight can try another
transport before starting setup. See [network service details](../docs/linux-ble-package.md).

For a tablet-free hardware check, select the discovered relay and choose
**Connection diagnostics → Test relay connection**. The Bluetooth-only lab can run
`python3 tools/ble-tablet-lab.py --transport-only` with no crypto-library,
identity-store or tablet arguments. The test sends three random payloads and
verifies 1,600 returned bytes across three round trips. The tablet may be off;
there is no approval gesture. A passing byte test establishes communication,
without creating or verifying saved pairing trust. Progress/timeout messages
show which connection stage was reached. Discovery also reports signal strength
when available. See the lab guide for its dedicated, bounded echo channels.

The byte diagnostic opens its echo channel directly and sends all three
payloads over that connection. It does not run a preliminary status/identity
lookup or use tablet setup. Automatic routing may try the next available route
after closing a failed one; Bluetooth-only mode remains restricted to Bluetooth.
Cancellation waits for connection cleanup before enabling another operation.
The byte test does not establish saved trust; Check Headset Authorization
performs that separate authenticated check.

Connection startup recovers once if the previous physical Bluetooth link closes
before the new L2CAP channel is ready. The fresh attempt uses the original
20-second deadline. This handles a setup/approval transition where CoreBluetooth
briefly reuses a link that Linux is still closing. Recovery happens before any
authorization or input protocol bytes are sent; established sessions and
protocol failures are not replayed. Live readings expose the same progress
messages, and connection-stage logs contain no identifiers, keys or input.

With [relay package revision 14 or newer](../docs/linux-ble-package.md),
select the relay and follow the [Wacom pairing instructions](../docs/bluetooth-tablet-pairing.md#pair-using-the-headset-app)
under **Add Tablet**. When the blue light blinks, choose **Find Tablets**,
then **Pair**. The relay verifies the tablet and saves the headset approval.
Setup then starts Vision registration. **Test Tablet** is optional. Existing
owners use **Manage Tablets** to replace a tablet without losing headset authorization.
Discovery and saved tablet rows show the Bluetooth MAC address below the name,
including when a saved tablet is offline. Manage Tablets uses aligned saved
rows with a three-dot menu, matching saved Wi-Fi networks. The selected tablet
is identified in its status; Select Tablet appears only for other tablets and
Reconnect only for the selected offline tablet. A retained tablet can still
finish headset setup after an ownership reset. Remove Tablet requires a
confirmation with the name and MAC address, forgets the tablet bond and retains
headset approval. Removing the last tablet leaves Add Tablet available and
disables testing until a tablet is paired or selected again.

One Done button closes management, including canceling an in-progress setup.
Progress is shown only while opening, scanning, changing or closing setup;
idle monitoring does not show a spinner. Connection Diagnostics stays on the
Tablet tab.

The read-only setup endpoint supplies the public relay identity. Changes
use a restricted Noise session. Tablet verification promotes only the
initiating headset key to persistent ownership. An unclaimed relay with
a USB keyboard or mouse can instead use **Set Up Relay**
over the isolated headset cable. Setup verifies ownership on the next
encrypted status check. A keyboard or mouse on the paired relay is
available to bookmarks that enable it, even after moving ports.
Readings open a fresh authenticated
connection. Initial identity pinning uses trust on first use. Existing
pins are never silently replaced.
Additional headsets can test the selected tablet and register Vision. Only the
original setup identity can administer the relay. See
[headless setup and recovery](../docs/bluetooth-tablet-pairing.md).

Test Tablet opens a large testing sheet with a pressure-sensitive stroke trail
and a pen area that preserves the tablet coordinate proportions. Stop Testing
or dismissing the sheet ends capture; tab changes and inactivity retain the
existing cancellation/disconnect reservation. A failed connection stays visible
in the sheet until it is closed. Frequent input updates are observed only by
the test surface, rather than the surrounding setup pages.

Reading details show input reports/s and received updates/s. Move the pen
continuously when comparing them. Input reports count all Linux pen, pad and
touch SYN_REPORT events. Receipt rate excludes idle/status snapshots. Source
rate uses the relay clock and receipt rate uses the app clock; these are not
one-way latency measurements. No fixed hardware reporting rate is assumed.

The screen shows pen position, pressure, tilt, Pad buttons and touch count.
Tablet sleep retains the bond and headset ownership. Selection uses physical
ancestry and capabilities rather than a product-ID allowlist.

The readout preserves completed Linux input reports using the existing encrypted
observer protocol. It does not forward raw HID to a workstation or create a
system-wide visionOS pointer. Discovery, setup and readings support both transports.

## Direct tablet experiment

Build 5 explored a tablet paired directly to visionOS. The operator confirmed
Settings showed the tablet connected, but no useful pen, pressure or button
input reached the app, and the tablet was not found in its BLE scan. Build 6
removes that unsuccessful experiment and focuses on the verified Linux relay
path. Its source remains in Git history at `606d5bd`.

## PLANK boundary and connection labels

Setup manages the tablet. PLANK Vision owns the drawing connection.
**Open PLANK AVP Relay** in Vision opens the PLANK tab for a configured
relay, or the appropriate selection or pairing page for a new one. Opening
Setup alone never grants access or interrupts a test.

**Tablet → Relay** shows the tablet’s USB or Bluetooth link. **Setup
connection** shows the last verified management exchange. The test sheet
reports the transport that actually delivered pen samples. The PLANK tab
shows Vision’s saved preference. Only Vision reports a live drawing connection.

## Saved pairing

Setup and readings use the existing C Noise implementation and the app's
Keychain namespace. Updates retain Bluetooth account identifiers and the Client
key. A provisional relay pin is stored before tablet changes, so interruption
after relay-side approval can recover using the same headset identity. The
transfer of administrative control uses an explicit SSH reset. After an identity-change
error, the targeted **Forget saved relay** action recovers a reinstalled or
replaced relay; it does not transfer ownership of an unchanged relay.

Stop readings before using **Check Drawing Access** or **Test Relay
Connection**. Canceling, interruption and backgrounding preserve saved
identities. The app never logs private keys or raw tablet reports.

Both the management and [drawing](../drawing/) services ship in the
[Linux package](../docs/complete-relay-installation.md). Setup manages
the tablet. Vision uses the drawing service during a remote session.

## Build

Use an authorized Apple Silicon builder with Xcode/SDK27+, CMake3.30+ and
the command-line tools selected for that Xcode. No personal signing IDs are
checked in. From `apps/avp-relay/`, run the unsigned builds below.

```sh
bash scripts/build-avp-relay.sh simulator
bash scripts/build-avp-relay.sh device
bash scripts/build-avp-relay.sh macos
```

The script verifies the [shared libsodium archive](../shared/archives/libsodium.json), builds it
for the selected SDK and caches the verified library/headers by SDK/compiler
fingerprint under `build/avp-relay/dependencies`. Jobs default to 4. Override
with positive `PLANK_BUILD_JOBS`. CMake/CTest paths may be supplied through
`CMAKE_COMMAND`/`CTEST_COMMAND`. `PLANK_AVP_RELAY_BUILD_ROOT` relocates all output.
The macOS build also runs pure Swift state and actual C protocol/crypto tests.
Workflow tests cover canceled/stale operations, retained Bluetooth Keychain account
identifiers, observation and the distinction between byte echo and saved trust.
Connection tests reproduce early link closure, require cleanup before retry,
preserve the original deadline, and cover retry limits and cancellation.
Native C tests cover the shared pairing, framing and Noise implementation.
These tests do not access the app Keychain or Bluetooth devices.
Existing Linux daemon builds and service behavior are unchanged.

Generated Xcode projects live in `build/avp-relay/{simulator,device,macos}`.
The app is under the configuration's output directory; Xcode may add a platform
suffix, e.g. `Debug-xrsimulator/PLANK AVP Relay.app`. The simulator requires
an installed compatible visionOS runtime; compilation alone does not install
one. Keep the simulator runtime separate from product dependencies.

For a physical headset, open the generated device Xcode project and select
the PLANK AVP Relay target, your Apple development team, and the paired
headset. Enable signing for the app target, or reconfigure with
`-DPLANK_DEVELOPMENT_TEAM=YOUR_TEAM_ID` and build with Xcode's automatic
development provisioning. Device registration/provisioning must be available
to that account. macOS Developer ID/notarization cannot sign a visionOS app
for installation. Do not publish keys, certificates or provisioning profiles.

For the local macOS preview, apply an ad-hoc signature to the unsigned app
before opening it if required by the local launcher. This is a UI preview,
not evidence about gaze/pinch, headset behavior or Bluetooth hardware.

## Direct headset testing

Under **Tablet → Tests and Diagnostics**, set **Test connection** to
Automatic or Bluetooth only. It applies to tablet test
preflight/readings/retries, Test Relay Connection and Check Headset Authorization.
Bluetooth-only fails if the selected relay has no Bluetooth route; it never
falls back to TCP. Selection is saved locally and locked while an operation is
active. The testing sheet reports the actual connection after readings arrive
and clears it on interruption. Discovery, tablet management and the Network tab
retain normal routing. This does not change the tablet-to-relay connection.

This is temporary app-only qualification code. Build with
`PLANK_ENABLE_TRANSPORT_TESTING=OFF bash scripts/build-avp-relay.sh device`
to hide the selector and ignore even a previously saved Bluetooth-only choice.
The CMake option has the same name. `RelayTestTransport.swift` owns the policy
and single defaults key; `RelayTestTransportView.swift` owns the selector UI.
Removal needs no Linux, wire-protocol or identity migration. The current
Starting with 0.6.4, Bluetooth connections require the relay's LE credit-based
L2CAP endpoint. GATT only discovers its dynamic PSM; input, management and echo
use the socket stream. There is no automatic GATT fallback. Update both app and
relay together. The test sheet identifies the active path as Bluetooth · L2CAP
only after a sample arrives. Physical throughput acceptance is still pending.

## Direct development installs

For side-by-side testing with TestFlight, use the
[Vision and Relay Dev pair](../../../docs/development/build/apple-native-builds.md#incremental-vision-development).
Both development apps have independent identities and can register a test
relay together. The first Relay Dev install has no TestFlight pairing keys.

For an in-place update of a development archive, install directly through the Mac paired with the AVP.
Build/signing can run on another authorized Mac, then transfer the signed app
to the paired Mac. The headset must be reachable, have Developer Mode enabled,
and be included in the development provisioning profile. Keep the same bundle
identifier and signing team so an update can retain app data and relay trust.
Do not uninstall the existing app as part of this workflow.

Use `scripts/export-avp-relay-development.sh <archive> <new-output-directory>` to export a development
app from a validated archive, then run
`scripts/install-avp-relay-development.sh <signed.app> <device-identifier>` on the
paired Mac. These commands do not upload to App Store Connect. Record the source
revision, software version and build number for each installed candidate.

After physical testing and operator approval, distribute that approved source
through TestFlight using the separate workflow below. Direct development builds
still need valid Apple signing/provisioning; they bypass TestFlight processing.

## TestFlight delivery

The [AVP Relay Setup workflow](https://github.com/instinctual/plank/actions/workflows/avp-relay-setup.yml)
builds the device archive and verifies its bundle and debug symbols. Dispatch
the workflow on PLANK `main` with the exact source commit and
`testflight=true` to deliver it to the Setup app's existing internal group.
For an explicitly authorized external test, also select `external_eligible=true`.
Follow the [external testing steps](../../../docs/development/build/apple-native-builds.md#external-headset-testers)
to assign the build to the intended group and verify Apple review separately.

Setup retains the `la.instinctual.PLANK.AVPrelay` app record and its private
pairing namespace. Both signed headset apps use the
`la.instinctual.PLANK.DrawingRegistration` Keychain group for a public drawing key,
one-use requests and registration status. Existing testers install Setup and PLANK Vision separately in TestFlight.

The [previous Setup delivery](https://github.com/instinctual/plank-avp-relay/commit/b31584c)
records standalone build 41. The [release notes](TestFlight/) retain its
historical metadata. A successful build or TestFlight delivery still requires
headset acceptance for physical tablet input, pairing and reconnect.

## Acceptance checklist

- The app opens directly to relay discovery, with no Simulation selector.
- First-time tablet setup authorizes its initiating headset without a second gesture.
- Removing every tablet preserves ownership and offers replacement pairing.
- Timeout, interruption, cancel and backgrounding are recoverable.
- No stale callback can save trust after cancellation or mode/relay changes.
- Existing trust survives failed reconnect; identity mismatch does not replace it.
- Readings start after pairing, using saved-key authentication and no workstation session.
- Verify pen position, pressure and tablet buttons after combined enrollment.

See the [relay handoff](../HANDOFF.md) for the remaining device checks.

## Headless tablet enrollment

Select the relay hostname to view its tablet setup status. On an unconfigured
relay, **Find Tablets** starts bounded discovery. Select the intended
tablet in pairing mode. Linux verifies the bond and input capabilities, saves
the initiating headset and starts Vision registration. An approved
headset can stop readings and use **Manage tablets** to reconnect, select or
remove saved tablets. Sleeping tablets remain saved.

Use the [combined Linux package](../docs/complete-relay-installation.md).
No hardware button or web UI is required; explicit SSH recovery commands are
in [the tablet enrollment guide](../docs/bluetooth-tablet-pairing.md).

## Register a drawing relay with PLANK

Select a relay with one USB Wacom or choose **Pair** beside a Bluetooth
Wacom. Setup prepares drawing access for PLANK Vision
on this headset. If Vision is closed, tap **Open PLANK Vision** once and leave
Setup open. Vision verifies the drawing connection and saves the approval.
Check the **PLANK** tab for **Selected in PLANK Vision**. The two labels here
distinguish your Wacom’s connection to the relay from the routes the relay
can use to send pen data to Vision.

See the [handoff guide](../docs/plank-drawing-handoff.md) for registration
checks and how to refresh a connection.
