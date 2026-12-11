#!/usr/bin/env python3
"""Exercise the shared wire ABI from both supported C-family interfaces."""
import importlib.util
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROTOCOL = ROOT / 'protocol/plank-transport'
SPEC = importlib.util.spec_from_file_location('headers', ROOT / 'scripts/test/check-host-protocol-headers.py')
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)


class HostProtocolHeaders(unittest.TestCase):
    def test_current_headers(self):
        CHECK.validate(PROTOCOL / 'include')

    def test_wire_values_and_layouts(self):
        checks = {
            'COLORSPACE_IDENTITY_GBR': 3, 'VIDEO_FORMAT_H265_REXT10_444': 0x0800,
            'SCM_HEVC_REXT10_444': 0x00100000, 'SCM_IDENTITY_GBR_444': 0x00800000,
            'LI_TOUCH_EVENT_CANCEL_ALL': 7, 'LI_TOOL_TYPE_ERASER': 2,
            'LI_PEN_BUTTON_SECONDARY': 2, 'MODIFIER_SHIFT': 1, 'KEY_ACTION_UP': 4,
            'BUTTON_ACTION_PRESS': 7, 'LI_FF_RAW_HID_FOCUS_SUSPEND': 0x20,
            'LI_FF_LOCAL_CURSOR': 0x40, 'sizeof(PLANK_RAW_HID_WIRE_HEADER)': 20,
            'sizeof(PLANK_CURSOR_WIRE_HEADER)': 48,
        }
        for compiler, language, standard, assertion in (('cc', 'c', 'c11', '_Static_assert'),
                                                      ('c++', 'c++', 'c++17', 'static_assert')):
            with self.subTest(language=language):
                source = '#include "plank_protocol_constants.h"\n' + ''.join(
                    f'{assertion}({name} == {value}, "{name}");\n' for name, value in checks.items())
                subprocess.run([compiler, '-x', language, '-std=' + standard, '-Werror', '-fsyntax-only',
                                '-I', str(PROTOCOL / 'include'), '-'], input=source, text=True, check=True)

    def test_reject_client_function_in_shared_header(self):
        with tempfile.TemporaryDirectory() as scratch:
            include = Path(scratch) / 'include'
            include.mkdir()
            shutil.copytree(PROTOCOL / 'licenses', include.parent / 'licenses')
            for name in CHECK.HEADERS:
                shutil.copyfile(PROTOCOL / 'include' / name, include / name)
            with (include / 'plank_protocol_constants.h').open('a') as handle:
                handle.write('\nint LiGetLaunchUrlQueryParameters(void);\n')
            with self.assertRaises(ValueError):
                CHECK.validate(include)


if __name__ == '__main__':
    unittest.main()
