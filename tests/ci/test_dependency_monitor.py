"""Exercise release, advisory and failure reporting without external requests."""
from contextlib import redirect_stdout
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('dependencies', ROOT / 'scripts/maintenance/check-dependencies.py')
deps = importlib.util.module_from_spec(spec)
spec.loader.exec_module(deps)


class DependencyMonitorTests(unittest.TestCase):
    def setUp(self):
        deps.crate_versions.cache_clear()
        self.addCleanup(deps.crate_versions.cache_clear)
        self.fetch = self.enterContext(patch.object(deps, 'fetch'))
        self.git = self.enterContext(patch.object(deps.subprocess, 'check_output'))

    def run_report(self, pins):
        output = io.StringIO()
        with patch.object(deps, 'inventory', return_value=pins), patch(
                'sys.argv', ['check-dependencies.py', '--json']), redirect_stdout(output):
            code = deps.main()
        return code, json.loads(output.getvalue())

    def test_release_selection_skips_previews_and_yanked_versions(self):
        self.fetch.return_value = b'\n'.join(
            json.dumps({'vers': v, 'yanked': v == '4.0.0'}).encode()
            for v in ('1.0.9', '1.0.10', '2.0.0+meta', '3.0.0-rc.1', '4.0.0'))
        pin = deps.Pin('cc', '1.0.9', 'crates.io')
        self.assertEqual(deps.releases(pin), ('1.0.9', ['1.0.10', '2.0.0'], None))
        self.fetch.assert_called_once_with('https://index.crates.io/2/cc')
        self.assertIsNone(deps.advisory_query(deps.Pin('cc', '1.0', 'requirement'), '1.0', None))

    def test_cargo_requirement_floor_and_compatible_series(self):
        for requirement, floor, prefix in [
            ('1', (1, 0, 0), (1,)), ('0.0', (0, 0, 0), (0, 0)),
            ('0.4.1', (0, 4, 1), (0, 4)), ('^0.0.3', (0, 0, 3), (0, 0, 3)),
            ('~1.2.3', (1, 2, 3), (1, 2)), ('=1.2', (1, 2, 0), (1, 2)),
            ('=1.2.3', (1, 2, 3), (1, 2, 3)), ('1.0.58', (1, 0, 58), (1,)),
        ]:
            with self.subTest(requirement=requirement):
                self.assertEqual(deps.cargo_requirement(requirement), (floor, prefix))
        with self.assertRaises(ValueError):
            deps.cargo_requirement('>=1, <2')

    def test_abbreviated_cargo_requirements_do_not_report_equal_releases(self):
        with patch.object(deps, 'crate_versions', return_value={'1.0.0'}):
            for requirement in ('1', '1.0', '=1.0', '^1', '~1.0'):
                self.assertEqual(deps.releases(deps.Pin('cc', requirement, 'requirement')),
                                 (requirement, [], None))

    def test_pypi_keeps_maintenance_releases_with_available_files(self):
        self.fetch.return_value = json.dumps({
            'info': {'version': '4.0.0'},
            'releases': {'3.3.1': [{'yanked': True}, {'yanked': False}], '3.3.2': [{'yanked': True}],
                         '4.0.0': [{'yanked': False}], '4.0.1': [], '5.0.0rc1': [{'yanked': False}]},
        }).encode()
        self.assertEqual(deps.releases(deps.Pin('aqtinstall', '3.3.0', 'PyPI')),
                         ('3.3.0', ['3.3.1', '4.0.0'], None))

    def test_pinned_action_compares_peeled_tags_and_queries_the_release(self):
        pin = deps.Pin('actions/cache', 'a' * 40, 'actions/cache', 'Actions')
        self.git.return_value = (f"{'b' * 40}\trefs/tags/v1.2.3\n{'a' * 40}\trefs/tags/v1.2.3^{{}}\n"
                                 f"{'c' * 40}\trefs/tags/v1.2.4\n{'d' * 40}\trefs/tags/v1.3.0-rc\n")
        self.fetch.return_value = b'{"results":[{}]}'
        code, report = self.run_report([pin])
        self.assertEqual(code, 0)
        self.assertEqual(report['updates'][0]['available'], ['1.2.4'])
        self.fetch.assert_called_once_with(deps.OSV, {'queries': [{
            'package': {'name': pin.name, 'ecosystem': 'GitHub Actions'}, 'version': '1.2.3'}]})
        command, = self.git.call_args.args
        self.assertEqual(command[:2], ['git', 'ls-remote'])
        self.assertEqual(self.git.call_args.kwargs['env']['GIT_TERMINAL_PROMPT'], '0')
        self.assertGreater(self.git.call_args.kwargs['timeout'], 0)

    def test_transitive_package_checks_the_locked_version_without_update_noise(self):
        pin = deps.Pin('example', '0.1.0+meta', 'crates.io', 'indirect')
        self.fetch.return_value = b'{"results":[{}]}'
        code, report = self.run_report([pin])
        self.assertEqual(code, 0)
        self.assertEqual(report['checked'], 0)
        self.assertEqual(report['advisory_checks'], 1)
        self.fetch.assert_called_once_with(deps.OSV, {'queries': [{
            'package': {'name': 'example', 'ecosystem': 'crates.io'}, 'version': '0.1.0+meta'}]})

    def test_timer_gets_only_advisory_review(self):
        pin = deps.Pin('kywasmtime', 'b' * 40, 'advisory-only')
        self.fetch.return_value = b'{"results":[{"vulns":[{"id":"TEST-123"}]}]}'
        code, report = self.run_report([pin])
        self.assertEqual(code, 1)
        self.git.assert_not_called()
        self.fetch.assert_called_once_with(deps.OSV, {'queries': [{'commit': pin.current}]})
        self.assertEqual(report['checked'], 0)
        self.assertEqual(report['advisories'][0]['id'], 'TEST-123')

    def test_failures_keep_advisories_and_omit_diagnostics(self):
        pin = deps.Pin('quinn-proto', '0.11.19', 'crates.io', 'Quinn fork')
        self.fetch.side_effect = [subprocess.TimeoutExpired('private command', 1),
                                  b'{"results":[{"vulns":[{"id":"TEST-567"}]}]}']
        code, report = self.run_report([pin])
        self.assertEqual(code, 2)
        self.assertEqual(report['advisories'][0]['name'], pin.name)
        self.assertEqual(report['errors'][0]['name'], pin.name)
        self.assertNotIn('private command', json.dumps(report))

    def test_missing_extra_or_paginated_results_are_incomplete(self):
        for results in ([], [{}, {}], [{'next_page_token': 'private token'}],
                        [{'error': 'private diagnostic'}], [{'vulns': None}]):
            with self.subTest(results=results):
                self.fetch.return_value = json.dumps({'results': results}).encode()
                code, report = self.run_report([deps.Pin('example', 'a' * 40, 'advisory-only')])
                self.assertEqual(code, 2)
                self.assertNotIn('private', json.dumps(report))

    def test_malformed_osv_row_preserves_matches_in_the_same_and_later_results(self):
        self.fetch.return_value = json.dumps({'results': [
            {'error': 'private diagnostic'},
            {'vulns': [None, {'id': 'private text'}, {'id': 'TEST-1'}]},
            {'vulns': [{'id': 'TEST-2'}]},
        ]}).encode()
        code, report = self.run_report([deps.Pin(name, '1.0.0', 'crates.io', 'indirect')
                                        for name in ('first', 'second', 'last')])
        self.assertEqual(code, 2)
        self.assertEqual(report['advisory_checks'], 1)
        self.assertEqual([row['name'] for row in report['errors']], ['first', 'second'])
        self.assertEqual([(row['name'], row['id']) for row in report['advisories']],
                         [('second', 'TEST-1'), ('last', 'TEST-2')])
        self.assertNotIn('private', json.dumps(report))

    def test_inventory_failure_never_reports_success_or_starts_lookups(self):
        with patch.object(deps, 'inventory', side_effect=ValueError('private path')):
            report = deps.check()
        self.fetch.assert_not_called()
        self.git.assert_not_called()
        self.assertEqual(report['errors'][0]['name'], 'local inventory')
        self.assertNotIn('private', json.dumps(report))


if __name__ == '__main__':
    unittest.main()
