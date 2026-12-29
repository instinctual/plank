"""Exercise the signing dispatcher and catalog with a local, inert SSH substitute."""
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
DISPATCH = 'scripts/build/local-apple.sh'
RUN = 'sign.aB123456'
VERSION = '1.2.3-feature'

# Never run the supplied command. Serve fixture bytes and record job submissions.
TRANSPORT = '''#!/usr/bin/env python3
import os, shlex, sys
from pathlib import Path
home = Path.home()
args = shlex.split(sys.argv[-1])
(home / 'contacted').touch()
if args[1] == '-s':
    sys.stdin.read()
    if args[-1].startswith('sign.'):
        request = home / 'src/artifacts/qualification/local-apple' / (args[-1] + '.request')
        if request.read_text().strip() != (home / 'submitted').read_text():
            sys.exit(1)
    elif len(args) == 4:
        print(args[-1])  # source already staged
    else:
        (home / 'submitted').write_text(' '.join(args[3:]))
        print(os.environ['RUN'])
else:
    action = shlex.split(args[-1].splitlines()[-1])
    if action[:2] == ['/bin/launchctl', 'bootout']:
        (home / 'removed').write_text(action[2])
    else:
        assert action[0] == 'cat'
        path = home / 'job' / action[1]
        data = path.read_bytes()
        if os.getenv('CUT') and path.name.startswith('plank-client_'):
            sys.stdout.buffer.write(data[:1])
            sys.exit(1)
        sys.stdout.buffer.write(data)
'''


class AppleSigningTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.source = self.home / 'src'
        self.catalog = self.source / 'artifacts/packages'
        self.job = self.home / 'job'
        self.job.mkdir()
        (self.job / 'state').write_text('passed')
        self.env = dict(PATH=str(self.home) + os.pathsep + os.environ['PATH'], HOME=str(self.home),
                        GIT_CONFIG_NOSYSTEM='1', GIT_ALLOW_PROTOCOL='file', RUN=RUN)
        (self.home / 'ssh').write_text(TRANSPORT)
        (self.home / 'ssh').chmod(0o700)
        config = self.home / '.config/plank-builder/apple.ssh'
        config.parent.mkdir(parents=True)
        config.touch()
        for name in (DISPATCH, 'scripts/build/local/apple-collect.py', 'scripts/package/collect-package.py'):
            (self.source / name).parent.mkdir(parents=True)
            shutil.copyfile(ROOT / name, self.source / name)
        (self.source / 'packaging').mkdir()
        (self.source / 'packaging/VERSION').write_text('1.2.3\n')
        (self.source / '.gitignore').write_text('artifacts/\n')
        self.git('init', '-q', '-b', 'feature')
        self.git('add', '.')
        self.git('commit', '-qm', 'Fixture')
        self.rev = self.git('rev-parse', 'HEAD')

    def git(self, *args):
        return subprocess.check_output(['git', '-c', 'user.name=Test', '-c', 'user.email=test@example.org', *args],
                                       env=self.env, cwd=self.source, text=True).strip()

    def dispatch(self, *args, ok=True, **env):
        result = subprocess.run(['bash', DISPATCH, *args], cwd=self.source, env={**self.env, **env},
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stderr

    def installers(self, target='26.7'):
        version = VERSION if target == '26.7' else VERSION + '-macos27.0'
        folder = Path('candidates') / version
        remote = self.job / 'packages' / folder
        (remote / 'macos').mkdir(parents=True)
        entries = []
        for role in (('host', 'client') if target == '26.7' else ('host',)):
            name = f'macos/plank-{role}_{version}_arm64.pkg'
            data = role.encode()
            (remote / name).write_bytes(data)
            entries.append(dict(product=role, platform='macos', architecture='arm64', target_os='macos-' + target,
                                path=name, source_commit=self.rev, validation={'package': 'passed', 'level': 'full'},
                                sha256=hashlib.sha256(data).hexdigest(), size=len(data)))
        manifest = dict(version=version, schema_version=1, channel='candidates', branch='feature', packages=entries)
        (remote / 'manifest.json').write_text(json.dumps(manifest))
        return folder, remote, manifest

    def test_invalid_dispatches_never_contact_mac(self):
        for args in (['both'], ['fullscreen-probe'], ['vision', '--sign'], ['pilot', '--sign'],
                     ['client', '--sign', '27.0'], ['both', '--sign', '27.0'], ['host', '--sign', '26.7'],
                     ['host', '--collect', '../bad'], ['host', '--sign', '--development']):
            with self.subTest(args=args):
                self.dispatch(*args, ok=False)
        self.dispatch('both', '--sign', GITHUB_ACTIONS='true', ok=False)
        self.git('branch', '-m', 'main')
        self.dispatch('host', '--sign', '27.0', ok=False)
        self.dispatch('host', '--sign', ok=False)  # no pushed main
        self.assertFalse((self.home / 'contacted').exists())

    def test_rejects_incomplete_duplicate_or_unverified_manifest(self):
        _, remote, manifest = self.installers()
        validate = runpy.run_path(str(self.source / 'scripts/build/local/apple-collect.py'))['validate']
        host, client = manifest['packages']
        invalid = [dict(schema_version=2), dict(schema_version=True), dict(schema_version=1.0),
                   dict(branch='main'), dict(channel='releases'), dict(version='1.2.3'),
                   dict(packages=[host]), dict(packages=[host, host]), dict(packages=[host, client, client])]
        for change in (dict(source_commit='0' * 40), dict(size=True), dict(size=2**30 + 1),
                       dict(sha256='z' * 64), dict(path='../other.pkg'), dict(target_os='macos-27.0'),
                       dict(architecture='amd64'), dict(validation={'package': 'not-recorded', 'level': 'full'}),
                       dict(validation={'package': 'passed'}),
                       dict(validation={'package': 'passed', 'level': 'package-only'}),
                       dict(validation={'package': 'passed', 'level': 'quick'})):
            invalid.append(dict(packages=[host, {**client, **change}]))
        for change in invalid:
            with self.subTest(change=change), self.assertRaises(ValueError):
                validate({**manifest, **change}, 'both', self.rev, 'feature', '26.7', VERSION)
        (remote / 'manifest.json').write_text('{}')
        self.assertIn('Malformed Mac signing result', self.dispatch('both', '--sign', ok=False))
        self.assertFalse(self.catalog.exists())

    def test_main_installer_uses_release_manifest_without_candidate_level(self):
        _, _, manifest = self.installers()
        validate = runpy.run_path(str(self.source / 'scripts/build/local/apple-collect.py'))['validate']
        client = manifest['packages'][1]
        name = 'plank-client_1.2.3_arm64.pkg'
        client.update(path='macos/' + name, validation={'package': 'passed'})
        manifest.update(channel='releases', branch='main', version='1.2.3', packages=[client])
        self.assertIn(name, validate(manifest, 'client', self.rev, 'main', '26.7', '1.2.3'))
        client['validation']['level'] = 'quick'
        with self.assertRaises(ValueError):
            validate(manifest, 'client', self.rev, 'main', '26.7', '1.2.3')

    def test_pair_interrupted_or_changed_before_resume(self):
        folder, remote, manifest = self.installers()
        client = manifest['packages'][1]['path']
        self.dispatch('both', '--sign', CUT='1', ok=False)
        self.assertEqual(list(self.catalog.iterdir()), [])
        (remote / client).write_bytes(b'tamper')
        error = self.dispatch('both', '--collect', RUN, ok=False)
        self.assertIn('package changed during transfer', error)
        self.assertEqual(list(self.catalog.iterdir()), [])
        (remote / client).write_bytes(b'client')
        self.git('commit', '--allow-empty', '-qm', 'Next revision')
        (self.source / 'packaging/VERSION').write_text('1.2.4\n')
        (self.home / 'submitted').unlink()
        for _ in range(2):
            self.dispatch('both', '--collect', RUN)
        self.assertFalse((self.home / 'submitted').exists())
        saved = json.loads((self.catalog / folder / 'manifest.json').read_text())
        self.assertEqual({p['product']: p['source_commit'] for p in saved['packages']},
                         {'host': self.rev, 'client': self.rev})
        self.assertTrue(all(p['validation']['level'] == 'full' for p in saved['packages']))
        self.assertEqual((self.catalog / folder / client).read_bytes(), b'client')
        self.assertFalse((self.catalog / 'runs').exists())

    def test_probe_stays_in_diagnostics_on_resume(self):
        folder = Path('diagnostics') / VERSION / 'macos'
        remote = self.job / 'packages' / folder
        remote.mkdir(parents=True)
        name = f'plank-fullscreen-probe_{VERSION}_arm64.dmg'
        digest = hashlib.sha256(b'probe').hexdigest()
        manifest = dict(version=VERSION, file=name, source_commit=self.rev, package_validation='passed',
                        functional_validation='not-recorded', size=5, sha256=digest)
        (remote / 'manifest.json').write_text(json.dumps(manifest))
        (remote / name).write_bytes(b'probe')
        self.dispatch('fullscreen-probe', '--sign')
        self.dispatch('fullscreen-probe', '--collect', RUN)
        self.assertEqual((self.catalog / folder / 'SHA256SUMS').read_text(), f'{digest}  {name}\n')
        self.assertEqual(list(self.catalog.iterdir()), [self.catalog / 'diagnostics'])

    def test_host_comparison_preserves_earlier_bytes(self):
        folder, _, manifest = self.installers('27.0')
        name = folder / manifest['packages'][0]['path']
        previous = self.catalog / name
        previous.parent.mkdir(parents=True)
        previous.write_bytes(b'first signature')
        self.dispatch('host', '--sign', '27.0')
        self.assertEqual((self.home / 'submitted').read_text(), f'host {self.rev} feature 27.0')
        self.assertEqual(previous.read_bytes(), b'first signature')
        self.assertEqual((self.catalog / 'runs' / RUN / name).read_bytes(), b'host')
        self.dispatch('host', '--collect', RUN, ok=False)
        self.dispatch('host', '--collect', RUN, '27.0')

    def test_failed_job_removes_only_the_requested_service(self):
        (self.job / 'state').write_text('failed')
        self.dispatch('client', '--sign', ok=False)
        self.assertEqual((self.home / 'removed').read_text(), 'gui/$uid/la.instinctual.plank.' + RUN)
        self.assertFalse(self.catalog.exists())

    def test_unattended_probe_and_privileged_host_fixtures(self):
        worker = ROOT / 'scripts/build/local/apple-sign.sh'
        subprocess.run(['bash', '-n', worker], check=True)
        code = '\n'.join(line for line in worker.read_text().splitlines() if not line.lstrip().startswith('#'))
        self.assertNotRegex(code, r'\b(sudo|osascript|Terminal|unlock-keychain)\b')
        self.assertIn('for step in --build --package', code)
        self.assertIn('build-macos-fullscreen-probe.sh "$step"', code)
        dispatch = (ROOT / DISPATCH).read_text()
        self.assertIn("StandardInPath='/dev/null'", dispatch)
        self.assertIn("LimitLoadToSessionType='Aqua'", dispatch)
        build = (ROOT / 'scripts/ci/build.sh').read_text()
        self.assertIn('sudo -n /bin/bash "$PLANK_SOURCE_ROOT/tests/packaging/macos-pkg-scripts.sh" --filesystem', build)
        preview = (ROOT / 'scripts/test/build-macos-preview.sh').read_text()
        self.assertLess(preview.index('link_synthetic preview-graceful-close'), preview.index('PLANK_LOCAL_SIGNING'))
        self.assertEqual(preview.count('tests/auth/macos-https-handoff.py'), 2)
        self.assertIn('--expect-lingering-close', preview)
