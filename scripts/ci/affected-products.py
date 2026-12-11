#!/usr/bin/env python3
"""Select product builds from changed paths; unknown changes build everything."""
import json
import os
from pathlib import Path
import subprocess

PRODUCTS = ('linux-host', 'linux-client', 'macos-host', 'macos-client')


# Product-only build scripts outside the product directories. Unlisted changes
# keep the full matrix, including unknown shared protocol and packaging inputs.
BUILD_INPUTS = {
    'linux-host': {
        'scripts/build/build-host-package-binaries.sh',
        'scripts/build/verify-host-dependency-patches.sh',
        'scripts/ci/dependencies/host-ffmpeg.sh',
        'scripts/ci/dependencies/boost.sh', 'scripts/build/host-cuda.sh',
        'scripts/ci/test-linux-host-input.sh', 'scripts/ci/host-object-cache.py',
        'scripts/test/test-linux-native10.sh', 'scripts/test/build-linux-native10-probes.sh',
        'scripts/package/build-host-rpm.sh',
    },
    'linux-client': {
        'scripts/build/build-client-package-binaries.sh', 'scripts/build/build-client-ffmpeg.sh',
        'scripts/build/build-vaapi-decode-probe.sh', 'scripts/ci/dependencies/client-ffmpeg.sh',
        'scripts/package/build-client-deb.sh', 'scripts/test/run-qt-session-tests.sh',
        'scripts/ci/test-qt-session.sh', 'scripts/test/run-qt-session-compositor.sh',
        'scripts/test/run-qt-pipewire-test.sh', 'scripts/test/test-linux-wacom.sh',
        'tests/packaging/test-client-policy-upgrade.py', 'tests/protocol/client-navigation-smoke.cpp',
    },
    'macos-host': {
        'scripts/package/build-macos-host-pkg.sh', 'scripts/build/build-macos-host.sh',
        'scripts/build/build-macos-transport.sh', 'scripts/test/build-macos-preview.sh',
        'scripts/build/macos-host-target.sh', 'scripts/test/build-macos-display-recovery.sh',
        'tests/auth/macos-display-retirement.py', 'tests/auth/macos-display-lease.py',
    },
    'macos-client': {
        'scripts/build/bootstrap-macos-client-deps.sh', 'scripts/build/build-macos-client.sh',
        'scripts/package/build-macos-client-pkg.sh', 'scripts/package/stage-macos-client-dev.sh',
        'scripts/ci/dependencies/macos-libraries.sh', 'scripts/ci/dependencies/qt.sh',
        'scripts/build/macos-client-target.sh',
        'apps/client/app/deploy/linux/ffmpeg-patches/0002-videotoolbox-require-hevc-hardware.patch',
    },
}

MAC_PRODUCTS = ('macos-host', 'macos-client')
LINUX_PRODUCTS = ('linux-host', 'linux-client')
CLIENTS = ('linux-client', 'macos-client')
SHARED_INPUTS = {
    'apps/client/app/res/changelog.md': CLIENTS,
    'packaging/client/config/plank-client.conf': CLIENTS,
    'packaging/common/linux/10-plank-receive-buffer.conf': LINUX_PRODUCTS,
    'scripts/ci/install-linux-deps.sh': LINUX_PRODUCTS,
    'scripts/ci/compiler-cache.py': LINUX_PRODUCTS,
    'scripts/ci/sign-macos.py': MAC_PRODUCTS,
    'scripts/ci/macos-object-cache.sh': MAC_PRODUCTS,
    'apps/host/macos/session/host-configuration.h': MAC_PRODUCTS,
    'apps/host/macos/session/host-configuration.m': MAC_PRODUCTS,
    'scripts/package/macos-configure.m': MAC_PRODUCTS,
    'scripts/test/build-macos-configuration.sh': MAC_PRODUCTS,
    'tests/packaging/macos-host-configuration.m': MAC_PRODUCTS,
    'scripts/build/desktop-ffmpeg.lock': ('linux-host', 'linux-client', 'macos-client'),
}


def affected(paths):
    result = set()
    for path in paths:
        if path in SHARED_INPUTS:
            result.update(SHARED_INPUTS[path])
            continue
        if path.startswith('docs/') or path.endswith(('.md', '.plan')):
            continue
        if path == 'scripts/ci/affected-products.py' or (
                path.startswith('tests/ci/test_') and path.endswith('.py')):
            continue
        if (path.startswith(('apps/apple-client/', 'apps/avp-relay/', '.github/actions/apple-internal-testflight/')) or
                path in ('.github/workflows/apple-native.yml', '.github/workflows/avp-relay.yml',
                         '.github/workflows/avp-relay-setup.yml',
                         'scripts/ci/avp-relay-setup.py',
                         'scripts/ci/block-external-plank-fetches.sh', 'scripts/ci/apple-native.py',
                         'scripts/ci/apple-native-testflight.py', 'tests/ci/test_apple_native.py')):
            continue
        if owners := {product for product, files in BUILD_INPUTS.items() if path in files}:
            result.update(owners)
        elif path.startswith('apps/client'):
            result.update(CLIENTS)
        elif path.startswith(('apps/host/linux', 'packaging/host/linux/')):
            result.add('linux-host')
        elif path.startswith(('apps/host/macos/', 'packaging/host/macos/')):
            result.add('macos-host')
        elif path.startswith('packaging/client/linux/'):
            result.add('linux-client')
        elif path.startswith('packaging/client/macos/'):
            result.add('macos-client')
        else:
            return list(PRODUCTS)
    return sorted(result)


def select(event, event_name, head):
    if event_name == 'workflow_dispatch':
        return list(PRODUCTS)
    base = event.get('pull_request', {}).get('base', {}).get('sha') if event_name == 'pull_request' else event.get('before')
    try:
        if not base or set(base) == {'0'}:
            branch = event.get('repository', {}).get('default_branch')
            if (event_name != 'push' or not event.get('created') or not branch or
                    not event.get('ref', '').startswith('refs/heads/') or
                    event['ref'] == 'refs/heads/' + branch):
                print('Missing comparison base, selecting all desktop products')
                return list(PRODUCTS)
            base = subprocess.check_output(
                ['git', 'merge-base', 'refs/remotes/origin/' + branch, head],
                stderr=subprocess.PIPE, text=True).strip()
        # A rename can remove a compiled input and add an unrelated document.
        paths = subprocess.check_output(['git', 'diff', '--no-renames', '--name-only', '-z', base, head],
                                        stderr=subprocess.PIPE).decode().split('\0')
    except (subprocess.CalledProcessError, UnicodeError):
        print('Comparison unavailable, selecting all desktop products')
        return list(PRODUCTS)
    print(f'Compared {base} to {head} ({len(paths) - 1} changed paths)')
    return affected([path for path in paths if path])


def validate_dispatch(inputs):
    product = inputs.get('product', 'all')
    signed = inputs.get('signed') in (True, 'true')
    if signed and product not in (*MAC_PRODUCTS, 'macos-fullscreen-probe'):
        raise ValueError('Select one Mac product for signing')
    if not signed and product == 'macos-fullscreen-probe':
        raise ValueError('The fullscreen probe requires signing')
    if inputs.get('macos_host_min_os') == '27.0' and product != 'macos-host':
        raise ValueError('The 27.0 comparison is for macos-host only')


if __name__ == '__main__':
    event = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())
    if os.environ['GITHUB_EVENT_NAME'] == 'workflow_dispatch':
        validate_dispatch(event['inputs'])
    products = select(event, os.environ['GITHUB_EVENT_NAME'], os.environ['GITHUB_SHA'])
    with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
        output.write('products=' + json.dumps(products) + '\n')
        output.write('macos=' + json.dumps([p.removeprefix('macos-') for p in products if p.startswith('macos-')]) + '\n')
    print('Selected product builds:', ', '.join(products) or 'none for the desktop build')
