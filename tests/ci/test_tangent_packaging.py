"""Pinned driver packaging checks without network access or system changes."""
import hashlib
import importlib.util
import lzma
import re
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("tangent_package", ROOT / "scripts/package/stage-tangent-usbip.py")
PACKAGE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PACKAGE)


class ActiveSeatTests(unittest.TestCase):
    def test_only_the_four_element_ids_receive_usb_access_and_retrigger(self):
        linux = ROOT / "packaging/client/linux"
        rules = [l for l in (linux / "udev/70-plank-client-tangent.rules").read_text().splitlines()
                 if l and not l.startswith("#")]
        self.assertEqual(len(rules), 1)
        match = re.fullmatch(r'SUBSYSTEM=="usb", ENV\{DEVTYPE\}=="usb_device", ATTR\{idVendor\}=="04d8", '
                             r'ATTR\{idProduct\}=="([a-f0-9|]+)", TAG\+="uaccess"', rules[0])
        self.assertIsNotNone(match)
        products = {"fa1a", "fa1c", "fa1e", "fa1f"}
        self.assertEqual(set(match.group(1).split("|")), products)
        for hook in ("postinst", "postrm"):
            script = (linux / "deb" / hook).read_text()
            loop = re.search(r'for product in ([a-f0-9 ]+); do', script)
            self.assertIsNotNone(loop)
            self.assertEqual(set(loop.group(1).split()), products)
            self.assertIn('--attr-match=idVendor=04d8 --attr-match=idProduct="$product"', script)


class DriverPackageTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.cache = self.root / "cache"
        self.cache.mkdir()
        self.payload = self.root / "payload"
        self.drivers = []
        for suffix in ("a", "b"):
            driver = {"kernel_abi": "kernel-" + suffix,
                      "module": {"member": "./" + suffix + ".ko",
                                 "sha256": hashlib.sha256(self.module_bytes(suffix)).hexdigest()}}
            for kind in ("binary", "source"):
                name = f"{kind}-{suffix}.rpm"
                contents = name.encode()
                driver[kind] = {"name": name, "sha256": hashlib.sha256(contents).hexdigest(),
                                "url": "https://invalid.example/never-fetched"}
                (self.cache / name).write_bytes(contents)
            self.drivers.append(driver)
        self.manifest = {"drivers": self.drivers}

    @staticmethod
    def module_bytes(suffix):
        return suffix.encode() + b"~Module signature appended~\n"

    def stage(self):
        def archive_member(archive, name):
            if name == "GPL-v2.0.txt":
                return b"GPL license fixture"
            suffix = archive.stem.split("-")[-1]
            self.assertEqual(name, "./" + suffix + ".ko")
            return self.module_bytes(suffix)

        with patch.object(PACKAGE, "member", side_effect=archive_member), \
                patch.object(PACKAGE.urllib.request, "urlopen", side_effect=AssertionError("network request")):
            PACKAGE.stage(self.payload, self.cache, self.manifest)

    def test_payload_preserves_each_signed_module_and_its_source(self):
        self.stage()
        for driver in self.drivers:
            module = PACKAGE.module_path(self.payload, driver)
            self.assertEqual(module.suffixes, [".ko", ".xz"])
            self.assertEqual(lzma.decompress(module.read_bytes()), self.module_bytes(driver["kernel_abi"][-1]))
            source = self.payload / "usr/share/doc/plank-host/usbip" / driver["source"]["name"]
            self.assertEqual(source.read_bytes(), (self.cache / source.name).read_bytes())
        PACKAGE.verify_payload(self.payload, self.manifest)

    def test_final_gate_detects_swapped_driver_or_source(self):
        old, new = self.drivers
        self.stage()
        module = PACKAGE.module_path(self.payload, new)
        module.write_bytes(PACKAGE.module_path(self.payload, old).read_bytes())
        with self.assertRaises(ValueError):
            PACKAGE.verify_payload(self.payload, self.manifest)
        self.stage()
        doc = self.payload / "usr/share/doc/plank-host/usbip"
        (doc / new["source"]["name"]).write_bytes((doc / old["source"]["name"]).read_bytes())
        with self.assertRaises(ValueError):
            PACKAGE.verify_payload(self.payload, self.manifest)

    def test_bad_second_archive_is_rejected_before_staging_either_driver(self):
        (self.cache / self.drivers[1]["binary"]["name"]).write_bytes(b"wrong input")
        with self.assertRaises(ValueError):
            self.stage()
        self.assertFalse(self.payload.exists())

    def test_final_gate_rejects_an_unpinned_kernel_module(self):
        self.stage()
        module_dir = PACKAGE.module_path(self.payload, self.drivers[0]).parent
        (module_dir / "unexpected.ko.xz").touch()
        with self.assertRaisesRegex(ValueError, "pinned driver list"):
            PACKAGE.verify_payload(self.payload, self.manifest)

    def test_never_stages_into_running_system(self):
        with self.assertRaises(ValueError):
            PACKAGE.stage(Path("/"), self.cache, self.manifest)


if __name__ == "__main__":
    unittest.main()
