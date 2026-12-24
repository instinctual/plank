#!/usr/bin/env python3
"""Run the pinned unsigned native recipe using a private per-target workspace."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[3]
RECIPE = ROOT / 'apps/apple-client/scripts/apple-native'


def build(target):
    sys.path.insert(0, str(RECIPE))
    from build import library_key, settings, toolchain

    workspace = Path(os.environ['PLANK_WORK_ROOT'])
    work = workspace / 'native'
    if (os.environ.get('GITHUB_ACTIONS') or os.environ.get('PLANK_BUILD_BRANCH') != 'dev-local'
            or not workspace.is_absolute() or not workspace.name.startswith('local-')
            or work.is_symlink()):
        raise RuntimeError('Run through the local Apple development worker')
    previous = workspace / 'previous-native'
    if previous.exists():
        raise RuntimeError('An interrupted native build needs inspection')
    versions = toolchain(settings(), target)[-1]
    hit = False
    if work.exists():
        work.rename(previous)
    args = ['--platform', target, '--work', work, '--cache', workspace / 'downloads',
            '--configuration', 'Release', '--jobs', os.environ['PLANK_BUILD_JOBS'],
            '--branch', 'dev-local', '--build-number', '1']

    def stage(name):
        env = os.environ.copy()
        env.pop('PLANK_NATIVE_LIBRARY_HIT', None)
        if hit:
            env['PLANK_NATIVE_LIBRARY_HIT'] = 'true'
        subprocess.run([sys.executable, RECIPE / 'build.py', name, *args], env=env, check=True)

    stage('prepare')
    stage('verify')
    if previous.exists():
        if (previous / 'cargo').is_dir():
            (previous / 'cargo').rename(work / 'cargo')
        receipt = previous / 'dependencies.json'
        if receipt.is_file() and json.loads(receipt.read_text())['key'] == library_key(target, work, versions):
            (previous / 'install').rename(work / 'install')
            receipt.rename(work / 'dependencies.json')
            hit = True  # The recipe verifies every restored file before using it.
        shutil.rmtree(previous)
    stage('deps')
    stage('build' if target == 'macos' else 'archive')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target', choices=('macos', 'device', 'ios-device'))
    build(parser.parse_args().target)
