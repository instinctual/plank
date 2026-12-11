# SPDX-License-Identifier: GPL-3.0-or-later
"""Focused source preparation and package boundary checks; no root or services."""
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
wacom = runpy.run_path(str(ROOT / 'packaging/drawing/plank-drawing-permissions'))['wacom']


class DrawingPackageTests(unittest.TestCase):
    def test_wacom_only_permissions(self):
        with tempfile.TemporaryDirectory() as directory:
            scratch = Path(directory)
            for vendor, expected in [('056a', True), ('1234', False)]:
                parent = scratch / vendor
                (parent / 'child').mkdir(parents=True)
                (parent / 'idVendor').write_text(vendor + '\n')
                self.assertEqual(wacom(parent / 'child'), expected)
            self.assertTrue(wacom(scratch / '0005:056A:0360.0001' / 'input'))
            self.assertFalse(wacom(scratch / '0005:1234:0360.0001' / 'input'))
            self.assertFalse(wacom(scratch / 'plain' / 'input'))

    def test_unmanaged_unit_binary_and_dangling_link_refused_before_unpack(self):
        with tempfile.TemporaryDirectory() as directory:
            scratch = Path(directory)
            script = (ROOT / 'debian/plank-avp-relay.preinst').read_text()
            paths = ['/etc/systemd/system/plank-tablet-relay.service',
                     '/run/systemd/system/plank-tablet-relay.service',
                     '/usr/local/libexec/plank-tablet-relay']
            for index, path in enumerate(paths):
                script = script.replace(path, str(scratch / f'owned-by-operator-{index}'))
            check = scratch / 'preinst'
            check.write_text(script)
            self.assertEqual(subprocess.run(['sh', str(check), 'install'], capture_output=True).returncode, 0)
            for index in range(len(paths)):
                existing = scratch / f'owned-by-operator-{index}'
                existing.write_text('operator fixture\n')
                result = subprocess.run(['sh', str(check), 'upgrade'], capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('before changing files', result.stderr)
                self.assertEqual(existing.read_text(), 'operator fixture\n')
                existing.unlink()
            dangling = scratch / 'owned-by-operator-0'
            dangling.symlink_to(scratch / 'absent')
            self.assertNotEqual(subprocess.run(['sh', str(check), 'install'], capture_output=True).returncode, 0)
            self.assertTrue(dangling.is_symlink())


if __name__ == '__main__':
    unittest.main()
