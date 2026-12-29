import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
LOCAL = ROOT / 'scripts/build/local'
incremental = runpy.run_path(str(LOCAL / 'incremental.py'))
collect = runpy.run_path(str(LOCAL / 'collect.py'))['collect']


class LocalBuilderTests(unittest.TestCase):
    def test_fast_path_only_for_existing_sources_in_the_right_product(self):
        accepts = incremental['eligible']
        self.assertTrue(accepts('linux-client', 'M\tapps/client/app/gui/PcView.qml\n'))
        self.assertTrue(accepts('macos-client', 'M\tapps/client/app/gui/PcView.qml\nM\tapps/client/app/metal.mm'))
        self.assertFalse(accepts('linux-client', 'M\tapps/client/app/metal.mm'))
        self.assertFalse(accepts('macos-client', 'A\tapps/client/app/metal.mm'))
        self.assertFalse(accepts('macos-client', 'M\tapps/client/app/Info.plist'))
        self.assertFalse(accepts('macos-client', 'M\tapps/client/app/qt.pri'))
        self.assertFalse(accepts('macos-client', 'M\tpackaging/VERSION'))
        self.assertTrue(accepts('linux-host', 'M\tapps/host/linux/src/video.cpp\n'))
        self.assertTrue(accepts('linux-client', 'M\tHANDOFF.md\nA\tdocs/development/test.md'))
        self.assertFalse(accepts('linux-client', 'M\tapps/client/app/res/changelog.md'))
        for change in ['A\tapps/client/app/new.cpp', 'D\tapps/client/app/old.h',
                       'M\tapps/client/app/app.pro', 'M\tpackaging/VERSION',
                       'M\tapps/host/linux/src/video.cpp', 'M\tscripts/ci/build.sh',
                       'M\tprotocol/plank-transport/src/native.rs', 'invalid']:
            with self.subTest(change=change):
                self.assertFalse(accepts('linux-client', 'M\tapps/client/app/file.cpp\n' + change))

    def test_toolchain_or_missing_commit_forces_full_development_checks(self):
        with tempfile.TemporaryDirectory() as d:
            stamp = Path(d) / 'success'
            reuse = incremental['reusable']
            self.assertFalse(reuse('linux-client', stamp, 'A'))
            stamp.write_text('0' * 40 + ' A')
            self.assertFalse(reuse('linux-client', stamp, 'B'))
            stamp.write_text('not-a-commit A')
            self.assertFalse(reuse('linux-client', stamp, 'A'))

    def test_mac_reuse_requires_the_previous_worktree_and_its_own_stamp(self):
        with tempfile.TemporaryDirectory() as directory:
            reuse = incremental['reusable']
            revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
            stamp = Path(directory) / 'last-success'
            stamp.write_text(revision + ' tools')
            self.assertFalse(reuse('macos-client', stamp, 'tools'))
            self.assertFalse(reuse('macos-client', stamp, 'tools', '0' * 40))
            self.assertFalse(reuse('macos-client', stamp, 'other', revision))
            self.assertTrue(reuse('macos-client', stamp, 'tools', revision))
            link = stamp.with_name('other')
            link.symlink_to(stamp)
            self.assertFalse(reuse('macos-client', link, 'tools', revision))

    def test_collector_requires_the_selected_commit_and_package_directory(self):
        with tempfile.TemporaryDirectory() as d:
            import json
            root = Path(d)
            folder = root / 'packages/candidates/test'
            folder.mkdir(parents=True)
            record = {'source_commit': 'one', 'platform': 'linux',
                      'validation': {'package': 'passed'}, 'path': '../untrusted.deb'}
            (folder / 'manifest.json').write_text(json.dumps({'branch': 'feature', 'packages': [record]}))
            (folder.parent / 'untrusted.deb').touch()
            with self.assertRaisesRegex(ValueError, 'provenance'):
                collect(root, root, 'feature', 'other')
            with self.assertRaisesRegex(ValueError, 'location'):
                collect(root, root, 'feature', 'one')

    def test_no_public_workflow_can_start_internal_jobs(self):
        for workflow in (ROOT / '.github/workflows').glob('*.y*ml'):
            source = workflow.read_text()
            for internal in ('scripts/build/local-linux.sh', 'scripts/build/local-apple.sh', 'self-hosted'):
                self.assertNotIn(internal, source, workflow)
        hosted = (ROOT / '.github/workflows/build.yml').read_text()
        for product in ('linux-host', 'linux-client'):
            condition = hosted.split('  ' + product + ':\n', 1)[1].splitlines()[0]
            expected = "if: ${{ inputs.product == 'all' || inputs.product == '%s' }}" % product
            self.assertEqual(condition.strip(), expected)

    def test_invalid_invocations_exit_before_provisioning(self):
        script = ROOT / 'scripts/build/local-linux.sh'
        for args in (('relay-arm64', 'dev'), ('unknown',), ('client', 'deploy'), ('client', 'release')):
            run = subprocess.run(['bash', str(script), *args], capture_output=True,
                                 env={'PATH': os.environ['PATH'], 'GITHUB_ACTIONS': 'true'})
            self.assertEqual(run.returncode, 2)

    def test_scripts_parse(self):
        for path in [*LOCAL.glob('*.sh'), ROOT / 'scripts/build/local-linux.sh',
                     ROOT / 'scripts/ci/test-relay-deb.sh']:
            subprocess.run(['bash', '-n', path], check=True)
