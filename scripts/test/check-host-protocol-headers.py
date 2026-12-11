#!/usr/bin/env python3
"""Verify the shared Host/Client wire headers without linking the Client core."""
import argparse
from pathlib import Path
import re

HEADERS = ('plank.h', 'plank_protocol_constants.h')


def validate(include):
    include = Path(include)
    if not (include.parent / 'licenses/moonlight-common-c.txt').is_file():
        raise ValueError('Missing license for the shared protocol declarations')
    for header in HEADERS:
        contents = (include / header).read_text()
        if re.search(r'\benet\b|\benet_\w*|\bnanors\b|\bLi[A-Z]\w*\s*\(', contents, re.I):
            raise ValueError('Client or retired transport API in ' + header)
    if (include / 'Limelight.h').exists() or any(
            p.suffix in ('.c', '.cc', '.cpp') for p in include.iterdir()):
        raise ValueError('Shared protocol headers must remain declaration-only')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('include', type=Path)
    try:
        validate(parser.parse_args().include)
    except (OSError, ValueError) as exc:
        parser.exit(1, str(exc) + '\n')
    print('host_protocol_headers_only_gate=pass')
