#!/usr/bin/env python3
"""Check version changes and compiler inputs in one retained qmake build."""
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

APP = Path(__file__).resolve().parents[2] / 'app'
QMAKE = 'qmake' if sys.platform == 'darwin' else 'qmake6'


class ClientBuildVersion(unittest.TestCase):
    def test_only_version_object_changes(self):
        self.assertNotIn('PLANK_VERSION_STR', (APP / 'app.pro').read_text())
        with tempfile.TemporaryDirectory(prefix='plank-client-version-') as directory:
            root = Path(directory)
            source, build = root / 'source', root / 'build'
            source.mkdir()
            build.mkdir()
            project = source / 'version.pro'
            project.write_text(f'''TEMPLATE = app
TARGET = version
CONFIG -= qt app_bundle debug_and_release
CONFIG += console c++17 release
macx: QMAKE_MACOSX_DEPLOYMENT_TARGET = $$(MACOSX_DEPLOYMENT_TARGET)
INCLUDEPATH += "{APP}"
include("{APP}/clientversion.pri")
!equals(VERSION, $$EXPECTED_BASE): error("Unexpected bundle version")
SOURCES += main.cpp video.cpp
''')
            (source / 'main.cpp').write_text('''#include "clientidentity.h"
#include <cstdio>
int main() { std::puts(PlankClientIdentity::version); }
''')
            (source / 'video.cpp').write_text('''#ifdef PLANK_VERSION_STR
#error The package label must stay out of unrelated compiler flags
#endif
int frame_value() { return 42; }
''')
            previous = None
            for label in ('', '1.8.05-dev-local', '1.8.05-dev-local', '1.8.05', '1.8.06'):
                expected = label or 'development'
                # On macOS Make 3.81 compares only whole seconds. Model a
                # retained build from a previous invocation. Otherwise make
                # can consider a freshly compiled object as old as its binary.
                if sys.platform == 'darwin' and previous and label != previous[0]:
                    next_tick = int((build / 'version').stat().st_mtime) + 1
                    time.sleep(max(0, next_tick - time.time()))
                command = [QMAKE, '-r', str(project), 'EXPECTED_BASE=' + expected.split('-')[0]]
                if label:
                    command.append('PLANK_VERSION=' + label)
                subprocess.run(command, cwd=build, check=True)
                subprocess.run(['make', '-s', '-j2'], cwd=build, check=True)
                self.assertEqual(subprocess.check_output([build / 'version'], text=True), expected + '\n')

                # Make doesn't recompile just because a flag changed. Compare
                # the commands a fresh build would run as well as object times.
                commands = subprocess.check_output(
                    ['make', '-nB', '-o', 'Makefile', 'main.o', 'video.o'], cwd=build)
                self.assertIn(b'main.cpp', commands)
                self.assertIn(b'video.cpp', commands)
                unchanged = (commands, (build / 'main.o').stat().st_mtime_ns,
                             (build / 'video.o').stat().st_mtime_ns)
                version = ((build / 'clientversion.cpp').stat().st_mtime_ns,
                           (build / 'clientversion.o').stat().st_mtime_ns)
                if previous:
                    old_label, old_unchanged, old_version = previous
                    self.assertEqual(unchanged, old_unchanged)
                    if label == old_label:
                        self.assertEqual(version, old_version)
                previous = label, unchanged, version


if __name__ == '__main__':
    unittest.main()
