"""Only reuse generated development projects for edits to existing source files."""
import re
import subprocess
import sys
from pathlib import Path


def eligible(role, changes):
    prefix = {'linux-client': 'apps/client/app/', 'macos-client': 'apps/client/app/',
              'linux-host': 'apps/host/linux/src/'}[role]
    extensions = {'.c', '.cpp', '.h', '.hpp', '.qml'}
    extensions.update({'.m', '.mm'} if role == 'macos-client' else {'.cu', '.cuh'})
    for line in changes.splitlines():
        status, _, path = line.partition('\t')
        if path in ('HANDOFF.md', 'AGENTS.md') or path.startswith(('docs/', 'tests/ci/')):
            continue
        if status != 'M' or not path.startswith(prefix):
            return False
        if Path(path).suffix not in extensions:
            return False
    return True


def reusable(role, last, fingerprint, prior_checkout=None):
    if last.is_symlink() or not last.is_file():
        return False
    revision, _, previous = last.read_text().strip().partition(' ')
    if previous != fingerprint or not re.fullmatch('[0-9a-f]{40}', revision):
        return False
    if role == 'macos-client' and revision != prior_checkout:
        return False
    result = subprocess.run(['git', 'diff', '--no-renames', '--name-status', revision, 'HEAD'],
                            stdout=subprocess.PIPE, text=True)
    return result.returncode == 0 and eligible(role, result.stdout)


def mac_client_fingerprint():
    """Bind the private development project to its SDK, flags and installed inputs."""
    import hashlib
    import json
    import os
    import runpy

    cache = runpy.run_path(str(Path(__file__).resolve().parents[2] / 'ci/cache-dependencies.py'))
    tools = cache['toolchain_inputs']('macos-client')
    qt = Path(os.environ['PLANK_QT_ROOT'])
    native = Path(os.environ['PLANK_MAC_CLIENT_DEPS']) / 'install'
    flags = {key: os.environ.get(key) for key in (
        'CFLAGS', 'CXXFLAGS', 'LDFLAGS', 'RUSTFLAGS', 'SDKROOT', 'DEVELOPER_DIR',
        'MACOSX_DEPLOYMENT_TARGET', 'PLANK_MAC_CLIENT_MIN_MACOS', 'PLANK_BUILD_BRANCH')}
    identity = hashlib.sha256(json.dumps([tools, flags], sort_keys=True).encode())
    # A replacement SDK, Qt install or native library must invalidate qmake's
    # objects even if a tool reports the same public version as before.
    for root in (qt, native):
        if not root.is_dir():
            raise ValueError('missing Mac development dependency')
        for path in sorted(root.rglob('*')):
            stat = path.lstat()
            identity.update(f'{path}:{stat.st_ino}:{stat.st_size}:{stat.st_ctime_ns}\n'.encode())
    return identity.hexdigest()


if __name__ == '__main__':
    if sys.argv[1:] == ['--mac-client-fingerprint']:
        print(mac_client_fingerprint())
        sys.exit(0)
    sys.exit(0 if reusable(sys.argv[1], Path(sys.argv[2]), *sys.argv[3:]) else 1)
