#!/usr/bin/env python3
"""Wait for the console job and verify the complete result over pinned SSH."""
import hashlib
import json
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[3]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(manifest, product, rev, branch, target, version):
    diagnostic = product == 'fullscreen-probe'
    roles = ['host', 'client'] if product == 'both' else [product]
    require(manifest['version'] == version, 'wrong version')
    if diagnostic:
        entries = [manifest]
    else:
        require(manifest['schema_version'] == 1 and manifest['branch'] == branch
                and manifest['channel'] == ('releases' if branch == 'main' else 'candidates'),
                'wrong catalog or branch')
        entries = manifest['packages']
    require(len(entries) == len(roles), 'incomplete or unexpected result')
    files = {}
    for role in roles:
        name = f'plank-{role}_{version}_arm64.' + ('dmg' if diagnostic else 'pkg')
        if diagnostic:
            entry = manifest
            require(entry['file'] == name and entry['package_validation'] == 'passed',
                    'unexpected diagnostic')
        else:
            matches = [entry for entry in entries if entry['product'] == role]
            require(len(matches) == 1, 'missing or duplicate package')
            entry = matches[0]
            require(entry['platform'] == 'macos' and entry['architecture'] == 'arm64'
                    and entry['target_os'] == 'macos-' + target and entry['path'] == 'macos/' + name
                    and entry['validation']['package'] == 'passed', 'unverified installer or wrong target')
        require(entry['source_commit'] == rev and 0 < entry['size'] <= 1024**3
                and re.fullmatch('[0-9a-f]{64}', entry['sha256']), 'wrong source or invalid digest')
        files[name] = (role, entry['sha256'], entry['size'])
    return files


def main(product, rev, branch, target, run, guard, *ssh):
    require(re.fullmatch(r'sign\.[A-Za-z0-9]{8}', run), 'invalid job ID')
    require(re.fullmatch('[a-z0-9][a-z0-9-]*', branch) and re.fullmatch('[0-9a-f]{40}', rev),
            'invalid branch or revision')
    version = subprocess.check_output(['git', 'show', rev + ':packaging/VERSION'], text=True).strip()
    require(re.fullmatch(r'\d+\.\d+\.\d+', version), 'invalid package version')
    channel = 'releases' if branch == 'main' else 'candidates'
    if branch != 'main':
        version += '-' + branch
    if target == '27.0':
        version += '-macos27.0'
    diagnostic = product == 'fullscreen-probe'
    folder = f'diagnostics/{version}/macos' if diagnostic else f'{channel}/{version}'

    def fetch(path, stream=None):
        # Paths are computed from the original request, never from remote metadata.
        command = guard + f'\ncd "$PLANK_DEP_ROOT/work/{run}"\ncat {shlex.quote(path)}'
        return subprocess.run([*ssh, '/bin/bash -c ' + shlex.quote(command)], check=True,
                              stdin=subprocess.DEVNULL, stdout=stream or subprocess.PIPE).stdout

    last = None
    deadline = time.monotonic() + 5400
    while time.monotonic() < deadline:
        state = fetch('state').decode().strip()
        require(state in ('waiting', 'preflight', 'host', 'client', 'fullscreen-probe', 'passed'),
                'Mac signing failed. Inspect the private job logs on the Mac.')
        if state != last:
            print(f'{run} {state}', flush=True)
            last = state
        if state == 'passed':
            break
        time.sleep(10)
    else:
        raise TimeoutError('Job is still pending. Resume with --collect and the original job ID.')

    manifest = json.loads(fetch(f'packages/{folder}/manifest.json'))
    files = validate(manifest, product, rev, branch, target, version)
    catalog = ROOT / 'artifacts/packages'
    catalog.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=catalog) as temp:
        for name, (_, digest, size) in files.items():
            path = Path(temp) / name
            with path.open('wb') as stream:
                fetch(f'packages/{folder}/' + ('' if diagnostic else 'macos/') + name, stream)
            with path.open('rb') as stream:
                require(path.stat().st_size == size and hashlib.file_digest(stream, 'sha256').hexdigest() == digest,
                        'package changed during transfer')
        if diagnostic:
            (Path(temp) / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
            (Path(temp) / 'SHA256SUMS').write_text(f'{digest}  {name}\n')
            (catalog / folder).parent.mkdir(parents=True, exist_ok=True)
            shutil.copytree(temp, catalog / folder)
            print(catalog / folder / name)
            return
        for name, (role, digest, _) in files.items():
            subprocess.run([sys.executable, ROOT / 'scripts/package/collect-package.py',
                            '--source-root', ROOT, '--source-commit', rev, '--branch', branch,
                            '--product', role, '--platform', 'macos', '--architecture', 'arm64',
                            '--target-os', 'macos-' + target, '--package', Path(temp) / name,
                            '--validation', 'passed', '--expected-sha256', digest], check=True)
            print(f'{digest}  {name}')


if __name__ == '__main__':
    try:
        main(*sys.argv[1:])
    except (ValueError, KeyError, TimeoutError) as error:
        sys.exit(str(error))
