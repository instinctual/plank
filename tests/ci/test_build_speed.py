"""Exercise the actual Bash helpers with isolated fixtures and a fake compiler."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class BuildSpeedTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)

    def shell(self, script, **env):
        return subprocess.run(['bash', '-euc', 'set -o pipefail\n' + script], cwd=self.work,
                              env=dict(PATH=os.environ['PATH'], ROOT=str(ROOT), **env),
                              timeout=15, capture_output=True, text=True)

    def test_parallel_jobs_overlap_and_propagate_each_failure(self):
        for failed in ('none', 'first', 'second'):
            result = self.shell('''
source "$ROOT/scripts/test/parallel-tests.sh"
check_peer() {
    touch "$FAIL-$1"
    for i in {1..100}; do
        if [[ -e "$FAIL-$2" ]]; then break; fi
        sleep 0.02
    done
    [[ -e "$FAIL-$2" ]]
    [[ $FAIL != "$1" ]]
    echo "finished $1"
}
first() { check_peer first second; }
second() { check_peer second first; }
plank_parallel_tests "$PWD/$FAIL" first second
echo done
''', FAIL=failed)
            self.assertEqual(result.returncode == 0, failed == 'none', result.stderr)
            for label in ('first', 'second'):
                self.assertEqual('finished ' + label in result.stdout, label != failed)
            self.assertEqual('done' in result.stdout, failed == 'none')

    def test_object_group_uses_one_compilation_per_source_and_preserves_link_order(self):
        compiler = self.work / 'compiler-tools/clang'
        compiler.parent.mkdir()
        compiler.write_text('''#!/bin/bash
set -eu
[[ $1 = -fobjc-arc && $2 = "-Iheader path" && $3 = -c && $5 = -o && $# = 6 ]]
[[ $4 != fail.m ]] || exit 4
[[ $4 != missing.m ]] || exit 0
echo "$4" > "$6"
''')
        compiler.chmod(0o700)
        env = dict(GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted',
                   PLANK_WORK_ROOT=str(self.work), PLANK_QMAKE_COMPILER_CACHE=str(compiler.parent))
        command = '''
source "$ROOT/scripts/build/macos-host-objects.sh"
plank_macos_compile_objects "$PWD/$group" -fobjc-arc "-Iheader path" -- "A B/test.m" "C/test.m" "$last"
cat "${PLANK_MACOS_OBJECTS[@]}"
'''
        result = self.shell(command, group='test', last='end.m', **env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), ['A B/test.m', 'C/test.m', 'end.m'])
        for directory, last in [('test', 'end.m'), ('failed', 'fail.m'), ('empty', 'missing.m')]:
            self.assertNotEqual(self.shell(command, group=directory, last=last, **env).returncode, 0)
        self.assertNotEqual(self.shell(command, group='signed', last='end.m',
                                       PLANK_CI_SIGNED='true', **env).returncode, 0)

    def test_development_cannot_write_caches_or_publish_a_package(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        for job in ('linux-host', 'linux-client', 'macos'):
            block = re.split(r'\n  [a-z][a-z0-9-]+:\n', workflow.split(f'\n  {job}:\n')[1])[0]
            self.assertIn('PLANK_CI_DEVELOPMENT: ${{ needs.policy.outputs.development }}', block)
            steps = [s for s in block.split('\n      - ') if
                     'operation: save' in s or 'actions/cache/save@' in s or 'actions/upload-artifact@' in s]
            self.assertGreaterEqual(len(steps), 2)
            for step in steps:
                self.assertIn("needs.policy.outputs.development == 'false'", step)
        self.assertNotIn('PLANK_CI_DEVELOPMENT', workflow.split('\n  macos-signed:\n')[1])
        for path in (ROOT / 'scripts/package').glob('*.sh'):
            self.assertNotIn('--development', path.read_text(), path)

    def test_shell_rejects_ineligible_development_builds(self):
        env = dict(GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted', GITHUB_EVENT_NAME='push',
                   PLANK_CI_DEVELOPMENT='true', GITHUB_REF_TYPE='branch', PLANK_BUILD_BRANCH='dev-screen',
                   GITHUB_REF_NAME='dev-screen', GITHUB_REF='refs/heads/dev-screen')
        script = 'bash "$ROOT/scripts/ci/require-development.sh"'
        self.assertEqual(self.shell(script, **env).returncode, 0)
        for key, value in (('GITHUB_EVENT_NAME', 'pull_request'), ('GITHUB_REF_TYPE', 'tag'),
                           ('PLANK_BUILD_BRANCH', 'main'), ('GITHUB_ACTIONS', 'false'),
                           ('PLANK_CI_SIGNED', 'true'), ('PLANK_CI_DEVELOPMENT', 'false')):
            self.assertNotEqual(self.shell(script, **dict(env, **{key: value})).returncode, 0)
        for product in ('host-package-binaries', 'client-package-binaries', 'macos-host', 'macos-client'):
            script = f'bash "$ROOT/scripts/build/build-{product}.sh" --development'
            result = self.shell(script, **dict(env, PLANK_CI_SIGNED='true'))
            self.assertNotEqual(result.returncode, 0)
