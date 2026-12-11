"""Small source guards for the root update policy; no package builds required."""
import configparser
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class DependencyPolicyTests(unittest.TestCase):
    def setUp(self):
        self.policy = (ROOT / '.github/dependabot.yml').read_text()

    def test_supported_production_inputs_are_monitored(self):
        self.assertEqual(re.findall(r'package-ecosystem: (\S+)', self.policy),
                         ['github-actions', 'gitsubmodule', 'cargo'])
        for manifest in ('protocol/plank-transport',):
            self.assertIn('/' + manifest, self.policy)
            self.assertTrue((ROOT / manifest / 'Cargo.toml').is_file())
            self.assertTrue((ROOT / manifest / 'Cargo.lock').is_file())

        self.assertIn("/third_party/kyber-kymux", self.policy)
        self.assertTrue((ROOT / "third_party/kyber-kymux/Cargo.toml").is_file())

    def test_proposals_are_weekly_and_bounded(self):
        self.assertEqual(self.policy.count('interval: weekly'), 3)
        self.assertEqual(self.policy.count('open-pull-requests-limit: 3'), 3)
        for forbidden in ('registries:', 'insecure-external-code-execution:',
                          'auto-merge', 'target-branch:'):
            self.assertNotIn(forbidden, self.policy)

    def test_repaired_quinn_requires_manual_qualification(self):
        for dependency in ('quinn', 'quinn-proto'):
            self.assertRegex(self.policy, rf'(?m)^      - dependency-name: {dependency}$')
        self.assertNotIn('directory: /third_party/quinn-proto', self.policy)

    def test_webassembly_timer_only_skips_version_updates(self):
        rule = re.search(r'^      - dependency-name: kywasmtime\n        update-types:\n'
                         r'((?:          - [^\n]+\n)+)', self.policy, re.MULTILINE)
        self.assertIsNotNone(rule)
        self.assertCountEqual(re.findall(r'- (\S+)', rule.group(1)), [
            'version-update:semver-major', 'version-update:semver-minor', 'version-update:semver-patch',
        ])

    def test_production_has_one_rustls_identity(self):
        lock = (ROOT / 'protocol/plank-transport/Cargo.lock').read_text()
        packages = [block for block in lock.split('[[package]]')
                    if re.search(r'(?m)^name = "rustls"$', block)]
        self.assertEqual(len(packages), 1)
        for field in ('version', 'source', 'checksum'):
            self.assertEqual(len(re.findall(rf'(?m)^{field} = "([^"]+)"$', packages[0])), 1)

    def test_external_dependency_coverage_and_paired_vulkan_updates(self):
        modules = configparser.ConfigParser()
        modules.read(ROOT / '.gitmodules')
        paths = {modules[s]['path'] for s in modules.sections()}
        self.assertTrue(all('/third-party/' in p or p == 'apps/client/qmdnsengine/qmdnsengine'
                            for p in paths))
        proposed = set(re.findall(r'^      - dependency-name: (apps/\S+)$',
                                  self.policy, re.MULTILINE))
        unused = {'apps/host/linux/third-party/doxyconfig',
                  'apps/host/linux/third-party/build-deps/third-party/FFmpeg/SVT-AV1'}
        self.assertEqual(proposed, paths - unused)
        self.assertIn('apps/client/qmdnsengine/qmdnsengine', proposed)
        pair = set(re.findall(r'^          - (apps/\S+)$', self.policy, re.MULTILINE))
        self.assertEqual(pair, {p for p in proposed if '/Vulkan-' in p})
        self.assertEqual(len(pair), 2)


if __name__ == '__main__':
    unittest.main()
