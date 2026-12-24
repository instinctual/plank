import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
DISPATCH = ROOT / 'scripts/build/local-apple.sh'
GUARD = ROOT / 'scripts/ci/require-development.sh'


class LocalAppleTests(unittest.TestCase):
    def test_invalid_product_or_hosted_run_never_connects(self):
        for args, env in ((['signed'], {}), (['host', 'release'], {}), (['vision'], {'GITHUB_ACTIONS': 'true'}),
                          (['client'], {'RUNNER_ENVIRONMENT': 'github-hosted'})):
            result = subprocess.run(['bash', DISPATCH, *args], env={'PATH': os.environ['PATH'], **env},
                                    capture_output=True)
            self.assertEqual(result.returncode, 2)

    def test_development_guard_requires_unsigned_apple_silicon(self):
        env = dict(PATH=os.environ['PATH'], PLANK_LOCAL_APPLE='macos-host', PLANK_CI_DEVELOPMENT='true',
                   PLANK_CI_SIGNED='false', PLANK_BUILD_BRANCH='dev-local')
        stub = 'uname(){ if [[ $1 == -s ]]; then echo Darwin; else echo arm64; fi; }; source "$1"'
        for key, value in (('PLANK_LOCAL_APPLE', 'macos-client'), ('PLANK_BUILD_BRANCH', 'main'),
                           ('PLANK_CI_SIGNED', 'true'), ('PLANK_MACOS_SIGNING_IDENTITY', 'fixture'),
                           ('GITHUB_ACTIONS', 'true'), ('PLANK_MACOS_DISTRIBUTION', '1'),
                           ('PLANK_CI_DEVELOPMENT', 'false'), ('PLANK_MACOS_HOST_MIN_OS', '27.0')):
            with self.subTest(key=key):
                status = subprocess.run(['bash', '-c', stub, 'guard', GUARD], env={**env, key: value}).returncode
                self.assertEqual(status, 0 if key == 'PLANK_LOCAL_APPLE' else 2)
        for machine in ('Linux', 'x86_64'):
            status = subprocess.run(['bash', '-c', stub.replace('arm64', machine), 'guard', GUARD], env=env).returncode
            self.assertEqual(status, 2)

    def test_parse_scripts(self):
        for script in (GUARD, DISPATCH, ROOT / 'scripts/build/local/apple-worker.sh'):
            subprocess.run(['bash', '-n', script], check=True)
