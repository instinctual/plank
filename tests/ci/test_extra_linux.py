"""Exercise local qualification orchestration with a disposable Git history and fake Podman."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
LOCAL = Path('scripts/build/local')
COMMAND = LOCAL / 'extra-linux.sh'


class StandaloneChecks(unittest.TestCase):
    def test_rejects_hosted_jobs_and_unknown_suites(self):
        for args in ([], ['client'], ['transport', 'release'], ['clipboard'], ['transport'], ['vulkan']):
            result = subprocess.run(['bash', ROOT / COMMAND, *args],
                                    env={'GITHUB_ACTIONS': 'true', 'PATH': os.environ['PATH']},
                                    capture_output=True)
            self.assertEqual(result.returncode, 2)

    def test_qualification_steps_remain_enabled(self):
        worker = (ROOT / LOCAL / 'extra-linux-worker.sh').read_text()
        for token in ('-fsanitize=address,undefined', 'tests/protocol/clipboard-wire.c',
                      'run-x11-backend.sh --negative-controls', 'qualify-vulkan-loader.sh', 'verify-quinn-udp.py',
                      'router::dispatch_tests', 'connection::datagrams::', '--lib --tests',
                      '--features quinn-telemetry,sender-timing', 'test_sender_timing.py',
                      '--features sender-timing,receiver-timing', 'test-metrics-telegraf.py',
                      'PLANK_REQUIRE_UDP_SEND_BUFFER=1', 'run-plank-transport-native-ffi-loopback.sh',
                      'run-plank-transport-stalls.sh', 'run-plank-transport-native-loopback.sh'):
            self.assertIn(token, worker)
        self.assertNotIn('--functional-only', worker)
        self.assertNotIn('sysctl -w', worker)


@unittest.skipUnless(sys.platform == 'linux' and os.geteuid() != 0, 'rootless Linux only')
class LocalRunner(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        base = Path(temporary.name)
        self.root, self.store = base / 'source', base / 'builder'
        self.store.mkdir()
        (self.store / '.plank1-builder').touch()
        (self.root / LOCAL).mkdir(parents=True)
        for script in (ROOT / LOCAL).glob('extra-linux*.sh'):
            shutil.copy(script, self.root / LOCAL)
        for recipe in ('scripts/build/local/prepare-image.sh', 'scripts/ci/install-linux-deps.sh',
                       'scripts/build/host-cuda.sh', 'scripts/ci/ubuntu-apt.conf',
                       'scripts/build/rust-toolchain.sh', 'rust-toolchain.toml'):
            (self.root / recipe).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / recipe, self.root / recipe)
        tools = base / 'tools'
        tools.mkdir()
        (tools / 'stat').write_text('#!/bin/bash\necho xfs\n')
        (tools / 'podman').write_text('''#!/usr/bin/env python3
import json, os, subprocess, sys
from pathlib import Path
args = sys.argv[1:]
if "run" in args:
    args = args[args.index("run"):]
    source = Path(next(s for s in args if s.endswith(":/plank/source")).split(":")[0])
    assert source.parent.parent == Path(os.environ["PLANK_LOCAL_ROOT"]) / "work"
    def git(*cmd):
        return subprocess.check_output(["git", *cmd], cwd=source, text=True).strip()
    assert git("rev-parse", "HEAD") == os.environ["COMMIT"]
    assert not git("remote")
    if args[-1] == "clipboard":
        git("cat-file", "-e", os.environ["BASELINE"] + "^{commit}")
    if args[-1] == "vulkan":
        for path in json.loads(os.environ["VULKAN_PATHS"]):
            assert git("-C", path, "rev-parse", "HEAD") == os.environ["BASELINE"]
            assert Path(git("-C", path, "rev-parse", "--absolute-git-dir")) == source / path / ".git"
    with open(os.environ["RECORD"], "a") as log:
        print(json.dumps(args), file=log)
    if args[-1] == os.environ.get("FAIL"):
        sys.exit(9)
''')
        for script in tools.iterdir():
            script.chmod(0o700)
        self.record = base / 'runs'
        self.env = dict(HOME=str(base), PLANK_LOCAL_ROOT=str(self.store), RECORD=str(self.record),
                        PATH=str(tools) + os.pathsep + os.environ['PATH'])

        self.git('init', '-q')
        self.git('add', '.')
        self.git('commit', '-qm', 'fixture baseline')
        self.env['BASELINE'] = self.git('rev-parse', 'HEAD')
        fixture = self.root / 'apps/host/linux/tests/clipboard/run-x11-backend.sh'
        fixture.parent.mkdir(parents=True)
        fixture.write_text('  baseline=' + self.env['BASELINE'] + '\n')
        self.git('add', '.')
        self.git('commit', '-qm', 'fixture head')
        self.env['COMMIT'] = self.git('rev-parse', 'HEAD')

    def git(self, *args):
        return subprocess.check_output(['git', '-c', 'user.name=Builder', '-c',
                                        'user.email=builder@example.invalid', *args],
                                       cwd=self.root, env=self.env, text=True).strip()

    def invoke(self, suite, fail=''):
        result = subprocess.run(['bash', COMMAND, suite], cwd=self.root,
                                env=dict(self.env, FAIL=fail), capture_output=True, text=True)
        self.assertEqual(result.returncode, 9 if fail else 0, result.stderr + result.stdout)
        return [json.loads(line) for line in self.record.read_text().splitlines()]

    def prepare_toolchain(self):
        import tomllib
        version = tomllib.loads((ROOT / 'rust-toolchain.toml').read_text())['toolchain']['channel']
        binary = (self.store / 'work/linux-client/deps/rustup/toolchains' /
                  (version + '-x86_64-unknown-linux-gnu') / 'bin')
        binary.mkdir(parents=True)
        for name in ('rustc', 'cargo'):
            (binary / name).touch(mode=0o700)

    def test_clipboard_has_baseline_without_external_checkout(self):
        run, = self.invoke('clipboard')
        self.assertIn('--network=none', run)
        self.assertIn('--pull=never', run)
        self.assertEqual(run[-1], 'clipboard')
        self.assertFalse((self.store / 'linux-host.lock').exists())

    def test_vulkan_fetches_only_its_pinned_local_sources(self):
        base = 'apps/host/linux/third-party/'
        deps = base + 'build-deps/third-party/FFmpeg/'
        paths = [base + 'googletest', deps + 'Vulkan-Headers', deps + 'Vulkan-Loader']
        self.env['VULKAN_PATHS'] = json.dumps(paths)
        for path in paths + [base + 'unavailable']:
            (self.root / path).mkdir(parents=True)
            self.git('update-index', '--add', '--cacheinfo', '160000', self.env['BASELINE'], path)
        self.git('commit', '-qm', 'fixture Git links')
        self.env['COMMIT'] = self.git('rev-parse', 'HEAD')
        for path in paths:
            mirror = self.store / 'source' / path
            self.git('init', '-q', mirror)
            self.git('-C', mirror, 'fetch', '-q', '--depth=1', self.root, self.env['BASELINE'])
        run, = self.invoke('vulkan')
        self.assertIn('--network=none', run)
        self.assertEqual(run[-1], 'vulkan')

    def test_transport_prepares_separately_and_runs_offline(self):
        self.prepare_toolchain()
        prepare, run = self.invoke('transport')
        self.assertEqual(prepare[-1], 'prepare-transport')
        self.assertIn('--network=none', run)
        self.assertEqual(run[-1], 'transport')
        for args in (prepare, run):
            product_mounts = [a for a in args if '/work/linux-client/' in a]
            self.assertEqual(len(product_mounts), 1)
            self.assertTrue(product_mounts[0].endswith(':/toolchain:ro'))
        self.assertFalse((self.store / 'linux-client.lock').exists())

    def test_fetch_failure_aborts_before_reporting_success(self):
        self.prepare_toolchain()
        prepare, = self.invoke('transport', fail='prepare-transport')
        self.assertEqual(prepare[-1], 'prepare-transport')
        self.assertNotIn('checks passed', (self.store / 'logs/extra-transport.log').read_text())


if __name__ == '__main__':
    unittest.main()
