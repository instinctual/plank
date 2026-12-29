#!/usr/bin/env python3
"""Collect an already validated package; never infer validation or rename it."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


PRODUCTS = ('host', 'client', 'avp-relay', 'native-macos')
VALIDATION_LEVELS = ('quick', 'full', 'package-only')


def git(root, *args):
    return subprocess.check_output(['git', '-C', str(root), *args], text=True).strip()


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            result.update(block)
    return result.hexdigest()


def atomic_text(path, contents):
    fd, temporary = tempfile.mkstemp(prefix='.' + path.name, dir=path.parent)
    try:
        with os.fdopen(fd, 'w') as stream:
            stream.write(contents)
        os.chmod(temporary, 0o644)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def collect(args):
    root = args.source_root.resolve()
    commit = git(root, 'rev-parse', '--verify', args.source_commit + '^{commit}')
    if args.product not in PRODUCTS:
        raise ValueError('unsupported product')
    version = git(root, 'show', commit + ':packaging/VERSION')
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise ValueError('source commit does not have a valid package version')
    if not re.fullmatch(r'[a-z0-9][a-z0-9-]*', args.branch):
        raise ValueError('invalid branch qualifier')
    source = args.package.resolve(strict=True)
    if not source.is_file():
        raise ValueError('package must be a regular file')
    extension = source.suffix
    channel = 'releases' if args.branch == 'main' else 'candidates'
    if args.validation_level is not None and args.validation_level not in VALIDATION_LEVELS:
        raise ValueError('invalid validation level')
    if args.validation_level == 'quick':
        if (args.product != 'client' or args.platform != 'linux' or
                args.architecture != 'amd64' or args.target_os != 'ubuntu-26.04' or
                extension != '.deb' or
                args.branch in ('main', 'release', 'dev-local', 'local-verification') or
                args.branch.startswith('release-')):
            raise ValueError('quick validation requires an Ubuntu Client feature candidate')
    if args.validation_level and args.validation != 'passed':
        raise ValueError('a validation level requires passed package checks')
    if channel == 'candidates' and args.validation == 'passed' and not args.validation_level:
        raise ValueError('specify the validation level recorded by the candidate builder')
    effective = version if args.branch == 'main' else version + '-' + args.branch
    if args.product == 'host' and args.platform == 'macos':
        # Match plank_load_macos_host_package_version. Historical macos-27
        # artifacts retain their original identity when transferred/re-collected.
        if args.target_os not in ('macos-27', 'macos-27.0', 'macos-26.7'):
            raise ValueError('unsupported macOS Host package target')
        # Mainline now targets 26.7; retain original target metadata when
        # transferring historical 27-only packages. Conflicting provenance
        # remains an error, even if the package bytes are identical.
        if args.branch != 'main' and args.target_os == 'macos-27.0':
            effective += '-macos27.0'
    allowed = {'linux': ('.deb', '.rpm'), 'macos': ('.pkg', '.dmg')}
    if args.product == 'native-macos':
        if (args.platform, extension, args.architecture, args.target_os) != ('macos', '.zip', 'arm64', 'macos-26.7'):
            raise ValueError('unsupported native Mac pilot target')
        # CI names the unsigned pilot with the exact branch and Apple build
        # number, even on main. Never accept a ZIP as a desktop installer.
        pattern = (re.escape(f'plank-native-macos-{version}-{args.branch}-')
                   + r'[1-9][0-9]{0,3}\.[1-9][0-9]?-unsigned\.zip')
    elif extension not in allowed[args.platform]:
        raise ValueError('package extension does not match platform')
    elif args.product == 'avp-relay':
        targets = {'amd64': 'ubuntu-26.04', 'arm64': 'debian-13'}
        if args.platform != 'linux' or extension != '.deb' or targets.get(args.architecture) != args.target_os:
            raise ValueError('unsupported AVP relay package target')
        # Keep its installer name and record candidate ancestry in the catalog.
        pattern = re.escape(f'plank-avp-relay_{version}_{args.architecture}.deb')
    elif extension == '.rpm':
        release = '1' if args.branch == 'main' else '0.' + args.branch.replace('-', '_') + '.1'
        expected = 'plank-' + args.product + '-' + version + '-' + release
        pattern = re.escape(expected) + r'\.el\d+\.' + re.escape(args.architecture) + r'\.rpm'
    else:
        expected = 'plank-' + args.product + '_' + effective + '_' + args.architecture + extension
        pattern = re.escape(expected)
    if not re.fullmatch(pattern, source.name):
        raise ValueError('filename disagrees with product/version/branch/architecture')
    checksum = digest(source)
    if args.expected_sha256 and checksum != args.expected_sha256:
        raise ValueError('package checksum does not match expected value')
    output = (args.output_root or root / 'artifacts/packages').resolve()
    directory = output / channel / effective
    destination = directory / args.platform / source.name
    destination.parent.mkdir(parents=True, exist_ok=True)
    # Lock per version: separate platform builders/collectors cannot lose entries.
    with (directory / '.collection.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        manifest_path = directory / 'manifest.json'
        manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {
            'schema_version': 1, 'version': effective, 'branch': args.branch,
            'channel': channel, 'packages': []}
        if (manifest.get('schema_version'), manifest.get('version'), manifest.get('branch'),
                manifest.get('channel')) != (1, effective, args.branch, channel):
            raise ValueError('existing manifest does not match collection')
        relative = destination.relative_to(directory).as_posix()
        submodules = {}
        for line in git(root, 'ls-tree', '-r', commit).splitlines():
            metadata, path = line.split('\t', 1)
            mode, kind, oid = metadata.split()
            if kind == 'commit':
                submodules[path] = oid
        record = {'path': relative, 'product': args.product, 'platform': args.platform,
                  'architecture': args.architecture, 'target_os': args.target_os,
                  'size': source.stat().st_size, 'sha256': checksum,
                  'source_commit': commit, 'submodules': submodules,
                  'validation': {'package': args.validation, 'functional': 'not-recorded'}}
        # Scope belongs to each candidate, since one version can contain a
        # quick Ubuntu Client alongside fully checked Mac installers.
        if channel == 'candidates' and args.validation_level:
            record['validation']['level'] = args.validation_level
        previous = next((p for p in manifest['packages'] if p['path'] == relative), None)
        if previous and previous != record:
            # A verified transfer may fill in a missing level on a pre-level
            # candidate. Never change a recorded level, checksum or revision.
            legacy = dict(record, validation={'package': 'passed', 'functional': 'not-recorded'})
            if (channel != 'candidates' or not args.validation_level or
                    args.expected_sha256 != checksum or previous != legacy):
                raise ValueError('conflicting artifact/provenance; increment the version, do not overwrite')
            previous['validation'] = record['validation']
        if destination.exists() and digest(destination) != checksum:
            raise ValueError('destination contains a different package; refusing overwrite')
        if not destination.exists():
            fd, temporary = tempfile.mkstemp(prefix='.package-', dir=destination.parent)
            os.close(fd)
            try:
                shutil.copyfile(source, temporary)
                if digest(Path(temporary)) != checksum:
                    raise ValueError('copy checksum mismatch')
                os.chmod(temporary, 0o644)
                os.replace(temporary, destination)
            finally:
                if os.path.exists(temporary):
                    os.unlink(temporary)
        if not previous:
            manifest['packages'].append(record)
        manifest['packages'].sort(key=lambda p: p['path'])
        if args.validation_level == 'quick':
            atomic_text(destination.parent / 'QUICK-CANDIDATE.txt',
                        'Ubuntu Client test candidate only. Full checks are required for distribution.\n'
                        'Extended component, sanitizer and scaling checks were deferred.\n'
                        f'Package {destination.name}\nSource {commit}\nSHA-256 {checksum}\n')
        atomic_text(destination.with_name(destination.name + '.sha256'), checksum + '  ' + destination.name + '\n')
        atomic_text(manifest_path, json.dumps(manifest, indent=2, sort_keys=True) + '\n')
        atomic_text(directory / 'SHA256SUMS', ''.join(p['sha256'] + '  ' + p['path'] + '\n' for p in manifest['packages']))
        if args.move and source != destination:
            # Only remove the explicitly supplied source after verified collection.
            if digest(source) != checksum:
                raise ValueError('source changed while collecting; refusing to remove it')
            source.unlink()
    print(destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-root', required=True, type=Path)
    parser.add_argument('--source-commit', default='HEAD')
    parser.add_argument('--package', required=True, type=Path)
    parser.add_argument('--product', required=True, choices=PRODUCTS)
    parser.add_argument('--platform', required=True, choices=['linux', 'macos'])
    parser.add_argument('--architecture', required=True, choices=['x86_64', 'amd64', 'arm64', 'all'])
    parser.add_argument('--target-os', required=True, help='qualified OS baseline, e.g. ubuntu-26.04')
    parser.add_argument('--branch', required=True)
    parser.add_argument('--validation', choices=['not-recorded', 'passed'], default='not-recorded',
                        help='package checks only; never implies functional acceptance')
    parser.add_argument('--validation-level', choices=VALIDATION_LEVELS,
                        help='scope of the package checks performed on this candidate')
    parser.add_argument('--expected-sha256')
    parser.add_argument('--output-root', type=Path)
    parser.add_argument('--move', action='store_true', help='remove the supplied file only after verified collection')
    args = parser.parse_args()
    try:
        collect(args)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        parser.exit(1, 'Package collection failed: ' + str(exc) + '\n')


if __name__ == '__main__':
    main()
