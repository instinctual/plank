"""Failure-boundary tests; no network, signing or Apple SDK required."""
import importlib.util
import io
import json
from pathlib import Path
import plistlib
from types import SimpleNamespace
import tarfile
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("native_build", Path(__file__).with_name("build.py"))
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


class TargetIntegrationTests(unittest.TestCase):
    def test_bundle_version_and_build_must_match(self):
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_bytes(plistlib.dumps({"CFBundleShortVersionString": "0.9.0",
                                              "CFBundleVersion": "52.1"}, fmt=plistlib.FMT_BINARY))
            build.verify_app_version(plist, "0.9.0", "52.1")
            for version, number in (("0.1.0", "52.1"), ("0.9.0", "52.2")):
                with self.assertRaises(RuntimeError):
                    build.verify_app_version(plist, version, number)

    def test_native_library_cache_checks_target_tools_and_every_file(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            args = SimpleNamespace(platform="simulator", work=work)
            prefix = work / "install"
            prefix.mkdir()
            lib = prefix / "fixture.a"
            lib.write_bytes(b"approved")
            versions = {"sdk_build": "fixture"}
            receipt = {"key": build.library_key(args.platform, work, versions),
                       "prefix_inventory": build.tree_inventory(prefix)}
            (work / "dependencies.json").write_text(json.dumps(receipt))
            build.verify_libraries(args, versions)
            for target, tools in (("device", versions), ("simulator", {"sdk_build": "changed"})):
                with self.assertRaises(RuntimeError):
                    build.verify_libraries(SimpleNamespace(platform=target, work=work), tools)
            lib.write_bytes(b"changed")
            with self.assertRaises(RuntimeError):
                build.verify_libraries(args, versions)

    def test_ipad_build_keeps_separate_metadata_and_release_configuration(self):
        source = Path(build.__file__).read_text()
        self.assertIn('f"-DPLANK_IPAD_BUILD_NUMBER={args.build_number}"', source)
        self.assertNotIn("_VERSION={args.version}", source)
        self.assertIn('args.version = native_version()', source)
        self.assertIn('f"-DPLANK_IPAD_BUNDLE_ID={args.bundle_id}"', source)
        self.assertIn('f"-DPLANK_BUILD_BRANCH={args.branch}"', source)
        self.assertIn('f"{args.configuration}-{sdk}"', source)
        self.assertIn('CARGO_PROFILE_RELEASE_STRIP="none"', source)
        plist = (build.REPOSITORY / "ios-native/Info.plist.in").read_text()
        self.assertIn("$(PLANK_BUILD_BRANCH)", plist)
        self.assertIn("$(CURRENT_PROJECT_VERSION)", plist)

    def test_ipad_device_archive_contains_application_and_symbols(self):
        source = (build.REPOSITORY / "ios-native/CMakeLists.txt").read_text()
        self.assertIn("XCODE_ATTRIBUTE_SKIP_INSTALL NO", source)
        self.assertIn('XCODE_ATTRIBUTE_INSTALL_PATH "/Applications"', source)
        self.assertIn('XCODE_ATTRIBUTE_DEBUG_INFORMATION_FORMAT "dwarf-with-dsym"', source)
        self.assertIn("XCODE_ATTRIBUTE_GCC_GENERATE_DEBUGGING_SYMBOLS YES", source)

    def test_both_simulators_exclude_only_presentation_timestamp_callback(self):
        source = (build.REPOSITORY / "visionos-native/Sources/Views/PlankMetalVideoView.swift").read_text()
        self.assertIn("#if !targetEnvironment(simulator)", source)
        self.assertNotIn("#if !os(iOS) || !targetEnvironment(simulator)", source)
        self.assertIn("drawable.addPresentedHandler", source)


class SourceVerificationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name)
        self.archive = self.work / "fixture.tar.gz"
        self.entry = {"directory": "fixture"}
        with tarfile.open(self.archive, "w:gz") as archive:
            for name, data in (("a.c", b"original\n"), ("b.c", b"untouched\n")):
                info = tarfile.TarInfo("fixture/" + name)
                info.size = len(data)
                info.mode = 0o644
                archive.addfile(info, io.BytesIO(data))
        with tarfile.open(self.archive) as archive:
            archive.extractall(self.work, filter="data")
        self.source = self.work / "fixture"

    def test_exact_archive_accepted_and_any_change_rejected(self):
        build.verify_source(self.archive, self.source, self.entry)
        (self.source / "a.c").write_bytes(b"unexpected change")
        with self.assertRaisesRegex(RuntimeError, "a.c"):
            build.verify_source(self.archive, self.source, self.entry)

    def test_native_video_linkage(self):
        self.assertEqual(set(build.settings()["archives"]), {"opus", "sodium"})
        system = "/System/Library/Frameworks/VideoToolbox.framework/VideoToolbox"
        for dylibs, symbols in (("libavutil.61.dylib", ""), ("", "T _avcodec_open2"),
                                ("", "T _plank_video_decoder_create")):
            with patch.object(build, "output", side_effect=[system + dylibs, symbols]):
                with self.assertRaisesRegex(RuntimeError, "software video decoder"):
                    build.verify_video_backend(Path("fixture"))
        with patch.object(build, "output", return_value=""):
            with self.assertRaisesRegex(RuntimeError, "VideoToolbox"):
                build.verify_video_backend(Path("fixture"))

    def test_backup_and_reject_residue_rejected(self):
        for suffix in ("orig", "rej"):
            residue = self.source / ("a.c." + suffix)
            residue.write_text("residue")
            with self.assertRaisesRegex(RuntimeError, suffix):
                build.verify_source(self.archive, self.source, self.entry)
            residue.unlink()

    def test_missing_file_rejected(self):
        (self.source / "b.c").unlink()
        with self.assertRaisesRegex(RuntimeError, "b.c"):
            build.verify_source(self.archive, self.source, self.entry)

    def test_symlink_substitution_rejected(self):
        (self.source / "b.c").unlink()
        (self.source / "b.c").symlink_to("a.c")
        with self.assertRaisesRegex(RuntimeError, "b.c"):
            build.verify_source(self.archive, self.source, self.entry)

    def test_executable_bit_change_rejected(self):
        (self.source / "b.c").chmod(0o755)
        with self.assertRaisesRegex(RuntimeError, "b.c"):
            build.verify_source(self.archive, self.source, self.entry)

    def test_cached_archive_mismatch_fails_without_download(self):
        entry = {"name": self.archive.name, "sha256": "0" * 64}
        with patch.object(build, "run") as run:
            with self.assertRaisesRegex(RuntimeError, "Checksum mismatch"):
                build.verified_archive(self.work, entry)
            run.assert_not_called()

    def test_git_wrong_commit_and_dirty_source_rejected(self):
        with patch.object(build, "output", return_value="other"):
            with self.assertRaisesRegex(RuntimeError, "commit mismatch"):
                build.verify_git(self.work, "expected")
        with patch.object(build, "output", side_effect=["expected", " M tracked.c"]):
            with self.assertRaisesRegex(RuntimeError, "dirty"):
                build.verify_git(self.work, "expected")


if __name__ == "__main__":
    unittest.main()
