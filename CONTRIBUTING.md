# Contributing to PLANK

Pull requests start with a review. Opening or updating a PR does not run
GitHub Actions. Include the tests you ran and their results. A maintainer
can request isolated build checks for the reviewed changes.

Start with [AGENTS.md](AGENTS.md), the [platform matrix](docs/development/platforms.md)
and the [build runbooks](docs/development/build/). Current work and outstanding
validation are recorded in [HANDOFF.md](HANDOFF.md).

For a fresh fork, read [Building from source](docs/development/build/from-source.md),
including the distinction between dependency bootstrap, development builds and
macOS distribution signing. No maintainer signing key is needed to compile.

## Where changes belong

- [Qt desktop Client](apps/client/) for Ubuntu and macOS.
- [Linux Host](apps/host/linux/) and [macOS Host](apps/host/macos/).
- [Native Apple clients](apps/apple-client/) for Vision, iPad and the Mac pilot.
  Put common changes and tests in [shared](apps/apple-client/shared/) and
  check all three targets. Keep device-specific UI in each app.
- [AVP Relay](apps/avp-relay/) for the Linux tablet accessory, drawing
  protocol and headset Setup app.
- [Shared transport and negotiation](protocol/). Keep both ends in sync
  and add matching test vectors.
- [Packaging](packaging/), [build and test scripts](scripts/),
  [integration tests](tests/) and [hardware probes](probes/).

Submit changes to this repository. Include product code, packaging,
documentation and tests together when they change as a unit. Preserve
upstream history, copyright, license notices and each subtree’s style.
See the [native Apple build guide](docs/development/build/apple-native-builds.md)
and [dependency history](docs/development/dependency-maintenance.md).

## Platform changes

Use existing platform boundaries before creating an abstraction. Share protocol
and product policy; keep capture, input, presentation and service integration
platform-specific where necessary. Windows is a future contribution target,
not an existing qualified build. A directory or compiling stub is not support.

Keep PRs focused. Describe behavior, security implications, tests, target OS
and hardware, limitations and any incomplete acceptance gates. UI changes need
screenshots. Build on the documented platform with pinned dependency patches;
never silently replace exact-format media behavior to make a test pass.

Do not commit packages, caches, signing material, credentials, logs or private
deployment inventories. Keep operational notes outside Git and use synthetic
addresses/accounts in reproducible examples. Report security issues privately
to the maintainers instead of posting secrets in a public issue.

Read [Private information and public Git](docs/security/private-information.md)
and enable the local pre-commit/commit-message checks before contributing.
Keep optional private denylists outside the checkout; CI must never receive
operator credentials. Hooks and CI supplement, not replace, a publication audit.
