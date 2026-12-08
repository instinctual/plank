#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Stage pinned signed VHCI bytes and complete corresponding source, at build time."""
import argparse
import hashlib
import json
import lzma
from pathlib import Path
import shutil
import subprocess
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
PIN = ROOT / "packaging/host/linux/usbip/inputs.json"
MAX_ARCHIVE = 1024 * 1024


def verify(data, expected, name):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("checksum mismatch for " + name)


def fetch(cache, entry):
    destination = cache / entry["name"]
    if destination.exists():
        if destination.stat().st_size > MAX_ARCHIVE:
            raise ValueError("cached driver archive exceeds its size bound")
        data = destination.read_bytes()
        verify(data, entry["sha256"], entry["name"])
        return destination
    with urllib.request.urlopen(entry["url"], timeout=30) as response:
        data = response.read(MAX_ARCHIVE + 1)
    if len(data) > MAX_ARCHIVE:
        raise ValueError("driver archive exceeds the reviewed size bound")
    verify(data, entry["sha256"], entry["name"])
    temporary = destination.with_suffix(destination.suffix + ".part")
    temporary.write_bytes(data)
    temporary.replace(destination)
    return destination


def archives(manifest):
    for driver in manifest["drivers"]:
        yield driver["binary"]
        yield driver["source"]


def verify_cache(cache, manifest):
    for entry in archives(manifest):
        path = cache / entry["name"]
        if path.stat().st_size > MAX_ARCHIVE:
            raise ValueError("cached driver archive exceeds its size bound")
        verify(path.read_bytes(), entry["sha256"], entry["name"])


def member(archive, name):
    # Archives have already passed their pinned digest. Extract exactly one
    # member to stdout; cpio never gets to create paths or symlinks on disk.
    payload = subprocess.check_output(["rpm2cpio", str(archive)])
    result = subprocess.run(["cpio", "-i", "--quiet", "--to-stdout", name],
                            input=payload, capture_output=True, check=True)
    if not result.stdout:
        raise ValueError("missing driver archive member: " + name)
    return result.stdout


def install_bytes(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(0o644)


def module_path(payload, driver):
    return payload / "usr/lib/modules" / driver["kernel_abi"] / "extra/plank/vhci-hcd.ko.xz"


def verify_payload(payload, manifest):
    doc = payload / "usr/share/doc/plank-host/usbip"
    if json.loads((doc / "inputs.json").read_text()) != manifest:
        raise ValueError("packaged USB/IP inputs differ from the build pins")
    expected = {module_path(payload, driver) for driver in manifest["drivers"]}
    packaged = set((payload / "usr/lib/modules").rglob("*.ko*"))
    if not expected or len(expected) != len(manifest["drivers"]) or packaged != expected:
        raise ValueError("packaged kernel modules do not match the pinned driver list")
    # RPM's generic ELF stripping must not invalidate the embedded signature.
    # Compression is lossless and kmod loads the original signed bytes.
    for driver in manifest["drivers"]:
        module = module_path(payload, driver)
        if module.is_symlink():
            raise ValueError("expected a packaged module file: " + str(module))
        verify(lzma.decompress(module.read_bytes()), driver["module"]["sha256"], str(module))
        source = doc / driver["source"]["name"]
        verify(source.read_bytes(), driver["source"]["sha256"], source.name)
    if not (payload / "usr/share/licenses/plank-host/LICENSE-USBIP-GPLv2").is_file():
        raise ValueError("packaged USB/IP license is missing")


def stage(payload, cache, manifest):
    if payload.resolve() == Path("/"):
        raise ValueError("refusing to stage into the running system")
    verify_cache(cache, manifest)
    doc = payload / "usr/share/doc/plank-host/usbip"
    license_path = payload / "usr/share/licenses/plank-host/LICENSE-USBIP-GPLv2"
    for driver in manifest["drivers"]:
        binary = cache / driver["binary"]["name"]
        source = cache / driver["source"]["name"]
        module = member(binary, driver["module"]["member"])
        verify(module, driver["module"]["sha256"], binary.name)
        install_bytes(module_path(payload, driver), lzma.compress(module, check=lzma.CHECK_CRC32))
        install_bytes(doc / source.name, source.read_bytes())
        license_text = member(source, "GPL-v2.0.txt")
        if license_path.exists() and license_path.read_bytes() != license_text:
            raise ValueError("USB/IP source RPMs do not share identical license text")
        install_bytes(license_path, license_text)
    install_bytes(doc / "inputs.json", json.dumps(manifest, indent=2).encode() + b"\n")
    install_bytes(doc / "README.md", (PIN.parent / "README.md").read_bytes())
    # Independently read back the staged payload, not just the download cache.
    verify_payload(payload, manifest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--payload", type=Path)
    mode.add_argument("--prepare", action="store_true")
    mode.add_argument("--verify-cache", action="store_true")
    mode.add_argument("--verify-payload", type=Path)
    mode.add_argument("--kernel-abis", action="store_true")
    parser.add_argument("--cache", type=Path)
    args = parser.parse_args()
    manifest = json.loads(PIN.read_text())
    if args.kernel_abis:
        print(" ".join(driver["kernel_abi"] for driver in manifest["drivers"]))
        return
    if args.verify_payload:
        verify_payload(args.verify_payload, manifest)
        print("tangent_usbip_finished_payload=pass")
        return
    if args.cache is None:
        parser.error("--cache is required for driver inputs")
    for tool in ("rpm2cpio", "cpio"):
        if not shutil.which(tool):
            parser.error("missing build tool: " + tool)
    if args.prepare:
        args.cache.mkdir(parents=True, exist_ok=True)
        for entry in archives(manifest):
            fetch(args.cache, entry)
        verify_cache(args.cache, manifest)
        print("tangent_usbip_inputs=pass")
        return
    if args.verify_cache:
        verify_cache(args.cache, manifest)
        print("tangent_usbip_input_hashes=pass")
        return
    stage(args.payload, args.cache, manifest)
    print("tangent_usbip_payload_and_corresponding_source=pass")


if __name__ == "__main__":
    main()
