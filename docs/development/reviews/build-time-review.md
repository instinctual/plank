# PLANK build time review

The December 11, 2026 review used
[main at c8aaceef2](https://github.com/instinctual/plank/commit/c8aaceef2cdbf92279b9b4660e5d3db97c84a60c)
as its baseline. The findings below describe that revision. See the
[build guide](../build/github-builds.md) for today's selection rules, cache
boundaries, test coverage and manual build options.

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

## Findings on the baseline

1. **Keep coverage when pushes overlap.** The [desktop workflow](../../../.github/workflows/build.yml)
   canceled an older run for the same ref and requested product. A [four-product run](https://github.com/instinctual/plank/actions/runs/48880480512)
   was canceled when the [next push](https://github.com/instinctual/plank/actions/runs/48881219478)
   needed only policy checks. Each push compared just its own changes.
   Moving the embedded changelog to `docs/` in a temporary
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

   The old selector defaulted to all products for a new branch or an unavailable
   previous revision. It also selected all four for each of these changes.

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
   jobs both show it. The delay occurred during runner setup before any
   application compilation or testing.

4. **Protect reusable dependencies.** GitHub reported 49 entries occupying
   9.93 GiB with a configured 10 GB limit. Eight Ubuntu and seven Rocky
   compiler snapshots accounted for 6.68 GiB. Each successful eligible job
   used a new archive key. [GitHub cache eviction](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching#usage-limits-and-eviction-policy)

   The [FFmpeg cache keys](../../../scripts/ci/cache-dependencies.py) included
   the Mac-only VideoToolbox patch on Ubuntu and a Vulkan test patch on Rocky.
   The [Rocky](../../../scripts/ci/host-object-cache.py) and
   [Ubuntu](../../../scripts/ci/compiler-cache.py) compiler keys both include
   a run ID and attempt. Restores can use a prior snapshot via the prefix.
   Reusing one immutable key forever would prevent later saves.

5. **Separate fast feedback from qualification.** The Ubuntu Qt session suite
   took 3m 20s across five invocations on the version change. Several tests
   ran again in the package builder. For the Mac Host, the two independent
   [display tests](../../../scripts/test/build-macos-preview.sh) waited for real
   timeouts in sequence. The [five native Apple jobs](https://github.com/instinctual/plank/actions/runs/48881219407)
   spent 4m 22s to 7m 52s each on dependencies and policy tests. Their caches
   held downloads and toolchains.

   The [unsigned Mac Client](https://github.com/instinctual/plank/actions/runs/48861005542/job/150251878244)
   and [signed Mac Client](https://github.com/instinctual/plank/actions/runs/48861045825/job/150251969639)
   both compiled the same 1.6.16 revision. The signed job reruns compilation
   and tests with a clean checkout.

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
- The [dispatch helper](../../../scripts/ci/dispatch.sh) and workflow policy
  now both reject `product=all` with `signed=true`. Previously this combination
  selected Linux builds and skipped both Mac jobs in the workflow UI.
- The [shared internal TestFlight action](../../../.github/actions/apple-internal-testflight/action.yml)
  now uses the same download v8.0.2 and upload v7.0.2 pins as
  [#46](https://github.com/instinctual/plank/pull/46). Policy tests check
  the exact revisions. TestFlight delivery remains restricted to main.

## Validation on build-efficiency

The [first push](https://github.com/instinctual/plank/actions/runs/48887096430)
used the merge base with main and selected no desktop builds. The dedicated
native workflow ran all five targets. A [policy change](https://github.com/instinctual/plank/actions/runs/48888382834)
left all four active desktop jobs running. Local Git fixtures also cover
renaming an embedded file into documentation and missing comparison history.
Dependabot product builds now run on the PR, with push privacy checks retained.
Confirm this on the next new Dependabot update.

Removing 11 superseded compiler snapshots freed 4.87 GiB. The current
Linux compiler snapshots remained available. Future maintenance runs only
on the upstream default branch. It has no access to signing credentials.

### Desktop build checks

The [first desktop run](https://github.com/instinctual/plank/actions/runs/48887775094)
populated the Linux FFmpeg keys and both unsigned Mac compiler stores. It
already had access to the previous Linux compiler outputs. The same product
code was used throughout, with changes to test and build scripts.

All four products passed the [final repeat](https://github.com/instinctual/plank/actions/runs/48892331642)
at `6dea00b5b`. Times cover complete jobs and exclude the wait for a runner.
The last column shows the share of cacheable compiler requests served from
the cache on the repeat.

| Product | 1.7.0 baseline | First on branch | Repeat | Compiler hits |
| --- | ---: | ---: | ---: | ---: |
| [Rocky Host](https://github.com/instinctual/plank/actions/runs/48892331642/job/150362106405) | 7m 38s | 8m 16s | 6m 11s | 90.08% |
| [Ubuntu Client](https://github.com/instinctual/plank/actions/runs/48892331642/job/150362106543) | 17m 59s | 18m 24s | 13m 48s | 81.21% |
| [macOS Host](https://github.com/instinctual/plank/actions/runs/48892331642/job/150362106646) | 10m 53s | 10m 57s | 9m 45s | 100% |
| [macOS Client](https://github.com/instinctual/plank/actions/runs/48892331642/job/150362106693) | 9m | 10m 14s | 6m 12s | 95.79% |

Combined desktop job time fell from 45m 30s on the baseline to 35m 56s.
The final workflow took 14m 23s from creation to the last job finishing.
All products started within 36 seconds, compared with up to 7m 59s on
the first branch run. Runner availability and speed vary.

Ubuntu compositor package setup took 25s compared with 115s on the baseline.
Ubuntu bootstrap took 1s after the initial 293s to populate FFmpeg. The
GNOME tests passed at 100% and 125%. All five offscreen launcher layouts,
the Wayland launcher, ordinary and instrumented Wacom tests passed.
Rocky sccache still counted four C/C++ cache errors, as on the earlier main
build. It reported zero read errors, write errors or timeouts. The cause of
the four entries remains unconfirmed.

The package manifests and SHA-256 values matched their respective builds.
Comparing the first and final Linux payloads showed identical executable
code. Rocky differed in the embedded commit and build ID. Ubuntu differed
in build metadata, the build ID and 152 resource timestamps in read-only
data. The complete RPM and DEB files have distinct checksums.

Two failures during the comparison prompted fixes.

- On the [125% Wayland test](https://github.com/instinctual/plank/actions/runs/48890790194/job/150356857693),
  the window had returned to its normal size before the restored fullscreen
  glyph was visible. The test now waits for rendered pixels in both directions.
  The same contrast and pixel count are required.
- On [the next Ubuntu run](https://github.com/instinctual/plank/actions/runs/48891714149/job/150359948133),
  an unrelated vendor feed returned HTTP 403. The hosted APT commands now
  use the image's Ubuntu indexes only, with signature verification intact.

### Native Apple clients

These are the dependency preparation and policy test steps for the same
source (`04d019d8a`) on [the first run](https://github.com/instinctual/plank/actions/runs/48887096454/attempts/1)
and [the repeat](https://github.com/instinctual/plank/actions/runs/48887096454/attempts/2).
The first run compiled the libraries. The repeat verified cached inventories
and ran the same policy tests. Separate cache restore steps took 1–3 seconds.

| Native target | First | Repeat |
| --- | ---: | ---: |
| macOS | 8m 28s | 3m 29s |
| Vision device | 5m 09s | 33s |
| Vision simulator | 4m 37s | 46s |
| iPad device | 4m 57s | 30s |
| iPad simulator | 4m 22s | 46s |

The five steps saved 21m 29s of combined runner time. They run concurrently.
Each application still compiles and runs its verification steps. No signing
or TestFlight delivery was requested.

## Follow-up on the consolidated build

The [main Rocky job](https://github.com/instinctual/plank/actions/runs/48896323275/job/150376035051)
checked out 12 external repositories. The RPM and its tests use five.
Two Vulkan repositories belong to the loader qualification job. The other
five provide documentation tools and a second GoogleTest checkout.
The [README-only push](https://github.com/instinctual/plank/actions/runs/48900922339)
also provisioned a separate Rocky clipboard test runner.

The warm run above spent 11 to 15 seconds per desktop product fetching
the parent repository. Even with all 92 cacheable requests served from
the cache, the [Mac Host](https://github.com/instinctual/plank/actions/runs/48892331642/job/150362106646)
spent nine minutes building and testing. The logs show time spent testing
recovery, cancellation and sign-in. Preserve those checks when comparing
changes. The [Ubuntu Client](https://github.com/instinctual/plank/actions/runs/48892331642/job/150362106543)
also needs separate ordinary, instrumented and Wayland runs. Its former
frontend identity variants used a compiler definition with no consumers.

The [first run on main](https://github.com/instinctual/plank/actions/runs/48904529295)
spent 81 seconds bootstrapping the Rocky dependencies, including the new
FFmpeg build. The subsequent jobs below restored that FFmpeg tree and
verified its patches.

## Desktop development checks

These timings cover checkout through job completion, excluding queue waits.
They include different runner speeds and cache hit rates. Each link points
to the individual successful job. The initial combined runs also contained
Mac failures, corrected and retested separately.

| Product | Development | Full | Development time saved |
| --- | ---: | ---: | ---: |
| Ubuntu Client | [3m 25s](https://github.com/instinctual/plank/actions/runs/48907832478/job/150415456385) | [11m 28s](https://github.com/instinctual/plank/actions/runs/48907884787/job/150415638314) | 8m 03s |
| Rocky Host | [3m 42s](https://github.com/instinctual/plank/actions/runs/48907832478/job/150415456389) | [7m 12s](https://github.com/instinctual/plank/actions/runs/48907884787/job/150415638145) | 3m 30s |
| Mac Client | [5m 42s](https://github.com/instinctual/plank/actions/runs/48908228393/job/150416828789) | [6m 37s](https://github.com/instinctual/plank/actions/runs/48908241155/job/150416849121) | 55s |
| Mac Host | [4m 35s](https://github.com/instinctual/plank/actions/runs/48908082372/job/150416299017) | [6m 03s](https://github.com/instinctual/plank/actions/runs/48908237599/job/150416810762) | 1m 28s |

The full Linux jobs produced the RPM and DEB. Mac jobs ran unsigned. The
[development option](../build/github-builds.md#fast-development-builds)
kept the existing caches read-only and skipped installer uploads.

In full validation, both Ubuntu launcher groups completed in 31 seconds
with the Wayland job taking 16 of those seconds. The Mac Client's 29-second
connectivity suite overlapped its 31-second controls group. Mac Host
registry and display checks took 35 and 51 seconds concurrently. The
three isolated preview groups took 63, 82 and 36 seconds concurrently.
The two cross-user handoff tests then ran in sequence and the negative
control detected the expected port conflict.

The [Mac Host development repeat](https://github.com/instinctual/plank/actions/runs/48909025408/job/150419486282)
ran on another worker after the full build saved its compiler snapshot.
It took 3m 36s, with 138 hits and zero misses among cacheable requests.
The initial development run had 92 hits and 46 misses. Both runs verified
that changing an Objective-C header produced a different object. These
numbers exclude non-cacheable commands such as linking. Runner speed also
varies, so the timing difference cannot be attributed to the cache alone.

## Shorter checks during development

For immediate iteration, the [existing dispatch helper](../../../scripts/ci/dispatch.sh)
offers `client-ui-preview` for the toolbar and `linux-native10-tests` for capture
fixtures. Both require a pushed revision. Check that revision's running jobs
before requesting an additional package.
