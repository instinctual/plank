"""Inputs shared by the local Apple recipe and GitHub-hosted builds."""
import json
from pathlib import Path
import re

RECIPE = Path(__file__).resolve().parent
CLIENT = RECIPE.parents[1]
ROOT = CLIENT.parents[1]
MANIFEST = RECIPE / "inputs.json"
TRANSPORT = ROOT / "protocol/plank-transport"


def bundle_identifier(target):
    if target == "macos":
        return "la.instinctual.PLANK.NativeMac"
    if target.startswith("ios-"):
        return "com.instinctual.plank.ipadpilot"
    return "la.instinctual.PLANK.Client.Vision"


def settings():
    inputs = json.loads(MANIFEST.read_text())
    channel = (ROOT / "rust-toolchain.toml").read_text()
    (version,) = re.findall(r'^channel\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+)"$', channel, re.MULTILINE)
    inputs["toolchain"]["rust"] = version
    return inputs
