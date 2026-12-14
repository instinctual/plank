#!/usr/bin/env python3
"""Check the reader-facing release history without requiring network access."""
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"


def released_versions():
    tags = subprocess.check_output(
        ["git", "-C", str(ROOT), "tag", "--merged", "HEAD", "--list", "v*"], text=True
    ).splitlines()
    # Include signed records even when CI checks out a single commit without tags.
    records = (ROOT / "docs/releases").glob("*.sha256")
    return {tag[1:] for tag in tags if re.fullmatch("v" + VERSION, tag)} | {
        path.stem for path in records if re.fullmatch(VERSION, path.stem)
    }


def validate(text, released, current=None):
    if re.search(r"(?m)^\s*(?:#{1,6} |[-*] |\|)|\*\*|`|\]\(", text):
        raise ValueError("Use plain text in CHANGELOG.txt")
    history, _, _ = text.partition("Earlier standalone PLANK AVP Relay releases")
    entries = list(re.finditer(rf"^PLANK ({VERSION}) +[^\n]+$", history, re.MULTILINE))
    versions = [entry[1] for entry in entries]
    if not versions:
        raise ValueError("Missing PLANK release history")
    if current and versions[0] != current:
        raise ValueError(f"Add PLANK {current} at the top of CHANGELOG.txt")
    missing = sorted(released.difference(versions))
    if missing:
        raise ValueError("Missing released versions in CHANGELOG.txt: " + ", ".join(missing))
    numbers = [tuple(map(int, version.split("."))) for version in versions]
    if numbers != sorted(set(numbers), reverse=True):
        raise ValueError("List each PLANK release once, newest first")
    for i, heading in enumerate(entries):
        end = entries[i + 1].start() if i + 1 < len(entries) else len(history)
        body = history[heading.end():end]
        if not any(line.startswith("    ") and line.strip() for line in body.splitlines()):
            raise ValueError(f"Add a short summary for PLANK {heading[1]}")


if __name__ == "__main__":
    version = (ROOT / "packaging/VERSION").read_text().strip()
    try:
        validate((ROOT / "CHANGELOG.txt").read_text(), released_versions(), version)
    except ValueError as exc:
        raise SystemExit(str(exc))
    print(f"CHANGELOG.txt is ready for PLANK {version}")
