"""Failure-boundary tests; no network, signing or Apple SDK required."""
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import subprocess
from types import SimpleNamespace
import tarfile
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("native_build", Path(__file__).with_name("build.py"))
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
import plank_archives


class TargetIntegrationTests(unittest.TestCase):
    def test_generated_project_keeps_configured_cargo(self):
        # Finder launches Xcode without the terminal's developer tool PATH.
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            project = work / "project"
            (work / "CMakeLists.txt").write_text(f"""cmake_minimum_required(VERSION 3.20)
project(HostTools C)
include("{build.REPOSITORY}/shared/Dependencies.cmake")
add_library(Pilot STATIC pilot.c)
plank_link_native_transport(Pilot aarch64-apple-visionos XROS_DEPLOYMENT_TARGET)
""")
            (work / "pilot.c").touch()

            def path_with_cargo(folder, command):
                folder.mkdir()
                cargo = folder / "cargo"
                cargo.write_text("#!/bin/sh\n" + command + "\n")
                cargo.chmod(0o700)
                return dict(os.environ, PATH=str(folder) + os.pathsep + os.environ["PATH"])

            configured = path_with_cargo(work / "developer tools",
                                         'rustc "$@" > "$RESULT"')
            compiler = work / "developer tools" / "rustc"
            compiler.write_text('#!/bin/sh\necho "$@"\n')
            compiler.chmod(0o700)
            finder = path_with_cargo(work / "other", "exit 17")
            finder["RESULT"] = str(work / "actual")
            subprocess.run(["cmake", "-S", work, "-B", project], env=configured,
                           check=True, stdout=subprocess.DEVNULL)
            subprocess.run(["cmake", "--build", project, "--target", "PilotTransport"],
                           env=finder, check=True, stdout=subprocess.DEVNULL)
            self.assertIn("build --locked --offline", (work / "actual").read_text())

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

    def test_shared_pin_controls_download_cache_and_installed_libraries(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            pin = work / "libsodium.json"
            def keys(version, sha):
                pin.write_text(json.dumps({"version": version, "sha256": sha}))
                return (build.manifest_digest(archives_only=True),
                        build.library_key("device", work, {"sdk_build": "test"}))

            with patch.object(plank_archives, "SODIUM_PIN", pin):
                original = keys("1.2.3", "a" * 64)
                for new in (keys("1.2.4", "a" * 64), keys("1.2.3", "b" * 64)):
                    self.assertNotEqual(original[0], new[0])
                    self.assertNotEqual(original[1], new[1])
                for invalid in (("../1.2.3", "a" * 64), ("1.2", "b" * 64), ("1.2.3", "z" * 64)):
                    with self.assertRaises(ValueError):
                        keys(*invalid)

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
        source = (build.REPOSITORY / "shared/Video/PlankMetalVideoView.swift").read_text()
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
        with patch.object(plank_archives.subprocess, "run") as run:
            for offline in (False, True):
                with self.assertRaisesRegex(RuntimeError, "Checksum mismatch"):
                    build.verified_archive(self.work, entry, offline=offline)
            run.assert_not_called()

    def test_failed_download_never_becomes_a_cache_hit(self):
        cache = self.work / "downloads"
        entry = {"name": "fixture.tar.gz", "url": "https://example.org/fixture.tar.gz",
                 "sha256": hashlib.sha256(b"verified").hexdigest()}
        def fetch(command, *, check):
            target = Path(command[command.index("--output") + 1])
            target.write_bytes(b"corrupt")

        with patch.object(plank_archives.subprocess, "run", side_effect=fetch) as run:
            with self.assertRaisesRegex(RuntimeError, "Checksum mismatch"):
                build.verified_archive(cache, entry)
            self.assertEqual(list(cache.iterdir()), [])
            with self.assertRaises(FileNotFoundError):
                build.verified_archive(cache, entry, offline=True)
            (cache / entry["name"]).write_bytes(b"verified")
            self.assertEqual(build.verified_archive(cache, entry, offline=True), cache / entry["name"])
            run.assert_called_once()

    def test_git_wrong_commit_and_dirty_source_rejected(self):
        with patch.object(build, "output", return_value="other"):
            with self.assertRaisesRegex(RuntimeError, "commit mismatch"):
                build.verify_git(self.work, "expected")
        with patch.object(build, "output", side_effect=["expected", " M tracked.c"]):
            with self.assertRaisesRegex(RuntimeError, "dirty"):
                build.verify_git(self.work, "expected")


if __name__ == "__main__":
    unittest.main()
