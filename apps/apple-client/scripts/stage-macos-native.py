#!/usr/bin/env python3
"""Stage an isolated native Mac app with a verified dynamic-library closure."""
import argparse
import json
import plistlib
import re
import shutil
import subprocess
from pathlib import Path

def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)

def dependencies(binary):
    return [line.strip().split(' (compatibility')[0]
            for line in run('otool', '-L', str(binary)).splitlines()[1:]]

def validate_target(binary):
    details = run('vtool', '-show-build', str(binary))
    match = re.search(r'minos\s+(\d+)\.(\d+)', details)
    if 'platform MACOS' not in details or not match or tuple(map(int, match.groups())) > (26, 7):
        raise RuntimeError(f'{binary.name} is incompatible with the macOS 26.7 deployment target')
    if run('lipo', '-archs', str(binary)).strip() != 'arm64':
        raise RuntimeError(f'{binary.name} is not the expected Apple silicon build')

parser = argparse.ArgumentParser()
parser.add_argument('--app', type=Path, required=True)
parser.add_argument('--output', type=Path, required=True)
parser.add_argument('--opus-license', type=Path, required=True)
parser.add_argument('--sodium-license', type=Path, required=True)
parser.add_argument('--identity', required=True)
args = parser.parse_args()
if args.output.exists():
    raise RuntimeError('Output already exists; choose a fresh staging directory')
shutil.copytree(args.app, args.output, symlinks=True)
contents = args.output / 'Contents'
info_path = contents / 'Info.plist'
info = plistlib.loads(info_path.read_bytes())
root = Path(__file__).resolve().parent.parent
info['PLANKSourceCommit'] = run('git', '-C', str(root), 'rev-parse', 'HEAD').strip()
info_path.write_bytes(plistlib.dumps(info))
executable = contents / 'MacOS' / info['CFBundleExecutable']
validate_target(executable)
for dep in dependencies(executable):
    if not dep.startswith(('/System/Library/', '/usr/lib/')):
        raise RuntimeError(f'Unexpected non-system dependency: {Path(dep).name}')
if any(contents.rglob('*.dylib')):
    raise RuntimeError('Unexpected bundled native library')
licenses = contents / 'Resources' / 'licenses'
licenses.mkdir(parents=True, exist_ok=True)
shutil.copy2(root / 'LICENSE', licenses / 'PLANK-GPL.txt')
shutil.copy2(args.opus_license, licenses / 'libopus-COPYING.txt')
shutil.copy2(args.sodium_license, licenses / 'libsodium-LICENSE.txt')
run('codesign', '--force', '--sign', args.identity, '--options', 'runtime', '--timestamp=none', str(args.output))
run('codesign', '--verify', '--deep', '--strict', str(args.output))
print(json.dumps({'bundle': str(args.output), 'source': info['PLANKSourceCommit'],
                  'version': info['CFBundleShortVersionString'], 'build': info['CFBundleVersion'],
                  'bundled_libraries': [], 'signed_verified': True}, indent=2))
