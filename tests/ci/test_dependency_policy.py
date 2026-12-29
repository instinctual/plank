"""Guard the read-only monitor against drift in the production inventory."""
import configparser
import json
from pathlib import Path
import subprocess
import sys
import tomllib
import unittest

ROOT = Path(__file__).resolve().parents[2]


class DependencyPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        data = subprocess.check_output(
            [sys.executable, 'scripts/maintenance/check-dependencies.py', '--inventory', '--json'],
            cwd=ROOT, text=True)
        cls.pins = json.loads(data)['inventory']
        cls.by_name = {pin['name']: pin for pin in cls.pins}
        cls.packages = tomllib.loads((ROOT / 'protocol/plank-transport/Cargo.lock').read_text())['package']

    def test_version_review_is_local_and_covers_manual_workflows(self):
        for suffix in ('yml', 'yaml'):
            self.assertFalse((ROOT / f'.github/dependabot.{suffix}').exists())
        actions = {p['name']: p['current'] for p in self.pins if p['policy'] == 'Actions'}
        self.assertEqual(set(actions), {'actions/cache', 'actions/checkout',
                                       'actions/download-artifact', 'actions/upload-artifact'})
        for sha in actions.values():
            self.assertRegex(sha, r'^[a-f0-9]{40}$')
        for name in ('Rust', 'rustup', 'Qt', 'Boost', 'aqtinstall', 'libva', 'OpenSSL',
                     'Gitleaks', 'libsodium', 'Opus'):
            self.assertIn(name, self.by_name)

    def test_cargo_registry_coverage_and_exceptions(self):
        registry = {(p['name'], p['version']) for p in self.packages if 'checksum' in p}
        monitored = {(p['name'], p['current']) for p in self.pins if p['source'] == 'crates.io'}
        self.assertTrue(registry <= monitored)
        self.assertEqual({name for name, _ in monitored - registry}, {'quinn-proto', 'quinn-udp'})
        for name in ('quinn', 'quinn-proto'):
            self.assertEqual(self.by_name[name]['policy'], 'Quinn fork')
        self.assertEqual(self.by_name['quinn-udp']['policy'], 'UDP backport')
        self.assertEqual(self.by_name['raptorq']['policy'], 'wire qualification')
        self.assertEqual(self.by_name['kywasmtime']['source'], 'advisory-only')
        self.assertEqual(self.by_name['actix-ws']['source'], 'requirement')
        self.assertNotIn('plank-transport', self.by_name)
        self.assertNotIn('kyproto', self.by_name)

    def test_production_has_one_rustls_identity(self):
        rustls, = [p for p in self.packages if p['name'] == 'rustls']
        for field in ('version', 'source', 'checksum'):
            self.assertTrue(rustls[field])

    def test_distinct_kymux_requirement_is_not_hidden_by_another_locked_major(self):
        manifest = tomllib.loads((ROOT / 'third_party/kyber-kymux/kywebsocket/Cargo.toml').read_text())
        requirement = manifest['dependencies']['thiserror']
        locked, = [p['version'] for p in self.packages if p['name'] == 'thiserror']
        self.assertNotEqual(requirement.split('.')[0], locked.split('.')[0])
        self.assertEqual({(p['source'], p['current']) for p in self.pins if p['name'] == 'thiserror'},
                         {('requirement', requirement), ('crates.io', locked)})

    def test_external_dependency_coverage_and_paired_vulkan_updates(self):
        modules = configparser.ConfigParser()
        modules.read(ROOT / '.gitmodules')
        paths = {modules[s]['path'] for s in modules.sections()}
        self.assertTrue(all(p.startswith('apps/host/linux/third-party/') for p in paths))
        self.assertFalse(any('SVT-AV1' in path for path in paths))
        expected = {Path(path).name for path in paths} - {'doxyconfig'}
        self.assertEqual(expected & self.by_name.keys(), expected)
        self.assertNotIn('doxyconfig', self.by_name)
        pair = {p['name'] for p in self.pins if p['policy'] == 'Vulkan pair'}
        self.assertEqual(pair, {'Vulkan-Headers', 'Vulkan-Loader'})
        self.assertEqual(self.by_name['FFmpeg']['policy'], 'desktop FFmpeg')
        self.assertEqual(self.by_name['nv-codec-headers']['policy'], 'hold for NVIDIA driver qualification')


if __name__ == '__main__':
    unittest.main()
