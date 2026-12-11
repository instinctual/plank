# Dependency Patch Inventory

PLANK treats dependency patches as versioned source inputs. A candidate build
must not depend on an old builder directory having been modified manually.
For every active patch, bootstrap applies it explicitly and package preflight
independently proves that the prepared source contains it.

SDL and SDL_ttf are retired Client dependencies. The former Wayland
cursor-retirement patch, its bootstrap and SDL-only fixtures are no longer
active inputs. Historical evidence remains in Git; current source and package
gates require no SDL APIs or linkage. See [the removal plan](../plans/client-no-sdl.plan).

## Active product patches

### Desktop Client FFmpeg

The [desktop lock](../../../scripts/build/desktop-ffmpeg.lock) records the
release, archive checksum and matching Rocky Host commit. Update all three
with the Host submodule.

`apps/client/app/deploy/linux/ffmpeg-patches/0001-hevc-enable-hwaccel-for-identity-gbr.patch`
allows FFmpeg's HEVC hardware decoder selection to retain VA-API for PLANK's
identity-matrix GBR/GBR10 streams. It is required for the qualified HEVC Rext
10-bit 4:4:4 Y410/XR30 path.

- `scripts/build/build-client-ffmpeg.sh` checksum-verifies and applies it. A patch
  that is neither applicable nor already applied is fatal.
- The macOS Client bootstrap applies the same identity patch and
  `0002-videotoolbox-require-hevc-hardware.patch`. The second patch requires
  hardware when creating an HEVC decoder. Both bootstrap and
  `scripts/build/build-macos-client.sh` verify its checksum, reverse application
  and the resulting `videotoolbox.c` hash.
- `scripts/build/build-client-package-binaries.sh` checksum-verifies it again and
  proves it reverses cleanly from the prepared FFmpeg source before qmake.
  Both stages reject patch backup (`*.orig`) and reject (`*.rej`) residue.
  Package preflight also compares the complete prepared source against the
  checksum-pinned FFmpeg archive, permits only the patched `hevcdec.c`, and
  verifies the exact expected post-patch hash of that file.

### Native Apple Clients

The [native Apple manifest](../../../apps/apple-client/scripts/apple-native/inputs.json)
pins separate archives and expected patch results. The Mac and iPad pilots use
the identity patch under `apps/apple-client/`. Vision uses the visionOS
VideoToolbox patch. The [recipe](../../../apps/apple-client/scripts/apple-native/build.py)
checks every source file against the archive and expected modifications.

### Host build-deps FFmpeg family

`apps/host/linux/third-party/build-deps/patches/` contains the patches
selected by the retained Host FFmpeg dependency configuration. Its
`APPLY_GIT_PATCH` helper performs a forward check and application, or proves
the exact patch is already present with a reverse check. Any other result is
fatal. `scripts/build/build-host-package-binaries.sh` independently requires this
fail-closed contract before configuring a package build.
`scripts/build/verify-host-dependency-patches.sh` also proves that the generated
dependency worktrees contain exactly the tracked files named by those patches,
with no additional tracked source modifications or patch residue.
The [Rocky recipe](../../../scripts/ci/dependencies/host-ffmpeg.sh) disables
libva and Vulkan. The [Host verifier](../../../scripts/build/verify-host-dependency-patches.sh)
requires both settings, checks that AMF and SVT-AV1 are disabled, and verifies
the FFmpeg CBS patches. Run `python3 tests/packaging/test-host-dependency-patches.py`
to exercise the verifier against valid and modified fixtures.

### Transport

The [transport manifest](../../../protocol/plank-transport/Cargo.toml) selects
the in-tree Quinn protocol and UDP repairs via Cargo path overrides.
`scripts/build/verify-quinn-udp.py` checks the locked UDP package identity and
the Unix receiver source hash. See the [dependency policy](../dependency-maintenance.md#quinn-and-vulkan-exceptions)
before changing either crate.

## Present but inactive for qualified RPM/DEB packages

- The [Vulkan Loader and Headers](../dependency-maintenance.md#quinn-and-vulkan-exceptions)
  have separate qualification. The hosted `dependency-tests` job with scope
  `vulkan` exercises the Loader's allocation failure paths with the test patch
  and a negative control. The [earlier results](../reviews/vulkan-loader-qualification.md)
  apply only to the revision tested there.
- `apps/client/app/deploy/linux/appimage/` contains an AppImage
  libplacebo patch. PLANK does not build or publish AppImages; the Ubuntu DEB
  uses its qualified system libplacebo.

If any currently inactive packaging path becomes supported, move its patches
into the active inventory and add both an application check and an independent
package preflight before shipping it.

## Pinned dependencies without PLANK patches

- Boost 1.92.0 is extracted from its SHA-256-pinned release archive and is not
  patched. Its archive hash and prepared-source version are checked during
  bootstrap and package preflight.
- Rust dependencies resolve from committed lockfiles and the retained Cargo
  cache with `--locked --offline`; there is no post-fetch source mutation.
- Kymux and the Client streaming core are part of the PLANK commit. The
  [external submodules](../../../.gitmodules) include qmdnsengine and the
  Rocky Host's upstream inputs. Verify their exact revisions with
  `bash scripts/maintenance/verify-upstream-pins.sh` in a complete checkout.
- Qt, libplacebo, and the remaining Ubuntu Client development/runtime inputs
  are qualified Ubuntu packages. Their versions and runtime closure are
  package gates; PLANK does not patch their installed files.

The absence of a patch does not permit a manually modified prepared source.
If a dependency needs a product change, add a tracked patch (or a maintained
fork commit), document it here, and add an independent package gate in the
same change.
