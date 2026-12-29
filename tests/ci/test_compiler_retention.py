from pathlib import Path
import runpy
import unittest


ROOT = Path(__file__).resolve().parents[2]
superseded = runpy.run_path(str(ROOT / 'scripts/maintenance/prune-compiler-caches.py'))['superseded']
MAIN = 'refs/heads/main'
TOPIC = 'refs/heads/topic'


def entry(number, ref=MAIN, platform='linux-host', toolchain='a', **overrides):
    key = f'plank-{platform}-compiler-v1-{toolchain * 64}-{"b" * 40}'
    if platform.startswith('linux-'):
        key += f'-{number}-1'
    return dict({'id': number, 'ref': ref, 'key': key, 'version': 'v', 'size_in_bytes': 100,
                 'created_at': f'2026-12-01T00:00:{number:02d}Z'}, **overrides)


class CompilerRetention(unittest.TestCase):
    def test_only_superseded_copies_with_the_same_toolchain_and_cache_version(self):
        caches = [entry(1), entry(3), entry(2), entry(4, TOPIC), entry(5, TOPIC),
                  entry(6, version='other'), entry(7, platform='macos-client'),
                  entry(8, toolchain='c'), entry(9, size_in_bytes=0), entry(3)]
        self.assertCountEqual([item['id'] for item in superseded(caches, {MAIN, TOPIC}, MAIN)], [1, 4])

    def test_deleted_branch_requires_a_matching_default_restore(self):
        caches = [entry(1, TOPIC), entry(2, TOPIC, platform='macos-client'), entry(3),
                  entry(4, 'refs/pull/1/merge'), entry(5, TOPIC, key='plank-linux-client-ffmpeg-v3-x'),
                  entry(6, TOPIC, key=entry(6)['key'] + '-other'), entry(7, TOPIC, version='')]
        self.assertEqual(list(superseded(caches, {MAIN}, MAIN)), [entry(1, TOPIC)])
        with self.assertRaises(ValueError):
            list(superseded(caches, set(), MAIN))

    def test_only_trusted_maintenance_can_delete_caches(self):
        for file in (ROOT / '.github/workflows').glob('*.yml'):
            workflow = file.read_text()
            if file.stem != 'compiler-cache-maintenance':
                self.assertNotIn('actions: write', workflow)
                continue
            self.assertIn("github.ref == 'refs/heads/main'", workflow)
            self.assertNotIn('pull_request', workflow)
            self.assertNotIn('workflow_run', workflow)
            self.assertNotIn('schedule', workflow)
            self.assertIn('type: boolean\n        default: false', workflow)
            self.assertIn('APPLY: ${{ inputs.apply }}', workflow)
            self.assertIn('if [[ "$APPLY" == true ]]; then args+=(--apply); fi', workflow)
