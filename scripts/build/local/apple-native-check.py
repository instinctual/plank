#!/usr/bin/env python3
"""Build a fresh unsigned native archive and run its component checks on the Apple builder."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import platform
import sys
import tempfile

from apple_native_archive import ROOT, TARGETS, Request, digest, git, owned_directory, require, verify


def load_recipe(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts/ci' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def validate_worker(request):
    require(sys.version_info >= (3, 12) and platform.system() == 'Darwin' and platform.machine() == 'arm64'
            and os.geteuid() != 0 and not sys.flags.optimize, 'Use the dedicated Apple builder with Python 3.12+')
    forbidden = ('GITHUB_ACTIONS', 'RUNNER_ENVIRONMENT', 'PLANK_LOCAL_SIGNING', 'PLANK_MACOS_DISTRIBUTION',
                 'PLANK_MACOS_SIGNING_IDENTITY', 'PLANK_MACOS_INSTALLER_IDENTITY', 'PLANK_NOTARY_PROFILE',
                 'PLANK_TESTFLIGHT_PRODUCT', 'PLANK_ASC_PRIVATE_KEY')
    require(not any(os.environ.get(key) for key in forbidden)
            and os.environ.get('PLANK_CI_SIGNED', 'false') == 'false'
            and os.environ.get('PLANK_CI_DEVELOPMENT', 'false') == 'false',
            'Native qualification must be unsigned and isolated from delivery')
    workspace = Path(os.environ['PLANK_WORK_ROOT'])
    expected = Path(os.environ['PLANK_DEP_ROOT']) / 'work' / ('local-' + request.product)
    marker = workspace / '.plank-apple-work'
    results = Path(os.environ.get('PLANK_ARTIFACT_ROOT', workspace / 'checks'))
    require(workspace == expected and results == workspace / 'checks'
            and ROOT == workspace / 'source' == Path(os.environ['PLANK_SOURCE_ROOT'])
            and marker.is_file() and not marker.is_symlink() and marker.stat().st_uid == os.getuid(),
            'Expected a managed native qualification workspace')
    for folder in (workspace, ROOT):
        owned_directory(folder)
    require(git('rev-parse', 'HEAD') == request.commit and not git('status', '--porcelain'),
            'Native qualification requires a clean checkout of the requested commit')
    results.mkdir(exist_ok=True, mode=0o700)
    owned_directory(results)
    destination = results / request.product
    require(not destination.exists() and not destination.is_symlink(), 'Previous native qualification still present')
    return workspace, destination


def run_checks(request, scratch):
    target, project, app = TARGETS[request.product]
    if request.product == 'relay':
        relay = load_recipe('avp-relay-setup')
        work = scratch / 'avp-setup'
        os.environ['PLANK_ENABLE_TRANSPORT_TESTING'] = 'ON'
        for platform_name in ('macos', 'simulator', 'device'):
            relay.build_unsigned(platform_name, request.commit, request.version, request.number, work, request.branch)
        artifacts = work / 'artifacts'
    else:
        native = load_recipe('apple-native')
        artifacts = scratch / 'artifacts'
        os.environ.update(PLANK_NATIVE_VERSION=request.version, PLANK_NATIVE_DOWNLOADS=str(scratch / 'downloads'),
                          PLANK_NATIVE_ARTIFACTS=str(artifacts))
        # Device builds need their independent Mac-hosted shared suite and
        # transport roundtrip. The pilot already runs both with its app build.
        if target != 'macos':
            os.environ.update(PLANK_NATIVE_WORK=str(scratch / 'checks'), PLANK_VISION_CHECKS_ONLY='true',
                              PLANK_CHECKS_SCOPE=request.product + '-checks')
            native.recipe('prepare', 'macos')
            native.dependencies('macos')
        work = scratch / target
        os.environ.update(PLANK_NATIVE_WORK=str(work), PLANK_VISION_CHECKS_ONLY='false', PLANK_CHECKS_SCOPE=target)
        native.recipe('prepare', target)
        native.dependencies(target)
        native.build(target)

    if request.product != 'pilot':
        # Both recipes have already matched the dSYM UUID to the binary on the Mac.
        # Carry a digest so the receiver can check the same DWARF file without Xcode.
        symbols = work / f'{project}.xcarchive/dSYMs/{app}.app.dSYM/Contents/Resources/DWARF/{app}'
        receipt_path = artifacts / 'provenance.json'
        receipt = json.loads(receipt_path.read_text())
        with symbols.open('rb') as stream:
            receipt['symbols_sha256'] = digest(stream)
        receipt_path.write_text(json.dumps(receipt, indent=2) + '\n')
    return artifacts


def main(product):
    os.umask(0o077)
    request = Request.from_git(product, os.environ['EXPECTED_SOURCE_SHA'], os.environ['PLANK_BUILD_BRANCH'],
                               os.environ['PLANK_NATIVE_BUILD'])
    workspace, destination = validate_worker(request)
    for key in ('PLANK_NATIVE_LIBRARY_HIT', 'PLANK_AVP_CONFIGURE_ONLY', 'PYTHONOPTIMIZE'):
        os.environ.pop(key, None)
    os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
    with tempfile.TemporaryDirectory(dir=workspace, prefix='native-check-') as temporary:
        artifacts = run_checks(request, Path(temporary))
        receipt = verify(request, artifacts)
        require(git('rev-parse', 'HEAD') == request.commit and not git('status', '--porcelain'),
                'Native source changed during qualification')
        artifacts.rename(destination)
    print(f"Verified unsigned {product} {request.version} ({request.number}) {receipt['artifact_sha256']}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('product', choices=TARGETS)
    main(parser.parse_args().product)
