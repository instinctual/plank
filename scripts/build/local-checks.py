#!/usr/bin/env python3
"""Select checks for a reviewed local commit. No publishing or installation."""
import argparse
import concurrent.futures
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
DESKTOP = runpy.run_path(str(ROOT / 'scripts/ci/affected-products.py'))
NATIVE = ('vision', 'ipad', 'pilot')
MAC = ('macos-client', 'macos-host', *NATIVE, 'relay')
RELAYS = ('relay-amd64', 'relay-arm64')
LINUX = ('linux-host', 'linux-client', 'clipboard', 'transport', 'vulkan', *RELAYS)
# Shared desktop interfaces also consumed by the Apple bridges.
APPLE_HEADERS = ('input/linuxrawwacom.h', 'input/linuxwacomreportworker.h', 'input/macrawwacom',
                 'input/macwacomcapturelease.h', 'video/ffmpeg-testframes.h',
                 'video/applevideo-test-frame.h', 'videopacketlosswindow.h')


def affected(paths):
    selected = set(DESKTOP['affected'](paths))
    for path in paths:
        # Some Markdown files are installed in the product itself.
        if (path.startswith('apps/avp-relay/docs/') or
                path == 'apps/avp-relay/drawing/vendor/plank-client/VENDOR.md'):
            selected.update(RELAYS)
        if path == 'apps/avp-relay/apple/NOTICE.md':
            selected.add('relay')
        if path == 'apps/apple-client/visionos-native/PrivacyInfo.xcprivacy':
            selected.update(NATIVE)
        if path.startswith('apps/apple-client/visionos-native/Branding/'):
            selected.add('pilot')
        if path == 'scripts/build/local/arm64.sh':
            selected.add('relay-arm64')
        if path.endswith(('.md', '.plan')) or path.startswith('docs/'):
            continue
        if path.startswith(('apps/apple-client/', 'scripts/build/local/apple-native',
                            'scripts/build/local/apple_native', 'scripts/ci/apple-native',
                            '.github/workflows/apple-native.', '.github/actions/apple-internal-testflight/')):
            for folder, app in [('visionos-native', 'vision'), ('ios-native', 'ipad'), ('apple-native', 'pilot')]:
                if path.startswith('apps/apple-client/' + folder + '/'):
                    selected.add(app)
                    break
            else:
                selected.update(NATIVE)
        if path.startswith(('apps/avp-relay/', 'scripts/ci/avp-relay-setup',
                            '.github/workflows/avp-relay', 'scripts/build/local/relay.sh')):
            if not path.startswith(('apps/avp-relay/setup/', 'apps/avp-relay/apple/',
                                    'scripts/ci/avp-relay-setup', '.github/workflows/avp-relay-setup')):
                selected.update(RELAYS)
            if not path.startswith(('apps/avp-relay/debian/', 'apps/avp-relay/packaging/',
                                    '.github/workflows/avp-relay.', 'scripts/build/local/relay.sh')):
                selected.add('relay')
            if path.startswith(('apps/avp-relay/src/', 'apps/avp-relay/drawing/', 'apps/avp-relay/shared/',
                                'apps/avp-relay/tests/fixtures/')):
                selected.update(NATIVE)
        if path.startswith(tuple('apps/client/app/streaming/' + f for f in APPLE_HEADERS)):
            selected.update(NATIVE)
        if path.startswith(('protocol/', 'third_party/kyber-kymux/', 'third_party/quinn-')):
            selected.update((*NATIVE, 'transport'))
        if path.startswith(('tests/network/', 'scripts/test/run-plank-transport', 'probes/network/plank-transport/',
                            'scripts/test/test-metrics-telegraf.py', 'packaging/metrics/', 'scripts/build/verify-quinn-udp.py',
                            'scripts/test/run-source-first-fec.sh', 'tests/protocol/source-first-fec.rs')):
            selected.add('transport')
        if path.startswith('scripts/build/local/extra-linux'):
            selected.update(('transport', 'vulkan', 'clipboard'))
        if 'clipboard' in path or path.startswith('protocol/') or path == 'apps/host/linux/src/stream.cpp':
            selected.add('clipboard')
        if path in ('scripts/ci/test-relay-deb.sh', 'scripts/ci/block-external-plank-fetches.sh',
                    'scripts/build/local-linux.sh', 'scripts/build/local/prepare-image.sh',
                    'scripts/build/local/extra-linux-image.sh', 'scripts/build/local/collect.py'):
            selected.update(RELAYS)
        if path.startswith(('scripts/build/local/apple', 'scripts/build/local-apple.',
                            'scripts/build/apple_archive.', 'scripts/ci/block-external-plank-fetches.',
                            '.github/actions/apple-internal-testflight/')):
            selected.update(MAC)
        if path in ('packaging/VERSION', 'packaging/PlankVersion.cmake', 'rust-toolchain.toml'):
            selected.update((*MAC, *LINUX))
    return selected


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True).strip()


def changes(base):
    head = git('rev-parse', 'HEAD')
    if not base:
        ref = 'refs/heads/main'
        if subprocess.run(['git', 'show-ref', '--verify', '--quiet', ref], cwd=ROOT).returncode:
            ref = 'HEAD^'
        base = ref if git('rev-parse', ref) != head else 'HEAD^'
    base = git('rev-parse', '--verify', '--end-of-options', base + '^{commit}')
    base = git('merge-base', base, head)
    files = subprocess.check_output(['git', 'diff', '--no-renames', '--name-only', '-z', base, head],
                                    cwd=ROOT).decode().split('\0')
    return base, head, [p for p in files if p]


def policy(base, head):
    python = sys.executable
    return [
        (python, 'scripts/maintenance/check-private-information.py', '--range', base, head),
        (python, 'scripts/test/check-repository-layout.py'),
        (python, '-m', 'unittest', 'discover', '-s', 'tests/ci'),
        (python, 'tests/packaging/test-package-collection.py'),
        (python, 'tests/security/test-private-information.py'),
    ]


def command(product, full):
    if product in ('clipboard', 'transport', 'vulkan'):
        return ['bash', 'scripts/build/local/extra-linux.sh', product]
    if product in LINUX:
        mode = 'verify' if full or product in RELAYS else 'dev'
        return ['scripts/build/local-linux.sh', product.removeprefix('linux-'), mode]
    if product in MAC:
        return ['scripts/build/local-apple.sh', product.removeprefix('macos-')] + (['--verify'] if full else [])
    raise ValueError('Unknown product')


def require_revision(head):
    if git('rev-parse', 'HEAD') != head or git('status', '--porcelain'):
        raise RuntimeError('Source changed during checks. Start again from the reviewed commit.')


def run_group(group, head, full):
    failures = []
    for product in group:
        require_revision(head)
        start = time.monotonic()
        print(f'Checking {product} at {head}', flush=True)
        rc = subprocess.run(command(product, full), cwd=ROOT,
                            env=dict(os.environ, PLANK_CHECK_COMMIT=head)).returncode
        require_revision(head)
        print(f'{product} {"FAILED" if rc else "passed"} in {time.monotonic() - start:.1f}s', flush=True)
        if rc:
            failures.append(product)
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('policy', 'plan', 'changed', 'full'))
    parser.add_argument('--base', help='compare the reviewed commit with the merge base of this Git revision')
    args = parser.parse_args()
    if os.environ.get('GITHUB_ACTIONS') or os.geteuid() == 0:
        parser.error('Use the ordinary account on the dedicated Linux Builder')
    os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
    os.umask(0o077)
    if git('status', '--porcelain'):
        parser.error('Commit reviewed changes first. For in-progress Linux edits use local-linux.sh PRODUCT dev.')
    base, head, paths = changes(args.base)
    full = args.mode == 'full'
    targets = set(LINUX + MAC) if full else affected(paths)
    if args.mode == 'policy':
        targets.clear()
    if targets.difference(LINUX + MAC):
        parser.error('Missing a local runner for a selected product')
    print(f'{base[:12]}..{head[:12]} — policy', *sorted(targets), flush=True)
    if args.mode == 'plan':
        return 0
    for check in policy(base, head):
        if subprocess.run(check, cwd=ROOT).returncode:
            return 1
    require_revision(head)
    if not targets:
        return 0
    # One product per machine at a time, so timing gates do not compete for CPU.
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        tasks = [pool.submit(run_group, [p for p in group if p in targets], head, full)
                 for group in (LINUX, MAC)]
        failures = [name for task in tasks for name in task.result()]
    if failures:
        print('Failed checks', *failures, file=sys.stderr)
    return int(bool(failures))


if __name__ == '__main__':
    sys.exit(main())
