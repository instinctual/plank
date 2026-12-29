# Documentation

- [Desktop Client guide](user/client-interface.md) covers bookmarks,
  [Wake PC](user/client-interface.md#wake-an-offline-workstation),
  sign-in, session controls and performance statistics.
- [User documentation](user/) covers configuration and troubleshooting.
  [Host bookmark options](user/bookmark-host-options.md) covers independent
  configurations for the same Host and Host-specific display/profile choices.
  [Desktop Client displays](user/client-displays.md) covers per-bookmark fullscreen
  monitor selection and spanning.
  [macOS configuration](user/macos-configuration.md) covers Host/Client INI files,
  installation, upgrade preservation and identity separation.
  [Permissions](user/permissions.md) covers launch-time setup, denied access,
  and OS-controlled prompts that cannot be moved out of a session.
  [Remembered usernames](user/remembered-usernames.md) documents the Client's
  default-off, per-bookmark sign-in prefill policy.
  [Internet and VPN indicators](user/client-internet-connectivity.md) cover the
  main-window connectivity checks and administrator-controlled targets.
  [Mac remote audio output](user/macos-audio-output.md) explains PLANK Output,
  volume controls and restoration of local playback.
  [Application metrics](user/metrics.md) covers Telegraf, InfluxDB 2 and the Grafana dashboard.
- [Desktop cleanup inventory](development/reviews/desktop-cleanup-inventory.md):
  removed components, retained callers and validation boundaries.
- [Architecture](architecture/): media, input, authentication and lifecycle.
- [PLANK Vision](../apps/apple-client/visionos-native/README.md) covers headset use.
  The [native build guide](development/build/apple-native-builds.md) covers Vision,
  the Mac and iPad pilots, Relay Setup and TestFlight delivery.
- [AVP relay installation](../apps/avp-relay/docs/complete-relay-installation.md) covers Linux packages and enrolled tablets.
- [Development](development/): platform matrix, acceptance, build runbooks and plans.
  The historical [macOS 15 integration review](development/macos15-integration-review.md)
  covers the experimental fork, evidence, regression risks and linked PR plan.
  [macOS 26.7 Host PR review](development/reviews/macos26-host-pr32-review.md)
  records the candidate packaging concern and remaining qualification gates.
  [Local Linux builds](development/build/local-linux.md) covers development,
  on-demand checks, candidates and package collection on the dedicated Builder.
  [Local Apple builds](development/build/local-apple.md) covers Mac and
  headset development, signed desktop installers and package collection.
  [GitHub-hosted builds](development/build/github-builds.md) covers manual dispatch,
  artifacts and signing boundaries.
  [Build time review](development/reviews/build-time-review.md) separates
  runner waits, dependency preparation, compilation and session tests.
  [Dependency maintenance](development/dependency-maintenance.md) covers manual
  scans, script-pinned inputs and upgrade qualification.
  The original [Ubuntu Qt session experiment](development/plans/ubuntu-qt-session.plan)
  documents the early prototype. Qt is now standard on both desktop platforms.
  [Qt playback timing](development/investigations/qt-presentation-timing.md)
  covers overlay redraws, Client queue drops and capture-to-swap measurements.
  [Native media forwarding](development/investigations/native-media-forwarding.md)
  investigates preserving webcam and microphone device payloads through transport.
  [Installed media reader](development/investigations/installed-media-reader.md)
  describes bounded application checks for the production camera and microphone.
  [Sender-window recovery](development/investigations/sender-window-recovery.md)
  records delayed-acknowledgment comparisons and remaining live-session gates.
  [Tangent panel forwarding](development/plans/tangent-panel-forwarding.plan)
  records the KnobX1/Element USB compatibility gate and integration boundaries.
- [Security](security/): threat models and security-focused contracts.
  [Private information policy](security/private-information.md) defines the
  boundary between public development material and private operational notes.
- [Hardware](hardware/): qualified hardware and display data.
- [Plain-text changelog](../CHANGELOG.txt) lists released versions, newest first.
  [Release notes](releases/) include installation and verification details.
- [Reference](reference/): retained technical reference material.

Shared wire contracts live in [protocol](../protocol/). Current work belongs in
[HANDOFF.md](../HANDOFF.md), not a growing chronology in the top-level README.
