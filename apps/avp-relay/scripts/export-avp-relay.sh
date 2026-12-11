#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Uses the archive's team and Xcode account; no credentials are passed in argv.
set -euo pipefail
relay_root=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 2 || ! -d "$1/Products/Applications/PLANK AVP Relay.app" ]]; then
    echo "Usage: $0 archive.xcarchive new-output-directory" >&2
    exit 2
fi
archive_path=$1
export_path=$2
[[ ! -e "$export_path" ]] || { echo "Output directory already exists." >&2; exit 1; }
python3 "$relay_root/scripts/check-avp-relay-bundle.py" \
    "$archive_path/Products/Applications/PLANK AVP Relay.app" --platform device
codesign --verify --deep --strict "$archive_path/Products/Applications/PLANK AVP Relay.app"
python3 "$relay_root/scripts/check-avp-relay-symbols.py" "$archive_path"
mkdir -p "$export_path"
options="$export_path/ExportOptions.plist"
cp "$relay_root/setup/ExportOptions.plist" "$options"
plutil -replace destination -string export "$options"
xcodebuild -exportArchive -archivePath "$archive_path" -exportPath "$export_path" \
    -exportOptionsPlist "$options" -allowProvisioningUpdates
echo "Export complete. Use the main-branch AVP Relay Setup workflow for internal TestFlight."
