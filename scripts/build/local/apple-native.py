#!/usr/bin/env python3
"""Run the pinned unsigned native recipe using a private per-target workspace."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]
RECIPE = ROOT / 'apps/apple-client/scripts/apple-native'


def build(target):
    sys.path.insert(0, str(RECIPE))
    from build import library_key, settings, toolchain

    workspace = Path(os.environ['PLANK_WORK_ROOT'])
    work = workspace / 'native'
    product = {'device': 'vision', 'ios-device': 'ipad', 'macos': 'pilot'}[target]
    expected = Path(os.environ['PLANK_DEP_ROOT']) / 'work' / ('local-' + product)
    if (os.environ.get('GITHUB_ACTIONS') or os.environ.get('PLANK_BUILD_BRANCH') != 'dev-local'
            or not workspace.is_absolute() or workspace != expected or workspace.resolve() != workspace
            or ROOT != workspace / 'source' or work.is_symlink()):
        raise RuntimeError('Run through the local Apple development worker')
    versions = toolchain(settings(), target)[-1]
    hit = False
    args = ['--platform', target, '--cache', workspace / 'downloads',
            '--configuration', 'Release', '--jobs', os.environ['PLANK_BUILD_JOBS'],
            '--branch', 'dev-local', '--build-number', '1']

    def stage(name, folder=work):
        env = os.environ.copy()
        env.pop('PLANK_NATIVE_LIBRARY_HIT', None)
        if hit:
            env['PLANK_NATIVE_LIBRARY_HIT'] = 'true'
        subprocess.run([sys.executable, RECIPE / 'build.py', name, '--work', folder, *args], env=env, check=True)

    # Verify the downloaded sources before replacing the previous project.
    # Only the listed Cargo download paths and verified libraries are reusable.
    with tempfile.TemporaryDirectory(dir=workspace, prefix='staging-') as scratch:
        fresh = Path(scratch) / 'native'
        stage('prepare', fresh)
        stage('verify', fresh)
        if work.exists():
            inputs = ['cargo/registry/cache', 'cargo/registry/index', 'cargo/registry/src',
                      'cargo/git/db', 'cargo/git/checkouts']
            receipt = work / 'dependencies.json'
            if receipt.is_file() and json.loads(receipt.read_text())['key'] == library_key(target, work, versions):
                inputs.extend(['install', 'dependencies.json'])
                hit = True  # The recipe checks the entire restored inventory.
            for name in inputs:
                current = work / name
                if current.exists():
                    if current.resolve() != current:
                        raise RuntimeError('Unexpected symlink in the native cache')
                    (fresh / name).parent.mkdir(parents=True, exist_ok=True)
                    current.rename(fresh / name)
            work.rename(Path(scratch) / 'previous')
        fresh.rename(work)
    stage('deps')
    stage('build' if target == 'macos' else 'archive')
    if target == 'macos':
        subprocess.run(['bash', ROOT / 'apps/apple-client/scripts/apple-native/test.sh',
                        work / 'policy-tests'], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target', choices=('macos', 'device', 'ios-device'))
    build(parser.parse_args().target)
