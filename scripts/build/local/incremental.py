"""Only reuse generated development projects for edits to existing source files."""
import re
import subprocess
import sys
from pathlib import Path


def eligible(role, changes):
    prefix = {'linux-client': 'apps/client/app/', 'linux-host': 'apps/host/linux/src/'}[role]
    for line in changes.splitlines():
        status, _, path = line.partition('\t')
        if path in ('HANDOFF.md', 'AGENTS.md') or path.startswith(('docs/', 'tests/ci/')):
            continue
        if status != 'M' or not path.startswith(prefix):
            return False
        if Path(path).suffix not in {'.c', '.cpp', '.h', '.hpp', '.cu', '.cuh', '.qml'}:
            return False
    return True


def reusable(role, last, fingerprint):
    if not last.is_file():
        return False
    revision, _, previous = last.read_text().strip().partition(' ')
    if previous != fingerprint or not re.fullmatch('[0-9a-f]{40}', revision):
        return False
    result = subprocess.run(['git', 'diff', '--no-renames', '--name-status', revision, 'HEAD'],
                            stdout=subprocess.PIPE, text=True)
    return result.returncode == 0 and eligible(role, result.stdout)


if __name__ == '__main__':
    sys.exit(0 if reusable(sys.argv[1], Path(sys.argv[2]), sys.argv[3]) else 1)
