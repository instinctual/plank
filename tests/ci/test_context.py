import importlib.util
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('ci_context', ROOT / 'scripts/ci/context.py')
context = importlib.util.module_from_spec(spec)
spec.loader.exec_module(context)


class ContextTests(unittest.TestCase):
    def test_static_build_references_are_tracked(self):
        # Protect literal in-repo script calls even on jobs that run rarely.
        tracked = set(subprocess.check_output(
            ['git', '-C', str(ROOT), 'ls-files', '-z'], text=True).split('\0'))
        script = re.compile(r'\b(scripts/(?:build|ci|maintenance|package|test)/[\w./-]+\.(?:py|sh|conf|lock))\b')
        for name in sorted(tracked):
            if not (name.startswith(('.github/workflows/', '.github/actions/', 'scripts/'))
                    and name.endswith(('.yml', '.sh', '.py'))):
                continue
            source = (ROOT / name).read_text()
            for path in script.findall(source):
                self.assertIn(path, tracked, f'{name} references missing {path}')
            for path in re.findall(r'uses: \./(\.github/[\w./-]+)', source):
                entry = path + '/action.yml' if path.startswith('.github/actions/') else path
                self.assertIn(entry, tracked, f'{name} references missing {entry}')

    def test_clipboard_skips_documentation_changes_only(self):
        workflow = (ROOT / '.github/workflows/clipboard-regression.yml').read_text()
        ignored = workflow.split('paths-ignore: &documentation\n', 1)[1].split('  pull_request:')[0]
        self.assertEqual(re.findall(r"- '([^']+)'", ignored), ['docs/**', '**/*.md', '**/*.plan'])
        self.assertIn('pull_request:\n    paths-ignore: *documentation', workflow)
        self.assertIn('workflow_dispatch:', workflow)

    def test_hosted_ubuntu_uses_only_its_own_package_indexes(self):
        apt = (ROOT / 'scripts/ci/ubuntu-apt.conf').read_text()
        self.assertIn('Dir::Etc::sourcelist "/etc/apt/sources.list.d/ubuntu.sources";', apt)
        self.assertIn('Dir::Etc::sourceparts "-";', apt)
        self.assertIn('APT::Update::Error-Mode "any";', apt)
        for source in ('.github/workflows/build.yml', '.github/workflows/dependency-qualification.yml',
                       'scripts/ci/install-linux-deps.sh', 'scripts/ci/build.sh'):
            calls = [line for line in (ROOT / source).read_text().splitlines() if 'apt-get ' in line]
            self.assertTrue(calls, source)
            for call in calls:
                self.assertIn('-c scripts/ci/ubuntu-apt.conf', call)

    def test_auto_builds_cancel_only_the_same_product(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        self.assertNotRegex(workflow, r'(?m)^concurrency:')
        groups = re.findall(r'(?m)^      group: desktop-(.*)$', workflow)
        self.assertEqual(len(groups), 3)
        self.assertEqual({g.split('-${{ github.ref }}')[0] for g in groups},
                         {'linux-host', 'linux-client', 'macos-${{ matrix.product }}'})
        for group in groups:
            self.assertIn("github.event_name == 'workflow_dispatch' && github.run_id", group)

    def test_bot_proposals_run_once_as_pull_requests(self):
        for name in ('build', 'apple-native', 'avp-relay', 'avp-relay-setup', 'clipboard-regression'):
            workflow = (ROOT / f'.github/workflows/{name}.yml').read_text()
            push, pr = workflow.split('\n  pull_request:')
            self.assertRegex(push, r"branches: \['\*\*', '!dependabot/\*\*'\]|branches-ignore: \['dependabot/\*\*'\]")
            self.assertNotIn('dependabot/**', pr)
        self.assertNotIn('dependabot/**', (ROOT / '.github/workflows/private-information.yml').read_text())

    def test_signed_macs_never_reuse_unsigned_compiler_objects(self):
        automatic, signed = (ROOT / '.github/workflows/build.yml').read_text().split('\n  macos-signed:\n')
        unsigned = automatic.split('\n  macos:\n')[1]
        self.assertIn('macos-object-cache.sh verify', unsigned)
        self.assertEqual(unsigned.count('path: ${{ steps.mac-compiler.outputs.path }}'), 2)
        save = unsigned.split('Save verified unsigned Mac compiler outputs')[1].split('\n      - ')[0]
        self.assertIn('!inputs.clean_bootstrap', save)
        self.assertIn("github.event_name != 'pull_request'", save)
        self.assertIn("steps.mac-restore.outputs.cache-matched-key == ''", save)
        self.assertIn("steps.mac-report.outputs.fully-reused != 'true'", save)
        self.assertIn('--zero-stats', (ROOT / 'scripts/ci/macos-object-cache.sh').read_text())
        self.assertNotIn('always()', save)
        self.assertNotIn('macos-object-cache', signed)
        self.assertNotIn('steps.mac-compiler', signed)

    def test_main_stays_unqualified(self):
        self.assertEqual(context.branch_name('main'), 'main')

    def test_normal_branch_is_preserved(self):
        self.assertEqual(context.branch_name('github-builds'), 'github-builds')

    def test_normalization_cannot_impersonate_main(self):
        self.assertNotEqual(context.branch_name('MAIN'), 'main')
        self.assertNotEqual(context.branch_name('main/'), 'main')

    def test_normalization_keeps_distinct_refs_distinct(self):
        self.assertNotEqual(context.branch_name('fix/a'), context.branch_name('fix-a'))
        self.assertRegex(context.branch_name('fix/a'), r'^fix-a-[0-9a-f]{8}$')

    def test_empty_names_rejected(self):
        for name in ['', '/', '___']:
            with self.assertRaises(ValueError):
                context.branch_name(name)

    def test_worktree_and_explicit_path_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            # macOS exposes /var through /private/var; compare canonical paths
            # just as the production context writer does.
            base = Path(directory).resolve()
            source = base / 'checkout'
            source.mkdir()
            subprocess.run(['git', 'init', '-q', str(source)], check=True)
            subprocess.run(['git', '-C', str(source), '-c', 'user.name=CI fixture',
                            '-c', 'user.email=ci@example.org', 'commit', '-q',
                            '--allow-empty', '-m', 'Fixture'], check=True)
            sha = subprocess.check_output(['git', '-C', str(source), 'rev-parse', 'HEAD'], text=True).strip()
            env_file = base / 'github-env'
            env = dict(os.environ, GITHUB_WORKSPACE=str(source), RUNNER_TEMP=str(base),
                       GITHUB_SHA=sha, EXPECTED_SOURCE_SHA=sha,
                       BUILD_REF='feature/check', GITHUB_ENV=str(env_file))
            # This fixture checks the default, regardless of the caller's target.
            env.pop('REQUESTED_MACOS_HOST_MIN_OS', None)
            subprocess.run(['python3', str(ROOT / 'scripts/ci/context.py')], env=env, check=True,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            values = dict(line.split('=', 1) for line in env_file.read_text().splitlines())
            worktree = base / 'plank-ci/source'
            self.assertEqual(values['PLANK_SOURCE_ROOT'], str(worktree))
            self.assertEqual(values['PLANK_BUILD_BRANCH'], context.branch_name('feature/check'))
            self.assertEqual(values['PLANK_MACOS_HOST_MIN_OS'], '26.7')
            self.assertEqual(subprocess.check_output(['git', '-C', str(worktree), 'rev-parse', 'HEAD'], text=True).strip(), sha)
            # Reusing a scratch root must fail instead of trusting stale outputs.
            self.assertNotEqual(subprocess.run(['python3', str(ROOT / 'scripts/ci/context.py')], env=env,
                                              stdout=subprocess.PIPE, stderr=subprocess.PIPE).returncode, 0)

    def test_untrusted_workflow_has_no_signing_or_write_authority(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text().split('  macos-signed:\n')[0]
        for forbidden in ['pull_request_target', 'secrets.', 'contents: write', 'self-hosted']:
            self.assertNotIn(forbidden, workflow)
        self.assertIn('contents: read', workflow)
        actions = re.findall(r'uses: ([^\s]+)', workflow)
        self.assertTrue(actions)
        for action in actions:
            if action == './.github/workflows/dependency-qualification.yml':
                # Same-commit reusable workflow; no signing or write authority.
                nested_workflow = (ROOT / action).read_text()
                for forbidden in ['pull_request_target', 'secrets.', 'contents: write', 'self-hosted']:
                    self.assertNotIn(forbidden, nested_workflow)
                self.assertIn('contents: read', nested_workflow)
                for nested in re.findall(r'uses: ([^\s]+)', nested_workflow):
                    self.assertRegex(nested, r'@([0-9a-f]{40})$')
                self.assertEqual(nested_workflow.count('actions/checkout@'),
                                 nested_workflow.count('persist-credentials: false'))
                continue
            if action == './.github/actions/dependency-cache':
                # Local code is pinned by the checked-out root commit. Its
                # external actions must obey the same immutable-SHA policy.
                composite = (ROOT / '.github/actions/dependency-cache/action.yml').read_text()
                self.assertNotIn('secrets.', composite)
                for nested in re.findall(r'uses: ([^\s]+)', composite):
                    self.assertRegex(nested, r'@([0-9a-f]{40})$')
                continue
            self.assertRegex(action, r'@([0-9a-f]{40})$')
        self.assertEqual(workflow.count('actions/checkout@'), workflow.count('persist-credentials: false'))

    def test_signing_requires_explicit_dispatch_and_protected_environment(self):
        caller = (ROOT / '.github/workflows/build.yml').read_text().split('  macos-signed:\n')[1]
        self.assertIn("github.event_name == 'workflow_dispatch' && inputs.signed", caller)
        self.assertIn('needs: policy', caller)
        workflow = caller
        self.assertFalse((ROOT / '.github/workflows/sign-macos.yml').exists())
        self.assertIn("github.event_name == 'workflow_dispatch'", workflow)
        self.assertIn('environment: macos-signing', workflow)
        self.assertIn('runs-on: xcode-27', workflow)
        for forbidden in ('pull_request_target', 'secrets: inherit', 'contents: write', 'self-hosted'):
            self.assertNotIn(forbidden, workflow)
        before, signing = workflow.split('      - name: Build, sign, notarize and verify\n')
        self.assertNotIn('secrets.', before)
        secret_step, after = signing.split('      - name: Remove temporary signing material\n')
        self.assertEqual(secret_step.count('secrets.'), 7)
        self.assertNotIn('secrets.', after)
        self.assertIn('if: always()', after)
        self.assertIn('path: ${{ env.PLANK_ARTIFACT_ROOT }}/', after)
        self.assertNotIn('RUNNER_TEMP', after)

    def test_host_floor_input_is_available_before_either_mac_build(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        self.assertIn("options: ['26.7', '27.0']", workflow)
        self.assertIn("REQUESTED_PRODUCT: ${{ inputs.product || 'all' }}", workflow)
        self.assertIn("REQUESTED_MACOS_HOST_MIN_OS: ${{ inputs.macos_host_min_os || '26.7' }}", workflow)
        for job in ('macos', 'macos-signed'):
            body = workflow.split('  ' + job + ':\n', 1)[1].split('\n  macos-signed:', 1)[0]
            self.assertLess(body.index('python3 scripts/ci/context.py'),
                            body.index('Restore and verify dependencies'))
        # Manual comparison builds, including each OS floor, have their own
        # run IDs. Signing has no auto-cancel group.
        unsigned, signing = workflow.split('  macos-signed:\n')
        self.assertIn("github.event_name == 'workflow_dispatch' && github.run_id",
                      unsigned.split('  macos:\n')[1])
        self.assertNotIn('cancel-in-progress:', signing)

    def test_all_root_workflows_use_current_node_actions(self):
        for path in (ROOT / '.github/workflows').glob('*.yml'):
            workflow = path.read_text()
            for action in re.findall(r'uses: (actions/checkout@[^\s]+)', workflow):
                self.assertEqual(action, 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1')


if __name__ == '__main__':
    unittest.main()
