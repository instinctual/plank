"""Portable checks of native qualification, transfer and pilot catalog admission."""
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import Mock, patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
LOCAL = ROOT / 'scripts/build/local'
sys.path.insert(0, str(LOCAL))
import apple_native_archive as archive


def load(name):
    spec = importlib.util.spec_from_file_location(name, LOCAL / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


check = load('apple-native-check')
collector = load('apple-native-collect')


def digest(data):
    return hashlib.sha256(data).hexdigest()


class LocalNativeArchiveTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.commit = archive.git('rev-parse', 'HEAD')
        cls.tree = archive.git('rev-parse', 'HEAD:apps/apple-client')
        cls.header = archive.git('rev-parse', 'HEAD:protocol/plank-transport/include/plank.h')

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.source = self.root / 'download'
        self.source.mkdir()
        self.output = self.root / 'qualification'

    def make_request(self, product, branch='local-verification'):
        return archive.Request.from_git(product, self.commit, branch, '1.1')

    def fixture(self, request, *, info=None, omit_symbols=False):
        target, project, name = archive.TARGETS[request.product]
        pilot = request.product == 'pilot'
        contents = dict(CFBundleIdentifier=request.bundle, CFBundleExecutable=name,
                        CFBundleShortVersionString=request.version, CFBundleVersion=request.number,
                        PLANKBuildBranch=request.branch)
        if pilot:
            contents.update(PLANKSourceCommit=self.commit, LSMinimumSystemVersion='26.7')
        else:
            contents.update(MinimumOSVersion='27.0' if request.product == 'relay' else '26.0',
                            CFBundleSupportedPlatforms=['iPhoneOS' if request.product == 'ipad' else 'XROS'])
        plist = plistlib.dumps({**contents, **(info or {})}, fmt=plistlib.FMT_BINARY)
        path = self.source / request.filename
        if pilot:
            with zipfile.ZipFile(path, 'w') as stream:
                stream.writestr(f'{name}.app/Contents/Info.plist', plist)
                stream.writestr(f'{name}.app/Contents/MacOS/{name}', b'bin')
        else:
            app = f'{project}.xcarchive/Products/Applications/{name}.app'
            members = {f'{app}/Info.plist': plist, f'{app}/{name}': b'bin'}
            if not omit_symbols:
                members[f'{project}.xcarchive/dSYMs/{name}.app.dSYM/Contents/Resources/DWARF/{name}'] = b'dwarf'
            with tarfile.open(path, 'w:gz') as stream:
                for filename, data in members.items():
                    item = tarfile.TarInfo(filename)
                    item.size = len(data)
                    stream.addfile(item, io.BytesIO(data))
        receipt = dict(parent_commit=self.commit, source_commit=self.commit, branch=request.branch,
                       version=request.version, build_number=request.number, configuration='Release',
                       signed=False, platform=target, bundle_id=request.bundle, artifact=request.filename,
                       artifact_sha256=digest(path.read_bytes()), executable_sha256=digest(b'bin'))
        if request.product != 'relay':
            receipt.update(client_tree=self.tree, protocol_header_blob=self.header,
                           compiled_executable_sha256=digest(b'pre-staging' if pilot else b'bin'))
        if not pilot:
            receipt.update(symbols_sha256=digest(b'dwarf'))
        (self.source / 'provenance.json').write_text(json.dumps(receipt))
        return receipt

    def test_all_local_verification_products_are_retained_outside_the_catalog(self):
        with patch.object(collector, 'subprocess') as process, patch('builtins.print'):
            for product in ('vision', 'ipad', 'pilot', 'relay'):
                request = self.make_request(product)
                expected = self.fixture(request)
                collector.collect(request, self.source, self.output)
                self.assertEqual(archive.verify(request, self.output / product), expected)
                with self.assertRaisesRegex(ValueError, 'Existing'):
                    collector.collect(request, self.source, self.output)
            process.run.assert_not_called()

    def test_numbered_pilot_goes_through_existing_native_mac_catalog_checks(self):
        catalog = self.root / 'catalog'
        request = self.make_request('pilot', branch='main')
        expected = self.fixture(request)
        with patch.object(collector, 'subprocess') as process, patch('builtins.print'):
            process.run.side_effect = lambda command, **kw: subprocess.run(
                [*command, '--output-root', catalog], stdout=subprocess.PIPE, **kw)
            collector.collect(request, self.source, self.output)
        directory = catalog / 'releases' / request.version
        entry, = json.loads((directory / 'manifest.json').read_text())['packages']
        self.assertEqual(entry['product'], 'native-macos')
        self.assertEqual(entry['sha256'], expected['artifact_sha256'])
        self.assertEqual(entry['path'], 'macos/' + request.filename)
        self.assertEqual(entry['source_commit'], request.commit)
        self.assertEqual(entry['validation'], {'package': 'passed', 'functional': 'not-recorded'})

    def test_wrong_source_build_identity_or_changed_bytes_never_collect(self):
        request = self.make_request('vision')
        expected = self.fixture(request)
        for field in ('parent_commit', 'source_commit', 'client_tree', 'protocol_header_blob', 'build_number',
                      'bundle_id', 'branch', 'signed', 'platform', 'configuration', 'version', 'artifact',
                      'compiled_executable_sha256', 'artifact_sha256', 'executable_sha256', 'symbols_sha256'):
            with self.subTest(field=field), self.assertRaises(ValueError):
                changed = {**expected, field: '../other' if field == 'artifact' else 'wrong'}
                (self.source / 'provenance.json').write_text(json.dumps(changed))
                collector.collect(request, self.source, self.output)
            self.assertFalse((self.output / request.product).exists())
        (self.source / 'provenance.json').write_text(json.dumps(expected))
        (self.source / request.filename).write_bytes(b'incomplete')
        with self.assertRaisesRegex(ValueError, 'archive checksum'):
            collector.collect(request, self.source, self.output)
        self.assertFalse(list(self.output.iterdir()))

    def test_bundle_metadata_and_symbol_presence_are_verified_independently_of_archive_hash(self):
        for product, key in [('pilot', 'PLANKSourceCommit'), ('vision', 'CFBundleIdentifier'),
                             ('ipad', 'CFBundleVersion'), ('relay', 'PLANKBuildBranch')]:
            request = self.make_request(product)
            self.fixture(request, info={key: 'incorrect'})
            with self.subTest(product=product), self.assertRaisesRegex(ValueError, 'bundle metadata'):
                collector.collect(request, self.source, self.output)
        self.fixture(request, omit_symbols=True)
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            collector.collect(request, self.source, self.output)
        self.assertFalse(list(self.output.iterdir()))

    def test_linked_receipts_and_malformed_arguments_are_rejected(self):
        request = self.make_request('vision')
        self.fixture(request)
        receipt = self.source / 'provenance.json'
        receipt.rename(self.root / 'other')
        receipt.symlink_to(self.root / 'other')
        with self.assertRaisesRegex(ValueError, 'linked'):
            collector.collect(request, self.source, self.output)
        for sha, branch, number in [('HEAD', 'main', '1.1'), (self.commit, '../main', '1.1'),
                                    (self.commit, 'main', '0.1'), (self.commit, 'main', '42.100')]:
            with self.assertRaises(ValueError):
                archive.Request.from_git('pilot', sha, branch, number)

    def test_device_checks_run_the_independent_shared_suite_before_archiving(self):
        for product, target in [('vision', 'device'), ('ipad', 'ios-device'), ('pilot', 'macos')]:
            request = self.make_request(product)
            native = Mock()
            calls = []
            native.dependencies.side_effect = lambda platform: calls.append(
                (platform, os.environ['PLANK_VISION_CHECKS_ONLY'], os.environ['PLANK_CHECKS_SCOPE']))
            native.build.side_effect = RuntimeError('stop before compilation')
            with patch.dict(os.environ, {}, clear=True), patch.object(check, 'load_recipe', return_value=native):
                with self.assertRaisesRegex(RuntimeError, 'stop before compilation'):
                    check.run_checks(request, self.root)
                self.assertNotIn('GITHUB_ACTIONS', os.environ)
            expected = [] if target == 'macos' else [('macos', 'true', product + '-checks')]
            self.assertEqual(calls, expected + [(target, 'false', target)])
            native.build.assert_called_once_with(target)
            self.assertTrue(all(call.args[0] == 'prepare' for call in native.recipe.call_args_list))

    def test_setup_checks_both_previews_and_device_without_hosted_metadata(self):
        request = self.make_request('relay')
        relay = Mock()
        relay.build_unsigned.side_effect = [None, None, RuntimeError('stop after previews')]
        with patch.dict(os.environ, {}, clear=True), patch.object(check, 'load_recipe', return_value=relay):
            with self.assertRaisesRegex(RuntimeError, 'stop after previews'):
                check.run_checks(request, self.root)
            self.assertEqual(os.environ['PLANK_ENABLE_TRANSPORT_TESTING'], 'ON')
        self.assertEqual([c.args[0] for c in relay.build_unsigned.call_args_list], ['macos', 'simulator', 'device'])
        for call in relay.build_unsigned.call_args_list:
            self.assertEqual(call.args[1:], (request.commit, request.version, request.number,
                                           self.root / 'avp-setup', request.branch))

    def test_worker_rejects_hosted_signed_dirty_and_stale_inputs(self):
        request = self.make_request('vision')
        work = self.root / 'work/local-vision'
        source = work / 'source'
        source.mkdir(parents=True)
        (work / '.plank-apple-work').touch()
        env = dict(PLANK_WORK_ROOT=str(work), PLANK_SOURCE_ROOT=str(source), PLANK_DEP_ROOT=str(self.root))
        with (patch.dict(os.environ, env, clear=True), patch.object(check, 'ROOT', source),
              patch.object(check.platform, 'system', return_value='Darwin'),
              patch.object(check.platform, 'machine', return_value='arm64'),
              patch.object(check.os, 'geteuid', return_value=501),
              patch.object(check.sys, 'version_info', (3, 12)),
              patch.object(check, 'git', side_effect=lambda command, *args: self.commit if command == 'rev-parse' else '')):
            self.assertEqual(check.validate_worker(request), (work, work / 'checks/vision'))
            for key in ('GITHUB_ACTIONS', 'RUNNER_ENVIRONMENT', 'PLANK_LOCAL_SIGNING',
                        'PLANK_CI_SIGNED', 'PLANK_CI_DEVELOPMENT'):
                with patch.dict(os.environ, {key: 'true'}), self.assertRaises(ValueError):
                    check.validate_worker(request)
            with patch.object(check, 'git', side_effect=[self.commit, 'dirty']), self.assertRaises(ValueError):
                check.validate_worker(request)
            (work / 'checks/vision').symlink_to(self.root / 'missing')
            with self.assertRaisesRegex(ValueError, 'Previous'):
                check.validate_worker(request)

    def test_hosted_entry_points_still_require_their_hosted_environment(self):
        with patch.dict(os.environ, {}, clear=True):
            with self.assertRaises(RuntimeError):
                check.load_recipe('apple-native').runner()
            with self.assertRaises(RuntimeError):
                check.load_recipe('avp-relay-setup').build('device')
