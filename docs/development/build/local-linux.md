# Local Linux builds

Run these commands from the trusted PLANK checkout on the dedicated x86-64
Builder as its ordinary owner. Use the dedicated Mac for
[Apple development builds](local-apple.md) and
[signed Mac installers](local-apple.md#signed-mac-installers).
Review external PRs on GitHub first. If requested, test outside code on
isolated GitHub-hosted workers. Keep [TestFlight](apple-native-builds.md#testflight)
behind its protected manual workflow.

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

## Local checks on request

Use a clean commit for comparisons. Choose `plan` to see the affected products
or `changed` to check them. The [local check modes](release-build-runbook.md#local-checks)
include an explicit `full` run. The only automatic local hooks are the opt-in
commit privacy checks. This setup installs no timers or background services.

```bash
python3 scripts/build/local-checks.py plan
python3 scripts/build/local-checks.py changed
python3 scripts/build/local-checks.py policy --base REVISION
python3 scripts/build/local-checks.py full
```

For a single extended suite, run
`bash scripts/build/local/extra-linux.sh clipboard`, `transport` or `vulkan`.
The suites use disposable rootless containers and the prepared desktop images.
The transport suite has its own compiler and download caches. For a single
full package check in scratch space, use `scripts/build/local-linux.sh client verify`
or substitute another Linux product. Only the normal candidate and release
commands collect installers in the distribution catalog.

Run the [dependency monitor](../dependency-maintenance.md) separately, only
when requested. No GitHub job starts when an edit is committed or pushed.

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

For a testing-only Ubuntu DEB use `scripts/build/local-linux.sh client candidate --quick`
on a committed feature branch. It runs the real binary and package checks,
package upgrades, the Wacom sanitizer, and offscreen and Wayland launcher
checks. The longer session, scaling and instrumented component suites still
run for ordinary candidates, verification and releases. The quick DEB has
the normal Client identity and can replace the installed Client.

Both modes put the DEB in
`artifacts/packages/candidates/<version>-<branch>/linux/`.
In that version's `manifest.json`, each installer has its own
`validation.level` of `quick` or `full`. The quick DEB also has a
`QUICK-CANDIDATE.txt` receipt next to it. Keep it for testing only.
To run full checks on the same source without replacing the DEB, use
`scripts/build/local-linux.sh client verify` on that commit.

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

Use [manual dispatch](github-builds.md) for an explicit comparison or a
reviewed external change. Pushes and PRs do not trigger builds.
