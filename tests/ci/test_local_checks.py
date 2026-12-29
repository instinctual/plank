"""Safety, scope and routing of the operator-invoked local build commands."""
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
runner = runpy.run_path(str(ROOT / 'scripts/build/local-checks.py'))
collect = runpy.run_path(str(ROOT / 'scripts/build/local/collect.py'))['collect']
select = runner['affected']


class LocalChecks(unittest.TestCase):
    def test_hosted_entry_points_require_manual_dispatch(self):
        workflows = list((ROOT / '.github/workflows').glob('*.yml'))
        self.assertTrue(workflows)
        for path in workflows:
            body = path.read_text().split('\non:\n', 1)[1]
            body = re.split(r'(?m)^[^\s#]', body, maxsplit=1)[0]
            triggers = set(re.findall(r'(?m)^  ([a-z0-9_]+):', body))
            expected = {'workflow_dispatch'}
            if path.name == 'dependency-qualification.yml':
                expected.add('workflow_call')
            self.assertEqual(triggers, expected, path)
        self.assertFalse((ROOT / '.github/dependabot.yml').exists())

    def test_change_selection(self):
        self.assertEqual(select(['README.md', 'docs/development/build/local-linux.md']), set())
        self.assertEqual(select(['apps/client/app/gui/Bookmark.qml']), {'linux-client', 'macos-client'})
        self.assertEqual(select(['apps/apple-client/visionos-native/Sources/Launcher.swift']), {'vision'})
        self.assertEqual(select(['apps/apple-client/shared/Test.swift']), set(runner['NATIVE']))
        self.assertEqual(select(['apps/apple-client/visionos-native/PrivacyInfo.xcprivacy']), set(runner['NATIVE']))
        self.assertIn('pilot', select(['apps/apple-client/visionos-native/Branding/plank-logo.png']))
        self.assertEqual(select(['apps/avp-relay/apple/NOTICE.md']), {'relay'})
        self.assertEqual(select(['apps/avp-relay/docs/linux-ble-package.md']), set(runner['RELAYS']))
        self.assertEqual(select(['apps/avp-relay/drawing/vendor/plank-client/VENDOR.md']), set(runner['RELAYS']))
        self.assertEqual(select(['apps/avp-relay/setup/View.swift']), {'relay'})
        self.assertIn('relay-arm64', select(['scripts/build/local/arm64.sh']))
        for script in ('local-linux.sh', 'local/prepare-image.sh', 'local/extra-linux-image.sh'):
            self.assertTrue(set(runner['RELAYS']).issubset(select(['scripts/build/' + script])))
        self.assertTrue(set(runner['NATIVE']).issubset(select(['apps/avp-relay/shared/registration/proof.c'])))
        self.assertIn('clipboard', select(['apps/host/linux/src/stream.cpp']))
        self.assertIn('transport', select(['scripts/test/test-metrics-telegraf.py']))
        all_jobs = set(runner['MAC'] + runner['LINUX'])
        self.assertEqual(select(['packaging/VERSION']), all_jobs)
        self.assertEqual(select(['apps/client/app/streaming/input/linuxwacom.cpp']), {'linux-client'})
        for f in ('input/macrawwacom.cpp', 'input/linuxrawwacom.h', 'video/ffmpeg-testframes.h'):
            self.assertTrue(set(runner['NATIVE']).issubset(select(['apps/client/app/streaming/' + f])))

    def test_no_install_delivery_or_live_dependency_lookup(self):
        for full in (False, True):
            for product in runner['MAC'] + runner['LINUX']:
                cmd = runner['command'](product, full)
                self.assertFalse(set(cmd).intersection({'--sign', '--archive', 'release', 'candidate', 'gh'}))
                self.assertNotIn('check-dependencies.py', ' '.join(cmd))
            for cmd in runner['policy']('a', 'b'):
                self.assertNotIn('scripts/maintenance/check-dependencies.py', cmd)
        self.assertEqual(runner['command']('linux-client', True)[-1], 'verify')
        self.assertEqual(runner['command']('macos-client', False)[-1], 'client')
        self.assertEqual(runner['command']('relay', True)[-1], '--verify')
        self.assertEqual(runner['command']('relay-amd64', False)[-1], 'verify')

    def test_revision_cannot_change_while_building(self):
        with patch.dict(runner['run_group'].__globals__, git=unittest.mock.Mock(side_effect=['a', '', 'b'])), \
                patch.object(subprocess, 'run', return_value=subprocess.CompletedProcess([], 0)) as build:
            with self.assertRaisesRegex(RuntimeError, 'Source changed'):
                runner['run_group'](['linux-host'], 'a', False)
        self.assertEqual(build.call_args.kwargs['env']['PLANK_CHECK_COMMIT'], 'a')

    def test_partial_verification_cannot_publish_or_sign(self):
        for args in (('client','release','--quick'), ('host','candidate','--quick'),
                     ('relay-amd64','candidate','--quick'), ('client','verify','--quick')):
            result = subprocess.run(['bash', 'scripts/build/local-linux.sh', *args], cwd=ROOT,
                                    env={'PATH': os.environ['PATH']}, capture_output=True)
            self.assertEqual(result.returncode, 2)
        for args in (('host','--archive','123.1'),('both','--verify'),('vision','--archive','0.1'),
                     ('vision','--archive','1.1;'),('relay','--verify','--sign'), ('client','--fetch-archive'),
                     ('vision','--fetch-archive','20.1','0'*40,'../branch'),
                     ('vision','--fetch-archive','20.1','HEAD','main')):
            result = subprocess.run(['bash', 'scripts/build/local-apple.sh', *args], cwd=ROOT,
                                    env={'PATH': os.environ['PATH']}, capture_output=True)
            self.assertEqual(result.returncode, 2)
        for key, value in (('PLANK_MACOS_HOST_MIN_OS','27.0'),('PLANK_MACOS_DISTRIBUTION','1'),
                           ('PLANK_MACOS_INSTALLER_IDENTITY','fixture'),('PLANK_MACOS_SIGNING_IDENTITY','fixture'),
                           ('PLANK_MACOS_APP_PROVISION_PROFILE','fixture'),('PLANK_ASC_PRIVATE_KEY','fixture')):
            env = dict(PATH=os.environ['PATH'], PLANK_LOCAL_APPLE='macos-host',
                       PLANK_BUILD_BRANCH='local-verification', PLANK_LOCAL_VERIFY='1')
            env[key] = value
            cmd = 'uname() { echo Darwin; }; set -- macos-host; source scripts/ci/build.sh'
            self.assertEqual(subprocess.run(['bash', '-c', cmd], cwd=ROOT, env=env,
                                            capture_output=True).returncode, 2)

    def test_quick_collection_has_its_own_revision_and_digest(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            folder = base / 'packages/candidates/1.0-demo'
            (folder / 'linux').mkdir(parents=True)
            (folder / 'linux/test.deb').write_bytes(b'fixture')
            record = dict(source_commit='1'*40, sha256='2'*64, product='client', platform='linux',
                          path='linux/test.deb', validation={'package':'passed'},
                          architecture='amd64', target_os='ubuntu-26.04')
            def invoke(args, **kwargs):
                output = Path(args[args.index('--output-root')+1])
                output.mkdir(parents=True)
            with patch.object(subprocess,'run', side_effect=invoke):
                for digest in ('2','3'):
                    record['sha256'] = digest * 64
                    (folder / 'manifest.json').write_text(json.dumps(dict(
                        branch='demo',channel='candidates',packages=[record])))
                    collect(base, base, 'demo', '1'*40, '1')
            receipts = list((base/'artifacts/packages/runs').glob('quick-*/QUICK-CANDIDATE.txt'))
            self.assertEqual(len(receipts), 2)
            self.assertTrue(all('Full' in p.read_text() or 'fully verified' in p.read_text() for p in receipts))
