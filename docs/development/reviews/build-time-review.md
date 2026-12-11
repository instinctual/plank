# PLANK build time review

Reviewed [main at c8aaceef2](https://github.com/instinctual/plank/commit/c8aaceef2cdbf92279b9b4660e5d3db97c84a60c)
on December 11, 2026. The biggest opportunity is to avoid starting unrelated
jobs. For a required Ubuntu build, the most repeatable delay is a service
timeout during runner setup.

## What a small change cost

[The 1.7.0 change](https://github.com/instinctual/plank/commit/925a514b6)
edited the shared version and handoff. All four products consume the version.
These are [GitHub job and step durations](https://github.com/instinctual/plank/actions/runs/48864382467).
Jobs overlap. Bootstrap excludes cache restore and system package installation.

| Product | Job | Bootstrap | Build, tests and any packaging |
| --- | ---: | ---: | ---: |
| [Rocky Host](https://github.com/instinctual/plank/actions/runs/48864382467/job/150263838403) | 7m 38s | 8s | 4m 46s |
| [Ubuntu Client](https://github.com/instinctual/plank/actions/runs/48864382467/job/150263838350) | 17m 59s | 1s | 14m 46s |
| [macOS Host](https://github.com/instinctual/plank/actions/runs/48864382467/job/150263838391) | 10m 53s | 1s | 10m 10s |
| [macOS Client](https://github.com/instinctual/plank/actions/runs/48864382467/job/150263838442) | 9m | 3s | 7m 46s |

The Ubuntu job restored Rust, Cargo downloads, FFmpeg and compiler outputs.
Of cacheable compilations, 67% hit overall and 100% hit for Rust. The
macOS jobs were unsigned. Signing and notarization contributed zero time.

On a [later push](https://github.com/instinctual/plank/actions/runs/48868480209)
the Mac Client started 10m 20s after the workflow was created and ran for
11m 15s. Report time to start separately from the job duration. The former
includes prerequisite jobs and runner scheduling. A [clean Rocky build](https://github.com/instinctual/plank/actions/runs/48868476980)
at that same revision took 11m 45s against 7m 18s with partial cache reuse.

## Changes to prioritize

1. **Keep coverage when pushes overlap.** The [desktop workflow](../../../.github/workflows/build.yml)
   cancels an older run for the same ref and product. A [four-product run](https://github.com/instinctual/plank/actions/runs/48880480512)
   was canceled when the [next push](https://github.com/instinctual/plank/actions/runs/48881219478)
   needed only policy checks. Each push compares just its own changes.
   Give independent products separate cancellation groups, or include all
   changes since the last successful build of each product. Keep manual
   qualification independent. Also use `git diff --no-renames` for path
   selection. Moving the embedded changelog to `docs/` in a temporary
   repository selected zero Clients because Git returned only the destination.

2. **Select fewer jobs.** Three Dependabot pushes for [#46](https://github.com/instinctual/plank/pull/46)
   consumed 127m 02s of combined desktop runner time. The corresponding PR
   runs selected zero desktop products. Combined job time counts work on
   parallel runners. The last push took 25m 14s on the clock.

   | Revision | Desktop job time on push | Selection on PR |
   | --- | ---: | --- |
   | `ce9124a0a` | [41m 43s](https://github.com/instinctual/plank/actions/runs/48823534397) | [None](https://github.com/instinctual/plank/actions/runs/48823549130) |
   | `7d0a4a023` | [43m 15s](https://github.com/instinctual/plank/actions/runs/48839723089) | [None](https://github.com/instinctual/plank/actions/runs/48839729620) |
   | `0eeefcc47` | [42m 04s](https://github.com/instinctual/plank/actions/runs/48848520133) | [None](https://github.com/instinctual/plank/actions/runs/48848534827) |

   The selector defaults to all products for a new branch or an unavailable
   previous revision. The logs report the selection but omit the reason.
   Log the reason and run the product matrix once on the PR for bot updates.
   Keep the privacy checks. For new feature branches, compare against a
   verified merge base when possible. Keep full coverage when history is
   unavailable.

   The [selector](../../../scripts/ci/affected-products.py) selects all four
   for each of these single-file changes. Narrow the mapping and test mixed
   changes, moves and deletions. Keep all four builds for shared protocol,
   version and unknown inputs.

   | Input | Consumers |
   | --- | --- |
   | `packaging/client/config/plank-client.conf` | Both desktop Clients |
   | `packaging/common/linux/10-plank-receive-buffer.conf` | Both Linux products |
   | `scripts/ci/test-qt-session.sh` | Ubuntu Client |
   | `scripts/build/build-macos-host.sh` | Mac Host |

3. **Remove the Ubuntu setup stall.** Four successful Ubuntu jobs recorded
   90 seconds between processing the `dbus-broker` package trigger and the
   service failure. The [1.6.16](https://github.com/instinctual/plank/actions/runs/48861005542/job/150251878287)
   and [1.7.0](https://github.com/instinctual/plank/actions/runs/48864382467/job/150263838350)
   jobs both show it. Test an isolated package provisioning step on disposable
   runners. Verify the private D-Bus, GNOME, PipeWire and launcher tests still
   run. Keep end-user package behavior unchanged.

4. **Protect reusable dependencies.** GitHub reported 49 entries occupying
   9.93 GiB with a configured 10 GB limit. Eight Ubuntu and seven Rocky
   compiler snapshots accounted for 6.68 GiB. Each successful eligible job
   uses a new archive key. Keep a small rolling set per active toolchain,
   preserving a known-good restore before dropping older entries. Measure
   actual misses before increasing storage. [GitHub cache eviction](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching#usage-limits-and-eviction-policy)

   The [FFmpeg cache keys](../../../scripts/ci/cache-dependencies.py) include
   the Mac-only VideoToolbox patch on Ubuntu and a Vulkan test patch on Rocky.
   Use explicit inputs per recipe, retaining all active patches, toolchain
   identities, required source pins and receipt checks. Exercise both a cache
   hit after an unrelated edit and a miss after a real dependency change.
   The [Rocky](../../../scripts/ci/host-object-cache.py) and
   [Ubuntu](../../../scripts/ci/compiler-cache.py) compiler keys both include
   a run ID and attempt. Restores can use a prior snapshot via the prefix.
   Reusing one immutable key forever would prevent later saves.

5. **Separate fast feedback from qualification.** The Ubuntu Qt session suite
   took 3m 20s across five invocations on the version change. Keep distinct
   display scales, compositor and sanitizer coverage. Run the normal Wacom
   fixture once per job instead of repeating it in the package builder, while
   preserving standalone checks. For the Mac Host, the
   [sequential display tests](../../../scripts/test/build-macos-preview.sh)
   exercise real timeouts. Investigate overlapping isolated fixtures while
   preserving all deadlines. The [five native Apple jobs](https://github.com/instinctual/plank/actions/runs/48881219407)
   spent 4m 22s to 7m 52s each on dependencies and policy tests. Their caches
   hold downloads and toolchains. Measure compilation separately before
   considering reuse by SDK, target and exact library inputs.

   The [unsigned Mac Client](https://github.com/instinctual/plank/actions/runs/48861005542/job/150251878244)
   and [signed Mac Client](https://github.com/instinctual/plank/actions/runs/48861045825/job/150251969639)
   both compiled the same 1.6.16 revision. The signed job reruns compilation
   and tests with a clean checkout. Measure a compiler cache for unsigned
   jobs first. Keep signing isolated from untrusted outputs.

## Configuration and dependency checks

- The [desktop FFmpeg lock](../../../scripts/build/desktop-ffmpeg.lock)
  and Rocky submodule agree on 9.0.3. The [native Apple recipe](../../../apps/apple-client/scripts/apple-native/inputs.json)
  pins 9.0.1 separately and verifies its own patches. Evaluate that recipe
  independently when updating the desktop lock. The two [open dependency
  decisions](../dependency-maintenance.md#integrated-source-origins) cover
  the Rocky FFmpeg submodule and NVIDIA headers.
- The three shipped desktop INI templates agree on port 28989 and default to
  metrics disabled. When enabled, the default metrics port matches the
  [local Telegraf example](../../../packaging/metrics/inputs.plank.conf).
  Keep the [Tangent driver](../../../packaging/README.md#tangent-element-panels)
  outside automatic kernel dependency resolution.
- The [dispatch helper](../../../scripts/ci/dispatch.sh) rejects
  `product=all` with `signed=true`. The workflow UI exposes both controls.
  Under the current job conditions this combination selects Linux builds
  and skips both Mac jobs. Validate the combination in the policy job too.
- The [shared internal TestFlight action](../../../.github/actions/apple-internal-testflight/action.yml)
  still uses download v8.0.0 and upload v7.0.1. The workflow files updated by
  [#46](https://github.com/instinctual/plank/pull/46) use v8.0.2 and v7.0.2.
  Include composite actions in the next pin alignment and test their exact
  references. Keep TestFlight delivery restricted to the approved main ref.

## Validation for the next change

Compare the same source with and without caches. Record selected jobs,
queue time, package setup, restore keys, compiler statistics and test time.
Check a single toolbar edit, a Host-only change, a documentation follow-up
while builds run, a Dependabot PR and a shared version bump. A successful
workflow should cover every affected product. Keep clean linking, full
package tests, protected signing and installed hardware qualification.

For immediate iteration, the [existing dispatch helper](../../../scripts/ci/dispatch.sh)
offers `client-ui-preview` for the toolbar and `linux-native10-tests` for capture
fixtures. Both require a pushed revision. Check that revision's running jobs
before requesting an additional package.
