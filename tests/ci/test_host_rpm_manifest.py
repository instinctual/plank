"""Exercise the finished-RPM manifest gate without compiling the product."""
from pathlib import Path
import os
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]

# Product files, not the retired upstream shader/UI/artwork payload.
FILES = """/usr/lib/modules-load.d/plank.conf
/usr/libexec/plank/plank-host-supervisor
/usr/libexec/plank/plank-pam-broker
/usr/libexec/plank/plank-host-certificate
/usr/libexec/plank/plank-host-state
/usr/libexec/plank/plank-display-prepare
/usr/share/licenses/plank-host/LICENSE-Kyber-AGPLv3
/usr/share/licenses/plank-host/LICENSE-Kyber-Notice
/usr/lib/systemd/system/plank-host.service
/usr/lib/systemd/system/plank-display-prepare.service
/etc/plank/host.conf
/usr/share/plank/host.conf.default
/etc/logrotate.d/plank-host
/etc/pam.d/plank-host
/usr/lib/udev/rules.d/70-plank-host-wacom.rules
/usr/share/X11/xorg.conf.d/90-plank-virtual-wacom.conf
/usr/share/plank/display/virtual-1.edid
/usr/share/plank/display/virtual-2.edid
"""
LOG_DIRECTORY = '/var/log/plank drwx------ root root flags='
ACTIVE_CONFIG = '/etc/plank/host.conf -rw-r--r-- root root flags=cn'
FACTORY_CONFIG = '/usr/share/plank/host.conf.default -rw-r--r-- root root flags='


class HostRpmManifestTests(unittest.TestCase):
    def check_manifest(self, files=FILES, log_directory=LOG_DIRECTORY,
                       requires='kmod', recommends='', active=ACTIVE_CONFIG, factory=FACTORY_CONFIG):
        script = (ROOT / 'scripts/package/build-host-rpm.sh').read_text()
        gate = script[script.index('rpm -qpl "$rpm_file" >/dev/null'):
                      script.index('# RPM\'s normal debug stripping')]
        # Replace only external package inspection, then execute the actual
        # production assertions, including pipefail and all required files.
        setup = '''set -euo pipefail
rpm_file=fixture.rpm
build_dir=fixture
package_version=fixture
rpm() {
  case "$1" in
    -qpl) printf '%s' "$TEST_RPM_FILES" ;;
    -qpR) printf '%s\\n' 'libX11.so.6()(64bit)' 'logrotate' ;;
    -qp) if [[ $3 == *FILENAMES* ]]; then printf '%s\\n' "$TEST_RPM_FILE_METADATA"; fi
         if [[ $3 == *REQUIRENAME* ]]; then printf '%s\\n' "$TEST_REQUIRES"; fi
         if [[ $3 == *RECOMMENDNAME* ]]; then printf '%s\\n' "$TEST_RECOMMENDS"; fi ;;
    *) return 2 ;;
  esac
}
readelf() { printf '%s\\n' 'Shared library: libX11.so.6'; }
'''
        return subprocess.run(['bash', '-c', setup + gate],
                              env={**os.environ, 'TEST_RPM_FILES': files,
                                   'TEST_RPM_FILE_METADATA': '\n'.join((log_directory, active, factory)),
                                   'TEST_REQUIRES': requires, 'TEST_RECOMMENDS': recommends},
                              text=True, capture_output=True)

    def test_current_payload_without_retired_assets_passes(self):
        result = self.check_manifest()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('host_rpm_manifest_gate=pass', result.stdout)

    def test_retired_assets_are_rejected(self):
        for path in ('/usr/share/plank/desktop.png',
                     '/usr/share/plank/shaders/opengl/Scene.frag',
                     '/usr/share/plank/web/index.html',
                     '/usr/share/plank/apps.json'):
            with self.subTest(path=path):
                self.assertNotEqual(self.check_manifest(FILES + path + '\n').returncode, 0)

    def test_missing_edid_and_extra_edid_are_rejected(self):
        self.assertNotEqual(self.check_manifest(FILES.replace(
            '/usr/share/plank/display/virtual-2.edid\n', '')).returncode, 0)
        self.assertNotEqual(self.check_manifest(
            FILES + '/usr/share/plank/display/virtual-3.edid\n').returncode, 0)

    def test_private_log_directory_is_required(self):
        self.assertNotEqual(self.check_manifest(log_directory='').returncode, 0)
        self.assertNotEqual(self.check_manifest(
            log_directory=LOG_DIRECTORY.replace('drwx------', 'drwxr-xr-x')).returncode, 0)

    def test_only_active_configuration_is_preserved(self):
        for active in ('', ACTIVE_CONFIG.removesuffix('n'), ACTIVE_CONFIG.removesuffix('cn')):
            with self.subTest(active=active):
                self.assertNotEqual(self.check_manifest(active=active).returncode, 0)
        for factory in ('', FACTORY_CONFIG + 'cn', FACTORY_CONFIG.replace('-rw-r--r--', '-rw-rw-rw-')):
            with self.subTest(factory=factory):
                self.assertNotEqual(self.check_manifest(factory=factory).returncode, 0)

    def test_vendor_driver_is_never_installed_as_a_dependency(self):
        for dependencies in ({'requires': 'kmod-usbip'}, {'recommends': 'kmod-usbip'},
                             {'requires': '(kmod-usbip if kernel-core)'}):
            with self.subTest(dependencies=dependencies):
                result = self.check_manifest(**dependencies)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('optional Tangent kernel driver', result.stderr)

    def test_host_leaves_driver_and_repo_files_to_elrepo(self):
        for path in ('/usr/lib/modules/kernel/extra/plank/vhci-hcd.ko.xz',
                     '/etc/yum.repos.d/elrepo.repo', '/etc/depmod.d/kmod-usbip.conf'):
            with self.subTest(path=path):
                self.assertNotEqual(self.check_manifest(FILES + path + '\n').returncode, 0)


if __name__ == '__main__':
    unittest.main()
