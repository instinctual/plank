#!/usr/bin/env python3
"""Report public dependency releases and published advisories without changing pins."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import configparser
from dataclasses import asdict, dataclass
from functools import lru_cache
import json
import os
from pathlib import Path
import re
import subprocess
import tomllib
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]
SHA = r'[0-9a-f]{40}'
VERSION = r'\d+\.\d+(?:\.\d+){0,2}'
CARGO_REQUIREMENT = r'([=^~]?)(\d+(?:\.\d+){0,2})(?:\+[\w.-]+)?'
REPO = r'[\w.-]+/[\w.-]+'
OSV = 'https://api.osv.dev/v1/querybatch'
TIMEOUT = 15


@dataclass(frozen=True, order=True)
class Pin:
    name: str
    current: str
    source: str  # crates.io, requirement, PyPI, advisory-only, or a public GitHub repository
    policy: str = 'review'
    prefix: str = 'v'


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


def numbers(version):
    return tuple(map(int, version.split('.')))


def cargo_requirement(requirement):
    """Return the numeric floor and matching prefix for the supported Cargo comparators."""
    match = re.fullmatch(CARGO_REQUIREMENT, requirement)
    if not match:
        raise ValueError('unsupported Cargo requirement')
    operator, version = match.groups()
    fields = numbers(version)
    if operator == '=':
        prefix = fields
    elif operator == '~':
        prefix = fields[:2]
    else:
        # Bare versions use caret semantics. Preserve the first nonzero field,
        # or all the stated zero fields for a requirement like 0.0.
        width = next((i for i, value in enumerate(fields, 1) if value), len(fields))
        prefix = fields[:width]
    return fields + (0,) * (3 - len(fields)), prefix


def cargo():
    transport = 'protocol/plank-transport'
    workspace = 'third_party/kyber-kymux'
    locked = tomllib.loads(read(f'{transport}/Cargo.lock'))['package']
    patched = tomllib.loads(read(f'{transport}/Cargo.toml'))['patch']['crates-io']
    members = tomllib.loads(read(f'{workspace}/Cargo.toml'))['workspace']['members']
    local = set(members) | {'plank-transport'}
    # The separate Kymux workspace has no tracked lockfile. Never resolve it here.
    versions = {}
    for package in locked:
        if 'checksum' in package or package['name'] in patched:
            versions.setdefault(package['name'], set()).add(package['version'])
    direct = set()
    for folder in [transport, *(f'{workspace}/{member}' for member in members)]:
        manifest = tomllib.loads(read(f'{folder}/Cargo.toml'))
        for target in (manifest, *manifest.get('target', {}).values()):
            for group in ('dependencies', 'dev-dependencies', 'build-dependencies'):
                for name, spec in target.get(group, {}).items():
                    if isinstance(spec, dict):
                        if 'path' in spec:
                            continue
                        name = spec.get('package', name)
                        if 'git' in spec:
                            source = f"git+{spec['git']}?tag={spec['tag']}#"
                            if not any(p['name'] == name and p.get('source', '').startswith(source) for p in locked):
                                raise ValueError('unmatched Cargo Git requirement')
                            continue
                    requirement = spec if isinstance(spec, str) else spec['version']
                    floor, prefix = cargo_requirement(requirement)
                    matches = set()
                    for version in versions.get(name, ()):
                        core = numbers(version.split('+')[0])
                        if core >= floor and core[:len(prefix)] == prefix:
                            matches.add((name, version))
                    direct.update(matches)
                    if not matches:
                        if folder == transport:
                            raise ValueError('transport dependency missing from lock')
                        yield Pin(name, requirement, 'requirement', 'Kymux manifest only')

    for package in locked:
        name, source = package['name'], package.get('source')
        if source is None and name in local:
            continue
        if name == 'kywasmtime':
            revision = re.fullmatch(r'git\+https://github.com/rom1v/kywasmtime\.git\?tag=[\d.]+#('
                                    + SHA + ')', source)
            yield Pin(name, revision[1], 'advisory-only', 'WebAssembly only')
            continue
        if source != 'registry+https://github.com/rust-lang/crates.io-index' and not (
                source is None and name in patched and name in ('quinn-proto', 'quinn-udp')):
            raise ValueError('unclassified Cargo source')
        default = 'review' if (name, package['version']) in direct else 'indirect'
        policy = {'quinn': 'Quinn fork', 'quinn-proto': 'Quinn fork', 'quinn-udp': 'UDP backport',
                  'raptorq': 'wire qualification'}.get(name, default)
        yield Pin(name, package['version'], 'crates.io', policy)


def actions():
    for folder in ('workflows', 'actions'):
        for path in (ROOT / '.github' / folder).rglob('*.y*ml'):
            for ref in re.findall(r'''(?m)^\s*(?:-\s*)?uses:\s*["']?([^\s"'#]+)''', path.read_text()):
                if ref.startswith('./'):
                    continue
                match = re.fullmatch(rf'({REPO})(?:/[\w./-]+)?@({SHA})', ref)
                if not match:
                    raise ValueError('expected a pinned action')
                yield Pin(match[1], match[2], match[1], 'Actions')


def submodules():
    modules = configparser.ConfigParser()
    modules.read_string(read('.gitmodules'))
    index = subprocess.check_output(['git', 'ls-files', '--stage'], cwd=ROOT, text=True,
                                    stderr=subprocess.DEVNULL, timeout=TIMEOUT)
    links = {path: sha for sha, path in re.findall(rf'(?m)^160000 ({SHA}) 0\t(.+)$', index)}
    if set(links) != {modules[s]['path'] for s in modules.sections()}:
        raise ValueError('inconsistent submodule inventory')
    policies = {
        'googletest': ('review', 'v'),
        'lizardbyte-common': ('branch', ''),
        'Simple-Web-Server': ('branch', ''),
        'FFmpeg': ('desktop FFmpeg', 'n'),
        'nv-codec-headers': ('hold for NVIDIA driver qualification', 'n'),
        'Vulkan-Headers': ('Vulkan pair', 'v'),
        'Vulkan-Loader': ('Vulkan pair', 'v'),
    }
    for section in modules.sections():
        entry = modules[section]
        path = entry['path']
        if path == 'apps/host/linux/third-party/doxyconfig':
            continue
        name = Path(path).name
        repo = re.fullmatch(rf'https://github\.com/({REPO})\.git', entry['url'])[1]
        policy, prefix = policies[name]
        if policy == 'branch':
            prefix = entry['branch']
        if name == 'FFmpeg' and links[path] != read('scripts/build/desktop-ffmpeg.lock').split()[2]:
            raise ValueError('FFmpeg gitlink differs from desktop lock')
        yield Pin(name, links[path], repo, policy, prefix)


def build_inputs():
    def version(path, marker):
        values = set(re.findall(marker + f'({VERSION})', read(path)))
        value, = values
        return value

    qt = 'scripts/ci/dependencies/qt.sh'
    mac = 'scripts/build/bootstrap-macos-client-deps.sh'
    yield Pin('Qt', version(qt, 'install-qt mac desktop '), 'qt/qtbase', 'desktop Clients')
    yield Pin('aqtinstall', version(qt, 'aqtinstall=='), 'PyPI')
    yield Pin('Boost', version('scripts/ci/dependencies/boost.sh', 'boost-'), 'boostorg/boost',
              prefix='boost-')
    yield Pin('OpenSSL', version(mac, 'openssl-'), 'openssl/openssl', prefix='openssl-')
    opus = json.loads(read('apps/apple-client/scripts/apple-native/inputs.json'))['archives']['opus']
    if opus['version'] != version(mac, 'opus-'):
        raise ValueError('Opus pins differ')
    yield Pin('Opus', opus['version'], 'xiph/opus', 'Mac and native Apple')
    sodium = json.loads(read('apps/avp-relay/shared/archives/libsodium.json'))
    yield Pin('libsodium', sodium['version'], 'jedisct1/libsodium', 'Apple and relay', '')
    yield Pin('Rust', tomllib.loads(read('rust-toolchain.toml'))['toolchain']['channel'],
              'rust-lang/rust', prefix='')
    yield Pin('rustup', version('scripts/ci/dependencies/rust.sh', 'rustup/archive/'),
              'rust-lang/rustup', prefix='')
    yield Pin('libva', version('apps/host/linux/third-party/build-deps/package-lock.cmake',
                              'LIBVA_VERSION '), 'intel/libva', prefix='')
    yield Pin('Gitleaks', version('.github/workflows/private-information.yml',
                                 'gitleaks/releases/download/v'), 'gitleaks/gitleaks')


def inventory():
    pins = sorted(set([*actions(), *submodules(), *cargo(), *build_inputs()]))
    for pin in pins:
        allowed = CARGO_REQUIREMENT if pin.source == 'requirement' else rf'{SHA}|{VERSION}(?:\+[\w.-]+)?'
        if not re.fullmatch(rf'[\w-]+|{REPO}', pin.name) or not re.fullmatch(allowed, pin.current):
            raise ValueError('unsupported dependency identity')
    return pins


def fetch(url, payload=None):
    data = json.dumps(payload).encode() if payload else None
    headers = {'User-Agent': 'PLANK dependency monitor', 'Content-Type': 'application/json'}
    with urlopen(Request(url, data=data, headers=headers), timeout=TIMEOUT) as response:
        limit = 16 * 1024 * 1024
        data = response.read(limit + 1)
        if len(data) > limit:
            raise ValueError('oversized response')
        return data


@lru_cache(maxsize=None)
def crate_versions(name):
    name = name.lower()
    prefix = {1: '1', 2: '2', 3: '3/' + name[0]}.get(len(name), f'{name[:2]}/{name[2:4]}')
    rows = fetch(f'https://index.crates.io/{prefix}/{name}').splitlines()
    return {item['vers'].split('+')[0] for item in map(json.loads, rows) if not item['yanked']}


def git_refs(pin):
    # Isolate these anonymous HTTPS reads from checkout hooks, URL rewrites and credentials.
    env = {'PATH': os.environ['PATH'], 'HOME': os.devnull, 'GIT_CONFIG_NOSYSTEM': '1',
           'GIT_CONFIG_GLOBAL': os.devnull, 'GIT_TERMINAL_PROMPT': '0'}
    pattern = 'refs/heads/' + pin.prefix if pin.policy == 'branch' else 'refs/tags/*'
    output = subprocess.check_output(
        ['git', 'ls-remote', '--exit-code', f'https://github.com/{pin.source}.git', pattern],
        cwd='/', env=env, timeout=TIMEOUT, stderr=subprocess.DEVNULL, text=True)
    refs = {}
    for line in output.splitlines():
        sha, ref = line.split()
        if not re.fullmatch(SHA, sha):
            raise ValueError('unexpected revision')
        # Prefer peeled commit IDs for annotated tags.
        refs[ref.removeprefix('refs/tags/').removesuffix('^{}')] = sha
    return refs


def releases(pin):
    """Return the version, newer releases and corresponding public commit if known."""
    current = pin.current.split('+')[0]
    commit = None
    if pin.source in ('crates.io', 'requirement'):
        versions = crate_versions(pin.name)
    elif pin.source == 'PyPI':
        files = json.loads(fetch(f'https://pypi.org/pypi/{pin.name}/json'))['releases']
        versions = {v for v, releases in files.items() if any(not item['yanked'] for item in releases)}
    else:
        refs = git_refs(pin)
        if pin.policy == 'branch':
            head = refs['refs/heads/' + pin.prefix]
            return current, [head] if head != current else [], current
        tags = {tag.removeprefix(pin.prefix): sha for tag, sha in refs.items()
                if re.fullmatch(re.escape(pin.prefix) + VERSION, tag)}
        if re.fullmatch(SHA, current):
            current = max((v for v, sha in tags.items() if sha == pin.current), key=numbers)
        if pin.name == 'FFmpeg' and current != read('scripts/build/desktop-ffmpeg.lock').split()[0]:
            raise ValueError('FFmpeg release differs from desktop lock')
        commit = tags[current]
        versions = tags.keys()
    stable = [v for v in versions if re.fullmatch(VERSION, v)]
    latest = max(stable, key=numbers)
    # Keep maintenance releases visible even if a newer series exists.
    baseline = cargo_requirement(current)[0] if pin.source == 'requirement' else numbers(current)
    same = max((v for v in stable if numbers(v)[:2] == baseline[:2]), key=numbers, default=latest)
    updates = sorted({v for v in (same, latest) if numbers(v) > baseline}, key=numbers)
    return current, updates, commit


def advisory_query(pin, version, commit):
    if pin.source == 'requirement':
        return None
    if pin.policy == 'Actions' and version != pin.current:
        ecosystem = 'GitHub Actions'
    elif pin.source in ('crates.io', 'PyPI'):
        ecosystem, version = pin.source, pin.current
    elif commit or re.fullmatch(SHA, pin.current):
        return {'commit': commit or pin.current}
    else:
        return None  # The failed release lookup is already reported.
    return {'package': {'name': pin.name, 'ecosystem': ecosystem}, 'version': version}


def advisories(queries, report):
    results = json.loads(fetch(OSV, {'queries': list(queries.values())}))['results']
    if not isinstance(results, list) or len(results) != len(queries):
        raise ValueError('incomplete OSV response')
    for pin, result in zip(queries, results):
        if (not isinstance(result, dict) or set(result) - {'vulns', 'next_page_token'}
                or not isinstance(result.get('vulns', []), list)):
            report['errors'].append({'name': pin.name, 'reason': 'invalid OSV result'})
            continue
        valid = isinstance(result.get('next_page_token', ''), str)
        for entry in result.get('vulns', []):
            if (not isinstance(entry, dict) or not isinstance(entry.get('id'), str)
                    or not re.fullmatch(r'[\w.-]+', entry['id'])):
                valid = False
                continue
            report['advisories'].append({'name': pin.name, 'current': pin.current,
                                         'id': entry['id'], 'policy': pin.policy})
        if not valid:
            report['errors'].append({'name': pin.name, 'reason': 'invalid OSV result'})
        elif result.get('next_page_token'):
            report['errors'].append({'name': pin.name, 'reason': 'additional OSV results pending'})
        else:
            report['advisory_checks'] += 1


def check(offline=False):
    report = {'checked': 0, 'advisory_checks': 0, 'updates': [], 'advisories': [], 'errors': []}
    # Never include paths, request bodies, external output or exception messages in reports.
    def error(name, exc):
        report['errors'].append({'name': name, 'reason': type(exc).__name__})

    try:
        pins = inventory()
    except Exception as exc:
        error('local inventory', exc)
        return report
    if offline:
        report['inventory'] = [asdict(pin) for pin in pins]
        return report

    queries = {}
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {p: pool.submit(releases, p) for p in pins if p.source != 'advisory-only'
                and p.policy != 'indirect'}
        for pin in pins:
            current, commit = pin.current, None
            if pin in jobs:
                try:
                    current, updates, commit = jobs[pin].result()
                    report['checked'] += 1
                    if updates:
                        report['updates'].append({'name': pin.name, 'current': current,
                                                  'available': updates, 'policy': pin.policy})
                except Exception as exc:
                    error(pin.name, exc)
            query = advisory_query(pin, current, commit)
            if query:
                queries[pin] = query
    try:
        advisories(queries, report)
    except Exception as exc:
        error('OSV', exc)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--json', action='store_true', help='write structured output to stdout')
    parser.add_argument('--inventory', action='store_true', help='only list local pins, offline')
    args = parser.parse_args()
    report = check(args.inventory)
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        for pin in report.get('inventory', []):
            print(pin['name'], pin['current'], pin['source'], pin['policy'])
        if not args.inventory:
            print('Release checks', report['checked'], 'OSV checks', report['advisory_checks'])
        for item in report['advisories']:
            print('ADVISORY', item['name'], item['current'], item['id'], f"({item['policy']})")
        for item in report['updates']:
            print('REVIEW', item['name'], item['current'], '->', ', '.join(item['available']),
                  f"({item['policy']})")
        for item in report['errors']:
            print('INCOMPLETE', item['name'], item['reason'])
    return 2 if report['errors'] else int(bool(report['advisories']))


if __name__ == '__main__':
    raise SystemExit(main())
