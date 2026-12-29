# Native Apple Client automation

[PLANK Vision](../../../apps/apple-client/visionos-native/) and the companion native
pilot targets are tracked in this repository under `apps/apple-client/`. Develop on a branch from `main` and submit changes to
`instinctual/plank`. Shared Swift and C sources live in
[apps/apple-client/shared](../../../apps/apple-client/shared/). The three native
clients compile the shipping [Rust transport](../../../protocol/plank-transport/)
and [drawing library](../../../apps/avp-relay/drawing/) from the same checkout.
Setup and the native drawing clients share the [registration contract](../../../apps/avp-relay/shared/registration/)
and [Bluetooth stream handling](../../../apps/avp-relay/shared/bluetooth/).
[Sources.cmake](../../../apps/apple-client/shared/Sources.cmake) assigns each
shared source to the targets that need it. Keep platform views, input
events and window lifecycle handling in the corresponding app.
The drawing client verifies the one-time enrollment proof. Setup and the
native Mac relay still use the separate pairing helpers for management.
The native [input manifest](../../../apps/apple-client/scripts/apple-native/inputs.json)
pins Opus. The [libsodium pin](../../../apps/avp-relay/shared/archives/libsodium.json)
also supplies Relay Setup and the Linux packages. Rust uses the root
toolchain and the transport's Cargo.lock.

Use the [dedicated Apple builder](local-apple.md) for trusted native
development, unsigned verification and inspection archives. GitHub runs
only on manual dispatch. Review external pull requests on GitHub without
building unless a build is requested. Never run outside code on internal
builders. Keep [TestFlight signing and uploads](#testflight) on the
protected hosted workflows. The [desktop signing command](local-apple.md#signed-mac-installers)
covers the Mac Host and Qt Client.

## Video requirements

Each client checks the [bookmark profile](../../../apps/apple-client/visionos-native/README.md#capture-and-encoding)
with the desktop Client's encoded test frames before sign-in. Every build
checks VideoToolbox linkage and rejects FFmpeg libraries or decoder symbols.
Device builds check the executable inside the final archive.

Exercise the six capture and profile combinations on each device. Record which
decode in hardware and which are explicitly rejected. Verify full-range RGB
identity on Linux and full-range BT.709 on Mac. Include two unequal displays
on Vision with a Linux Host and one display at 60 fps on Mac Hosts. Check
the iPad reference image with a color chart. Test sign-in, network loss and
[session recovery](../../../protocol/vision-sleep-resume.md) with both Hosts.
Simulator compilation cannot qualify hardware decoding.
The shipping Qt desktop Clients have a separate media build.

## Ordinary builds

Run the relevant commands from a clean, reviewed PLANK commit on the
Linux Builder. It sends the source to the dedicated Mac. Omit `--verify`
for faster development builds. Verify all three native clients for shared
changes.

```bash
scripts/build/local-apple.sh vision --verify
scripts/build/local-apple.sh ipad --verify
scripts/build/local-apple.sh pilot --verify
scripts/build/local-apple.sh relay --verify
```

These commands use the `local-verification` identity. Vision and iPad
include the shared tests and transport round trip. The native Mac pilot
runs its own component checks. Here `relay` selects Relay Setup, including
its Mac harness, simulator build and device archive. Each run checks the
transferred archive and `provenance.json` against the request and retains
the result under `artifacts/qualification/local-apple/verify-<product>.<id>/`.
No TestFlight submission or package publication occurs.

### Numbered archives for inspection

Use `--archive N.N` with an explicit Apple build number on a lowercase,
hyphenated feature branch or the current pushed `main`. For example, this command builds
a Vision archive with build number `101.1`. Substitute `ipad`, `pilot` or
`relay` for the other products.

```bash
scripts/build/local-apple.sh vision --archive 101.1
```

Keep the same checkout, branch and number if the transfer is interrupted.
Run `scripts/build/local-apple.sh vision --fetch-archive 101.1` to collect
the existing result. If the branch has advanced, append the original
full source commit and branch name after the build number. This reads a
retained result and performs the original provenance checks again.
The worker refuses to replace a retained archive.
Look under
`artifacts/qualification/local-apple/<commit>/<branch>-<number>/<product>/`
for the verified archive and its receipt. Verify the source, version,
build number, bundle identity and hashes. Device archives include matching
debug symbols. The numbered native Mac pilot ZIP also enters the
`native-macos` package catalog. It remains separate from the signed Qt
desktop Client PKG. Local numbers identify inspection builds only. They
do not reserve a build with Apple.

### Manual hosted comparisons

For a requested hosted comparison, supply the exact pushed revision.
For example, run the standard checks from a clean, current `main` checkout.

```bash
gh workflow run apple-native.yml --ref main -f source_sha="$(git rev-parse HEAD)" -f scope=standard -f testflight=false
```

Use `scope` on a manual unsigned run to select checks. Each app job verifies its
own dependencies and bundle, records provenance and uploads seven-day artifacts.

| Scope | Jobs |
| --- | --- |
| `standard` | Native Mac, Vision device and iPad device |
| `vision` | Vision device and shared checks, with the same build inputs as TestFlight |
| `simulator` | Vision simulator only |
| `full` | Standard plus Vision and iPad simulators |

For example, exercise the Vision delivery path without uploading anything.

```bash
gh workflow run apple-native.yml --ref main -f source_sha="$(git rev-parse HEAD)" -f scope=vision -f testflight=false
```

The native Mac targets Apple Silicon on macOS 26.7+. The iPad and Vision
targets require 26.0 or newer. All builds use SDK 27 or newer. A simulator
job compiles the app without launching it. Use a headset to validate
streaming, audio, color, pointer behavior and Wacom input.

For verifier or signing policy changes, run
`python3 scripts/build/local-checks.py policy` on trusted commits. A manual
delivery rebuilds and verifies the selected app at the requested commit
before signing. For a hosted Setup rehearsal, dispatch `avp-relay-setup.yml`
with the same `source_sha` and `testflight=false`, omitting `scope`.

The device jobs compile directly into an unsigned Xcode archive. The shared
[archive helper](../../../scripts/build/apple_archive.py) verifies the binary
and matching debug symbols and records checksums. Relay Setup uses the same
archive path. Signing runs separately after the required checks.

The Mac pilot runs its policy tests alongside application compilation.
It verifies a video payload over loopback with its linked
Rust library and the shared Apple bridge. Shared tests cover Relay Setup
handoff, identity migration, approval, transport selection and cancellation.
The [native HTTPS tests](../../../apps/apple-client/shared/Tests/PlankServerInfoTests.swift)
use temporary certificates and a local key store. They exercise enrollment,
worker certificate rotation under one Mac machine key, Mac display and
video negotiation, launch with the selected MTU, recovery on both Host
platforms and refusal when a different machine appears during sign-in.
The fixture checks which requests reach each endpoint without recording
credentials.
The shared audio test uses the pinned Mac Opus library and sanitizers to
check decoding, loss concealment, queue limits, drift correction and flushes.
The Mac job adds Wacom, cursor, tablet sharing, window and iPad interaction
tests, including shortcut ownership. Socket fixtures use loopback and
injected approval stores. The tests use simulated input and UIKit events.
Each check must pass without retries.

The hosted jobs cache verified source archives, the pinned Rust toolchain and locked Cargo
downloads. Unsigned checks also reuse installed Opus and libsodium
dependencies by exact platform, deployment target, SDK, toolchain, recipe,
manifest and prefix. Packaging-only edits leave the library key unchanged.
Relay Setup checks its own installed libsodium inventory against a key for
its SDK, compiler, target and build recipe. The native clients verify their
source files, fetch locked Cargo inputs and check the installed inventory on a hit.
Policy tests and the application build still run. Only a successful trusted
build saves the libraries. TestFlight and unsigned Vision rehearsals skip the prepared library cache.
No app or transport objects, signing material or Xcode archives are cached.

SDK27 native Mac builds retain the shipping `strip=none` workaround. Set the
Cargo **release profile** override too: target-only Rust flags do not cover host
proc-macro dylibs with an explicit `--target`. Vision counts completed
Metal renders for the toolbar. Only the optional performance log requests
drawable presentation timestamps on the headset. Simulator builds omit that
callback. CMake writes dSYMs outside Xcode's archive folder. Collect them
explicitly and require their UUIDs to match the archived executable before upload.
Each device application must explicitly use `SKIP_INSTALL=NO` and the
`/Applications` install path. A successful Xcode compile/archive command alone
does not prove that its `.xcarchive` contains the app; retain the application
presence and matching-symbol gates for both Vision and iPad.

The Mac artifact is an ad-hoc-signed, self-contained pilot ZIP for inspection,
not a notarized install package. The Vision device artifact contains an unsigned
Release `.xcarchive` with dSYMs. The iPad device build produces its own unsigned
`PlankIPad.xcarchive`, preserving the separate `com.instinctual.plank.ipadpilot`
identity. iPad signing and TestFlight delivery are not configured by this import.
The build receipt lists `artifact_sha256` for the downloadable archive and
`executable_sha256` for the executable it contains. The native client
records `compiled_executable_sha256` before packaging.
On devices it must match the archived executable. The Mac pilot is staged
with an ad-hoc signature and can have a different final hash.

None of these archives is a TestFlight installation. Simulator
compilation does not claim a simulator runtime or headset was exercised.

## Incremental Vision development

For direct headset testing, configure [Vision](../../../apps/apple-client/visionos-native/)
and [Relay Setup](../../../apps/avp-relay/setup/) in separate Xcode build
directories on the paired Mac. Add the following CMake options to both
device configurations.

```sh
-G Xcode -DCMAKE_SYSTEM_NAME=visionOS -DCMAKE_OSX_SYSROOT=xros \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_CONFIGURATION_TYPES=Debug \
  -DPLANK_DEVELOPMENT_PAIR=ON
```

Use the same signing team for both targets. Set `PLANK_VISION_TEAM_ID`
for Vision and `PLANK_DEVELOPMENT_TEAM` for Setup. Use the pinned device
libsodium prefix for `PLANK_RELAY_SODIUM_PREFIX` in Vision and
`PLANK_SODIUM_PREFIX` in Setup. Setup also needs the upstream license at
`share/licenses/libsodium/LICENSE` under that prefix.

**PLANK Vision Dev** and **PLANK AVP Relay Dev** install alongside TestFlight.
Their links use `plank-vision-dev` and `plank-relay-setup-dev`. They share a
development Keychain group for Vision’s public key, one-use drawing requests
and status. Each keeps its private keys in its own group. Updating Vision Dev in place preserves its bookmarks.
The first Relay Dev install has a new identity. On a Linux relay advertising
`drawingAccessVersion=1`, select the same relay to use it with Dev and TestFlight.
Each pair registers a separate drawing key. The original setup app retains
administrative access. No headset reset or Bluetooth bond removal is needed.

Use the pinned device libraries and Rust toolchain from the
[build recipe](../../../apps/apple-client/scripts/apple-native/README.md).
Configure the project from the developer shell so CMake finds the intended
Cargo installation. Xcode then uses that executable and its matching compiler
even when launched from Finder. Keep the local Xcode build directory across
edits. Set the project’s Rust and Cargo home paths to those used for setup.

Choose the physical headset and the **PlankVision** or **PlankAVPRelay**
scheme in Xcode. Run both once, then rebuild just the edited app unless
the shared contract changes. In Vision Dev, use **Settings → Tablet Relay →
Open PLANK AVP Relay** to check the link. Keep development provisioning and device
identifiers outside Git. Use clean checkouts for local inspection archives
and the separate hosted TestFlight builds.

## TestFlight

Upload only with explicit authorization for the named app. Use a manual
dispatch at the exact pushed `main` SHA. Choose the corresponding command
below, or both only when both deliveries were requested. These workflows
build fresh archives and never submit a locally collected archive.

Selecting `testflight=true` always selects the Vision delivery checks in the
native Client workflow. Two jobs run in parallel. One produces the real
headset archive and verifies its executable, bundle version and symbols.
The other runs Vision and shared tests for networking, playback, input,
toolbar behavior, pairing, Pencil and image processing on the Mac SDK.
It compiles the Rust library for the runner to test a real loopback
connection without building a Mac app. Both must pass before signing.
Only the Vision device archive is submitted.

PLANK Vision and PLANK AVP Relay Setup have distinct App Store records and
internal groups. Each publishes independently from `refs/heads/main`, using
the same protected `vision-testflight` environment. Each product binds that
environment directly to its signing job. Both use the same action to verify
and upload the archive. Feature branches build unsigned artifacts.
The signing job verifies the main commit, archive checksum,
bundle identifier, version, build number and internal group before upload.

```bash
git switch main
git pull --ff-only
gh workflow run apple-native.yml --ref main -f source_sha="$(git rev-parse HEAD)" -f testflight=true
gh workflow run avp-relay-setup.yml --ref main -f source_sha="$(git rev-parse HEAD)" -f testflight=true
```

All PLANK apps and installers use [packaging/VERSION](../../../packaging/VERSION).
Change that file once for a new release. The local checks select all
products for a shared version change. GitHub still requires manual dispatch.
Each job checks its app against the shared version before delivery. The
Linux relay builder renders its [Debian changelog](../../../apps/avp-relay/debian/changelog.in)
in the source snapshot and checks the finished package against the same version.

Select the workflow for the app being delivered. Vision uses the workflow
run and attempt for its build number. Setup continues after standalone
build 41. The Setup
workflow tests the native Mac harness and builds a visionOS simulator app and a
device archive with matching dSYMs. The public steps use no distribution
credentials. By default, both uploads are internal-only.
The iPad and Mac pilots produce unsigned test artifacts.

### External headset testers

Apple limits an internal-only archive to internal groups. For an authorized
external test, run the command for each requested app on the exact main revision.

```bash
gh workflow run apple-native.yml --ref main -f source_sha="$(git rev-parse HEAD)" -f testflight=true -f external_eligible=true
gh workflow run avp-relay-setup.yml --ref main -f source_sha="$(git rev-parse HEAD)" -f testflight=true -f external_eligible=true
```

The protected job verifies Apple's build audience and the internal group.
The optional flag only makes the build eligible for external review.
It never assigns an external group or submits a production release.
Both workflows default to internal-only. Each reads its own audience flag.

For the separate [external testing step](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers),
verify the intended group, release version, Apple build number and export
scope in App Store Connect. Supply the feedback address, review contact,
access instructions and testing notes there. Keep personal details and
credentials out of Git. Add the exact build to the requested group and
submit it for TestFlight App Review if required. Check the review state
and external testing state separately before announcing availability.

### Signing settings

Packaging expands the drawing-receipt Keychain group using the registered
application identifier prefix and includes the matching entitlements for export
re-signing; an unsigned build's empty prefix is not a distribution identity.

Environment secrets:

- `PLANK_ASC_KEY_ID`, `PLANK_ASC_ISSUER_ID`, `PLANK_ASC_PRIVATE_KEY`: a team App
  Store Connect API key authorized for this app and cloud distribution signing.

Environment variables:

- `PLANK_APPLE_TEAM_ID`: distribution team.
- `PLANK_VISION_APP_ID`: the App Store Connect numeric app record ID.
- `PLANK_VISION_GROUP_ID`: this app's internal TestFlight group ID.
- `PLANK_AVP_RELAY_APP_ID` and `PLANK_AVP_RELAY_GROUP_ID` identify the Setup app and its internal group.
- `PLANK_AVP_RELAY_EXPORT_POLICY` records the Setup app's confirmed export questionnaire separately.
- `PLANK_VISION_EXPORT_POLICY`: optional, explicitly confirmed compliance policy
  for this app. Leave unset until the account owner confirms its questionnaire.
  The supported `standard-no-france` policy means standard third-party encryption,
  no proprietary cryptography and no France distribution. It applies the confirmed
  `usesNonExemptEncryption=false` result to each exact uploaded build, refuses
  conflicting existing metadata and requires readback before group assignment.
  It does **not** mean the app has no encryption or uses only Apple's OS crypto.
  Reassess and clear this value if encryption or distribution scope changes.

The workflow's bundle ID is `la.instinctual.PLANK.Client.Vision`. The Client
recipe makes bundle/team configuration explicit; it no longer hardcodes a
contributor's team. An app record must be created once on Apple's website before
uploading. Set the environment's deployment branch policy to the single
branch `main`. Do not reuse
Developer ID/notarization credentials: TestFlight is a different distribution
channel. Forks must configure their own team, app identity and environment.

The job waits up to 25 minutes for Apple processing, then checks the configured
**internal** group's build list. For automatic groups it waits for Apple to
assign the build. For manual groups it requests assignment only when the
build is missing. Success requires both the exact
build in that group's list and Apple's `IN_BETA_TESTING` state. The job allows
five minutes for those records to appear after upload. It never submits an App Store release,
creates public testing links or invites arbitrary testers. Add the operator to
that group once in App Store Connect. Internal testers install/update with
TestFlight on their Apple Vision Pro.

An upload is not the same as an installable build. Apple can require export
compliance answers or updated agreements. CI reuses only the explicitly confirmed
policy above; without it, complete the required Apple questionnaire before
assignment. There is no automatic exemption in the app or fork defaults.
A processing timeout is not permission to re-upload the same build. Check
App Store Connect's exact version/build first.
If processing is `VALID` but internal testing says `MISSING_EXPORT_COMPLIANCE`,
complete the questionnaire (or apply the confirmed policy) for that existing
build, confirm group membership and verify `IN_BETA_TESTING`. A failed
workflow at this deliberate check
does not mean signing or uploading failed. Do not rerun compilation for it.
For a genuinely new build attempt, dispatch the complete workflow: a failed-job-
only rerun has a new attempt number but no correspondingly rebuilt device archive.

An export failure categorized `cloud-signing-denied` is a signing-authority
prerequisite, not a compile failure. Confirm the Team API key's access and cloud
distribution authority with the account owner; do not automatically broaden its
permissions, revoke existing keys, or loop through new builds. Team API keys have
account-wide scope. The qualified alternative is administrator-provisioned
distribution signing material, not a Developer ID certificate or a local Mac
build fallback. Raw Apple error text remains private; CI reports fixed diagnostic
categories only.

References: [Apple cloud signing](https://developer.apple.com/videos/play/wwdc2021/10204/),
[creating an app record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/),
[TestFlight distribution](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases).
