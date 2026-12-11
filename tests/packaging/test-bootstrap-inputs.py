#!/usr/bin/env python3
"""Bootstrap path/metadata contracts; mocks compilation, not a build qualification."""
from pathlib import Path
import os
import configparser
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PATCH = Path('apps/client/app/deploy/linux/ffmpeg-patches/0001-hevc-enable-hwaccel-for-identity-gbr.patch')


class BootstrapInputs(unittest.TestCase):
    def run_bootstrap(self, with_patch, valid_source=True):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            script = base / 'source/scripts/build/build-client-ffmpeg.sh'
            script.parent.mkdir(parents=True)
            shutil.copyfile(ROOT / 'scripts/build/build-client-ffmpeg.sh', script)
            for helper in ('build-paths.sh', 'sanitize-ffmpeg-build-info.py', 'desktop-ffmpeg.lock'):
                shutil.copyfile(ROOT / 'scripts/build' / helper, script.parent / helper)
            if with_patch:
                destination = base / 'source' / PATCH
                destination.parent.mkdir(parents=True)
                shutil.copyfile(ROOT / PATCH, destination)
            checker = base / 'source/scripts/test/check-client-ffmpeg-identity.py'
            checker.parent.mkdir(parents=True)
            shutil.copyfile(ROOT / 'scripts/test/check-client-ffmpeg-identity.py', checker)
            work = base / 'deps'
            source = work / 'ffmpeg-9.0.3'
            source.mkdir(parents=True)
            # Minimal parsed source for the real post-patch validator. This
            # fixture checks bootstrap paths; exact patch application has its
            # own source and decode gates.
            hevc = source / 'libavcodec/hevc/hevcdec.c'
            hevc.parent.mkdir(parents=True)
            hevc.write_text('static enum AVPixelFormat get_format(void) {\n'
                'switch (format) {\n'
                + ('case AV_PIX_FMT_GBRP: case AV_PIX_FMT_YUV444P: break;\n'
                   'case AV_PIX_FMT_GBRP10: case AV_PIX_FMT_YUV444P10: break;\n'
                   if valid_source else '') + '} }\n')
            (work / 'ffmpeg-9.0.3.tar.xz').touch()
            configure = source / 'configure'
            configure.write_text('#!/bin/sh\nexit 37\n')
            configure.chmod(0o755)
            commands = base / 'bin'
            commands.mkdir()
            # No dependency downloads or compiler calls in this contract test.
            # Only the fake archive bypasses its hash; the real patch is hashed.
            for name, content in {
                'curl': '#!/bin/sh\nexit 99\n',
                'nasm': '#!/bin/sh\nexit 99\n',
                'pkg-config': '#!/bin/sh\nexit 99\n',
                # The Linux command syntax is part of the fixture; macOS's
                # system realpath does not implement GNU -m.
                'realpath': '#!/usr/bin/env python3\nfrom pathlib import Path\nimport sys\n'
                    'assert sys.argv[1:3] == ["-m", "--"] and len(sys.argv) == 4\n'
                    'print(Path(sys.argv[3]).resolve())\n',
                'patch': '#!/bin/sh\ncat >/dev/null\nexit 0\n',
                'sha256sum': '#!/usr/bin/env python3\nimport hashlib,pathlib,sys\ns=sys.stdin.read()\n'
                    'if "ffmpeg-9.0.3.tar.xz" not in s:\n'
                    ' expected, name = s.strip().split(maxsplit=1)\n'
                    ' actual = hashlib.sha256(pathlib.Path(name.lstrip(" *")).read_bytes()).hexdigest()\n'
                    ' sys.exit(0 if actual == expected else 1)\n',
            }.items():
                program = commands / name
                program.write_text(content)
                program.chmod(0o755)
            environment = dict(os.environ, PATH=str(commands) + os.pathsep + os.environ['PATH'])
            result = subprocess.run(['bash', str(script), str(base / 'empty-stage'), str(work)],
                                    env=environment, text=True, capture_output=True)
            self.assertFalse((base / 'empty-stage').exists())
            return result

    def test_empty_runtime_stage_uses_tracked_patch(self):
        result = self.run_bootstrap(True)
        self.assertEqual(result.returncode, 37, result.stderr)
        self.assertIn('client_ffmpeg_identity_gbr_patch_gate=pass', result.stdout)

    def test_post_patch_source_validation_stops_bootstrap(self):
        result = self.run_bootstrap(True, valid_source=False)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn('hardware aliases', result.stderr)

    def test_missing_tracked_patch_stops_bootstrap(self):
        result = self.run_bootstrap(False)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn('Required identity-GBR FFmpeg patch is unavailable', result.stderr)

    def test_every_gitlink_has_one_external_source(self):
        modules = configparser.ConfigParser()
        modules.read(ROOT / '.gitmodules')
        pins = subprocess.check_output(['git', '-C', str(ROOT), 'ls-files', '--stage'],
                                       text=True).splitlines()
        paths = {line.split('\t', 1)[1] for line in pins if line.startswith('160000 ')}
        self.assertEqual(paths, {modules[s]['path'] for s in modules.sections()})
        self.assertEqual(len(paths), len(modules.sections()))
        for section in modules.sections():
            self.assertTrue(modules[section]['url'].startswith('https://'))


if __name__ == '__main__':
    unittest.main()
