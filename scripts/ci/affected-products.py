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
    },
    'linux-client': {
        'scripts/build/build-client-package-binaries.sh', 'scripts/build/build-client-ffmpeg.sh',
        'scripts/build/build-vaapi-decode-probe.sh', 'scripts/ci/dependencies/client-ffmpeg.sh',
        'scripts/package/build-client-deb.sh', 'scripts/test/run-qt-session-tests.sh',
    },
    'macos-host': {'scripts/package/build-macos-host-pkg.sh'},
    'macos-client': {
        'scripts/build/bootstrap-macos-client-deps.sh', 'scripts/build/build-macos-client.sh',
        'scripts/package/build-macos-client-pkg.sh', 'scripts/package/stage-macos-client-dev.sh',
    },
}

MAC_PRODUCTS = ('macos-host', 'macos-client')
SHARED_INPUTS = {
    'apps/client/app/res/changelog.md': ('linux-client', 'macos-client'),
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
            result.update(('linux-client', 'macos-client'))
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
    if not base or set(base) == {'0'}:
        return list(PRODUCTS)
    try:
        paths = subprocess.check_output(['git', 'diff', '--name-only', '-z', base, head], stderr=subprocess.PIPE).decode().split('\0')
    except (subprocess.CalledProcessError, UnicodeError):
        return list(PRODUCTS)
    return affected([path for path in paths if path])


if __name__ == '__main__':
    event = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())
    products = select(event, os.environ['GITHUB_EVENT_NAME'], os.environ['GITHUB_SHA'])
    with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
        output.write('products=' + json.dumps(products) + '\n')
        output.write('macos=' + json.dumps([p.removeprefix('macos-') for p in products if p.startswith('macos-')]) + '\n')
    print('Selected product builds:', ', '.join(products) or 'none for the desktop build')
