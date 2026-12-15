#!/usr/bin/env python3
"""Native/Qt fullscreen geometry and wiring; not installed notch acceptance."""
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
root = Path(sys.argv.pop(1)).resolve()
client = root / 'apps/client'

class NativeFullscreenTests(unittest.TestCase):
    def test_single_qt_session_owner(self):
        session = (client / 'app/streaming/session.cpp').read_text()
        self.assertIn('new QtSessionRuntime(this)', session)
        self.assertNotIn('execInternal', session)
        shell = (client / 'app/streaming/qt/metalsessionshell.mm').read_text()
        self.assertIn('showFullScreen();', shell)
        self.assertIn('showNormal();', shell)
        runtime = (client / 'app/streaming/qt/sessionruntime.cpp').read_text()
        self.assertIn('display.nativeSize = mode.nativeSize', runtime)
        info = plistlib.loads((client / 'app/Info.plist').read_bytes())
        self.assertIs(info['NSPrefersDisplaySafeAreaCompatibilityMode'], False)

    def test_failed_launch_detaches_windows_before_synchronous_focus_change(self):
        runtime = (client / 'app/streaming/qt/sessionruntime.cpp').read_text()
        finish = runtime.split('void QtSessionRuntime::finishWorker()', 1)[1].split(
            'void QtSessionRuntime::setStreaming', 1)[0]
        # A failed launch can still have a key window when QWindow destroys it.
        # AppKit can synchronously call updateFocus before the destructor returns.
        self.assertNotIn('m_Windows.clear()', finish)
        detach = finish.index('std::exchange(m_Windows, {}).clear()')
        self.assertLess(finish.index('m_Presenter.reset()'), detach)
        self.assertLess(detach, finish.index('emit session->sessionFinished()'))

    def test_authentication_and_session_share_native_display_geometry(self):
        for name in ('app/backend/computermanager.cpp', 'app/streaming/qt/sessionruntime.cpp'):
            code = (client / name).read_text()
            self.assertIn('ClientDisplays::sessionMode', code)
        displays = (client / 'app/backend/clientdisplays.h').read_text()
        self.assertIn('MacDisplays::currentModeForBounds', displays)
        self.assertIn('mode.nativeSize = mode.backingSize', displays)
        display = (client / 'app/streaming/macdisplays.mm').read_text()
        self.assertIn('std::ceil(selected.safeAreaInsets.top)', display)
        self.assertIn('MacDisplayGeometry::insetTop', display)
        self.assertNotIn('screen.visibleFrame', display)

    def test_geometry_executable(self):
        code = r'''
#include "macdisplaygeometry.h"
#include <cassert>
#include <initializer_list>
int main() {
    for (int scale : {1, 2}) {
        for (int top : {0, 24, 34, 38}) {
            int h = 1200, pixels = h * scale;
            assert(MacDisplayGeometry::insetTop(1900, h, 1900 * scale, pixels, top));
            assert(h == 1200 - top && pixels == h * scale);
        }
    }
    int h = 1107, pixels = 2214;
    assert(MacDisplayGeometry::insetTop(1710, h, 3420, pixels, 34));
    assert(h == 1073 && pixels == 2146);
    for (int top : {-1, 1200, 1201}) {
        h = 1200; pixels = 2400;
        assert(!MacDisplayGeometry::insetTop(1920, h, 3840, pixels, top));
        assert(h == 1200 && pixels == 2400);
    }
    h = 1200; pixels = 2400;
    assert(!MacDisplayGeometry::insetTop(0, h, 0, pixels, 0));
    assert(!MacDisplayGeometry::insetTop(1920, h, 3000, pixels, 34));
    assert(!MacDisplayGeometry::insetTop(1920, h, 1920, pixels, 34));
    assert(!MacDisplayGeometry::insetTop(1920, h, 5760, pixels, 34));
}
'''
        with tempfile.TemporaryDirectory(prefix='plank-fullscreen-') as tmp:
            source = Path(tmp) / 'geometry.cpp'
            source.write_text(code)
            binary = Path(tmp) / 'geometry'
            subprocess.run(['c++', '-std=c++17', '-Wall', '-Wextra', '-Werror',
                            '-I', str(client / 'app/streaming'), str(source), '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True)


unittest.main()
