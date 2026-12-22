#!/usr/bin/env python3
"""Select product builds from changed paths; unknown changes build everything."""
import json
import os
from pathlib import Path
import subprocess

PRODUCTS = ('linux-host', 'linux-client', 'macos-host', 'macos-client')
HOST_DEPS = 'apps/host/linux/third-party/build-deps/'
VULKAN_INPUTS = {
    HOST_DEPS + 'third-party/FFmpeg/Vulkan-Headers',
    HOST_DEPS + 'third-party/FFmpeg/Vulkan-Loader',
    HOST_DEPS + 'tests/vulkan-loader/id-filter-allocation-tests.patch',
    'scripts/test/qualify-vulkan-loader.sh',
}


# Product-only build scripts outside the product directories. Unlisted changes
# keep the full matrix, including unknown shared protocol and packaging inputs.
BUILD_INPUTS = {
    'linux-host': {
        'scripts/build/build-host-package-binaries.sh',
        'scripts/build/bind-prepared-host-ffmpeg.sh', 'scripts/build/build-native10-extension.sh',
        'scripts/test/check-host-protocol-headers.py', 'scripts/test/run-plank-transport-native-ffi-loopback.sh',
        'scripts/build/verify-host-dependency-patches.sh',
        'scripts/ci/dependencies/host-ffmpeg.sh',
        'scripts/ci/dependencies/boost.sh', 'scripts/build/host-cuda.sh',
        'scripts/ci/test-linux-host-input.sh', 'scripts/ci/host-object-cache.py',
        'scripts/test/test-linux-native10.sh', 'scripts/test/build-linux-native10-probes.sh',
        'scripts/package/build-host-rpm.sh',
        'tests/packaging/test-encoder-probe-order.py', 'tests/video/test-linux-cuda-scaling.py',
        'tests/video/nvenc-idr-recovery.cpp', 'tests/video/nvenc-live-bitrate.cpp',
        'tests/video/nvenc-multipass.cpp', 'tests/video/nvenc-profile-probe.cpp',
    },
    'linux-client': {
        'scripts/build/build-client-package-binaries.sh', 'scripts/build/build-client-ffmpeg.sh',
        'scripts/build/build-vaapi-decode-probe.sh', 'scripts/ci/dependencies/client-ffmpeg.sh',
        'scripts/package/build-client-deb.sh', 'scripts/package/client-package-identity.sh',
        'scripts/test/run-qt-session-tests.sh',
        'scripts/ci/test-qt-session.sh', 'scripts/test/run-qt-session-compositor.sh',
        'scripts/test/run-qt-pipewire-test.sh', 'scripts/test/test-linux-wacom.sh',
        'scripts/test/test-code-simplification.sh', 'scripts/test/check-client-qt-runtime.py',
        'tests/packaging/test-client-policy-upgrade.py', 'tests/protocol/client-navigation-smoke.cpp',
        'scripts/test/smoke-qt-client.py', 'scripts/test/test-native-camera-capture.sh',
        'scripts/test/test-client-camera-session.sh', 'scripts/ci/cached-compiler.sh',
        'scripts/ci/ubuntu-apt.conf',
    },
    'macos-host': {
        'scripts/package/build-macos-host-pkg.sh', 'scripts/build/build-macos-host.sh',
        'scripts/build/build-macos-transport.sh', 'scripts/test/build-macos-preview.sh',
        'scripts/build/macos-host-target.sh', 'scripts/test/build-macos-display-recovery.sh',
        'scripts/build/macos-host-objects.sh', 'scripts/test/test-macos-host-objects.sh',
        'scripts/test/build-macos-agent-registry.sh', 'scripts/test/build-macos-auth.sh',
        'scripts/test/build-macos-camera-device.sh', 'scripts/test/build-macos-native-camera-sample.sh',
        'scripts/test/build-macos-input.sh', 'scripts/test/build-macos-display-layout.sh',
        'scripts/test/build-macos-native-video.sh', 'scripts/test/build-macos-output-device.sh',
        'scripts/test/check-macos-host-permissions.py', 'tests/packaging/macos-pkg-scripts.sh',
        'tests/auth/macos-display-cancellation.py', 'tests/auth/macos-topology-recovery.py',
        'tests/auth/macos-display-retirement.py', 'tests/auth/macos-display-lease.py',
        'tests/auth/macos-preview-session.m', 'tests/input/macos-native-input.m',
        'tests/video/macos-video-recovery.c', 'tests/video/macos-capture-recovery.m',
    },
    'macos-client': {
        'scripts/build/bootstrap-macos-client-deps.sh', 'scripts/build/build-macos-client.sh',
        'scripts/package/build-macos-client-pkg.sh', 'scripts/package/stage-macos-client-dev.sh',
        'scripts/ci/dependencies/macos-libraries.sh', 'scripts/ci/dependencies/qt.sh',
        'scripts/build/macos-client-target.sh', 'scripts/build/relocate-openssl-pc.py',
        'scripts/test/test-macos-qt-metal.sh', 'scripts/test/test-macos-metal-scaling.sh',
        'scripts/test/build-macos-client-permissions.sh',
        'tests/packaging/test-macos-quit-lifecycle.py', 'tests/packaging/test-macos-keyboard-capture.py',
        'apps/client/app/deploy/linux/ffmpeg-patches/0002-videotoolbox-require-hevc-hardware.patch',
    },
}

MAC_PRODUCTS = ('macos-host', 'macos-client')
LINUX_PRODUCTS = ('linux-host', 'linux-client')
HOSTS = ('linux-host', 'macos-host')
CLIENTS = ('linux-client', 'macos-client')
# Mirrors the platform scopes in app.pro and the Qt video/session .pri files.
# The remaining sources, especially controls and session state, stay shared.
LINUX_CLIENT_FILES = {
    'audio/linuxmicrophone.cpp', 'audio/linuxmicrophone.h',
    'audio/renderers/pipewire.cpp', 'audio/renderers/pipewire.h', 'audio/renderers/pipewirebuffer.h',
    'camera/linuxnativecamera.cpp', 'camera/linuxnativecamera.h',
    'input/linuxwacom.cpp', 'input/linuxwacom.h', 'input/linuxrawwacom.cpp',
    'input/linuxrawwacom.h', 'input/linuxpenmetrics.h', 'input/linuxwacomreportworker.h',
    'qt/egltextureimport.cpp', 'qt/egltextureimport.h', 'qt/eglvideonode.cpp', 'qt/eglvideonode.h',
    'qt/vaapivideoframe.cpp', 'qt/vaapivideoframe.h', 'qt/sessionshell.cpp',
    'qt/waylandsessionguard.cpp', 'qt/waylandsessionguard.h', 'qt/qtwaylandguard.pri',
}
MAC_CLIENT_FILES = {
    'audio/macmicrophonepermission.h',
    'audio/coreaudiodevice.h', 'audio/coreaudioplaybackstate.h', 'audio/macmicrophone.h',
    'audio/renderers/coreaudio.h', 'input/macrawwacom.cpp', 'input/macrawwacom.h',
    'input/macwacomcapturelease.h', 'input/macrawwacomlogic.h', 'input/macrawwacomasync.h', 'qt/metalsessionshell.h',
    'qt/metalvideo.qrc', 'qt/metalvideonode.h',
}
STREAMING = 'apps/client/app/streaming/'
SHARED_INPUTS = {
    'protocol/plank-transport/include/plank_client_mtu.h': CLIENTS,
    **{STREAMING + path: ('linux-client',) for path in LINUX_CLIENT_FILES},
    **{STREAMING + path: ('macos-client',) for path in MAC_CLIENT_FILES},
    'apps/client/app/res/changelog.md': CLIENTS,
    'packaging/client/config/plank-client.conf': CLIENTS,
    'packaging/common/linux/10-plank-receive-buffer.conf': LINUX_PRODUCTS,
    'packaging/common/linux/10-plank-send-buffer.conf': LINUX_PRODUCTS,
    'scripts/ci/install-linux-deps.sh': LINUX_PRODUCTS,
    'scripts/ci/compiler-cache.py': LINUX_PRODUCTS,
    'scripts/ci/sign-macos.py': MAC_PRODUCTS,
    'scripts/ci/macos-object-cache.sh': MAC_PRODUCTS,
    'apps/host/macos/session/host-configuration.h': MAC_PRODUCTS,
    'apps/host/macos/session/host-configuration.m': MAC_PRODUCTS,
    'scripts/package/macos-configure.m': MAC_PRODUCTS,
    'scripts/test/build-macos-configuration.sh': MAC_PRODUCTS,
    'scripts/test/check-macos-client-target.py': MAC_PRODUCTS,
    'scripts/build/sanitize-ffmpeg-build-info.py': CLIENTS,
    'scripts/test/check-client-ffmpeg-identity.py': CLIENTS,
    'scripts/test/check-client-no-sdl.py': CLIENTS,
    'scripts/test/test-audio-timestamps.sh': CLIENTS,
    'scripts/test/test-client-streaming-core.sh': CLIENTS,
    'tests/session/native-optional-services.c': CLIENTS,
    'tests/session/native-input-wire.c': CLIENTS,
    'tests/packaging/test-client-ffmpeg-identity.py': CLIENTS,
    'scripts/test/run-plank-transport-native-loopback.sh': HOSTS,
    'scripts/test/run-source-first-fec.sh': HOSTS,
    'scripts/test/parallel-tests.sh': ('linux-client', 'macos-host', 'macos-client'),
    'tests/packaging/macos-host-configuration.m': MAC_PRODUCTS,
    'scripts/build/desktop-ffmpeg.lock': ('linux-host', 'linux-client', 'macos-client'),
}


def affected(paths):
    result = set()
    full_build = False
    for path in paths:
        # Only the qualification workflow builds the Vulkan loader. Keep
        # processing mixed diffs even when an unknown file needs all products.
        if path in VULKAN_INPUTS:
            result.add('vulkan')
            continue
        if path == 'apps/host/linux/third-party/googletest':
            result.add('vulkan')
        if path in SHARED_INPUTS:
            result.update(SHARED_INPUTS[path])
            continue
        if path == 'CHANGELOG.txt' or path.startswith('docs/') or path.endswith(('.md', '.plan')):
            continue
        if path in ('scripts/ci/affected-products.py', 'scripts/test/check-repository-layout.py',
                    'scripts/test/check-release-changelog.py',
                    '.github/workflows/compiler-cache-maintenance.yml',
                    'scripts/maintenance/prune-compiler-caches.py') or (
                path.startswith('tests/ci/test_') and path.endswith('.py')):
            continue
        if (path.startswith(('apps/apple-client/', 'apps/avp-relay/', '.github/actions/apple-internal-testflight/')) or
                path in ('.github/workflows/apple-native.yml', '.github/workflows/avp-relay.yml',
                         '.github/workflows/avp-relay-setup.yml',
                         'scripts/build/apple_archive.py', 'scripts/ci/avp-relay-setup.py',
                         'scripts/ci/block-external-plank-fetches.sh', 'scripts/ci/apple-native.py',
                         'scripts/ci/apple-native-testflight.py', 'tests/ci/test_apple_native.py')):
            continue
        if owners := {product for product, files in BUILD_INPUTS.items() if path in files}:
            result.update(owners)
        elif path.startswith('apps/client/app/') and path.endswith(('.mm', '.metal')):
            result.add('macos-client')
        elif path.startswith(('apps/client/tests/clientidentity/', 'apps/client/tests/qtsystemproperties/',
                              'apps/client/tests/qtsession/', 'apps/client/tests/pipewireaudio/')):
            result.add('linux-client')
        elif path.startswith(('apps/client/tests/macrawwacom/', 'apps/client/tests/macqtmetal/', 'apps/client/tests/macqtvideo/',
                              'apps/client/tests/macqtwindow/', 'apps/client/tests/macqtsession/',
                              'apps/client/tests/macnativeaudio/')):
            result.add('macos-client')
        elif path.startswith('apps/client'):
            result.update(CLIENTS)
        elif path.startswith(('apps/host/linux', 'packaging/host/linux/', 'tests/video/native10/')):
            result.add('linux-host')
        elif path.startswith(('apps/host/macos/', 'packaging/host/macos/')):
            result.add('macos-host')
        elif path.startswith('packaging/client/linux/'):
            result.add('linux-client')
        elif path.startswith('packaging/client/macos/'):
            result.add('macos-client')
        else:
            full_build = True
    if full_build:
        return list(PRODUCTS) + sorted(result.difference(PRODUCTS))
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
    if inputs.get('development') in (True, 'true') and (
            product not in PRODUCTS or signed or inputs.get('clean_bootstrap') in (True, 'true')
            or inputs.get('macos_host_min_os', '26.7') != '26.7'):
        raise ValueError('Development checks require one unsigned desktop product and standard build settings')


def development_build(event, event_name, ref):
    """Opt in by naming a scratch branch dev-*, or selecting a manual check."""
    branch = ref.removeprefix('refs/heads/')
    default = event.get('repository', {}).get('default_branch')
    feature = (ref.startswith('refs/heads/') and branch and default and branch not in (default, 'main', 'release')
               and not branch.startswith(('release/', 'release-', 'releases/')))
    if event_name == 'workflow_dispatch' and event['inputs'].get('development') in (True, 'true'):
        if not feature:
            raise ValueError('Development checks require a feature branch')
        return True
    return bool(feature and event_name == 'push' and branch.startswith('dev-') and len(branch) > 4)


if __name__ == '__main__':
    event = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())
    if os.environ['GITHUB_EVENT_NAME'] == 'workflow_dispatch':
        validate_dispatch(event['inputs'])
    development = development_build(event, os.environ['GITHUB_EVENT_NAME'], os.environ['GITHUB_REF'])
    products = select(event, os.environ['GITHUB_EVENT_NAME'], os.environ['GITHUB_SHA'])
    with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
        output.write('development=' + str(development).lower() + '\n')
        output.write('products=' + json.dumps(products) + '\n')
        output.write('macos=' + json.dumps([p.removeprefix('macos-') for p in products if p.startswith('macos-')]) + '\n')
    print('Selected build jobs:', ', '.join(products) or 'none for the desktop build')
    print('Desktop scope:', 'development checks only' if development else 'full')
