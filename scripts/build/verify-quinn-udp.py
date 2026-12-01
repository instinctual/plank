#!/usr/bin/env python3
"""Verify the UDP source actually selected by the locked production transport."""
import hashlib
from pathlib import Path
import subprocess


root = Path(__file__).resolve().parents[2]
vendor = root / 'third_party/quinn-udp-0.5.16'
resolved = subprocess.check_output(
    ['cargo', 'pkgid', '--locked', '--offline', '--manifest-path',
     'protocol/plank-transport/Cargo.toml', '--package', 'quinn-udp'],
    cwd=root, text=True,
).strip()
if resolved != f'path+{vendor.as_uri()}#quinn-udp@0.5.16':
    raise SystemExit('PLANK transport must resolve the vendored quinn-udp 0.5.16 backport')

# Only this source file differs from the published crate. See PLANK-PATCH.md.
expected = '9d5c1641fd19db3e95e0d331ad2db1958aaf5bdce02560cb731a17fa9ddac1a2'
if hashlib.sha256((vendor / 'src/unix.rs').read_bytes()).hexdigest() != expected:
    raise SystemExit('quinn-udp Unix receive source differs from the verified #3043 backport')
print('quinn_udp_receive_backport=verified')
