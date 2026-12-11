"""Keep standalone Host checks aligned with the production-source test build."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class HostSourceGateTests(unittest.TestCase):
    def test_host_input_gate_exercises_reservation_and_uhid_lifetimes(self):
        build = (ROOT / 'scripts/ci/test-linux-host-input.sh').read_text()
        fixture = (ROOT / 'tests/input/linux-recovery/CMakeLists.txt').read_text()
        self.assertIn('"$root/tests/input/linux-recovery"', build)
        self.assertIn('"$fixture_build/input-recovery"', build)
        self.assertIn('"${HOST}/src/process.cpp"', fixture)
        self.assertIn('-Wl,--wrap=open', fixture)
        self.assertIn('HEAD:apps/host/linux/third-party/googletest', fixture)
        self.assertIn('diff --quiet HEAD -- third-party/libvirtualhid', fixture)
        self.assertIn('virtualhid-linux-tests', build)
        self.assertNotIn('libdisplaydevice', fixture)

    def test_host_input_fixture_links_header_only_boost_dependencies(self):
        build = (ROOT / 'scripts/ci/test-linux-host-input.sh').read_text()
        fixture = (ROOT / 'tests/input/linux-recovery/CMakeLists.txt').read_text()
        links = re.search(r'target_link_libraries\(input-recovery\s+PRIVATE\s+(.*?)\)',
                          fixture, re.DOTALL).group(1).split()
        for dependency in ('Boost::asio', 'Boost::endian', 'Boost::format'):
            with self.subTest(dependency=dependency):
                self.assertIn(dependency, links)
        self.assertIn("'/usr/(local/)?include/boost/'", build)
        self.assertIn('"$fixture_build/CMakeFiles/input-recovery.dir"', build)

    def test_host_components_run_before_the_full_package_build(self):
        build = (ROOT / 'scripts/ci/build.sh').read_text()
        self.assertLess(build.index('scripts/ci/test-linux-host-input.sh'),
                        build.index('scripts/package/build-host-rpm.sh'))
        component = (ROOT / 'scripts/ci/test-linux-host-input.sh').read_text()
        self.assertNotIn('CMakeCache.txt', component)
        self.assertIn('PLANK_HOST_FFMPEG_ROOT', component)

    def test_macos_microphone_consumers_link_the_signing_requirement(self):
        for name in ('scripts/build/build-macos-host.sh',
                     'scripts/test/build-macos-preview.sh',
                     'scripts/test/build-macos-native-video.sh'):
            with self.subTest(script=name):
                build = (ROOT / name).read_text()
                self.assertIn('apps/host/macos/media/microphone-session.m', build)
                self.assertIn('apps/host/macos/session/agent-registry.m', build)

    def test_pam_channel_gate_uses_the_pam_suite_language_standard(self):
        suite = (ROOT / 'tests/session/pam/CMakeLists.txt').read_text()
        standard = re.search(r'set\(CMAKE_CXX_STANDARD (\d+)\)', suite).group(1)
        build = (ROOT / 'scripts/build/build-host-package-binaries.sh').read_text()
        command = build.split('"$repo_dir/tests/session/test-pam-broker-channel.cpp"', 1)[0]
        command = command.rsplit('/opt/rh/gcc-toolset-14/root/usr/bin/g++', 1)[1]
        self.assertEqual(re.findall(r'-std=c\+\+(\d+)', command), [standard])


if __name__ == '__main__':
    unittest.main()
