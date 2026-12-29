#!/usr/bin/env python3
"""Collect a single validated local build into the operator's package catalog."""
import json
from pathlib import Path
import re
import subprocess
import sys


def collect(work, root, branch, sha, quick='0'):
    manifest, = (work / 'packages').glob('*/*/manifest.json')
    data = json.loads(manifest.read_text())
    record, = data['packages']
    if (data['branch'], record['source_commit'], record['platform'], record['validation']['package']) != (
            branch, sha, 'linux', 'passed'):
        raise ValueError('Package provenance does not match this build')
    package = (manifest.parent / record['path']).resolve(strict=True)
    if package.parent != manifest.parent / 'linux':
        raise ValueError('Unexpected catalog location')
    if quick not in ('0', '1'):
        raise ValueError('Invalid validation mode')
    if not re.fullmatch('[0-9a-f]{40}', sha) or not re.fullmatch('[0-9a-f]{64}', record['sha256']):
        raise ValueError('Invalid package identity')
    level = 'quick' if quick == '1' else 'full'
    channel = 'releases' if branch == 'main' else 'candidates'
    expected_level = level if channel == 'candidates' else None
    if (data['channel'] != channel or manifest.parent.parent.name != channel or
            record['validation'].get('level') != expected_level or
            (quick == '1' and channel != 'candidates')):
        raise ValueError('Package validation does not match this build')
    subprocess.run([sys.executable, str(root / 'scripts/package/collect-package.py'),
                    '--source-root', str(root), '--source-commit', sha, '--branch', branch,
                    '--product', record['product'], '--platform', 'linux',
                    '--target-os', record['target_os'], '--architecture', record['architecture'],
                    '--package', str(package), '--expected-sha256', record['sha256'],
                    '--validation', 'passed', '--validation-level', level], check=True)


if __name__ == '__main__':
    collect(Path(sys.argv[1]), Path(sys.argv[2]), *sys.argv[3:])
