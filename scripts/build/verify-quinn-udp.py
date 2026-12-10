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
expected = 'de4b599bb054b0bdbc8c717732153564943c9140d30e39828484201524a7ba15'
if hashlib.sha256((vendor / 'src/unix.rs').read_bytes()).hexdigest() != expected:
    raise SystemExit('quinn-udp Unix receive source differs from the verified #3043 backport')
print('quinn_udp_receive_backport=verified')
