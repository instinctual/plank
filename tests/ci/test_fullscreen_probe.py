"""Probe isolation/wiring checks; not a replacement for AppKit live testing."""
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class FullscreenProbeTests(unittest.TestCase):
    def test_probe_does_not_change_product_or_system_state(self):
        source = (ROOT/'probes/macos/fullscreen-window.m').read_text()
        for forbidden in ('CGDisplaySetDisplayMode', 'CGEventPost', 'method_exchangeImplementations',
                          'setPresentationOptions', 'NSClassFromString', 'CGRequestScreenCaptureAccess'):
            self.assertNotIn(forbidden, source)
        self.assertIn('toggleFullScreen:sender', source)
        self.assertIn('self.fullPanelConstraint && self.fullscreenIntent', source)
        self.assertIn('return bypass ? frame : normal', source)
        self.assertIn('frame-matches-panel', source)
        self.assertIn('O_EXCL | O_NOFOLLOW, 0600', source)
        timer = source.split('scheduledTimerWithTimeInterval:')[1].split('}];')[0]
        self.assertNotIn('setFrame', timer)
        self.assertIn('snapshot:', timer)

    def test_package_has_independent_identity_and_distribution_gates(self):
        script = ROOT/'scripts/package/build-macos-fullscreen-probe.sh'
        subprocess.run(['bash', '-n', str(script)], check=True)
        source = script.read_text()
        for required in ('la.instinctual.plank.fullscreen-probe', '-mmacosx-version-min=27.0',
                         'NSPrefersDisplaySafeAreaCompatibilityMode=False',
                         'codesign --verify --deep --strict', 'notarytool submit',
                         'stapler validate', 'spctl --assess', "functional_validation='not-recorded'"):
            self.assertIn(required, source)
        for forbidden in ('bootstrap-macos-client-deps', 'sudo ', 'launchctl ', 'submodule update'):
            self.assertNotIn(forbidden, source)

    def test_probe_is_excluded_from_hosted_builds(self):
        for path in ('scripts/ci/dispatch.sh', '.github/workflows/build.yml'):
            source = (ROOT / path).read_text()
            self.assertNotIn('macos-fullscreen-probe', source)
            self.assertNotIn('fullscreen-window.m', source)


if __name__ == '__main__':
    unittest.main()
