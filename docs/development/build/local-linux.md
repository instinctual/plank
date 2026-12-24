# Local Linux builds

Run these commands from the trusted PLANK checkout on the dedicated x86-64
Builder as its ordinary owner. Use the dedicated Mac for
[Apple development builds](local-apple.md) and
[signed Mac installers](local-apple.md#signed-mac-installers).
Keep [TestFlight](apple-native-builds.md#testflight) and public pull requests
on hosted workers. Never run unreviewed pull requests on internal builders.

## Edit and test

```bash
scripts/build/local-linux.sh client dev
scripts/build/local-linux.sh host dev
```

Use just the command for the product you changed. A development build
includes tracked edits. Stage new files first. The builder creates a
temporary commit in its local scratch clone and leaves the authoring branch
and index alone. No push or version change is needed.

The first run builds the product and runs focused tests. Later edits to
existing application source files can reuse the development build tree.
The Client reruns Make and an offscreen startup check. The Host rebuilds
the selected CMake targets. A build script, dependency, project file,
version change or missing success record forces fresh development checks.
This mode never produces an installer.

## Installable builds

Commit the intended changes on a lowercase feature branch, then run the
commands you need. Read the [release runbook](release-build-runbook.md)
before building packages.

```bash
scripts/build/local-linux.sh host candidate
scripts/build/local-linux.sh client candidate
scripts/build/local-linux.sh relay-amd64 candidate
scripts/build/local-linux.sh relay-arm64 candidate
```

For a coordinated release, use the exact clean, pushed main revision and
replace `candidate` with `release`. These commands do not publish,
install on workstations or change the release version. Run timing
qualification without competing builds. A passing package still needs
its applicable hardware tests.

The [package collector](../../../scripts/package/collect-package.py) verifies
each result against its source commit and records hashes under
`artifacts/packages/`. Never overwrite an existing installer with different
bytes or provenance. Give new installers the next shared version.
Use separate development builds for quick changes between candidates.

## Provisioning and isolation

1. Install Git, Python 3.11+, Podman, fuse-overlayfs and rootless user namespace
   support on the Builder. Assign the build user distinct subordinate UID and
   GID ranges. Keep the working account unprivileged. Do not register it as a
   public Actions runner.
2. Set `PLANK_LOCAL_ROOT` in the owner's private
   `~/.config/plank-builder/paths.env` to an empty, dedicated, owner-only
   directory on local XFS, ext4 or Btrfs. Create the empty marker file
   `.plank1-builder` in it. Set `PLANK_BUILD_JOBS` to match capacity.
   A shared filesystem can hold the editable checkout and package catalog.
   Local storage holds the Git mirror, source snapshots, images, compiler
   objects, prepared libraries and scratch files. Never use project storage
   for credentials or private notes.
3. Check the machine clock, then verify `net.core.rmem_max` and
   `net.core.wmem_max` allow the packaged receive and send requests.
   Respect larger ceilings and leave the defaults alone. The loopback
   tests exercise both sockets.
4. Run the command for each product with `prepare` to populate its build
   image, or let the first build do it. The first package or development
   build bootstraps the pinned libraries. No existing VM's build tree is
   required. Inspect `logs/` beneath the local root for each build.

The owner starts a disposable rootless container. The Rocky 9.7 Host uses
GCC Toolset 14 and the pinned CUDA compiler. Ubuntu 26.04 provides Qt and
the isolated test compositor. A private D-Bus daemon and simulated logind
run only inside the Client test container. The two relay targets use
Ubuntu 26.04 amd64 and Debian 13 arm64. The ARM interpreter is registered
inside the builder's rootless user namespace for that build only.
ARM emulation exercises the package and its installation scripts.
Check physical tablet and Bluetooth operation separately on a relay.

Package builds start with clean sources and empty build directories.
Verified dependency receipts use the same versions, patches and toolchain
inputs as hosted CI. Compiler objects can be reused after checking their
inputs. The final link, tests and package verification run on every
candidate and release. One lock serializes a product's builds.
A failed build leaves its per-product log for diagnosis.

## Hosted fallback

Public pull requests continue to run on GitHub-hosted workers. Manual
dispatches remain available for cross-checking the Linux toolchains and
for the focused qualification jobs. Pushes keep privacy and policy checks,
plus the affected Apple products. Ordinary Linux package builds start on
the Builder through the commands above.
