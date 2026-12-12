#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the built bundle, not merely its source templates."""
import argparse
import plistlib
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("bundle", type=Path)
parser.add_argument("--platform", choices=("device", "simulator", "macos"), required=True)
parser.add_argument("--build-number")
args = parser.parse_args()
contents = args.bundle / "Contents" if args.platform == "macos" else args.bundle
resources = contents / "Resources" if args.platform == "macos" else contents
with (contents / "Info.plist").open("rb") as source:
    info = plistlib.load(source)
assert info["CFBundleIdentifier"] == "la.instinctual.PLANK.AVPrelay"
assert info["CFBundleName"] == "PLANK AVP Relay"
assert info["CFBundleDisplayName"] == "PLANK AVP Relay"
assert info.get("NSBluetoothAlwaysUsageDescription")
assert info.get("NSLocalNetworkUsageDescription")
assert info["NSBonjourServices"] == ["_plank-avp-relay._tcp"]
assert info["CFBundleShortVersionString"] == (Path(__file__).resolve().parents[3] / "packaging/VERSION").read_text().strip()
assert re.fullmatch(r"[1-9][0-9]*(?:\.[0-9]{1,2})?", info["CFBundleVersion"])
if args.build_number:
    assert info["CFBundleVersion"] == args.build_number
assert info["PLANKBuildBranch"]
with (resources / "PrivacyInfo.xcprivacy").open("rb") as source:
    privacy = plistlib.load(source)
assert privacy["NSPrivacyTracking"] is False
assert privacy["NSPrivacyAccessedAPITypes"][0]["NSPrivacyAccessedAPITypeReasons"] == ["CA92.1"]
for name in ("LICENSE", "NOTICE.md", "libsodium-LICENSE.txt"):
    assert (resources / "licenses" / name).stat().st_size > 0
pin = Path(__file__).resolve().parents[1] / "shared/archives/libsodium.json"
assert (resources / "licenses/libsodium.json").read_bytes() == pin.read_bytes()
if args.platform != "macos":
    assert (resources / "Assets.car").stat().st_size > 0
    assert "UIApplicationSceneManifest" in info
    assert info["UIDeviceFamily"] == [7]
    assert info["MinimumOSVersion"] == "27.0"
    assert info["CFBundleSupportedPlatforms"] == ["XROS" if args.platform == "device" else "XRSimulator"]
print(f"PASS: {args.platform} bundle metadata, privacy declaration and resources")
