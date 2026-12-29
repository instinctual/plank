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
    destination = []
    if quick == '1':
        if record['product'] != 'client' or branch == 'main' or data['channel'] != 'candidates':
            raise ValueError('Quick checks require a Linux Client feature candidate')
        if not re.fullmatch('[0-9a-f]{40}', sha) or not re.fullmatch('[0-9a-f]{64}', record['sha256']):
            raise ValueError('Invalid candidate identity')
        output = root / 'artifacts/packages/runs' / f"quick-{sha[:12]}-{record['sha256'][:16]}"
        destination = ['--output-root', str(output)]
    elif quick != '0':
        raise ValueError('Invalid validation mode')
    subprocess.run([sys.executable, str(root / 'scripts/package/collect-package.py'), *destination,
                    '--source-root', str(root), '--source-commit', sha, '--branch', branch,
                    '--product', record['product'], '--platform', 'linux',
                    '--target-os', record['target_os'], '--architecture', record['architecture'],
                    '--package', str(package), '--expected-sha256', record['sha256'],
                    '--validation', 'passed'], check=True)
    if destination:
        (output / 'QUICK-CANDIDATE.txt').write_text(
            'Local Ubuntu Client test candidate only.\n'
            'Extended component, sanitizer and scaling checks still required.\n'
            'Build a fresh, fully verified package for distribution.\n'
            f"Source {sha}\nSHA-256 {record['sha256']}\n")


if __name__ == '__main__':
    collect(Path(sys.argv[1]), Path(sys.argv[2]), *sys.argv[3:])
