#!/usr/bin/env python3
"""Validate an unsigned Apple result after transfer and retain it for qualification."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from apple_native_archive import ROOT, TARGETS, Request, owned_directory, require, verify


def collect(request, source, output):
    owned_directory(source)
    require(output.resolve() == output.absolute(), 'Linked qualification directory')
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    owned_directory(output)
    destination = output / request.product
    require(not destination.is_symlink() and not destination.exists(), 'Existing native qualification result')
    with tempfile.TemporaryDirectory(dir=output, prefix='.native-') as temporary:
        staged = Path(temporary) / request.product
        staged.mkdir(mode=0o700)
        for name in ('provenance.json', request.filename):
            path = source / name
            require(path.is_file() and not path.is_symlink(), 'Missing or linked native result')
            shutil.copyfile(path, staged / name)
        receipt = verify(request, staged)
        if request.product == 'pilot' and request.branch != 'local-verification':
            subprocess.run([sys.executable, ROOT / 'scripts/package/collect-package.py',
                            '--source-root', ROOT, '--source-commit', request.commit, '--branch', request.branch,
                            '--product', 'native-macos', '--platform', 'macos', '--architecture', 'arm64',
                            '--target-os', 'macos-26.7', '--package', staged / request.filename,
                            '--validation', 'passed', '--validation-level', 'full',
                            '--expected-sha256', receipt['artifact_sha256']], check=True)
        staged.rename(destination)
    print(f"{receipt['artifact_sha256']}  {destination / request.filename}")


if __name__ == '__main__':
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('product', choices=TARGETS)
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--branch', required=True)
    parser.add_argument('--build-number', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    collect(Request.from_git(args.product, args.commit, args.branch, args.build_number), args.source, args.output)
