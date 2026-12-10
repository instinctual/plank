"""Check the Rocky Host instructions in the release template and versioned notes."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
RELEASES = ROOT / "docs/releases"
ELREPO = "https://www.elrepo.org"


class ReleaseInstallationTests(unittest.TestCase):
    def assert_rocky_install(self, notes, rpm, *, optional_driver):
        blocks = re.findall(r"^```(?:bash|sh|shell)[ \t]*\n(.*?)^```[ \t]*$",
                            notes, flags=re.MULTILINE | re.DOTALL)
        commands = [line.strip().replace("sudo dnf install -y ", "sudo dnf install ")
                    for block in blocks for line in block.splitlines()]
        enable = f"sudo dnf install {ELREPO}/elrepo-release-9.el9.elrepo.noarch.rpm"
        self.assertIn(enable, commands, "Include the ELRepo setup from docs/releases/template.md")
        repo_index = commands.index(enable)
        for key in ("RPM-GPG-KEY-elrepo.org", "RPM-GPG-KEY-v2-elrepo.org"):
            self.assertIn(f"sudo rpm --import {ELREPO}/{key}", commands[:repo_index])
        if optional_driver:
            self.assertIn(f"sudo dnf --exclude='kernel*' install ./{rpm}", commands[:repo_index])
            self.assertIn("sudo dnf --exclude='kernel*' install kmod-usbip", commands[repo_index + 1:])
        else:
            self.assertIn(f"sudo dnf install ./{rpm}", commands[repo_index + 1:])
            self.assertIn("kmod-usbip", notes)

    def test_install_guide_and_release_template(self):
        self.assert_rocky_install((ROOT / "README.md").read_text(),
                                 "plank-host-VERSION-RELEASE.el9.x86_64.rpm", optional_driver=True)
        version = (ROOT / "packaging/VERSION").read_text().strip()
        rendered = (RELEASES / "template.md").read_text().replace("@VERSION@", version)
        self.assert_rocky_install(rendered, f"plank-host-{version}-1.el9.x86_64.rpm", optional_driver=True)

    def test_releases_using_the_elrepo_driver(self):
        for path in RELEASES.glob("*.md"):
            version = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)", path.stem)
            if version and tuple(map(int, version.groups())) >= (1, 5, 3):
                with self.subTest(release=path.stem):
                    self.assert_rocky_install(path.read_text(), f"plank-host-{path.stem}-1.el9.x86_64.rpm",
                                             optional_driver=tuple(map(int, version.groups())) >= (1, 6, 7))
