import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('affected_products', ROOT / 'scripts/ci/affected-products.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class AffectedProducts(unittest.TestCase):
    def test_development_requires_opt_in_and_never_runs_for_releases_or_prs(self):
        def scope(event_name, ref, request=False, default='main'):
            event = {'repository': {'default_branch': default}, 'inputs': {'development': request}}
            return module.development_build(event, event_name, ref)

        self.assertTrue(scope('push', 'refs/heads/dev-toolbar'))
        self.assertTrue(scope('workflow_dispatch', 'refs/heads/experiment', 'true'))
        self.assertFalse(scope('workflow_dispatch', 'refs/heads/dev-toolbar'))
        self.assertFalse(scope('push', 'refs/heads/experiment'))
        self.assertFalse(scope('push', 'refs/heads/dev-other', default='dev-other'))
        self.assertFalse(scope('pull_request', 'refs/heads/dev-toolbar'))
        for ref in ('refs/heads/main', 'refs/heads/release', 'refs/heads/release-2',
                    'refs/heads/release/2', 'refs/tags/dev-toolbar', 'refs/pull/2/merge'):
            self.assertFalse(scope('push', ref))
            with self.assertRaises(ValueError):
                scope('workflow_dispatch', ref, True)

    def test_development_rejects_signing_clean_bootstrap_and_diagnostics(self):
        for product in module.PRODUCTS:
            request = {'product': product, 'development': 'true'}
            module.validate_dispatch(request)
            for key in ('clean_bootstrap', 'signed'):
                with self.assertRaises(ValueError):
                    module.validate_dispatch(dict(request, **{key: 'true'}))
        for product in ('dependency-tests', 'all', 'linux-native10-tests', 'macos-fullscreen-probe'):
            with self.assertRaises(ValueError):
                module.validate_dispatch({'product': product, 'development': True})
        with self.assertRaises(ValueError):
            module.validate_dispatch({'product': 'macos-host', 'development': True, 'macos_host_min_os': '27.0'})

    def test_policy_and_packaged_inputs(self):
        self.assertEqual(module.affected(['tests/ci/test_context.py', 'scripts/ci/affected-products.py']), [])
        self.assertEqual(module.affected(['packaging/client/config/plank-client.conf']), list(module.CLIENTS))
        for direction in ('receive', 'send'):
            self.assertEqual(module.affected([f'packaging/common/linux/10-plank-{direction}-buffer.conf']),
                             sorted(module.LINUX_PRODUCTS))
        self.assertEqual(module.affected(['scripts/ci/test-qt-session.sh', 'scripts/build/build-macos-host.sh']),
                         ['linux-client', 'macos-host'])

    def test_new_branch_merge_base_and_renamed_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            def git(*args):
                return subprocess.check_output(['git', '-C', directory, '-c', 'user.name=CI fixture',
                    '-c', 'user.email=ci@example.invalid', '-c', 'commit.gpgsign=false', *args], text=True).strip()
            git('init', '-q')
            old = Path(directory) / 'apps/client/app/res/changelog.md'
            old.parent.mkdir(parents=True)
            old.write_text('embedded')
            git('add', '.')
            git('commit', '-qm', 'Initial input')
            git('update-ref', 'refs/remotes/origin/main', 'HEAD')
            git('mv', str(old), 'README.md')
            git('commit', '-qm', 'Move input to documentation')
            event = {'before': '0' * 40, 'ref': 'refs/heads/topic', 'created': True,
                     'repository': {'default_branch': 'main'}}
            with patch.dict(module.os.environ, GIT_DIR=directory + '/.git', GIT_WORK_TREE=directory):
                self.assertEqual(module.select(event, 'push', 'HEAD'), list(module.CLIENTS))
                self.assertEqual(module.select({'before': 'HEAD^'}, 'push', 'HEAD'), list(module.CLIENTS))
                self.assertEqual(module.select(dict(event, ref='refs/heads/main'), 'push', 'HEAD'),
                                 list(module.PRODUCTS))
                event['repository']['default_branch'] = 'absent'
                self.assertEqual(module.select(event, 'push', 'HEAD'), list(module.PRODUCTS))

    def test_dispatch_rejects_legacy_signing_inputs_and_the_local_only_probe(self):
        for product in ('all', *module.PRODUCTS, 'macos-client-videotoolbox-probe'):
            module.validate_dispatch({'product': product})
            for flag in (True, 'true', False, 'false'):
                with self.subTest(product=product, flag=flag), self.assertRaises(ValueError):
                    module.validate_dispatch({'product': product, 'signed': flag})
        for values in ({'product': 'macos-fullscreen-probe'},
                       {'product': 'macos-fullscreen-probe', 'signed': 'true'},
                       {'product': 'macos-client', 'macos_host_min_os': '27.0'}):
            with self.assertRaises(ValueError):
                module.validate_dispatch(values)
        module.validate_dispatch({'product': 'macos-host', 'macos_host_min_os': '27.0'})

    def test_documentation_only_skips_packages(self):
        self.assertEqual(module.affected(['HANDOFF.md', 'docs/development/plans/example.plan',
                                          'CHANGELOG.txt', 'scripts/test/check-release-changelog.py']), [])
        self.assertEqual(module.affected(['CHANGELOG.txt', 'apps/client/app/res/changelog.md']),
                         ['linux-client', 'macos-client'])

    def test_loader_pins_use_the_dedicated_workflow_even_in_mixed_diffs(self):
        loader = 'apps/host/linux/third-party/build-deps/third-party/FFmpeg/Vulkan-Loader'
        self.assertIn(loader, module.VULKAN_INPUTS)
        tracked = subprocess.check_output(['git', '-C', str(ROOT), 'ls-files', '-z'], text=True).split('\0')
        for path in module.VULKAN_INPUTS:
            self.assertIn(path, tracked, path)
            self.assertEqual(module.affected([path]), ['vulkan'])
        self.assertEqual(module.affected([loader, 'apps/host/linux/src/video.cpp']), ['linux-host', 'vulkan'])
        self.assertEqual(module.affected(['apps/host/linux/third-party/googletest']), ['linux-host', 'vulkan'])
        for paths in ([loader, 'unknown'], ['unknown', loader]):
            self.assertEqual(module.affected(paths), [*module.PRODUCTS, 'vulkan'])
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        job = workflow.split('\n  dependency-tests:\n')[1].split('\n  policy:\n')[0]
        self.assertIn('options: [all, transport, vulkan]', workflow)
        self.assertIn("if: ${{ inputs.product == 'dependency-tests' }}", job)
        self.assertIn('uses: ./.github/workflows/dependency-qualification.yml', job)
        self.assertIn("scope: ${{ inputs.dependency_scope || 'all' }}", job)

    def test_native_apple_changes_use_the_dedicated_workflow(self):
        native = ['scripts/build/apple_archive.py', 'apps/apple-client/visionos-native/CMakeLists.txt',
                  '.github/workflows/apple-native.yml', 'scripts/ci/apple-native.py',
                  'apps/avp-relay/drawing/src/protocol.c', '.github/workflows/avp-relay.yml']
        self.assertEqual(module.affected(native), [])
        for name in ["macrawwacom.cpp", "macrawwacomlogic.h", "macwacomcapturelease.h"]:
            self.assertEqual(module.affected(["apps/client/app/streaming/input/" + name]), ["macos-client"])
        self.assertEqual(module.affected(native + ['apps/client/app/example.cpp']),
                         ['linux-client', 'macos-client'])

    def test_gitlinks_and_shared_changes(self):
        self.assertEqual(module.affected(['apps/host/linux']), ['linux-host'])
        self.assertEqual(module.affected(['apps/client']), ['linux-client', 'macos-client'])
        for path in ['protocol/plank-transport/src/native.rs', 'third_party/kyber-kymux',
                     'packaging/VERSION', '.github/workflows/build.yml', 'unknown-path']:
            self.assertEqual(module.affected([path]), list(module.PRODUCTS))

    def test_product_build_recipes_and_shared_ffmpeg(self):
        for path, products in module.SHARED_INPUTS.items():
            self.assertTrue((ROOT / path).is_file(), path)
            self.assertEqual(module.affected([path]), sorted(products))
        for product, files in module.BUILD_INPUTS.items():
            for file in files:
                self.assertTrue((ROOT / file).is_file(), file)
                self.assertEqual(module.affected([file]), [product], file)
        self.assertEqual(module.affected(["scripts/build/desktop-ffmpeg.lock"]),
                         ["linux-client", "linux-host", "macos-client"])

    def test_linux_capture_qualification_is_host_only(self):
        fixtures = ['tests/video/native10/handoff.cpp', 'tests/video/native10/receiver.c',
                    'tests/video/nvenc-profile-probe.cpp', 'tests/video/test-linux-cuda-scaling.py',
                    'tests/packaging/test-encoder-probe-order.py']
        self.assertEqual(module.affected(fixtures), ['linux-host'])
        self.assertEqual(module.affected(fixtures + ['apps/client/streaming-core/src/VideoStream.c']),
                         ['linux-client', 'linux-host', 'macos-client'])
        self.assertEqual(module.affected(fixtures + ['packaging/VERSION']), list(module.PRODUCTS))

    def test_desktop_backend_ownership(self):
        base = 'apps/client/app/streaming/'
        mac = base + 'qt/metalsessionshell.mm'
        linux = base + 'audio/renderers/pipewire.cpp'
        self.assertEqual(module.affected([mac]), ['macos-client'])
        self.assertEqual(module.affected([linux]), ['linux-client'])
        self.assertEqual(module.affected([linux, mac]), list(module.CLIENTS))
        for fixture in ('clientidentity', 'qtsystemproperties', 'qtsession', 'pipewireaudio'):
            self.assertEqual(module.affected([f'apps/client/tests/{fixture}/test_{fixture}.cpp']),
                             ['linux-client'])
        for fixture in ('macqtwindow', 'macqtsession', 'macnativeaudio'):
            self.assertEqual(module.affected([f'apps/client/tests/{fixture}/{fixture}.pro']),
                             ['macos-client'])
        self.assertEqual(module.affected(['apps/client/tests/plankclientpolicy/plankclientpolicy.pro']),
                         list(module.CLIENTS))
        self.assertEqual(module.affected(['scripts/test/run-source-first-fec.sh']), list(module.HOSTS))
        self.assertEqual(module.affected([base + 'qt/qtsession.pri']), list(module.CLIENTS))
        for common in ('qt/sessionwindow.cpp', 'qt/SessionSurface.qml', 'qt/sessionshell.h'):
            self.assertEqual(module.affected([base + common]), list(module.CLIENTS))

    def test_platform_paths_union(self):
        self.assertEqual(module.affected(['apps/host/macos/media/native-video.m',
                                         'packaging/client/linux/control']), ['linux-client', 'macos-host'])

    def test_compiled_mac_configuration_and_embedded_client_changelog(self):
        config = 'apps/host/macos/session/host-configuration.'
        changelog = 'apps/client/app/res/changelog.md'
        for suffix in ('m', 'h'):
            self.assertEqual(module.affected([config + suffix]), ['macos-client', 'macos-host'])
        self.assertEqual(module.affected([changelog]), ['linux-client', 'macos-client'])
        self.assertEqual(module.affected([changelog, config + 'm', 'docs/README.md']),
                         ['linux-client', 'macos-client', 'macos-host'])

    def test_manual_and_missing_history_build_everything(self):
        self.assertEqual(module.select({}, 'workflow_dispatch', 'head'), list(module.PRODUCTS))
        self.assertEqual(module.select({'before': '0' * 40}, 'push', 'head'), list(module.PRODUCTS))
        with patch.object(module.subprocess, 'check_output', side_effect=module.subprocess.CalledProcessError(1, 'git')):
            self.assertEqual(module.select({'before': 'missing'}, 'push', 'head'), list(module.PRODUCTS))

    def test_deleted_paths_are_still_inputs(self):
        with patch.object(module.subprocess, 'check_output', return_value=b'apps/host/linux\0HANDOFF.md\0'):
            self.assertEqual(module.select({'before': 'base'}, 'push', 'head'), ['linux-host'])
