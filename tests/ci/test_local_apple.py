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


class LocalDispatchTests(unittest.TestCase):
    """Real bundle and fetch, with a local shell standing in for SSH."""

    def setUp(self):
        import tempfile
        import shutil
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name).resolve()
        self.source = self.home / 'src'
        self.remote = self.home / 'mac'
        self.tools = self.home / 'bin'
        self.stage = self.home / 'deps/downloads'
        self.config = self.home / '.config/plank-builder'
        for folder in (self.source, self.tools, self.stage, self.config):
            folder.mkdir(parents=True)
        self.env = {'PATH': str(self.tools) + os.pathsep + os.environ['PATH'],
                    'HOME': str(self.home), 'GIT_CONFIG_NOSYSTEM': '1'}
        (self.config / 'apple.ssh').touch()
        (self.config / 'paths.env').write_text('PLANK_CANONICAL_ROOT="$HOME/mac"\nPLANK_DEP_ROOT="$HOME/deps"\n')
        self.tool('ssh', '''command=${!#}
if [[ $command == *"sha"* && ${CUT_UPLOAD:-} == 1 ]]; then
  head -c 17 | bash -c "$command"
else
  exec bash -c "$command"
fi''')
        self.tool('shasum', 'exec sha256sum -c -')
        self.tool('uname', 'if [[ $1 == -s ]]; then echo Darwin; else echo arm64; fi')
        self.tool('id', 'echo 502')
        self.tool('stat', 'exec /usr/bin/stat -c %a "$3"')
        for path in (self.stage, self.stage.parent):
            path.chmod(0o700)
        (self.config / 'paths.env').chmod(0o600)
        self.git('init', '-q')
        self.git('config', 'user.name', 'Test')
        self.git('config', 'user.email', 'test@example.org')
        self.script = self.source / 'scripts/build/local-apple.sh'
        self.script.parent.mkdir(parents=True)
        shutil.copy2(DISPATCH, self.script)
        worker = self.source / 'scripts/build/local/apple-worker.sh'
        worker.parent.mkdir()
        worker.write_text('set -eu\ncd "$HOME/mac"\ngit cat-file -e "$2^{commit}"\necho "$1 $2"\n')
        self.git('add', '.')
        self.git('commit', '-qm', 'Seed')
        self.git('clone', '-q', '--no-local', '.', str(self.remote))
        self.remote.chmod(0o700)
        (self.source / 'input').write_text('new commit')
        self.git('add', 'input')
        self.git('commit', '-qm', 'Build')
        self.revision = self.git('rev-parse', 'HEAD').strip()

    def tool(self, name, code):
        p = self.tools / name
        p.write_text('#!/bin/bash\nset -eu\n' + code + '\n')
        p.chmod(0o700)

    def git(self, *args):
        return subprocess.check_output(['git', *args], cwd=self.source, env=self.env, text=True)

    def run_job(self, **env):
        return subprocess.run(['bash', str(self.script), 'vision'], cwd=self.source,
                              env={**self.env, **env}, capture_output=True, text=True, timeout=20)

    def test_incomplete_bundle_never_runs_worker_and_clean_retry_reuses_commit(self):
        corrupt = self.run_job(CUT_UPLOAD='1')
        self.assertNotEqual(corrupt.returncode, 0)
        self.assertNotIn('vision ' + self.revision, corrupt.stdout)
        self.assertEqual(list(self.stage.iterdir()), [])
        for _ in range(2):
            success = self.run_job()
            self.assertEqual(success.returncode, 0, success.stderr)
            self.assertIn('vision ' + self.revision, success.stdout)
            self.assertEqual(list(self.stage.iterdir()), [])
        self.assertNotEqual(self.git('-C', str(self.remote), 'rev-parse', 'HEAD').strip(), self.revision)

    def test_dirty_checkout_is_rejected_before_transfer(self):
        (self.source / 'input').write_text('not committed')
        result = self.run_job()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Commit local changes', result.stderr)
        self.assertEqual(list(self.stage.iterdir()), [])

    def test_remote_rejected_before_transfer_on_wrong_platform_or_shared_directory(self):
        self.stage.chmod(0o755)
        self.assertNotEqual(self.run_job().returncode, 0)
        self.stage.chmod(0o700)
        self.tool('id', 'exit 1')
        self.assertNotEqual(self.run_job().returncode, 0)
        self.tool('id', 'echo 502')
        self.tool('uname', 'echo Linux')
        self.assertNotEqual(self.run_job().returncode, 0)
        self.assertEqual(list(self.stage.iterdir()), [])
        self.assertNotEqual(self.git('-C', str(self.remote), 'rev-parse', 'HEAD').strip(), self.revision)


class NativeCacheTests(unittest.TestCase):
    def test_verified_hit_changed_key_and_interrupted_prepare(self):
        from unittest.mock import patch
        from types import SimpleNamespace
        import importlib.util
        import json
        import sys
        import tempfile

        spec = importlib.util.spec_from_file_location('local_native', ROOT / 'scripts/build/local/apple-native.py')
        worker = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(worker)
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp).resolve()
            home = base / 'work/local-vision'
            home.mkdir(parents=True)
            worker.ROOT = home / 'source'
            key = 'first'
            fail = False
            cache = []
            recipe = SimpleNamespace(settings=lambda: {}, toolchain=lambda *_: ({},),
                                     library_key=lambda *_: key)

            def run(command, env, check):
                stage = command[2]
                target = command[command.index('--work') + 1]
                if stage == 'prepare':
                    target.mkdir()
                if stage == 'verify' and fail:
                    raise RuntimeError('rejected archive')
                if stage == 'deps':
                    hit = env.get('PLANK_NATIVE_LIBRARY_HIT') == 'true'
                    cache.append(hit)
                    self.assertEqual((target / 'install').is_dir(), hit)
                    self.assertFalse((target / 'cargo/credentials.toml').exists())
                    (target / 'install').mkdir(exist_ok=True)
                    (target / 'dependencies.json').write_text(json.dumps({'key': key}))
                    (target / 'cargo').mkdir(exist_ok=True)
                    (target / 'cargo/credentials.toml').touch()

            env = dict(PLANK_WORK_ROOT=str(home), PLANK_BUILD_BRANCH='dev-local',
                       PLANK_DEP_ROOT=str(base), PLANK_BUILD_JOBS='3')
            with (patch.dict(os.environ, env, clear=True), patch.dict(sys.modules, {'build': recipe}),
                    patch.object(worker.subprocess, 'run', run), patch.object(sys, 'path', list(sys.path))):
                with self.assertRaises(RuntimeError):
                    worker.build('ios-device')
                worker.build('device')
                fail = True
                with self.assertRaisesRegex(RuntimeError, 'rejected archive'):
                    worker.build('device')
                fail = False
                worker.build('device')
                key = 'second'
                worker.build('device')
            self.assertEqual(cache, [False, True, False])
            self.assertEqual(list(home.glob('staging-*')), [])
