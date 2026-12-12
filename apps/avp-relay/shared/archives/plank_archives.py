"""Use the same verified source archives for native Apple and relay builds."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

SODIUM_PIN = Path(__file__).with_name("libsodium.json")


def sodium_archive():
    pin = json.loads(SODIUM_PIN.read_text())
    version, checksum = pin["version"], pin["sha256"]
    if not (isinstance(version, str) and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
            and isinstance(checksum, str) and re.fullmatch(r"[0-9a-f]{64}", checksum)):
        raise ValueError("Invalid libsodium version or SHA-256")
    directory = f"libsodium-{version}"
    name = f"{directory}.tar.gz"
    return {"version": version, "name": name, "directory": directory, "sha256": checksum,
            "url": f"https://github.com/jedisct1/libsodium/releases/download/{version}-RELEASE/{name}"}


def verified_archive(cache, entry, *, offline=False):
    """Never extract or publish unchecked bytes, including on a cache hit."""
    archive = cache / entry["name"]

    def verify(path):
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
            raise RuntimeError(f"Checksum mismatch: {archive.name}")

    if archive.exists() or offline:
        verify(archive)
        return archive

    cache.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache) as pending:
        download = Path(pending) / archive.name
        subprocess.run(["curl", "--fail", "--location", "--silent", "--show-error",
                        "--proto", "=https", "--proto-redir", "=https", "--tlsv1.2",
                        "--retry", "3", "--connect-timeout", "30", "--max-time", "900",
                        "--output", str(download), entry["url"]], check=True)
        verify(download)
        download.replace(archive)
    return archive


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Resolve and verify the pinned libsodium archive")
    parser.add_argument("cache", type=Path)
    parser.add_argument("--offline", action="store_true", help="Require an existing archive")
    args = parser.parse_args()
    print(verified_archive(args.cache, sodium_archive(), offline=args.offline))
