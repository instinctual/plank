#!/usr/bin/env python3
"""Validate each local cache using the same product fingerprints as CI."""
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys


def prepare(root, deps, product):
    cache = runpy.run_path(str(root / 'scripts/ci/cache-dependencies.py'))
    tools = cache['toolchain_inputs'](product)
    keys = {part: cache['fingerprint'](root, deps, product, part, tools)
            for part in cache['COMPONENTS'][product]}
    reusable = {}
    for part, key in keys.items():
        paths = cache['cache_paths'](root, deps, product, part)
        if paths[-1].is_file() and json.loads(paths[-1].read_text()) == {'schema': 2, 'key': key}:
            reusable[part] = key
            continue
        # Include incomplete builds. Never let bootstrap treat a leftover library as a hit.
        for path in paths:
            if path.is_symlink() or path.is_file():
                path.unlink()
            elif path.is_dir():
                shutil.rmtree(path)
        if part == 'ffmpeg' and product == 'linux-client':
            shutil.rmtree(deps / 'client-ffmpeg', ignore_errors=True)
    cache['verify_restored'](root, deps, product, keys, reusable)
    print('Verified dependencies:', ', '.join(reusable) or 'cold build', flush=True)
    if keys != reusable:
        subprocess.run(['bash', 'scripts/ci/bootstrap.sh', product], cwd=root, check=True)
        cache['seal'](root, deps, product, keys)
    else:
        # Check rustup and locked source availability without any network requests.
        env = dict(os.environ, CARGO_NET_OFFLINE='true')
        target = 'x86_64-unknown-linux-gnu'
        subprocess.run(['bash', 'scripts/ci/dependencies/rust.sh', target], env=env, cwd=root, check=True)
        subprocess.run(['bash', 'scripts/ci/dependencies/cargo.sh', product, target], env=env, cwd=root, check=True)


if __name__ == '__main__':
    assert Path('/run/.containerenv').exists()
    prepare(Path('/plank/source'), Path('/plank/deps'), sys.argv[1])
