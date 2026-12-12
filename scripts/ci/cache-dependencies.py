#!/usr/bin/env python3
"""Exact, independent dependency caches; never application or signing state."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shlex
import subprocess

# Keep jointly-built trees together. In particular the Mac native libraries
# share an install prefix; separate caches must never restore overlapping paths.
COMPONENTS = {
    'linux-host': ('rust', 'cargo', 'ffmpeg', 'boost'),
    'linux-client': ('rust', 'cargo', 'ffmpeg'),
    'macos-host': ('rust', 'cargo'),
    'macos-client': ('rust', 'cargo', 'native', 'qt'),
}
PRODUCTS = tuple(COMPONENTS)
ALL_COMPONENTS = ('rust', 'cargo', 'ffmpeg', 'boost', 'native', 'qt')
HOST_THIRD_PARTY = 'apps/host/linux/third-party/'
HOST_DEPS = HOST_THIRD_PARTY + 'build-deps'
HOST_SOURCES = (
    HOST_THIRD_PARTY + 'Simple-Web-Server',
    HOST_THIRD_PARTY + 'googletest',
    HOST_THIRD_PARTY + 'lizardbyte-common',
    HOST_DEPS + '/third-party/FFmpeg/FFmpeg',
    HOST_DEPS + '/third-party/FFmpeg/nv-codec-headers',
)
CLIENT_PATCHES = 'apps/client/app/deploy/linux/ffmpeg-patches'
IDENTITY_PATCH = CLIENT_PATCHES + '/0001-hevc-enable-hwaccel-for-identity-gbr.patch'
VIDEOTOOLBOX_PATCH = CLIENT_PATCHES + '/0002-videotoolbox-require-hevc-hardware.patch'
RECIPES = 'scripts/ci/dependencies/'
FFMPEG_LOCK = 'scripts/build/desktop-ffmpeg.lock'


def output(command):
    return subprocess.check_output(command, text=True).strip()


def desktop_ffmpeg(root):
    version, digest, revision = (root / FFMPEG_LOCK).read_text().split()
    if (not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version)
            or not re.fullmatch(r'[0-9a-f]{64}', digest)
            or not re.fullmatch(r'[0-9a-f]{40}', revision)):
        raise ValueError('Invalid desktop FFmpeg release lock')
    return 'ffmpeg-' + version


def dependency_inputs(root, product, component):
    if component not in COMPONENTS[product]:
        raise ValueError('Dependency does not belong to this product')
    paths = set()
    pins = {}
    if component == 'rust':
        paths.update((RECIPES + 'rust.sh', 'scripts/build/rust-toolchain.sh', 'rust-toolchain.toml'))
    elif component == 'cargo':
        paths.update((RECIPES + 'cargo.sh', 'protocol/plank-transport/Cargo.lock',
                      'protocol/plank-transport/Cargo.toml'))
        if product == 'linux-host':
            paths.update(('third_party/quinn-proto-0.11.19/Cargo.toml',
                          'third_party/quinn-proto-0.11.19/Cargo.lock'))
    elif component == 'boost':
        paths.add(RECIPES + 'boost.sh')
    elif component == 'qt':
        paths.update((RECIPES + 'qt.sh', 'scripts/build/macos-client-target.sh'))
    elif component == 'native':
        paths.update((RECIPES + 'macos-libraries.sh',
                      'scripts/build/bootstrap-macos-client-deps.sh',
                      'scripts/build/macos-client-target.sh',
                      'scripts/build/build-paths.sh',
                      'scripts/build/relocate-openssl-pc.py',
                      'scripts/build/sanitize-ffmpeg-build-info.py', IDENTITY_PATCH))
        paths.update(str(p.relative_to(root)) for p in (root / CLIENT_PATCHES).glob('*.patch'))
    elif product == 'linux-client':
        paths.update((RECIPES + 'client-ffmpeg.sh',
                      'scripts/build/build-client-ffmpeg.sh',
                      'scripts/build/build-paths.sh',
                      'scripts/build/sanitize-ffmpeg-build-info.py', IDENTITY_PATCH))
        paths.update(str(p.relative_to(root)) for p in (root / CLIENT_PATCHES).glob('*.patch')
                     if str(p.relative_to(root)) != VIDEOTOOLBOX_PATCH)
    else:
        paths.update((RECIPES + 'host-ffmpeg.sh',
                      'scripts/build/verify-host-dependency-patches.sh'))
        # The Rocky recipe and its independent package preflight require
        # Vulkan to be off. Its separate qualification job uses both pins.
        for entry in output(['git', '-C', str(root / HOST_DEPS), 'ls-files', '--stage', '--', '.']).splitlines():
            metadata, name = entry.split('\t', 1)
            mode, revision, stage = metadata.split()
            if stage != '0':
                raise ValueError('Unmerged dependency input')
            if (name.startswith(('.github/', 'docs/', 'tests/', 'patches/FFmpeg/FFmpeg/vulkan/'))
                    or name.endswith(('.md', '.rst', '/.keep'))
                    or name in ('.gitignore', '.sonarcloud.properties', 'renovate.json',
                                'sonar-project.properties', 'attributes',
                                'third-party/FFmpeg/Vulkan-Headers', 'third-party/FFmpeg/Vulkan-Loader')):
                continue
            if mode == '160000':
                pins[name] = revision
            else:
                paths.add(HOST_DEPS + '/' + name)
    if component in ('ffmpeg', 'native'):
        paths.add(FFMPEG_LOCK)
    return paths, pins


def fingerprint(root, deps, product, component, toolchain):
    paths, pins = dependency_inputs(root, product, component)
    hashes = {p: hashlib.sha256((root / p).read_bytes()).hexdigest() for p in sorted(paths)}
    # Rust downloads and Boost sources do not depend on the C/C++ compiler,
    # installed Qt, CUDA or SDK. Compiled libraries still match those exactly.
    tools = {'platform': toolchain['platform']}
    if component in ('ffmpeg', 'native'):
        tools['compiled'] = toolchain['compiled']
    if component == 'cargo':
        tools['rust'] = fingerprint(root, deps, product, 'rust', toolchain)
    # Scope the schema change to the affected compiled inputs. Keep the v3
    # namespace for the independent downloads and diagnostic receipt format.
    schema = 3
    if component == 'ffmpeg':
        schema = 5 if product == 'linux-host' else 4
    data = {'schema': schema, 'product': product, 'component': component,
            'inputs': hashes, 'pins': pins, 'toolchain': tools}
    if component in ('ffmpeg', 'native', 'qt'):
        data.update(source_root=str(root), dependency_root=str(deps))
    if product == 'macos-client' and component in ('native', 'qt'):
        target = os.environ.get('PLANK_MAC_CLIENT_MIN_MACOS') or '26.7'
        if target != '26.7':
            raise ValueError('PLANK Client deployment target must be 26.7')
        data['deployment_target'] = target
    return f'plank-{product}-{component}-v3-' + hashlib.sha256(
        json.dumps(data, sort_keys=True).encode()).hexdigest()


def cache_paths(root, deps, product, component):
    if component not in COMPONENTS[product]:
        raise ValueError('Dependency does not belong to this product')
    paths = []
    if component == 'rust':
        paths = [deps / 'rustup', deps / 'cargo/bin']
    elif component == 'cargo':
        # Never include credentials.toml, config or compiled Cargo targets.
        paths = [deps / name for name in ('cargo/registry/cache', 'cargo/registry/index',
                 'cargo/registry/src', 'cargo/git/db', 'cargo/git/checkouts')]
    elif component == 'boost':
        paths = [deps / 'boost-1.92.0']
    elif component == 'qt':
        paths = [deps / 'qt']
    elif component == 'native':
        paths = [deps / 'macos-client' / name for name in ('install', 'src', 'downloads')]
    elif product == 'linux-host':
        paths = [deps / 'host-ffmpeg', root / HOST_DEPS / 'build']
    else:
        release = desktop_ffmpeg(root)
        paths = [deps / 'client-ffmpeg' / name for name in ('install', release, release + '.tar.xz')]
    paths.append(deps / 'cache-receipts' / f'{product}-{component}.json')
    return paths


def key_valid(key, product, component):
    return re.fullmatch(
        f'plank-{re.escape(product)}-{re.escape(component)}-v3-[0-9a-f]{{64}}',
        key or '') is not None


def verify_receipt(root, deps, product, component, key):
    if not key_valid(key, product, component):
        raise ValueError('Invalid dependency cache key')
    receipt = json.loads(cache_paths(root, deps, product, component)[-1].read_text())
    if receipt != {'schema': 2, 'key': key}:
        raise ValueError('Restored dependency cache does not match exact inputs')


def check_prepared(root, deps, product, component):
    if component not in COMPONENTS[product]:
        raise ValueError('Dependency does not belong to this product')
    release = desktop_ffmpeg(root) if component in ('native', 'ffmpeg') else ''
    required = {
        'rust': ['cargo/bin/rustup', 'rustup/settings.toml'],
        'cargo': [],  # Locked fetch always runs; registry/Git sources may be absent.
        'boost': ['boost-1.92.0/CMakeLists.txt'],
        'qt': ['qt/6.10.2/macos/bin/qmake'],
        'native': ['macos-client/install/lib/' + name + '.dylib' for name in
                   ('libavcodec', 'libavutil', 'libswscale', 'libswresample',
                    'libssl', 'libcrypto', 'libopus')],
        'ffmpeg': (['host-ffmpeg/lib/libavcodec.a', 'host-ffmpeg/lib/libavutil.a']
                   if product == 'linux-host' else
                   [f'client-ffmpeg/{release}.tar.xz'] +
                   ['client-ffmpeg/install/lib/' + name + '.so' for name in
                    ('libavcodec', 'libavutil', 'libswscale', 'libswresample')]),
    }[component]
    if any(not (deps / name).is_file() for name in required):
        raise ValueError('Incomplete prepared dependency cache')
    if component == 'ffmpeg' and product == 'linux-host':
        subprocess.run(['bash', str(root / 'scripts/build/verify-host-dependency-patches.sh'),
                        str(root / HOST_DEPS / 'build')], check=True)
    elif component == 'native' or (component == 'ffmpeg' and product == 'linux-client'):
        source = (f'macos-client/src/{release}' if component == 'native'
                  else f'client-ffmpeg/{release}')
        patches = (IDENTITY_PATCH, VIDEOTOOLBOX_PATCH) if component == 'native' else (IDENTITY_PATCH,)
        for name in patches:
            with (root / name).open('rb') as patch:
                subprocess.run(['patch', '--batch', '--fuzz=0', '--reverse', '--dry-run', '-p1',
                                '-d', str(deps / source)], stdin=patch, check=True)


def toolchain_inputs(product):
    system = 'Linux' if product.startswith('linux-') else 'Darwin'
    architecture = 'x86_64' if system == 'Linux' else 'arm64'
    if platform.system() != system or platform.machine() != architecture:
        raise ValueError('Cache requires the qualified product builder')
    identity = {'architecture': architecture, 'os': 'Darwin'}
    if system == 'Linux':
        release = dict(entry.split('=', 1) for entry in shlex.split(Path('/etc/os-release').read_text(), comments=True)
                       if '=' in entry)
        expected = ('ubuntu', '26.04') if product == 'linux-client' else ('rocky', '9.7')
        if (release.get('ID'), release.get('VERSION_ID')) != expected:
            raise ValueError('Cache requires the qualified product OS')
        identity['os'] = '-'.join(expected)
    commands = [['cmake', '--version'], ['ninja', '--version'], ['python3', '--version']]
    packages = []
    if product == 'macos-host':
        return {'platform': identity}  # Only downloaded Rust inputs are cached.
    if product == 'macos-client':
        commands += [['xcodebuild', '-version'], ['xcrun', '--sdk', 'macosx', '--show-sdk-version'],
                     ['xcrun', '--sdk', 'macosx', '--show-sdk-build-version'], ['xcrun', 'clang', '--version']]
    else:
        commands += [['nasm', '-v'], ['make', '--version']]
        if product == 'linux-host':
            commands += [['/opt/rh/gcc-toolset-14/root/usr/bin/gcc', '--version'],
                         ['/usr/local/cuda/bin/nvcc', '--version']]
            packages = rocky_build_packages(output(['rpm', '-qa', '--qf', '%{NAME}=%{VERSION}-%{RELEASE}.%{ARCH}\n']).splitlines())
        else:
            commands += [['gcc', '--version'], ['g++', '--version'], ['ld', '--version'],
                         ['pkg-config', '--version']]
            packages = ubuntu_build_packages(output(
                ['dpkg-query', '-W', '-f=${binary:Package}=${Version}\n']).splitlines())
    return {'platform': identity, 'compiled': {
        'packages': sorted(packages), 'tools': [output(command) for command in commands]}}


def rocky_build_packages(packages):
    """Header/toolchain/library identities, excluding unrelated runner utilities."""
    result = []
    for entry in packages:
        name, separator, version = entry.partition('=')
        if not separator or not version:
            raise ValueError('Invalid installed-package identity')
        if (name.endswith(('-devel', '-headers')) or
                re.match(r'^(?:lib|glibc|mesa|openssl|zlib|bzip2|xz|gcc|binutils|cuda|nasm|'
                         r'gcc-toolset|systemd-libs|alsa-lib|pulseaudio-libs)', name)):
            result.append(entry)
    return sorted(result)


def ubuntu_build_packages(packages):
    """Retain headers, toolchain and ABI inputs, not the whole runner desktop.

    FFmpeg can auto-detect optional libraries. Conservatively include native
    development packages so a newly available optional header also invalidates
    the cache. PHP SDKs are unrelated and neither project probes their headers.
    """
    result = []
    for entry in packages:
        name, separator, version = entry.partition('=')
        if not separator or not version:
            raise ValueError('Invalid installed-package identity')
        name = name.split(':', 1)[0]
        if re.fullmatch(r'php(?:[0-9]+(?:\.[0-9]+)*)?-dev', name):
            continue
        if (re.search(r'-dev(?:-|$)', name)
                or re.match(r'^(?:gcc|g\+\+|cpp|binutils)(?:-|$)', name)
                or name in ('libc6', 'libgcc-s1', 'libstdc++6', 'libwayland-bin',
                            'wayland-protocols')):
            result.append(entry)
    return sorted(result)


def prepare_sources(root, product):
    if product == 'linux-host':
        # Before restore, even on a clean bootstrap. Avoid the nested docs
        # and test dependencies of the standalone upstream projects.
        subprocess.run(['git', '-C', str(root), 'submodule', 'update', '--init',
                        '--checkout', '--depth', '1', '--jobs', '4', '--', *HOST_SOURCES], check=True)


def hits_path(deps, product):
    # Job-local state, deliberately outside every restored cache.
    return deps / f'{product}-cache-hits.json'


def emit_plan(root, deps, product, keys, hits, result):
    for component, key in keys.items():
        paths = '\n'.join(str(p) for p in cache_paths(root, deps, product, component))
        result.write(f'{component}-key={key}\n{component}-paths<<PLANK_CACHE_PATHS\n'
                     f'{paths}\nPLANK_CACHE_PATHS\n'
                     f'{component}-hit={str(hits.get(component) == key).lower()}\n')


def report_restores(product, hits, summary):
    summary.write(f'### {product} dependency reuse\n\n')
    for component in COMPONENTS[product]:
        status = 'restored and verified' if component in hits else 'not restored'
        summary.write(f'- {component} — {status}\n')
    summary.write('\n')


def verify_restored(root, deps, product, keys, matches):
    hits = {}
    for component, matched in matches.items():
        if not matched:
            continue
        if component not in keys or matched != keys[component]:
            raise ValueError('Restored dependency key is not an exact match')
        verify_receipt(root, deps, product, component, matched)
        if product == 'linux-host' and component == 'ffmpeg':
            subprocess.run(['bash', str(root / 'scripts/build/bind-prepared-host-ffmpeg.sh'),
                            str(root), str(root / HOST_DEPS / 'build')], check=True)
        check_prepared(root, deps, product, component)
        hits[component] = matched
    return hits


def seal(root, deps, product, keys):
    for component, key in keys.items():
        check_prepared(root, deps, product, component)
        receipt = cache_paths(root, deps, product, component)[-1]
        receipt.parent.mkdir(parents=True, exist_ok=True)
        receipt.write_text(json.dumps({'schema': 2, 'key': key}, sort_keys=True) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('operation', choices=('sources', 'prepare', 'verify', 'seal'))
    parser.add_argument('--product', required=True, choices=PRODUCTS)
    args = parser.parse_args()
    root = Path(os.environ['PLANK_SOURCE_ROOT']).resolve()
    deps = Path(os.environ['PLANK_DEP_ROOT']).resolve()
    if any(c in str(root) + str(deps) for c in ('\n', '\r')):
        raise ValueError('Invalid builder path')
    if args.operation == 'sources':
        prepare_sources(root, args.product)
        return
    tools = toolchain_inputs(args.product)
    keys = {component: fingerprint(root, deps, args.product, component, tools)
            for component in COMPONENTS[args.product]}
    state = hits_path(deps, args.product)
    if args.operation == 'verify':
        matches = {component: os.environ.get('CACHE_MATCHED_' + component.upper(), '')
                   for component in ALL_COMPONENTS}
        hits = verify_restored(root, deps, args.product, keys, matches)
        if os.environ.get('GITHUB_STEP_SUMMARY'):
            with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
                report_restores(args.product, hits, summary)
        state.parent.mkdir(parents=True, exist_ok=True)
        state.write_text(json.dumps(hits, sort_keys=True) + '\n')
    else:
        hits = json.loads(state.read_text()) if state.exists() else {}
        if args.operation == 'seal':
            # Only exact, verified hits are immutable. A partial restore or
            # changed input still requires a fresh check and receipt.
            seal(root, deps, args.product, {component: key for component, key in keys.items()
                                            if hits.get(component) != key})
        with open(os.environ['GITHUB_OUTPUT'], 'a') as result:
            emit_plan(root, deps, args.product, keys, hits, result)
        for component, key in keys.items():
            print(f'dependency_cache_key[{component}]={key}')
    print('dependency_cache_' + args.operation + '=pass')


if __name__ == '__main__':
    main()
