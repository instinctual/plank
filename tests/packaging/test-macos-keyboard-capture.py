#!/usr/bin/env python3
"""Wiring gates; the native callback/queue regression runs on the Mac builder."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CLIENT = ROOT / "apps/client"


class MacKeyboardCapture(unittest.TestCase):
    def test_public_session_tap_only(self):
        source = (CLIENT / "app/streaming/mackeyboardcapture.mm").read_text()
        self.assertIn("CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap", source)
        self.assertIn("kCGEventTapOptionDefault", source)
        self.assertIn("AXIsProcessTrusted", source)
        self.assertNotIn("kCGHIDEventTap", source)
        self.assertNotIn("CGSSet", source)
        self.assertNotIn("CGEventPost", source)
        self.assertNotIn("LiSend", source)
        self.assertIn("QueueLimit = 256", source)
        self.assertIn("kCGEventTapDisabledByTimeout", source)
        self.assertIn("kCGEventTapDisabledByUserInput", source)
        self.assertIn("CFMachPortInvalidate", source)

    def test_focused_session_routes_once(self):
        source = (CLIENT / "app/streaming/qt/sessioninput.cpp").read_text()
        self.assertIn("m_Enabled && m_SystemKeys", source)
        self.assertIn("m_NativeFocus ? m_NativeFocus() : m_Focused", source)
        self.assertIn("m_MacKeys.reset();", source)
        self.assertIn("m_MacKeys->dispatchPending", source)
        self.assertIn("Qt::QueuedConnection", source)
        self.assertIn("capturesNativeKeys()", source)

    def test_permission_requested_before_session_not_by_capture(self):
        main = (CLIENT / "app/main.cpp").read_text()
        self.assertIn("Session::get() == nullptr", main)
        self.assertIn("&StreamingPreferences::captureSysKeysModeChanged", main)
        self.assertIn("captureSysKeysMode != StreamingPreferences::CSK_OFF", main)
        startup = main.index("auto requestKeyboardPermission =")
        load = main.index('context->load(QUrl(startupView))')
        self.assertLess(startup, load)
        self.assertIn("GlobalCommandLineParser::NormalStartRequested", main[startup:load])
        self.assertIn("requestKeyboardPermission();", main[startup:load])
        source = (CLIENT / "app/streaming/mackeyboardcapture.mm").read_text()
        state = source[source.index("struct MacKeyboardCapture::State"):source.index(
            "void MacKeyboardCapture::requestPermissionIfNeeded")]
        self.assertNotIn("AXIsProcessTrustedWithOptions", state)
        self.assertNotIn("requestTrust", state)
        self.assertNotIn("requestPermissionIfNeeded", state)
        self.assertEqual(source.count("AXIsProcessTrustedWithOptions"), 1)

    def test_focus_loss_does_not_disable_native_event_source(self):
        source = (CLIENT / "app/streaming/mackeyboardcapture.mm").read_text()
        deactivate = source.split("void deactivate()", 1)[1].split("void removeTap()", 1)[0]
        self.assertNotIn("CGEventTapEnable", deactivate)
        remove = source.split("void removeTap()", 1)[1].split("void activate()", 1)[0]
        self.assertIn("CGEventTapEnable(tap, false)", remove)
        callback = source.split("CGEventRef handle(", 1)[1].split("static CGEventRef callback", 1)[0]
        self.assertLess(callback.index("!ownsKeyboard()"), callback.index("CGEventGetIntegerValueField"))
        self.assertIn("if (!isTrusted()) return event;", callback)
        self.assertNotIn("if (!active) return event;", callback)

    def test_mac_suite_is_mandatory(self):
        build = (ROOT / "scripts/build/build-macos-client.sh").read_text()
        lists = build.split("suites=(")[1:]
        self.assertEqual(len(lists), 2)
        for block in lists:
            suites = block.split(")", 1)[0].split()
            for required in ("macapplication", "mackeyboardcapture", "plankpresentation"):
                self.assertIn(required, suites)
        test = (CLIENT / "tests/mackeyboardcapture/test_mackeyboardcapture.mm").read_text()
        self.assertIn('#include "../../app/streaming/mackeyboardcapture.mm"', test)
        for name in ("commandTabAndSpaceAreQueuedOnce", "focusLossDiscardsQueuedKeys",
                     "deniedOrRevokedPermissionReleasesCapture", "disabledTapReleasesBeforeRecovery",
                     "overflowFailsOpenAndReleasesRemoteKeys", "qtDispatcherFailureReleasesCapture",
                     "repeatedSpaceReturnsCaptureFirstShortcutWithoutRefresh",
                     "focusReturnDoesNotOverrideExplicitCaptureRelease",
                     "focusReturnDoesNotOverridePermissionRevocation",
                     "backgroundKeysNeverEnterTheRemoteQueue",
                     "gesturesAndHardwareControlsStayLocal", "teardownReleasesPendingKeys"):
            self.assertIn(name, test)


if __name__ == "__main__":
    unittest.main()
