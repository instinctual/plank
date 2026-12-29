"""Keep Developer ID signing outside Actions."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / '.github/workflows'


class SigningTests(unittest.TestCase):
    def test_github_cannot_request_or_provision_desktop_signing(self):
        self.assertFalse((ROOT / 'scripts/ci/sign-macos.py').exists())
        self.assertFalse((WORKFLOWS / 'sign-macos.yml').exists())
        for folder in (WORKFLOWS, ROOT / '.github/actions'):
            for path in folder.rglob('*.y*ml'):
                source = path.read_text()
                for forbidden in ('macos-signing', 'macos-signed', 'sign-macos.py', 'apple-sign.sh',
                                  'PLANK_LOCAL_SIGNING', 'PLANK_CI_SIGNED', 'PLANK_DEVELOPER_ID_',
                                  'PLANK_APPLE_ID', 'PLANK_APPLE_APP_PASSWORD', 'PLANK_NOTARY_',
                                  'PLANK_MACOS_HOST_PROVISION_PROFILE', 'PLANK_MACOS_TEAM_ID'):
                    self.assertNotIn(forbidden, source, path)
        workflow = (WORKFLOWS / 'build.yml').read_text()
        self.assertNotRegex(workflow, r'(?m)^\s+signed:')
        self.assertNotIn('inputs.signed', workflow)

    def test_unsigned_mac_validation_still_runs_for_both_products(self):
        workflow = (WORKFLOWS / 'build.yml').read_text()
        job = re.split(r'\n  [a-z][a-z0-9-]+:\n', workflow.split('\n  macos:\n')[1])[0]
        for required in ('needs: policy', 'runs-on: xcode-27', "inputs.product == 'all'",
                         """inputs.product == 'macos-host' && '["host"]'""",
                         """inputs.product == 'macos-client' && '["client"]'""",
                         """|| '["host", "client"]'""",
                         'bash scripts/ci/build.sh macos-${{ matrix.product }}'):
            self.assertIn(required, job)
        self.assertNotIn('actions/upload-artifact@', job)
        self.assertNotIn('local-apple.sh', job)

    def test_hosted_runner_rejects_signing_before_starting_either_build(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            marker = root / 'started'
            gate = root / 'tests/network/test_datagram_sender.py'
            gate.parent.mkdir(parents=True)
            gate.write_text("from pathlib import Path\nPath('started').touch()\nraise SystemExit(99)\n")
            env = dict(PATH=os.environ['PATH'], PLANK_SOURCE_ROOT=directory, PLANK_WORK_ROOT=directory,
                       PLANK_CARGO_ROOT=directory, PLANK_RUSTUP_ROOT=directory,
                       GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted')
            for role in ('macos-host', 'macos-client'):
                for key, value in (('PLANK_CI_SIGNED', 'true'), ('PLANK_LOCAL_SIGNING', '1')):
                    with self.subTest(role=role, flag=key):
                        result = subprocess.run(['bash', ROOT / 'scripts/ci/build.sh', role],
                                                cwd=root, capture_output=True, env={**env, key: value})
                        self.assertEqual(result.returncode, 2)
                        self.assertFalse(marker.exists())


if __name__ == '__main__':
    unittest.main()
