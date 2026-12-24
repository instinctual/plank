# Dependency maintenance

Dependabot proposes updates; it does not qualify or merge them. Keep automatic
merging disabled. The packaged release's exact gitlinks and lockfiles remain
the source of truth, not a dependency repository's newest branch tip.

## Repository coverage

| PLANK manifest | Proposals against `main` |
| --- | --- |
| GitHub workflows | Grouped Actions updates |
| Root `.gitmodules` | GoogleTest, LizardByte common, Simple-Web-Server, FFmpeg, NV codec headers and paired Vulkan Headers/Loader |
| PLANK transport and Kymux Cargo manifests | Rust dependencies, with the repaired Quinn pair qualified separately |

### Integrated source origins

| Maintained location | Public source at import |
| --- | --- |
| `apps/host/linux` | [Linux Host eb051fb](https://github.com/instinctual/plank-host-linux/commit/eb051fbb1231f4149d55f4d2d338e7ebd005f50d) |
| `apps/client` | [Desktop Client a839353](https://github.com/instinctual/plank-client/commit/a8393533089b295f222997637cd5d5cd06642eda) |
| `third_party/kyber-kymux` in PLANK | [Kymux e4542d4](https://github.com/instinctual/plank-kymux/commit/e4542d4f0eef0f11fa98da9efccffff85514da91) |
| `third-party/build-deps` in the Linux Host | [Build recipes 45a2606](https://github.com/instinctual/plank-build-deps/commit/45a2606cb2b03f6e5a93dfbc9cd018d2a305d795) |
| `third-party/libvirtualhid` in the Linux Host | [Linux backend and fixtures b793fa2](https://github.com/instinctual/plank-libvirtualhid/commit/b793fa2f5369218c43e09c58d5b96a0cc638bf05) |
| `streaming-core` in the Client | [Client common-C c7d1b83](https://github.com/instinctual/plank-common-c/commit/c7d1b83143be1511735526ae8ce75a6d5c25f63c) |
| `protocol/plank-transport/include/plank.h` and `plank_protocol_constants.h` in PLANK | [Host header baseline 209604a](https://github.com/instinctual/plank-common-c/commit/209604aa2406592fe97523b580261277b43d90d6) and the Client revision above |

The product import preserves 4,218 Host and 5,183 Client commits under their current
paths. Use `git log -- apps/host/linux/src` or `git log -- apps/client/app`.
Path prefixes change commit IDs. The original public repositories retain the exact IDs,
release pins, authors, and licenses. The imported histories omit four historical demo
key bodies and use public examples in older documentation. Two historical messages
spell out the final component of software versions. At the source tips, only the
Host Docker guide’s home-directory example differed before integrating build metadata.

Desktop product features, tests and dependencies belong in `instinctual/plank`.
The native Apple clients build the transport, Kymux and the AVP drawing
protocol from the same PLANK revision. Their [manifest](../../apps/apple-client/scripts/apple-native/inputs.json)
pins Opus and the platform targets. They decode video with VideoToolbox.
The [native build workflow](build/apple-native-builds.md) covers those inputs.
Original release and contributor commits remain available in the archived Client repo.
[Mac release installers](build/local-apple.md#signed-mac-installers) use the
pushed `main` commit on the dedicated Mac. TestFlight stays on hosted `main`.
Three imported commit messages use public examples in place of deployment details.
The linked original commits identify the source even where those message edits
or Linux-only history filtering produced different Git hashes.

To trace a file before its move, start at the import merge’s second parent and
use the file’s original path. For example, the parent repository carries
Kymux router history in `git log bee9c7b5^2 -- kyproto/src/router.rs`. The
corresponding import merges are `2d9b9e8c` for Host build recipes, `421829b0`
for Linux virtual input, and `5d1f4a49` for the desktop streaming core.
Keep the [Rocky FFmpeg update](https://github.com/instinctual/plank/pull/44#issuecomment-7635771861)
with the next coordinated desktop release. Updating the Host submodule alone
breaks the release lock shared with both Qt Clients. The
[NVIDIA headers update](https://github.com/instinctual/plank/pull/45#issuecomment-7635774181)
requires a qualified driver at version 610 or newer and a matching Host API target.

Version checks run weekly on Monday, with at most three open version PRs per
update entry. Vulkan Headers and Loader are grouped for coordinated review.
GitHub Actions updates are grouped; retain full commit-SHA pins. Other runtime
updates remain individual proposals. Security updates have GitHub's separate
limits and are not delayed until the weekly version check.
Routine version updates skip `kywasmtime`, which KyProto uses only on
WebAssembly targets. PLANK's native targets use Tokio timers. GoogleTest
remains eligible for upgrades. Compare upstream tags when reviewing its gitlink.

The root default branch owns the external source revisions, dependency policy,
and qualification workflows. A fresh fork builds from the recorded revisions.
Public PR workers have read-only source access and receive no signing or
deployment credentials.

## Inputs Dependabot does not update

Review this inventory weekly and before a release, including upstream security
advisories. Versions below describe the setup baseline, not a promise that they
are latest. Change the owning source and all corresponding checks/cache inputs
together; do not treat this table as another build manifest.

| Input / baseline | Owning source and required related checks |
| --- | --- |
| Rust and Cargo | [`rust-toolchain.toml`](../../rust-toolchain.toml) selects the exact release for desktop and native builds. [`rust.sh`](../../scripts/ci/dependencies/rust.sh) pins rustup and checks both tool revisions against the release manifest. |
| Qt 6.10.2; aqtinstall 3.3.0 | `scripts/ci/bootstrap.sh`, `scripts/ci/install-linux-deps.sh`, Mac Client builder and dependency-cache scripts; Ubuntu's Qt is distribution-provided |
| Boost 1.92.0 | `scripts/ci/dependencies/boost.sh` URL/checksum, Host `cmake/dependencies/Boost_Sunshine.cmake`, PAM/input qualification CMake, Host package preflight and cache paths |
| Desktop FFmpeg release | [`desktop-ffmpeg.lock`](../../scripts/build/desktop-ffmpeg.lock) holds the version, upstream archive SHA-256 and Rocky gitlink in that order. Both desktop Clients, packaging and their caches read the lock. Update it with the Rocky gitlink. `apps/client/app/deploy/linux/ffmpeg-patches/`, package preflight and cache verification; mandatory identity patches must apply or be proven applied |
| Mac Client OpenSSL 3.5.9, Opus 1.6.1 | URLs and SHA256 values in `scripts/build/bootstrap-macos-client-deps.sh`; Ubuntu uses its qualified distribution packages |
| Native Apple and AVP Relay libsodium | Change only [libsodium.json](../../apps/avp-relay/shared/archives/libsodium.json) after verifying the upstream release and SHA-256. Run the native Apple, Relay Setup and Linux relay workflows. The Debian build verifies the staged archive offline. |
| AVP Relay Realtek firmware | Compare the four [firmware hashes](../../apps/avp-relay/packaging/ble/firmware/manifest.json) with linux-firmware and check its WHENCE aliases before testing Wi-Fi and Bluetooth on hardware. |
| Host libva 2.24.1 and CMake-fetched dependencies | Build-deps `package-lock.cmake`; Host dependency CMake files and package lock; inspect fetched tags/URLs/checksums, including test-only inputs |
| Qualified OS, compiler, CUDA and Apple SDK | `.github/workflows/build.yml`, `scripts/ci/install-linux-deps.sh`, bootstrap and runbooks; do not silently change the platform support contract |
| OS libraries and build tools | Distribution installs in `scripts/ci/install-linux-deps.sh` and macOS workflow setup; keep package inventories from builds, and verify runtime dependency closure |
| Downloaded CI utilities (including Gitleaks) | URLs/checksums and package installs embedded in `.github/workflows/`; Actions monitoring updates `uses:` references, not arbitrary commands inside `run:` blocks |
| Vendored libraries/headers | Host NvFBC headers and other non-submodule sources; review upstream security/source changes manually |

### Quinn and Vulkan exceptions

Quinn/Quinn-proto automatic PRs are intentionally excluded from the transport and
Kymux manifest directories, including automatic security fixes. Security alerts remain
enabled; these dependencies require manual advisory triage and repairs.
Production and probes share the repaired
`third_party/quinn-proto-0.11.19` source via Cargo patches. Review upstream
security advisories manually, including RustSec reports, and upgrade the fork,
callers, both lockfiles and documented repairs together. Never remove that path
override merely to make a bot PR compile. The vendored crate's own Cargo.lock
is not the production dependency lockfile.

When updating Quinn, check that its Rustls adapter passes the QUIC packet
space to `read_hs_in_space`. The vendored 0.11.19 adapter still calls
`read_hs`. Exercise the handshake and incompatible-peer tests on Linux and
macOS when adopting the replacement. [Rustls QUIC API change](https://github.com/rustls/rustls/releases/tag/v/0.23.47)

The transport also uses a verified `quinn-udp 0.5.16` backport for source
address initialization on Unix. Evaluate a compatible upstream release against
the UDP tests on Linux and macOS and the 150 Mbps loss matrices before retiring
it. [Backport provenance](../../third_party/quinn-udp-0.5.16/PLANK-PATCH.md)

The pinned Vulkan Loader/Headers pair is 1.4.370 (Loader `6e44707543b06978419e7e702f32aed9f6928b0f`).
The allocation-failure fix is now upstream. Require unmodified pinned production
sources, retain the 24-case fault-injection test patch and reproduce its negative
control before accepting this upgrade. The old
[qualification record](reviews/vulkan-loader-qualification.md) records results
for 1.4.362; do not treat them as acceptance of the new pair.
The operator's current NVIDIA
baseline is 595.104.02; historical qualification records retain their actual
tested driver. CUDA 13.2 Update 2 (NVCC 13.2.86) is the separate Host toolchain
candidate. The current NVENC headers remain SDK 13.0.19: the proposed 13.1
headers still require driver 610 or newer and remain on hold. See the
[CUDA compatibility table](https://docs.nvidia.com/cuda/archive/13.2.2/cuda-toolkit-release-notes/index.html)
and [SDK 13.1 requirements](https://docs.nvidia.com/video-technologies/video-codec-sdk/13.1/read-me/index.html).

## Upgrade sequence and acceptance

RaptorQ upgrades require a coordinated Host/Client wire qualification, not just
a passing Cargo build. The 1.x-to-2.x transition changes repair-symbol IDs;
mixed versions can reconstruct incorrect bytes. Native generation
`plank-native/2` rejects the old `kymux` ALPN during TLS, with no compatibility
fallback. Keep the exact KyProto dependency pin, the shared transport lockfile,
FEC validator and byte-level vectors synchronized. See the
[native transport contract](../../protocol/plank-transport/README.md#native-wire-generation-and-raptorq)
and [RaptorQ qualification record](reviews/raptorq-2-qualification.md).

1. Triage security advisories first. Determine whether the affected version and
   feature are actually shipped; absence of a GitHub alert is not proof of safety.
2. Update build-only tools/Actions separately from runtime dependencies. Keep
   version and source hashes reproducible; no floating dependency downloads.
3. Update runtime dependencies in small batches. Preserve required patches,
   codec precision, RGB identity, ABI and supported OS contracts.
4. Commit upstream pin changes together with the affected integration tests.
   Update `protocol/plank-transport/Cargo.lock` for changes shared by products
   and native probes. Verify `cargo ... --locked` with the qualified compiler.
5. Follow the release runbook for clean bootstrap builds of affected products,
   cache invalidation/verification, package dependency closure and patch gates.
   Media/input/network changes also require the matching hardware, color,
   audio/video sync, Wacom and intentional-loss acceptance tests.
6. Manually merge only after those checks, then rebuild from main. Do not relabel
   candidate packages. Record the exact release commits and remaining gates in
   HANDOFF. Never turn on auto-merge as a substitute for these gates.

At setup time no production gitlink, Cargo lockfile, library version or package
was changed. The next work is advisory triage and focused upgrade proposals,
not an unqualified all-dependencies update.

References: [Dependabot configuration](https://docs.github.com/en/code-security/concepts/supply-chain-security/about-the-dependabot-yml-file),
[configuration options](https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-options-reference),
[supported ecosystems](https://docs.github.com/en/code-security/reference/supply-chain-security/supported-ecosystems-and-repositories),
[Dependabot runners](https://docs.github.com/en/code-security/concepts/supply-chain-security/dependabot-on-actions).
