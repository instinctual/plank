#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Exercise Rocky's module selection and removal against a finished RPM payload."""
import gzip
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def kernel(root, release, symbols):
    """Supply kernel exports to depmod in the format shipped in kernel-core."""
    directory = root / "lib/modules" / release
    directory.mkdir(parents=True, exist_ok=True)
    with gzip.open(directory / "symvers.gz", "wt") as output:
        for crc, name in symbols:
            output.write(f"{crc}\t{name}\tvmlinux\tEXPORT_SYMBOL\t\n")
    (directory / "System.map").write_text("".join(
        f"{index:016x} T __ksymtab_{name}\n" for index, (_, name) in enumerate(symbols, 1)))
    for name in ("modules.order", "modules.builtin", "modules.builtin.modinfo"):
        (directory / name).touch()


def weak_modules(root, *args, module=None):
    # --basedir isolates both module links and depmod indexes. This test never
    # loads a module or generates an initramfs.
    subprocess.run(["/usr/sbin/weak-modules", "--basedir", str(root), "--no-initramfs",
                    "--dracut", "/usr/bin/true", *args],
                   input=f"{module}\n" if module else "", text=True, check=True)


def check_selection(root, release, expected):
    result = subprocess.run(["modinfo", "-b", str(root), "-k", release, "-n", "vhci-hcd"],
                            text=True, capture_output=True)
    if expected is None:
        if result.returncode == 0:
            raise RuntimeError(f"{release} unexpectedly resolved {result.stdout.strip()}")
        return
    if result.returncode or Path(result.stdout.strip()).resolve(strict=True) != expected.resolve():
        raise RuntimeError(f"{release} expected {expected}, got {result.stdout}{result.stderr}")


def test(payload, root):
    pins = json.loads((payload / "usr/share/doc/plank-host/usbip/inputs.json").read_text())
    (root / "usr/lib/modules").mkdir(parents=True)
    (root / "lib").symlink_to("usr/lib")
    modules = {}
    symbols = {}
    for driver in pins["drivers"]:
        abi = driver["kernel_abi"]
        relative = Path("lib/modules") / abi / "extra/plank/vhci-hcd.ko.xz"
        module = root / relative
        module.parent.mkdir(parents=True)
        shutil.copyfile(payload / "usr" / relative, module)
        versions = subprocess.check_output(["modprobe", "--show-modversions", str(module)], text=True)
        symbols[abi] = [line.split() for line in versions.splitlines()]
        if not symbols[abi]:
            raise RuntimeError(f"{abi} has no versioned kernel symbols")
        kernel(root, abi, symbols[abi])
        kernel(root, abi + ".update", symbols[abi])
        modules[abi] = module

    incompatible = "5.14.0-plank-incompatible"
    kernel(root, incompatible, [("0x00000000", "module_layout")])
    for module in modules.values():
        weak_modules(root, "--add-modules", module=module)
    for abi, module in modules.items():
        check_selection(root, abi, module)
        check_selection(root, abi + ".update", module)
    check_selection(root, incompatible, None)

    # Kernel installed after PLANK. Rocky scans extra/ in all installed ABIs.
    for abi, module in modules.items():
        kernel(root, abi + ".later", symbols[abi])
        weak_modules(root, "--add-kernel", abi + ".later")
        check_selection(root, abi + ".later", module)

    # RPM upgrades invoke the outgoing package's postun after the new files
    # are in place. Those links must survive until the files actually go away.
    for module in modules.values():
        weak_modules(root, "--remove-modules", module=module)
    for abi, module in modules.items():
        check_selection(root, abi + ".update", module)
        check_selection(root, abi + ".later", module)
    for module in modules.values():
        module.unlink()
        weak_modules(root, "--remove-modules", module=module)
    for abi in modules:
        for release in (abi, abi + ".update", abi + ".later"):
            check_selection(root, release, None)
    if list((root / "lib/modules").glob("*/weak-updates/**/vhci-hcd.ko*")):
        raise RuntimeError("uninstall left a Tangent driver link")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="plank-kmod-") as temporary:
        test(Path(sys.argv[1]).resolve(), Path(temporary))
    print("tangent_rpm_kernel_selection_upgrade_removal=pass")
