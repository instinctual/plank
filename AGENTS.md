# PLANK repository guidelines

Start with [HANDOFF.md](HANDOFF.md) for current work, verified builds and
open checks. Read the sections relevant to the task. Keep durable rules
here, procedures in the [guides](docs/README.md) and installation help in
README. See [CONTRIBUTING.md](CONTRIBUTING.md) for the source map and PR
conventions and [platforms](docs/development/platforms.md) for supported targets.

## Safety and authorization

- Treat Git history, commit messages and CI output as public. Follow the
  [privacy policy](docs/security/private-information.md). Never print secret
  matches. Use a password manager or OS Keychain for credentials and reserved
  examples in public material. Keep private infrastructure out of build inputs.
- Before machine work read `~/.local/share/plank/private-notes/README.md` for
  targets and session constraints. Keep operational notes there and audits in
  the sibling `private-audit/` outside Git. Use `0700` directories and `0600` files.
- Never install products on builders or build packages on test machines.
  Use approved test hardware. Reference Macs stay read-only unless
  the operator reassigns them. Remote installs on end-user NUCs need explicit
  authorization. Exclude [Gen11 NUCs](docs/hardware/intel-nuc-client-qualification.md)
  from acceptance. Reopen that investigation only on request.
- Review external PRs first. Never run their code on internal machines or give
  it credentials. Use [isolated hosted checks](docs/development/build/github-builds.md)
  only on request. Run `scripts/ci/block-external-plank-fetches.sh` only on
  disposable workers. It changes global Git configuration.
- A build request alone never authorizes installation, publication or
  TestFlight delivery. Never grant signing accounts unattended root access.

## Product rules

- Share Qt controls in `apps/client/` across **Ubuntu and macOS**. Test both.
  Preserve bookmarks, Host trust, administrator policy and logs. Ship one
  interactive Client without autostart or a user service.
- For **native Apple** changes, check Vision, iPad and the Mac pilot even
  when only one device is affected. Put common behavior, SwiftUI views and tests in
  `apps/apple-client/shared/`. Verify shared changes on all three. Keep OS
  integration local and the Mac pilot distinct from the Qt Client.
- Preserve stored [video profile IDs](protocol/encoding-profiles.md).
  Linux Hosts use NVENC only. Native X11 defaults to HEVC 10-bit 4:4:4 identity.
  Test hardware first with a real frame for the exact profile. Only the Qt
  Clients allow software fallback, for H.264 only. Native Apple requires VideoToolbox.
  Fail clearly on unsupported formats. Never substitute another profile.
- Poll **saved bookmarks** directly. Keep Bonjour for tablet and Pencil
  relays. [Wake PC](docs/user/client-interface.md#wake-an-offline-workstation)
  defaults off and requires desktop admin policy or native Apple opt-in.
  Only an explicit offline bookmark action may contact the wake relay.
  Keep MAC addresses and magic packets out of Clients. Test with loopback.
- Run [connectivity checks](docs/user/client-internet-connectivity.md) only
  while the launcher is visible. Never gate login. One reply satisfies
  Internet. VPN requires all replies in one round. Show partial counts,
  resolve IPv4 names afresh and keep site targets private. Test both dialogs.
- On the **Linux Host**, keep `/etc/plank/host.conf` separate from identity
  and TLS state. Preserve the [root-only PAM broker](docs/architecture/host-privilege-separation.md),
  desktop ownership checks and default root-login denial.
- Keep [Tangent](protocol/tangent-panels.md) separate from Wacom.
  No generic USB or public USB/IP. Keep ELRepo and
  `kmod-usbip` out of automatic RPM dependencies.
- Honor the [product boundaries](docs/development/platforms.md#product-boundaries).
  Preserve upstream history, attribution and licenses. Keep product source,
  integration changes and AVP Relay fixtures in this repository.

## Build and test

Start checks manually. Never schedule builds or scans. Run
`python3 scripts/maintenance/check-dependencies.py` only on operator request.

- For trusted edits use the [Linux Builder](docs/development/build/local-linux.md)
  or [dedicated Mac](docs/development/build/local-apple.md). For a clean commit
  use `python3 scripts/build/local-checks.py plan` and select `policy`,
  `changed` or `full`. Use Python 3.11+ for CI and 3.12+ for native Apple.
- Read the [release runbook](docs/development/build/release-build-runbook.md)
  **before every package build**. Follow its builder, cache, signing and
  hardware rules. Use clean Git snapshots and verified pinned inputs.
  Keep generated project reuse limited to local development.
- Match the surrounding style. Test failures as well as success. Protocol
  changes require coordinated Host and Client tests, version and feature
  negotiation, and matching [vectors](tests/protocol/). For headless Qt over
  SSH use `QT_QPA_PLATFORM=offscreen`. Report skipped or failed checks.
- Apply the [acceptance criteria](docs/development/acceptance-criteria.md)
  to the exact installed builds. Distinguish package checks from hardware
  acceptance. After documentation edits run `python3 scripts/test/check-repository-layout.py`.

## Delivery

- [packaging/VERSION](packaging/VERSION) covers all products. For a feature's
  first installable candidate, bump the patch unless given an explicit
  version. Commit it and the [Client changelog](apps/client/app/res/changelog.md)
  before building. Keep that version for retries, other products and release.
- Build candidates on clean lowercase kebab-case branches. Rebuild releases
  from one pushed `main` commit. Never relabel packages. Use the
  [catalog](artifacts/README.md) and preserve validation levels and receipts.
  Ubuntu `--quick` is test-only. Run full checks before distribution.
- Desktop Mac PKGs target Apple Silicon macOS 26.7+ with SDK 27+. Deliver
  signed, notarized, stapled installers by default. Test identical packages
  on 26.7 and 27. Chris owns 26.7. Mac Host releases also require the
  [privileged hosted checks](docs/development/build/release-build-runbook.md#local-mac-signing)
  at the exact commit and target.
- Follow the [native Apple guide](docs/development/build/apple-native-builds.md#testflight).
  TestFlight uses protected manual workflows from pushed `main`. Default to
  internal testing. Enable external eligibility only for requested apps.
  Verify export scope, group membership and Apple's review and testing
  state before claiming availability.
- Follow [release recording](docs/development/build/release-build-runbook.md#release-recording)
  for GitHub releases, including `CHANGELOG.txt` and the Rocky Host install
  steps. Record commits, recursive dependencies, hashes and open gates in HANDOFF.
- Keep commits focused and use imperative subjects. Retain upstream cherry-pick references.
  Before deleting branches check contributor use, workflow approvals and
  signing policies. Retain approved test branches until the operator retires them.
