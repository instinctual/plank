#!/usr/bin/env python3
"""Plan or remove superseded successful PLANK compiler snapshots by cache ID."""
import argparse
from collections import defaultdict
import json
import re
import subprocess


# Match only the object stores written by the unsigned desktop jobs. Never
# delete dependency caches, application artifacts, or keys we don't own.
COMPILER = re.compile(
    r'(plank-(?:linux|macos)-(?:client|host)-compiler-v1-[a-f0-9]{64})-'
    r'[a-f0-9]{40}(?:-[1-9][0-9]*-[1-9][0-9]*)?'
)


def superseded(caches, branches, default):
    if default not in branches:
        raise ValueError('Missing default branch in branch listing')
    groups = defaultdict(dict)
    for cache in caches:
        match = COMPILER.fullmatch(cache['key'])
        if (match and cache['ref'].startswith('refs/heads/') and cache['size_in_bytes'] > 0
                and cache.get('version') and type(cache['id']) is int and cache['id'] > 0):
            group = (cache['ref'], match[1], cache['version'])
            groups[group][cache['id']] = cache
    for (ref, toolchain, version), entries in groups.items():
        keep = 2 if ref == default else 1
        # An unreachable branch archive has no consumer. Only drop its last
        # copy once a compatible default-branch snapshot is also available.
        if ref not in branches and (default, toolchain, version) in groups:
            keep = 0
        ordered = sorted(entries.values(), key=lambda x: (x['created_at'], x['id']), reverse=True)
        yield from ordered[keep:]


def pages(endpoint):
    return json.loads(subprocess.check_output(
        ['gh', 'api', '--paginate', '--slurp', f'repos/{{owner}}/{{repo}}/{endpoint}?per_page=100'],
        text=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='Delete listed IDs. Default is a dry run.')
    args = parser.parse_args()
    default = 'refs/heads/' + subprocess.check_output(
        ['gh', 'api', 'repos/{owner}/{repo}', '--jq', '.default_branch'], text=True).strip()
    refs = {'refs/heads/' + b['name'] for page in pages('branches') for b in page}
    caches = [c for page in pages('actions/caches') for c in page['actions_caches']]
    plan = list(superseded(caches, refs, default))
    print(f'{len(plan)} superseded compiler snapshots, {sum(c["size_in_bytes"] for c in plan) / 2**20:.1f} MiB')
    for cache in plan:
        print(f'cache {cache["id"]} created {cache["created_at"]}')
        if args.apply:
            subprocess.run(['gh', 'api', '--method', 'DELETE',
                            'repos/{owner}/{repo}/actions/caches/' + str(cache['id'])], check=True)


if __name__ == '__main__':
    main()
