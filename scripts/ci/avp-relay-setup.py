#!/usr/bin/env python3
"""Build and verify the existing headset Setup app from the PLANK checkout."""
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/build"))
from apple_archive import archive_device, package_archive, record_artifact, verify_unsigned

RELAY = ROOT / "apps/avp-relay"
APP = "PLANK AVP Relay"
PROJECT = "PlankAVPRelay"
BUNDLE = "la.instinctual.PLANK.AVPrelay"


def build_metadata():
    # The standalone app delivered build 41 before this workflow began.
    number = int(os.environ["GITHUB_RUN_NUMBER"]) + 41
    attempt = int(os.environ["GITHUB_RUN_ATTEMPT"])
    if not 42 <= number <= 9999 or not 1 <= attempt <= 99:
        raise ValueError("Advance the Apple build numbering scheme before reuse")
    version = (ROOT / "packaging/VERSION").read_text().strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("Invalid PLANK version")
    return version, f"{number}.{attempt}"


def run(*args, **kwargs):
    subprocess.run([str(x) for x in args], check=True, **kwargs)


def build(target):
    if (platform.system(), platform.machine()) != ("Darwin", "arm64") or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
        raise RuntimeError("Setup qualification requires a hosted Apple Silicon runner")
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if revision != os.environ["EXPECTED_SOURCE_SHA"]:
        raise RuntimeError("Setup checkout differs from requested source")
    version, number = build_metadata()
    work = Path(os.environ["RUNNER_TEMP"]) / "avp-setup"
    ref = os.environ.get("GITHUB_HEAD_REF") or os.environ["GITHUB_REF_NAME"]
    branch = re.sub(r"[^a-z0-9]+", "-", ref.lower()).strip("-")
    build_unsigned(target, revision, version, number, work, branch)


def build_unsigned(target, revision, version, number, work, branch):
    """Run the same unsigned Setup recipe on either approved Apple builder."""
    env = dict(os.environ, PLANK_BUILD_BRANCH=branch, PLANK_AVP_RELAY_BUILD_NUMBER=number,
               PLANK_AVP_RELAY_BUILD_ROOT=str(work),
               PLANK_AVP_RELAY_CONFIGURATION="Debug" if target == "macos" else "Release")
    if target == "device":
        env["PLANK_AVP_CONFIGURE_ONLY"] = "1"
    run("bash", RELAY / "scripts/build-avp-relay.sh", target, env=env)
    if target != "device":
        return
    archive = work / (PROJECT + ".xcarchive")
    app = archive_device(work / "device", PROJECT, "xros", APP, env)
    run(sys.executable, RELAY / "scripts/check-avp-relay-bundle.py", app, "--platform", "device", "--build-number", number)
    verify_unsigned(app)
    run(sys.executable, RELAY / "scripts/check-avp-relay-symbols.py", archive)
    out = work / "artifacts"
    out.mkdir()
    artifact = package_archive(archive, out)
    receipt = dict(parent_commit=revision, source_commit=revision, version=version, build_number=number, branch=branch,
                   bundle_id=BUNDLE, platform="device", configuration="Release", signed=False)
    record_artifact(receipt, artifact, app / APP)
    (out / "provenance.json").write_text(json.dumps(receipt, indent=2) + "\n")


if __name__ == "__main__":
    target = sys.argv[1]
    if target == "metadata":
        version, number = build_metadata()
        with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
            stream.write(f"version={version}\nbuild_number={number}\n")
    elif target in ("macos", "simulator", "device"):
        build(target)
    else:
        raise SystemExit("Expected metadata, macos, simulator or device")
