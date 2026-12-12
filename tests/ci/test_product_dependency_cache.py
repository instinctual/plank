"""Dependency isolation and fail-closed restore tests; no downloads or builds."""
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('product_cache', ROOT / 'scripts/ci/cache-dependencies.py')
cache = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cache)


class ProductDependencyCacheTests(unittest.TestCase):
    def test_report_lists_only_this_products_verified_components(self):
        result = io.StringIO()
        cache.report_restores('linux-client', {'ffmpeg': 'internal-key'}, result)
        self.assertIn('ffmpeg — restored and verified', result.getvalue())
        self.assertIn('cargo — not restored', result.getvalue())
        self.assertNotIn('internal-key', result.getvalue())
        self.assertNotIn('boost', result.getvalue())

    def test_host_source_preparation_keeps_exact_pins_without_full_history(self):
        root = Path('/source-fixture')
        with patch.object(cache.subprocess, 'run') as run:
            cache.prepare_sources(root, 'linux-host')
        commands = [call.args[0] for call in run.call_args_list]
        self.assertEqual(len(commands), 1)
        command = commands[0]
        self.assertEqual(command[:command.index('--')], [
            'git', '-C', str(root), 'submodule', 'update', '--init',
            '--checkout', '--depth', '1', '--jobs', '4'])
        paths = command[command.index('--') + 1:]
        self.assertCountEqual(paths, [cache.HOST_THIRD_PARTY + name for name in (
            'Simple-Web-Server', 'googletest', 'lizardbyte-common',
            'build-deps/third-party/FFmpeg/FFmpeg', 'build-deps/third-party/FFmpeg/nv-codec-headers')])
        pins = subprocess.check_output(['git', '-C', str(ROOT), 'ls-files', '--stage', '--', *paths],
                                       text=True).splitlines()
        self.assertCountEqual([s.split('\t')[1] for s in pins if s.startswith('160000 ')], paths)
        _, media = cache.dependency_inputs(ROOT, 'linux-host', 'ffmpeg')
        self.assertEqual({cache.HOST_DEPS + '/' + p for p in media},
                         {p for p in paths if p.startswith(cache.HOST_DEPS + '/')})
        self.assertIn('-DBUILD_FFMPEG_VULKAN=OFF', (ROOT / cache.RECIPES / 'host-ffmpeg.sh').read_text())
        self.assertTrue(all(call.kwargs['check'] for call in run.call_args_list))

    def test_client_source_is_present_without_submodule_fetches(self):
        with patch.object(cache.subprocess, 'run') as run:
            for product in ('linux-client', 'macos-client'):
                cache.prepare_sources(Path('/source-fixture'), product)
        run.assert_not_called()

    def test_rocky_ffmpeg_gitlink_matches_the_desktop_release(self):
        version, digest, commit = (ROOT / cache.FFMPEG_LOCK).read_text().split()
        self.assertEqual(cache.desktop_ffmpeg(ROOT), "ffmpeg-" + version)
        path = cache.HOST_DEPS + "/third-party/FFmpeg/FFmpeg"
        gitlink = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "--stage", "--", path], text=True)
        mode, actual, _rest = gitlink.split(maxsplit=2)
        self.assertEqual((mode, actual), ("160000", commit))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name) / 'source'
        self.deps = Path(self.tmp.name) / 'deps'
        self.tools = {'platform': {'architecture': 'fixture', 'os': 'fixture'},
                      'compiled': {'sdk': 'fixture', 'packages': ['lib=1']}}
        inputs = (
            'scripts/ci/cache-dependencies.py', 'rust-toolchain.toml', 'scripts/build/rust-toolchain.sh',
            'protocol/plank-transport/Cargo.toml', 'protocol/plank-transport/Cargo.lock',
            'third_party/quinn-proto-0.11.19/Cargo.toml',
            'third_party/quinn-proto-0.11.19/Cargo.lock',
            'scripts/build/build-paths.sh', 'scripts/build/build-client-ffmpeg.sh',
            'scripts/build/bootstrap-macos-client-deps.sh', 'scripts/build/macos-client-target.sh',
            'scripts/build/relocate-openssl-pc.py', 'scripts/build/sanitize-ffmpeg-build-info.py',
            'scripts/build/verify-host-dependency-patches.sh', cache.IDENTITY_PATCH, cache.VIDEOTOOLBOX_PATCH,
        )
        for name in (*inputs, *(str(p.relative_to(ROOT)) for p in
                                (ROOT / cache.RECIPES).glob('*.sh'))):
            self.write(self.root / name, 'fixture')
        self.write(self.root / cache.FFMPEG_LOCK, (ROOT / cache.FFMPEG_LOCK).read_text())
        self.host_deps = self.root / cache.HOST_DEPS
        self.write(self.host_deps / 'CMakeLists.txt', 'fixture')
        subprocess.run(['git', 'init', '-q', str(self.root)], check=True)
        subprocess.run(['git', '-C', str(self.host_deps), 'add', '.'], check=True)
        subprocess.run(['git', '-C', str(self.host_deps), '-c', 'user.name=CI fixture',
                        '-c', 'user.email=ci@example.org', 'commit', '-qm', 'Fixture'], check=True)

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def key(self, product, component, tools=None):
        return cache.fingerprint(self.root, self.deps, product, component, tools or self.tools)

    def keys(self):
        return {(product, component): self.key(product, component)
                for product, components in cache.COMPONENTS.items() for component in components}

    def assert_changes_only(self, path, expected):
        before = self.keys()
        self.write(self.root / path, 'changed')
        after = self.keys()
        self.assertEqual({pair for pair in before if before[pair] != after[pair]}, expected)
        self.write(self.root / path, 'fixture')

    def test_application_version_and_orchestration_changes_do_not_invalidate(self):
        keys = self.keys()
        for name in ('packaging/VERSION', 'apps/host/macos/example.m',
                     'apps/client/app/example.cpp', 'scripts/ci/bootstrap.sh',
                     'scripts/ci/build.sh', '.github/workflows/build.yml', 'scripts/ci/cache-dependencies.py'):
            self.write(self.root / name, 'application or orchestration change')
            self.assertEqual(keys, self.keys())

    def test_host_dependency_documentation_commit_preserves_libraries(self):
        before = self.keys()
        self.write(self.host_deps / 'README.md', 'documentation only')
        subprocess.run(['git', '-C', str(self.host_deps), 'add', '.'], check=True)
        subprocess.run(['git', '-C', str(self.host_deps), '-c', 'user.name=CI fixture',
                        '-c', 'user.email=ci@example.org', 'commit', '-qm', 'Document build'], check=True)
        self.assertEqual(before, self.keys())

    def test_only_host_media_inputs_invalidate_the_host_ffmpeg_cache(self):
        before = self.keys()
        host = self.root / 'apps/host/linux'
        self.write(host / 'src/input.cpp', 'unrelated host change')
        subprocess.run(['git', '-C', str(host), 'add', 'src/input.cpp'], check=True)
        self.assertEqual(before, self.keys())
        pin = 'third-party/build-deps/third-party/FFmpeg/nv-codec-headers'
        subprocess.run(['git', '-C', str(self.root), 'update-index', '--add', '--cacheinfo',
                        '160000,' + 'a' * 40 + ',apps/host/linux/' + pin], check=True)
        after = self.keys()
        self.assertEqual({key for key in before if before[key] != after[key]}, {('linux-host', 'ffmpeg')})

    def test_disabled_vulkan_pins_patches_and_tests_do_not_invalidate_host_media(self):
        before = self.keys()
        for path in ('tests/vulkan-loader/id-filter-allocation-tests.patch', 'tests/apply-git-patch.cmake',
                     'patches/FFmpeg/FFmpeg/vulkan/change.patch', 'renovate.json'):
            self.write(self.host_deps / path, 'test only')
        subprocess.run(['git', '-C', str(self.host_deps), 'add', '.'], check=True)
        for pin in ('Vulkan-Headers', 'Vulkan-Loader'):
            subprocess.run(['git', '-C', str(self.root), 'update-index', '--add', '--cacheinfo',
                            '160000,' + 'b' * 40 + ',' + cache.HOST_DEPS + '/third-party/FFmpeg/' + pin],
                           check=True)
        self.assertEqual(before, self.keys())
        patch_file = 'patches/FFmpeg/FFmpeg/cbs/01-explicit-intmath.patch'
        self.write(self.host_deps / patch_file, 'active patch')
        subprocess.run(['git', '-C', str(self.host_deps), 'add', patch_file], check=True)
        self.assertNotEqual(before['linux-host', 'ffmpeg'], self.key('linux-host', 'ffmpeg'))

    def test_videotoolbox_patch_only_changes_mac_libraries(self):
        self.assert_changes_only(cache.VIDEOTOOLBOX_PATCH, {('macos-client', 'native')})

    def test_rocky_ignores_utilities_but_keeps_headers_and_runtime_libraries(self):
        packages = ['gcc-toolset-14-gcc=14', 'openssl-libs=3', 'libX11-devel=1',
                    'cuda-toolkit=13', 'pulseaudio-libs=16', 'git=2', 'vim-minimal=9']
        selected = cache.rocky_build_packages(packages)
        self.assertEqual(selected, sorted(packages[:5]))
        self.assertEqual(selected, cache.rocky_build_packages(packages[:5] + ['git=3', 'vim-minimal=10']))
        self.assertNotEqual(selected, cache.rocky_build_packages(['openssl-libs=4'] + packages[:1]))

    def test_mac_image_rollout_does_not_invalidate_downloaded_inputs(self):
        with patch.object(cache.platform, 'system', return_value='Darwin'), \
             patch.object(cache.platform, 'machine', return_value='arm64'):
            with patch.dict(cache.os.environ, {'ImageVersion': 'first'}):
                before = cache.toolchain_inputs('macos-host')
            with patch.dict(cache.os.environ, {'ImageVersion': 'second'}):
                self.assertEqual(before, cache.toolchain_inputs('macos-host'))

    def test_transport_lock_and_manifest_only_invalidate_cargo(self):
        expected = {(product, 'cargo') for product in cache.PRODUCTS}
        for name in ('Cargo.lock', 'Cargo.toml'):
            self.assert_changes_only('protocol/plank-transport/' + name, expected)

    def test_vendor_test_inputs_only_invalidate_host_cargo(self):
        for name in ('Cargo.lock', 'Cargo.toml'):
            self.assert_changes_only('third_party/quinn-proto-0.11.19/' + name,
                                     {('linux-host', 'cargo')})

    def test_rust_toolchain_invalidates_rust_and_cargo_not_libraries(self):
        expected = {(product, component) for product in cache.PRODUCTS
                    for component in ('rust', 'cargo')}
        for name in ('rust-toolchain.toml', 'scripts/build/rust-toolchain.sh', cache.RECIPES + 'rust.sh'):
            self.assert_changes_only(name, expected)

    def test_packagers_require_one_numeric_rust_release(self):
        check = ['bash', '-c', 'source "$1"; plank_rust_channel "$2"', 'check',
                 str(ROOT / 'scripts/build/rust-toolchain.sh'), str(self.root)]
        for channels, expected in ((['1.2.3'], '1.2.3'), (['stable'], None),
                                   (['1.2.3', '2.3.4'], None), ([], None)):
            with self.subTest(channels=channels):
                (self.root / 'rust-toolchain.toml').write_text('[toolchain]\n' + ''.join(
                    f'channel = "{version}"\n' for version in channels))
                result = subprocess.run(check, capture_output=True, text=True)
                self.assertEqual(result.returncode == 0, expected is not None)
                if expected:
                    self.assertEqual(result.stdout.strip(), expected)

    def test_library_recipes_invalidate_only_their_dependency(self):
        for recipe, pair in (
            ('boost.sh', ('linux-host', 'boost')),
            ('host-ffmpeg.sh', ('linux-host', 'ffmpeg')),
            ('client-ffmpeg.sh', ('linux-client', 'ffmpeg')),
            ('macos-libraries.sh', ('macos-client', 'native')),
            ('qt.sh', ('macos-client', 'qt')),
        ):
            self.assert_changes_only(cache.RECIPES + recipe, {pair})

    def test_ffmpeg_patch_does_not_invalidate_qt_rust_or_boost(self):
        expected = {('linux-client', 'ffmpeg'), ('macos-client', 'native')}
        self.assert_changes_only(cache.IDENTITY_PATCH, expected)
        self.assert_changes_only(cache.CLIENT_PATCHES + '/new.patch', expected)

    def test_native_library_helpers_do_not_invalidate_qt(self):
        expected = {('macos-client', 'native')}
        self.assert_changes_only('scripts/build/bootstrap-macos-client-deps.sh', expected)
        self.assert_changes_only('scripts/build/relocate-openssl-pc.py', expected)
        self.assert_changes_only('scripts/build/build-paths.sh',
                                 expected | {('linux-client', 'ffmpeg')})

    def test_ubuntu_has_no_sdl_cache(self):
        self.assertNotIn('native', cache.COMPONENTS['linux-client'])
        self.assertFalse((ROOT / 'scripts/ci/dependencies/client-sdl.sh').exists())

    def test_host_codec_tree_changes_only_invalidate_host_ffmpeg(self):
        self.assert_changes_only(cache.HOST_DEPS + '/CMakeLists.txt', {('linux-host', 'ffmpeg')})
        with patch.object(cache, 'output', side_effect=lambda cmd: '0' * 40 if 'rev-parse' in cmd
                          else '160000 ' + '1' * 40 + ' 0\tFFmpeg/source'):
            before = self.key('linux-host', 'ffmpeg')
        with patch.object(cache, 'output', side_effect=lambda cmd: '0' * 40 if 'rev-parse' in cmd
                          else '160000 ' + '2' * 40 + ' 0\tFFmpeg/source'):
            self.assertNotEqual(before, self.key('linux-host', 'ffmpeg'))

    def test_compiler_sdk_or_package_updates_only_invalidate_compiled_libraries(self):
        before = self.keys()
        self.tools['compiled'] = {'sdk': 'new', 'packages': ['lib=2']}
        after = self.keys()
        self.assertEqual({pair for pair in before if before[pair] != after[pair]},
                         {('linux-host', 'ffmpeg'), ('linux-client', 'ffmpeg'),
                          ('macos-client', 'native')})

    def ubuntu_tools(self, packages, image='first', description='Ubuntu'):
        def command(args):
            return '\n'.join(packages) if args[0] == 'dpkg-query' else 'fixture tool version'
        with patch.object(cache.platform, 'system', return_value='Linux'), \
             patch.object(cache.platform, 'machine', return_value='x86_64'), \
             patch.object(cache.Path, 'read_text', return_value=(
                 f'ID=ubuntu\nVERSION_ID="26.04"\nPRETTY_NAME="{description}"\n')), \
             patch.dict(cache.os.environ, {'ImageVersion': image}), \
             patch.object(cache, 'output', side_effect=command):
            return cache.toolchain_inputs('linux-client')

    def test_ubuntu_image_and_unrelated_runtime_updates_do_not_invalidate(self):
        tools = self.ubuntu_tools(['libva-dev:amd64=1', 'libc6=2', 'gnome-shell=1', 'base-files=1'])
        newer = self.ubuntu_tools(['libva-dev:amd64=1', 'libc6=2', 'gnome-shell=2', 'base-files=2'],
                                  image='second', description='Ubuntu new description')
        self.assertEqual(tools, newer)
        self.assertNotIn('runner_image', tools['platform'])
        for component in cache.COMPONENTS['linux-client']:
            self.assertEqual(self.key('linux-client', component, tools),
                             self.key('linux-client', component, newer))

    def test_ubuntu_header_and_abi_updates_still_invalidate_libraries(self):
        packages = ['libva-dev:amd64=1', 'libc6=2', 'wayland-protocols=3', 'libwayland-bin=4']
        tools = self.ubuntu_tools(packages)
        for changed in ('libva-dev:amd64=2', 'libc6=3', 'wayland-protocols=4',
                        'libwayland-bin=5', 'new-optional-codec-dev=1'):
            name = changed.split('=', 1)[0]
            newer = self.ubuntu_tools([p for p in packages if not p.startswith(name + '=')] + [changed])
            for component in ('ffmpeg',):
                self.assertNotEqual(self.key('linux-client', component, tools),
                                    self.key('linux-client', component, newer))
            for component in ('rust', 'cargo'):
                self.assertEqual(self.key('linux-client', component, tools),
                                 self.key('linux-client', component, newer))

    def test_ubuntu_build_package_inventory_is_conservative_and_validated(self):
        retained = ['gcc-15=1', 'g++-15=1', 'binutils-x86-64-linux-gnu=1', 'cpp-15=1',
                    'libc6=1', 'libstdc++6=1', 'libgcc-s1=1', 'wayland-protocols=1',
                    'libwayland-bin=1', 'qt6-base-dev-tools=1', 'libva-dev:amd64=1']
        self.assertEqual(cache.ubuntu_build_packages(retained + ['gnome-shell=1', 'sccache=1']),
                         sorted(retained))
        for bad in ('missing-version', 'empty='):
            with self.assertRaises(ValueError):
                cache.ubuntu_build_packages([bad])

    def test_unrelated_php_sdk_update_does_not_rebuild_native_libraries(self):
        common = ['libva-dev:amd64=1', 'libc6=2', 'qt6-base-dev=3']
        before = self.ubuntu_tools(common + ['php-dev=1', 'php8.5-dev=8.5.4-0ubuntu1.3'])
        after = self.ubuntu_tools(common + ['php-dev=2', 'php8.5-dev=8.5.4-0ubuntu1.5'])
        self.assertEqual(before, after)
        for component in cache.COMPONENTS['linux-client']:
            self.assertEqual(self.key('linux-client', component, before),
                             self.key('linux-client', component, after))

    def test_ubuntu_cache_rejects_wrong_distro(self):
        with patch.object(cache.platform, 'system', return_value='Linux'), \
             patch.object(cache.platform, 'machine', return_value='x86_64'), \
             patch.object(cache.Path, 'read_text', return_value='ID=ubuntu\nVERSION_ID=24.04\n'):
            with self.assertRaises(ValueError):
                cache.toolchain_inputs('linux-client')

    def test_product_platform_and_absolute_paths_are_exact(self):
        keys = self.keys()
        self.assertEqual(len(set(keys.values())), len(keys))
        for (product, component), key in keys.items():
            self.assertTrue(cache.key_valid(key, product, component))
            compare = self.assertNotEqual if component in ('ffmpeg', 'native', 'qt') else self.assertEqual
            compare(key, cache.fingerprint(
                self.root, self.deps / 'other', product, component, self.tools))
            self.assertNotEqual(key, self.key(product, component,
                dict(self.tools, platform={'architecture': 'other'})))
            self.assertFalse(cache.key_valid(key, product, 'other'))

    def test_mac_client_target_is_preserved(self):
        for component in ('native', 'qt'):
            with patch.dict(cache.os.environ, {}, clear=True):
                key = self.key('macos-client', component)
            for value in ('', '26.7'):
                with patch.dict(cache.os.environ, {'PLANK_MAC_CLIENT_MIN_MACOS': value}):
                    self.assertEqual(key, self.key('macos-client', component))
            for value in ('15.0', '26.6', '27.0', 'unknown'):
                with patch.dict(cache.os.environ, {'PLANK_MAC_CLIENT_MIN_MACOS': value}):
                    with self.assertRaises(ValueError):
                        self.key('macos-client', component)

    def test_missing_patch_fails_closed_only_for_its_consumers(self):
        (self.root / cache.IDENTITY_PATCH).unlink()
        for product, component in (('linux-client', 'ffmpeg'), ('macos-client', 'native')):
            with self.assertRaises(FileNotFoundError):
                self.key(product, component)
        self.key('macos-client', 'qt')
        self.key('linux-client', 'cargo')

    def test_cache_paths_do_not_overlap_or_include_credentials_and_app_objects(self):
        for product, components in cache.COMPONENTS.items():
            paths = [path for component in components
                     for path in cache.cache_paths(self.root, self.deps, product, component)]
            for i, path in enumerate(paths):
                for other in paths[i + 1:]:
                    self.assertNotEqual(path, other)
                    self.assertNotIn(path, other.parents)
                    self.assertNotIn(other, path.parents)
                self.assertNotIn('target', path.parts)
                self.assertNotIn('packages', path.parts)
            for name in ('cargo/credentials.toml', 'cargo/config.toml', 'cargo/.credentials',
                         'signing/keychain', 'macos-client/build-ffmpeg'):
                sensitive = self.deps / name
                self.assertFalse(any(path == sensitive or path in sensitive.parents for path in paths))
            self.assertNotIn(cache.hits_path(self.deps, product), paths)
        self.assertEqual(cache.cache_paths(self.root, self.deps, 'linux-client', 'rust')[:-1],
                         [self.deps / 'rustup', self.deps / 'cargo/bin'])
        self.assertIn(self.deps / 'client-ffmpeg/ffmpeg-9.0.3.tar.xz',
                      cache.cache_paths(self.root, self.deps, 'linux-client', 'ffmpeg'))

    def test_receipts_reject_wrong_component_key_schema_or_missing_file(self):
        for (product, component), key in self.keys().items():
            receipt = cache.cache_paths(self.root, self.deps, product, component)[-1]
            for data in ({'schema': 1, 'key': key}, {'schema': 2, 'key': key + 'bad'}):
                self.write(receipt, json.dumps(data))
                with self.assertRaises(ValueError):
                    cache.verify_receipt(self.root, self.deps, product, component, key)
            self.write(receipt, json.dumps({'schema': 2, 'key': key}))
            cache.verify_receipt(self.root, self.deps, product, component, key)
            receipt.unlink()
            with self.assertRaises(FileNotFoundError):
                cache.verify_receipt(self.root, self.deps, product, component, key)

    def test_mixed_hits_and_misses_require_only_restored_dependencies(self):
        product = 'linux-client'
        keys = {c: self.key(product, c) for c in cache.COMPONENTS[product]}
        # Only Rust restored; the other dependencies will be bootstrapped.
        for name in ('cargo/bin/rustup', 'rustup/settings.toml'):
            self.write(self.deps / name, 'fixture')
        receipt = cache.cache_paths(self.root, self.deps, product, 'rust')[-1]
        self.write(receipt, json.dumps({'schema': 2, 'key': keys['rust']}))
        self.assertEqual(cache.verify_restored(self.root, self.deps, product, keys,
                         {'rust': keys['rust'], 'ffmpeg': ''}), {'rust': keys['rust']})
        with self.assertRaises(ValueError):
            cache.verify_restored(self.root, self.deps, product, keys, {'rust': keys['cargo']})
        with self.assertRaises(ValueError):
            cache.verify_restored(self.root, self.deps, product, keys, {'qt': keys['rust']})
        (self.deps / 'cargo/bin/rustup').unlink()
        with self.assertRaises(ValueError):
            cache.verify_restored(self.root, self.deps, product, keys, {'rust': keys['rust']})

    @unittest.skipUnless(cache.platform.system() == 'Linux', 'Rocky prepared source check')
    def test_restored_host_media_uses_the_recorded_ffmpeg_object_database(self):
        script = ROOT / 'scripts/build/bind-prepared-host-ffmpeg.sh'
        relative = cache.HOST_DEPS + '/third-party/FFmpeg/FFmpeg'
        upstream = self.root / relative
        upstream.mkdir(parents=True)
        subprocess.run(['git', 'init', '-q', str(upstream)], check=True)
        git = ['git', '-c', 'user.name=CI fixture', '-c', 'user.email=ci@example.org']
        subprocess.run([*git, '-C', str(upstream), 'commit', '-qm', 'FFmpeg fixture',
                        '--allow-empty'], check=True)
        pin = subprocess.check_output([*git, '-C', str(upstream), 'rev-parse', 'HEAD'],
                                      text=True).strip()
        subprocess.run([*git, '-C', str(self.root), 'update-index', '--add', '--cacheinfo',
                        '160000,' + pin + ',' + relative], check=True)
        subprocess.run([*git, '-C', str(self.root), 'commit', '-qm', 'Pin FFmpeg'], check=True)
        build = self.deps / 'build'
        prepared = build / 'FFmpeg/FFmpeg'
        self.write(prepared / '.git', 'gitdir: ../former-location\n')
        self.write(prepared / 'payload', 'original')
        command = ['bash', str(script), str(self.root), str(build)]
        subprocess.run(command, check=True)
        rebound = (prepared / '.git').read_text()
        self.assertEqual(subprocess.check_output([*git, '-C', str(prepared), 'rev-parse', 'HEAD'],
                         text=True).strip(), pin)
        subprocess.run([*git, '-C', str(upstream), 'commit', '-qm', 'Unpinned revision',
                        '--allow-empty'], check=True)
        self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)
        self.assertEqual((prepared / '.git').read_text(), rebound)
        self.assertEqual((prepared / 'payload').read_text(), 'original')

    def test_prepared_source_patch_checks_remain_mandatory(self):
        for product, component, names in (
            ('linux-host', 'ffmpeg', ['host-ffmpeg/lib/libavcodec.a', 'host-ffmpeg/lib/libavutil.a']),
            ('linux-client', 'ffmpeg', ['client-ffmpeg/ffmpeg-9.0.3.tar.xz'] +
             ['client-ffmpeg/install/lib/' + name + '.so' for name in
              ('libavcodec', 'libavutil', 'libswscale', 'libswresample')]),
            ('macos-client', 'native', ['macos-client/install/lib/' + name + '.dylib' for name in
             ('libavcodec', 'libavutil', 'libswscale', 'libswresample', 'libssl', 'libcrypto',
              'libopus')]),
        ):
            with self.assertRaises(ValueError):
                cache.check_prepared(self.root, self.deps, product, component)
            for name in names:
                self.write(self.deps / name, 'fixture')
            with patch.object(cache.subprocess, 'run') as run:
                cache.check_prepared(self.root, self.deps, product, component)
                self.assertTrue(run.call_args.kwargs['check'])
                if product == 'linux-host':
                    self.assertIn('verify-host-dependency-patches.sh', run.call_args.args[0][1])
                else:
                    self.assertEqual(run.call_count, 2 if component == 'native' else 1)
                    self.assertIn('--fuzz=0', run.call_args.args[0])
                    self.assertIn('--reverse', run.call_args.args[0])
                    self.assertIn('--dry-run', run.call_args.args[0])
            with patch.object(cache.subprocess, 'run', side_effect=subprocess.CalledProcessError(1, 'patch')):
                with self.assertRaises(subprocess.CalledProcessError):
                    cache.check_prepared(self.root, self.deps, product, component)

    def test_unsupported_product_component_pair_is_rejected(self):
        with self.assertRaises(ValueError):
            self.key('macos-host', 'ffmpeg')
        with self.assertRaises(ValueError):
            cache.cache_paths(self.root, self.deps, 'linux-host', 'qt')

    def test_cli_cold_seal_partial_restore_and_independent_miss(self):
        product = 'linux-client'
        output_path = Path(self.tmp.name) / 'github-output'
        env = {'PLANK_SOURCE_ROOT': str(self.root), 'PLANK_DEP_ROOT': str(self.deps),
               'GITHUB_OUTPUT': str(output_path)}

        def invoke(operation, extra=None):
            with patch.dict(cache.os.environ, dict(env, **(extra or {})), clear=True), \
                 patch('sys.argv', ['cache-dependencies.py', operation, '--product', product]), \
                 patch.object(cache, 'prepare_sources') as sources, \
                 patch.object(cache, 'toolchain_inputs', return_value=self.tools), \
                 patch.object(cache.subprocess, 'run'), patch('sys.stdout', new_callable=io.StringIO):
                with patch.object(cache, 'check_prepared', wraps=cache.check_prepared) as checked:
                    cache.main()
                sources.assert_not_called()
                return [call.args[-1] for call in checked.call_args_list]

        invoke('prepare')
        self.assertIn('rust-hit=false', output_path.read_text())
        self.assertIn('ffmpeg-hit=false', output_path.read_text())
        for name in ('cargo/bin/rustup', 'rustup/settings.toml',
                     'client-ffmpeg/ffmpeg-9.0.3.tar.xz',
                     *(f'client-ffmpeg/install/lib/{name}.so' for name in
                       ('libavcodec', 'libavutil', 'libswscale', 'libswresample'))):
            self.write(self.deps / name, 'fixture')
        self.assertCountEqual(invoke('seal'), cache.COMPONENTS[product])
        invoke('verify', {'CACHE_MATCHED_RUST': self.key(product, 'rust'),
                          'CACHE_MATCHED_FFMPEG': self.key(product, 'ffmpeg')})
        hits = json.loads(cache.hits_path(self.deps, product).read_text())
        self.assertEqual(set(hits), {'rust', 'ffmpeg'})
        self.assertEqual(invoke('seal'), ['cargo'])
        invoke('verify', {'CACHE_MATCHED_' + c.upper(): self.key(product, c)
                          for c in cache.COMPONENTS[product]})
        self.assertEqual(invoke('seal'), [])
        self.write(output_path, '')
        self.write(self.root / 'protocol/plank-transport/Cargo.lock', 'new lock')
        self.assertEqual(invoke('seal'), ['cargo'])
        result = output_path.read_text()
        self.assertIn('rust-hit=true', result)
        self.assertIn('ffmpeg-hit=true', result)
        self.assertIn('cargo-hit=false', result)


if __name__ == '__main__':
    unittest.main()
