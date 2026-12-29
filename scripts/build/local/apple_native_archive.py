"""Verify native qualification receipts against Git and the actual archive contents."""
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'apps/apple-client/scripts/apple-native'))
from source_inputs import bundle_identifier

# Use the requested product to locate every file, never filenames supplied in receipts.
TARGETS = {
    'vision': ('device', 'PlankVision', 'PLANK'),
    'ipad': ('ios-device', 'PlankIPad', 'PLANK iPad Pilot'),
    'pilot': ('macos', 'PlankMac', 'PLANK Native Pilot'),
    'relay': ('device', 'PlankAVPRelay', 'PLANK AVP Relay'),
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def git(*args):
    return subprocess.check_output(['git', '-C', ROOT, *args], text=True).strip()


def digest(stream):
    return hashlib.file_digest(stream, 'sha256').hexdigest()


@dataclass(frozen=True)
class Request:
    product: str
    commit: str
    branch: str
    number: str
    version: str

    @classmethod
    def from_git(cls, product, commit, branch, number):
        require(product in TARGETS and re.fullmatch('[0-9a-f]{40}', commit), 'Invalid product or source commit')
        require(re.fullmatch('[a-z0-9][a-z0-9-]{0,99}', branch), 'Invalid build branch')
        require(re.fullmatch(r'[1-9][0-9]{0,3}\.[1-9][0-9]?', number), 'Invalid Apple build number')
        version = git('show', commit + ':packaging/VERSION')
        require(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version), 'Invalid PLANK version')
        return cls(product, commit, branch, number, version)

    @property
    def filename(self):
        if self.product == 'pilot':
            return f'plank-native-macos-{self.version}-{self.branch}-{self.number}-unsigned.zip'
        return TARGETS[self.product][1] + '.xcarchive.tar.gz'

    @property
    def bundle(self):
        if self.product == 'relay':
            return 'la.instinctual.PLANK.AVPrelay'
        return bundle_identifier(TARGETS[self.product][0])


def owned_directory(path):
    require(path.is_dir() and path.resolve() == path.absolute() and path.stat().st_uid == os.getuid(),
            'Expected an owned directory without symbolic links')


def contents(request, artifact):
    """Read only the expected metadata, binary and device symbols, without unpacking."""
    _, project, name = TARGETS[request.product]
    if request.product == 'pilot':
        app = f'{name}.app/Contents'
        with zipfile.ZipFile(artifact) as archive:
            require(len(archive.namelist()) == len(set(archive.namelist())), 'Duplicate pilot ZIP entry')
            require(archive.testzip() is None, 'Corrupt pilot ZIP entry')
            info = plistlib.loads(archive.read(f'{app}/Info.plist'))
            with archive.open(f'{app}/MacOS/{name}') as binary:
                return info, digest(binary), None
    root = f'{project}.xcarchive'
    app = f'{root}/Products/Applications/{name}.app'
    dwarf = f'{root}/dSYMs/{name}.app.dSYM/Contents/Resources/DWARF/{name}'
    with tarfile.open(artifact, 'r:gz') as archive:
        entries = archive.getmembers()
        require(len(entries) == len({member.name for member in entries}), 'Duplicate device archive entry')
        for member in entries:
            path = Path(member.name)
            require(path.parts and path.parts[0] == root and '..' not in path.parts, 'Unexpected archive path')

        def read_file(key):
            member = archive.getmember(key)
            require(member.isfile() and member.size > 0, 'Expected a regular archive file')
            return archive.extractfile(member)

        with (read_file(f'{app}/Info.plist') as plist, read_file(f'{app}/{name}') as binary,
              read_file(dwarf) as symbols):
            return plistlib.loads(plist.read()), digest(binary), digest(symbols)


def verify(request, folder):
    owned_directory(folder)
    receipt_file = folder / 'provenance.json'
    artifact = folder / request.filename
    for path in (receipt_file, artifact):
        require(path.is_file() and not path.is_symlink(), 'Missing or linked native result')
    receipt = json.loads(receipt_file.read_text())
    target, _, app = TARGETS[request.product]
    expected = dict(parent_commit=request.commit, source_commit=request.commit, branch=request.branch,
                    build_number=request.number, version=request.version, configuration='Release',
                    platform=target, bundle_id=request.bundle, artifact=request.filename)
    require(isinstance(receipt, dict) and receipt.get('signed') is False
            and all(receipt.get(k) == v for k, v in expected.items()),
            'Native archive provenance mismatch')
    with artifact.open('rb') as stream:
        require(digest(stream) == receipt.get('artifact_sha256'), 'Native archive checksum mismatch')
    try:
        info, executable, symbols = contents(request, artifact)
    except (KeyError, EOFError, tarfile.TarError, zipfile.BadZipFile, plistlib.InvalidFileException) as error:
        raise ValueError('Incomplete or malformed native archive') from error
    require(executable == receipt.get('executable_sha256'), 'Native executable checksum mismatch')
    if request.product != 'relay':
        header = git('rev-parse', request.commit + ':protocol/plank-transport/include/plank.h')
        require(receipt.get('client_tree') == git('rev-parse', request.commit + ':apps/apple-client') and
                receipt.get('protocol_header_blob') == header,
                'Native Client source mismatch')
    metadata = dict(CFBundleIdentifier=request.bundle, CFBundleVersion=request.number,
                    CFBundleShortVersionString=request.version, CFBundleExecutable=app,
                    PLANKBuildBranch=request.branch)
    if request.product == 'pilot':
        # The isolated Mac pilot uses ad-hoc staging, which can change its binary hash.
        metadata.update(PLANKSourceCommit=request.commit, LSMinimumSystemVersion='26.7')
    else:
        metadata.update(CFBundleSupportedPlatforms=['iPhoneOS' if request.product == 'ipad' else 'XROS'],
                        MinimumOSVersion='27.0' if request.product == 'relay' else '26.0')
        if request.product != 'relay':
            require(receipt.get('compiled_executable_sha256') == executable, 'Device binary changed during packaging')
        require(symbols == receipt.get('symbols_sha256'), 'Device debug symbols changed during packaging')
    require(isinstance(info, dict) and all(info.get(key) == value for key, value in metadata.items()),
            'Native bundle metadata mismatch')
    return receipt
