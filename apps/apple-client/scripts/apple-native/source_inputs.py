"""Inputs shared by the local Apple recipe and GitHub-hosted builds."""
import hashlib
import json
from pathlib import Path
import re
import sys

RECIPE = Path(__file__).resolve().parent
CLIENT = RECIPE.parents[1]
ROOT = CLIENT.parents[1]
MANIFEST = RECIPE / "inputs.json"
TRANSPORT = ROOT / "protocol/plank-transport"
sys.path.insert(0, str(ROOT / "apps/avp-relay/shared/archives"))
from plank_archives import sodium_archive, verified_archive


def native_version():
    version = (ROOT / "packaging/VERSION").read_text().strip()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Native Client version must have three numeric components")
    return version


def bundle_identifier(target):
    if target == "macos":
        return "la.instinctual.PLANK.NativeMac"
    if target.startswith("ios-"):
        return "com.instinctual.plank.ipadpilot"
    return "la.instinctual.PLANK.Client.Vision"


def manifest():
    inputs = json.loads(MANIFEST.read_text())
    inputs["archives"]["sodium"] = sodium_archive()
    return inputs


def manifest_digest(*, archives_only=False):
    inputs = manifest()
    if archives_only:
        inputs = inputs["archives"]
    return hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()


def settings():
    inputs = manifest()
    channel = (ROOT / "rust-toolchain.toml").read_text()
    (version,) = re.findall(r'^channel\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+)"$', channel, re.MULTILINE)
    inputs["toolchain"]["rust"] = version
    return inputs
