from pathlib import Path
import importlib.util
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class QtSessionWorkflowTests(unittest.TestCase):
    def test_ordinary_package_owns_duplicated_component_checks(self):
        session = (ROOT / 'scripts/ci/test-qt-session.sh').read_text()
        components = (ROOT / 'scripts/test/run-qt-session-tests.sh').read_text()
        package = (ROOT / 'scripts/build/build-client-package-binaries.sh').read_text()
        self.assertEqual(session.count('run-qt-session-tests.sh --with-package'), 1)
        self.assertIn('PLANK_QT_SESSION_SANITIZERS:-0} == 1', components)
        for fixture in ('clientidentity.pro', 'client-hardware-formats.cpp'):
            self.assertIn(fixture, components)
            self.assertIn(fixture, package)
        for script in (components, package):
            self.assertEqual(script.count('./clientidentity'), 1)
            self.assertNotIn('for variant in production qt', script)
        for suite in ('clientidentity', 'qtsystemproperties'):
            project = (ROOT / f'apps/client/tests/{suite}/{suite}.pro').read_text()
            self.assertNotIn('PLANK_QT_SESSION', project)
        self.assertNotIn('mktemp -d --tmpdir plank-client-bookmark', package)
        self.assertIn('package build directory is not empty', package)

    @unittest.skipUnless(shutil.which('timeout') and shutil.which('bash'), 'GNU timeout and Bash required')
    def test_all_launcher_profiles_run_and_a_failed_child_fails_the_batch(self):
        session = (ROOT / 'scripts/ci/test-qt-session.sh').read_text()
        batch = session[session.index('plank_launcher_layout()'):session.index('wayland_launcher()')] + '\noffscreen_layouts\n'
        for fail in ('', '1.25', 'headless', 'ultrawide'):
            with self.subTest(fail=fail), tempfile.TemporaryDirectory() as work:
                launcher = Path(work) / 'client-build/app/plank-client'
                launcher.parent.mkdir(parents=True)
                launcher.write_text('''#!/bin/bash
set -eu
layout=${PLANK_UI_REPORT##*/navigation-}
echo "$XDG_RUNTIME_DIR" > "$PLANK_UI_REPORT/runtime"
[[ $layout != "$FAIL" ]] || exit 7
case "$layout" in
  headless) file=bookmark-headless.png ;;
  ultrawide) file=workstations-two-bookmarks.png ;;
  *) file=preferences-4.png ;;
esac
echo fixture > "$PLANK_UI_REPORT/$file"
''')
                launcher.chmod(0o700)
                env = dict(os.environ, PLANK_WORK_ROOT=work, PLANK_SOURCE_ROOT=work, FAIL=fail,
                           desktop='desktop', ultrawide='wide', reports=work, navigation='')
                result = subprocess.run(['bash', '-euc', batch], env=env, capture_output=True, text=True)
                self.assertEqual(result.returncode == 0, not fail, result.stderr)
                profiles = {file.read_text().strip() for file in Path(work).glob('navigation-*/runtime')}
                self.assertEqual(len(profiles), 5)
                self.assertTrue(all(not Path(path).exists() for path in profiles))

    def test_runner_package_install_and_parallel_coverage(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        self.assertEqual(workflow.count('SYSTEMD_OFFLINE=1'), 1)
        self.assertIn('sudo env SYSTEMD_OFFLINE=1 apt-get install', workflow)
        session = (ROOT / 'scripts/ci/test-qt-session.sh').read_text()
        package = (ROOT / 'scripts/build/build-client-package-binaries.sh').read_text()
        self.assertEqual(session.count('scripts/test/test-linux-wacom.sh'), 1)
        self.assertEqual(package.count('scripts/test/test-linux-wacom.sh'), 1)
        self.assertIn('wait "$scale_pid" || status=$?', session)
        self.assertIn('PLANK_QT_UI_REPORT_DIR="$reports/wayland-125"', session)
        self.assertIn('plank_parallel_tests "$reports/launcher-jobs" offscreen_layouts wayland_launcher', session)
        self.assertIn('plank_parallel_tests "$preview_build/checks" display_lease display_retirement https_auth',
                      (ROOT / 'scripts/test/build-macos-preview.sh').read_text())

    def test_launcher_smoke_requires_the_bookmark_page(self):
        spec = importlib.util.spec_from_file_location('launcher_smoke', ROOT / 'scripts/test/smoke-qt-client.py')
        smoke = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(smoke)
        window_ready = 'Qt launcher ready; decoder qualification deferred to the stream surface\n'
        healthy = 'PLANK bookmark page ready\n' + window_ready
        smoke.validate_launcher_log(healthy)
        for invalid in ('', window_ready,
                        window_ready + 'QQmlComponent: Component is not ready\n',
                        healthy + 'qrc:/gui/PcView.qml:482 Property value set multiple times\n',
                        healthy + 'QML StackView: initialItem: failed to create page\n',
                        healthy + 'QML StackView: pop: failed to create page\n'):
            with self.subTest(log=invalid), self.assertRaises(RuntimeError):
                smoke.validate_launcher_log(invalid)

    def test_ordinary_client_runs_qt_qualification_without_credentials(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        job = workflow.split('  linux-client:\n')[1].split('  macos:\n')[0]
        self.assertIn("inputs.product == 'all' || inputs.product == 'linux-client'", job)
        self.assertNotIn('linux-client-qt', workflow)
        self.assertIn('runs-on: ubuntu-26.04', job)
        self.assertIn('needs: policy', job)
        self.assertIn('product: linux-client', job)
        self.assertIn('scripts/ci/bootstrap.sh linux-client', job)
        self.assertIn('scripts/ci/build.sh linux-client', job)
        self.assertIn('gnome-shell dbus-x11 pipewire wireplumber', job)
        self.assertIn('qt-session-reports/', job)
        for forbidden in ('self-hosted', 'secrets.', 'environment:'):
            self.assertNotIn(forbidden, job)
        client = (ROOT / 'scripts/ci/build.sh').read_text().split('  linux-client)')[1].split('  macos-host)')[0]
        development, package = client.split('    else\n')
        self.assertIn('build-client-package-binaries.sh" --development', development)
        self.assertNotIn('build-client-deb.sh', development)
        self.assertIn('scripts/ci/test-qt-session.sh', package)
        self.assertNotIn('build-client-package-binaries.sh', package)
        self.assertIn('client-build/app/$client_package', package)
        self.assertIn('scripts/package/build-client-deb.sh', package)
        self.assertIn('export PLANK_PACKAGE_VALIDATION_LEVEL=full',
                      (ROOT / 'scripts/ci/build.sh').read_text())
        self.assertLess(package.index('scripts/ci/test-qt-session.sh'),
                        package.index('PLANK_PACKAGE_VALIDATION_LEVEL=quick'))
        self.assertLess(package.index('PLANK_PACKAGE_VALIDATION_LEVEL=quick'),
                        package.index('scripts/package/build-client-deb.sh'))

    def test_keeps_qualification_and_runtime_gates(self):
        script = (ROOT / 'scripts/ci/test-qt-session.sh').read_text()
        for gate in ('GITHUB_ACTIONS', 'ubuntu:26.04', '6.10.2',
                     'test-client-qt-package.py', 'run-qt-session-tests.sh',
                     'run-qt-session-compositor.sh', 'QT_SCALE_FACTOR=1.25',
                     'PLANK_QT_SESSION_SANITIZERS=1', 'detect_leaks=1', 'halt_on_error=1',
                     'PLANK_WACOM_SANITIZERS=1', 'scripts/test/test-linux-wacom.sh',
                     'wacom-asan.log',
                     'build-client-package-binaries.sh', 'package-upgrade.log',
                     'VK_DRIVER_FILES', 'LIBGL_ALWAYS_SOFTWARE=1',
                     'PLANK_QT_CLIENT_BINARY', 'PLANK_QT_LAUNCHER_REPORTS',
                     'hardware_acceptance=not-performed'):
            self.assertIn(gate, script)
        self.assertNotIn('build-client-deb.sh', script)
        self.assertEqual(script.count('bash scripts/build/build-client-package-binaries.sh'), 1)
        self.assertNotIn('baseline-client-build', script)
        self.assertNotIn('qt-runtime-build', script)
        self.assertIn('test -f app/release/pipewire.o', script)
        self.assertIn('test ! -f app/release/sdlaud.o', script)
        runner = (ROOT / 'scripts/test/run-qt-session-tests.sh').read_text()
        self.assertIn('qtsoftwarevideo.pro', runner)
        self.assertIn('pipewireaudio.pro', runner)
        self.assertIn('run-qt-pipewire-test.sh', runner)
        self.assertIn('timeout 120 ./qtsoftwarevideo', runner)
        self.assertIn('qtsystemproperties.pro', runner)
        self.assertIn('QT_SCALE_FACTOR=1.25 ./qtsystemproperties', runner)
        smoke = (ROOT / 'scripts/test/smoke-qt-client.py').read_text()
        self.assertIn("['ldd', str(args.binary.resolve())]", smoke)
        self.assertIn("Client still depends on SDL", smoke)
        self.assertIn('process.terminate()', smoke)
        self.assertIn('process.wait(timeout=20)', smoke)

    def test_audio_daemon_is_isolated(self):
        runner = (ROOT / 'scripts/test/run-qt-pipewire-test.sh').read_text()
        for required in ('GITHUB_ACTIONS', 'mktemp -d', 'XDG_RUNTIME_DIR',
                         'XDG_CONFIG_HOME', 'XDG_STATE_HOME', 'dbus-run-session',
                         'server_pid', 'manager_pid', 'timeout 30', 'realPipeWirePlayback'):
            self.assertIn(required, runner)
        for forbidden in ('systemctl', 'sudo', '/home/', 'ssh '):
            self.assertNotIn(forbidden, runner)
        config = (ROOT / 'tests/audio/qt-pipewire.conf').read_text()
        self.assertIn('support.null-audio-sink', config)
        self.assertIn('default.clock.quantum = 1024', config)

    def test_bitrate_gate_distinguishes_session_ui_from_global_preferences(self):
        script = (ROOT / 'scripts/build/build-client-package-binaries.sh').read_text()
        # Execute the real gate, not a second implementation of its patterns.
        gate = script.split('# Global preferences must not own bitrate;')[1].split("if rg -n 'NVENC")[0]
        gate = gate[gate.index('\nif rg '):]
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory)
            for path in ('settings', 'streaming/qt', 'cli'):
                (source / 'app' / path).mkdir(parents=True)
            settings = source / 'app/settings/streamingpreferences.h'
            settings.write_text('// no global bitrate\n')
            (source / 'app/streaming/qt/sessionwindow.h').write_text(
                'Q_PROPERTY(int bitrateKbps READ bitrateKbps WRITE setBitrateKbps NOTIFY bitrateChanged)\n')
            def check():
                return subprocess.run(['bash', '-c', 'set -euo pipefail; source_dir=$1\n' + gate,
                                       'gate-test', str(source)], text=True, capture_output=True)
            self.assertEqual(check().returncode, 0)
            for token in ('Q_PROPERTY(int bitrateKbps MEMBER bitrateKbps)',
                          'Q_PROPERTY(int rate READ bitrateKbps MEMBER bitrateKbps)',
                          '#define SER_BITRATE "bitrate"',
                          'getDefaultBitrate()', 'StreamingPreferences.bitrateKbps',
                          'm_Preferences.bitrateKbps', 'preferences->bitrateKbps'):
                with self.subTest(token=token):
                    settings.write_text(token + '\n')
                    self.assertEqual(check().returncode, 1)
            settings.write_text('// no global bitrate\n')
            for token in ('plank-bitrate-kbps', 'addValueOption("bitrate")'):
                with self.subTest(token=token):
                    (source / 'app/cli/start.cpp').write_text(token + '\n')
                    self.assertEqual(check().returncode, 1)

    def test_session_fixtures_use_production_style(self):
        style = (ROOT / 'apps/client/app/gui/plankquickstyle.h').read_text()
        for required in ('QQuickStyle::setStyle(QStringLiteral("Material"))',
                         '"QT_QUICK_CONTROLS_MATERIAL_THEME", "Dark"',
                         '"QT_QUICK_CONTROLS_MATERIAL_VARIANT", "Dense"',
                         '"QT_QUICK_CONTROLS_MATERIAL_ACCENT", "#9ad4ff"'):
            self.assertIn(required, style)
        # Each session test must initialize the shared style before Qt can
        # choose native controls that do not support our custom indicators.
        for path in ('probes/qt-session/main.cpp',
                     'apps/client/tests/qtsession/test_qtsession.cpp',
                     'apps/client/tests/macqtsession/test_macqtsession.cpp',
                     'apps/client/tests/macqtwindow/test_macqtwindow.mm'):
            with self.subTest(path=path):
                source = (ROOT / path).read_text()
                self.assertLess(source.index('applyPlankQuickStyle();'),
                                source.index('QGuiApplication app('))
        app = (ROOT / 'apps/client/app/main.cpp').read_text()
        self.assertLess(app.index('applyPlankQuickStyle();'), app.index('QQmlApplicationEngine engine;'))

    def test_wacom_suspend_gate_keeps_non_destructive_recovery(self):
        script = (ROOT / 'scripts/build/build-client-package-binaries.sh').read_text()
        start = script.index('for required_raw_hid_token in \\\n  LI_FF_RAW_HID_FOCUS_SUSPEND')
        end = script.index('echo "client_raw_hid_focus_suspend_gate=pass"', start)
        gate = script[start:end]
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory)
            inputs = source / 'app/streaming/input'
            inputs.mkdir(parents=True)
            qt = source / 'app/streaming/qt'
            qt.mkdir(parents=True)
            (qt / 'sessioninput.cpp').write_text('LI_FF_RAW_HID_FOCUS_SUSPEND\n')
            (qt / 'sessionruntime.cpp').write_text('')
            (inputs / 'linuxrawwacom.h').write_text('void suspendForwarding();\n')
            adapter = inputs / 'linuxrawwacom.cpp'
            valid = ('void LinuxRawWacomInput::setActive(bool active) {\n'
                     '    if (!active) { suspendForwarding(); }\n}\n'
                     'void LinuxRawWacomInput::suspendForwarding() {\n'
                     '    sendFrame(PLANK_RAW_HID_SUSPEND, 0, 0, nullptr, 0);\n}\n')
            def check(contents):
                adapter.write_text(contents)
                return subprocess.run(['bash', '-c', 'set -euo pipefail; source_dir=$1\n' + gate,
                                       'gate-test', str(source)], text=True, capture_output=True)
            self.assertEqual(check(valid).returncode, 0)
            self.assertEqual(check(valid.replace('if (!active)', 'if (active)')).returncode, 1)
            self.assertEqual(check(valid.replace('PLANK_RAW_HID_SUSPEND',
                                                 'PLANK_RAW_HID_DETACH')).returncode, 1)
            self.assertEqual(check(valid + 'sendFrame(PLANK_RAW_HID_DETACH, 0, 0, nullptr, 0);\n')
                             .returncode, 1)


if __name__ == '__main__':
    unittest.main()
