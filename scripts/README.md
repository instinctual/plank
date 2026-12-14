# Script entry points

- `build/`: pinned dependency preparation and product compilation.
- `package/`: package assembly, versioning, runtime checks and artifact collection.
- `test/`: qualification probes, regression checks and report runners.
- `maintenance/`: explicit development install/uninstall and maintenance tools.

Before tagging a public release, run `python3 scripts/test/check-release-changelog.py`
from the repository root. See the [release steps](../docs/development/build/release-build-runbook.md#release-recording).
