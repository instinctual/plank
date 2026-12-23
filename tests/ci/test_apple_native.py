"""Native hosted CI, provenance and credential boundary regressions; no Apple access."""
import importlib.util
import io
import hashlib
from fnmatch import fnmatchcase
import json
import os
from pathlib import Path
import plistlib
import re
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


native = load("native_ci", ROOT / "scripts/ci/apple-native.py")
delivery = load("native_delivery", ROOT / "scripts/ci/apple-native-testflight.py")


class NativePolicyTests(unittest.TestCase):
    def test_bonjour_is_scoped_to_accessories(self):
        drawing = {'_plank-tablet._tcp', '_plank-pencil._tcp', '_plank-pencil-image._tcp'}
        for path, expected in [
            ('client/app/Info.plist', set()),
            ('apple-client/visionos-native/Info.plist', drawing),
            ('apple-client/ios-native/Info.plist.in', drawing),
            ('apple-client/apple-native/Info.plist', drawing | {'_plank-avp-relay._tcp'}),
        ]:
            with self.subTest(path=path):
                info = plistlib.loads((ROOT / 'apps' / path).read_bytes())
                self.assertTrue(info['NSLocalNetworkUsageDescription'])
                self.assertCountEqual(info.get('NSBonjourServices', []), expected)

    def test_unsigned_workflows_only_rebuild_for_compiled_inputs(self):
        workflows = {}
        for name in ('apple-native', 'avp-relay-setup', 'avp-relay'):
            workflow = (ROOT / f'.github/workflows/{name}.yml').read_text()
            filters = re.search(r'    paths:(?: &(\S+))?\n((?:      - [^\n]+\n)+)', workflow)
            self.assertIsNotNone(filters, name)
            if name == 'avp-relay':
                self.assertNotIn('\n  push:', workflow)
                self.assertIn('\n  pull_request:', workflow)
            else:
                self.assertIn('    paths: *' + filters[1], workflow)
            workflows[name] = re.findall(r"      - '([^']+)'", filters[2])

        def selected(path):
            result = set()
            for workflow, patterns in workflows.items():
                for pattern in patterns:
                    if fnmatchcase(path, pattern.lstrip('!')):
                        if pattern.startswith('!'):
                            result.discard(workflow)
                        else:
                            result.add(workflow)
            return result

        for path in ('docs/development/build/apple-native-builds.md', 'scripts/ci/apple-native-testflight.py',
                     'tests/ci/test_apple_native.py', '.github/actions/apple-internal-testflight/action.yml'):
            self.assertEqual(selected(path), set(), path)
        shared = 'apps/avp-relay/shared/'
        self.assertEqual(selected(shared + 'registration/DrawingRegistrationReceipt.swift'),
                         {'apple-native', 'avp-relay-setup'})
        self.assertEqual(selected(shared + 'pairing/cpace.c'), set(workflows))
        for name in ("libsodium.json", "plank_archives.py", "CheckSodium.cmake"):
            self.assertEqual(selected(shared + "archives/" + name), set(workflows), name)
        for path in (shared + "bluetooth/RelayL2CAPStream.swift", shared + "archives/apple_sodium.py",
                     "scripts/build/apple_archive.py"):
            self.assertEqual(selected(path), {"apple-native", "avp-relay-setup"})
        self.assertEqual(selected('packaging/VERSION'), set(workflows))
        self.assertEqual(selected('packaging/PlankVersion.cmake'), set(workflows))
        self.assertEqual(selected('apps/apple-client/visionos-native/Sources/PlankVisionApp.swift'), {'apple-native'})
        self.assertEqual(selected(shared + 'pairing/tcp_io.hpp'), {'avp-relay'})
        self.assertEqual(selected('scripts/ci/apple-native.py'), {'apple-native'})
        self.assertEqual(selected('scripts/ci/avp-relay-setup.py'), {'avp-relay-setup'})
        hosted = (ROOT / '.github/workflows/build.yml').read_text()
        self.assertIn('python3 -m unittest discover -s tests/ci', hosted)

    def test_single_plank_version_across_products(self):
        relay = load("relay_setup", ROOT / "scripts/ci/avp-relay-setup.py")
        with patch.dict(os.environ, {"GITHUB_RUN_NUMBER": "15", "GITHUB_RUN_ATTEMPT": "1"}):
            version, _ = relay.build_metadata()
        shared = (ROOT / "packaging/VERSION").read_text().strip()
        self.assertRegex(shared, r"^[0-9]+\.[0-9]+\.[0-9]+$")
        self.assertEqual(native.native_version(), shared)
        self.assertEqual(version, shared)
        self.assertFalse((ROOT / "apps/avp-relay/VERSION").exists())
        changelog = (ROOT / "apps/avp-relay/debian/changelog.in").read_text()
        self.assertTrue(changelog.startswith("plank-avp-relay (@VERSION@) "))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "packaging").mkdir()
            with patch.dict(native.native_version.__globals__, ROOT=root), patch.object(relay, "ROOT", root):
                for text in ("0.9", "0.9.0.1", "v0.9.0", "0.9.0-beta", "0.9.0\nother=1"):
                    (root / "packaging/VERSION").write_text(text)
                    with self.assertRaises(ValueError):
                        native.native_version()
                    with patch.dict(os.environ, GITHUB_RUN_NUMBER="15", GITHUB_RUN_ATTEMPT="1"), self.assertRaises(ValueError):
                        relay.build_metadata()
        for workflow in ("apple-native", "avp-relay-setup"):
            source = (ROOT / f".github/workflows/{workflow}.yml").read_text()
            self.assertIn("PLANK_NATIVE_VERSION: ${{ needs.build.outputs.version }}", source)

    def test_only_hosted_mac_builders_and_protected_signing(self):
        workflow = (ROOT / ".github/workflows/apple-native.yml").read_text()
        self.assertNotIn("self-hosted", workflow)
        self.assertNotIn("pull_request_target", workflow)
        self.assertIn("platform: ${{ fromJSON(needs.policy.outputs.platforms) }}", workflow)
        self.assertIn("inputs.testflight && 'vision' || inputs.scope || 'auto'", workflow)
        self.assertIn("archive_name: native-device-${{ github.run_id }}-${{ github.run_attempt }}", workflow)
        signing = (ROOT / ".github/actions/apple-internal-testflight/action.yml").read_text()
        setup = (ROOT / ".github/workflows/avp-relay-setup.yml").read_text()
        for product in (workflow, setup):
            public, protected = product.split("\n  testflight:\n")
            self.assertNotIn("secrets.", public)
            self.assertNotIn("environment: vision-testflight", public)
            self.assertIn("github.event_name == 'workflow_dispatch' && inputs.testflight", protected)
            self.assertIn("github.ref == 'refs/heads/main'", protected)
            self.assertIn("inputs.source_sha == github.sha", protected)
            self.assertIn("github.repository == 'instinctual/plank'", protected)
            self.assertIn("needs: build", protected)
            self.assertIn("environment: vision-testflight", protected)
            self.assertIn("uses: ./.github/actions/apple-internal-testflight", protected)
            self.assertEqual(set(re.findall(r"secrets\.(\w+)", protected)),
                             {"PLANK_ASC_KEY_ID", "PLANK_ASC_ISSUER_ID", "PLANK_ASC_PRIVATE_KEY"})
        self.assertIn("using: composite", signing)
        self.assertIn("actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9", signing)
        self.assertIn("actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333", signing)
        self.assertIn("if: always()", signing)
        self.assertNotIn("secrets.", signing)
        for key in ("PLANK_ASC_KEY_ID", "PLANK_ASC_ISSUER_ID", "PLANK_ASC_PRIVATE_KEY"):
            self.assertEqual(signing.count(key + ":"), 1)
        for yml in (workflow, setup, signing):
            self.assertNotIn("pull_request_target", yml)
            self.assertNotIn("gh release", yml)
            for action in re.findall(r"uses: (actions/[^\s]+)", yml):
                self.assertRegex(action, r"^actions/[^@]+@[0-9a-f]{40}$")

    def test_native_sources_and_relay_manifest_belong_to_this_checkout(self):
        self.assertEqual(native.CLIENT, ROOT / "apps/apple-client")
        self.assertTrue((native.CLIENT / "visionos-native/CMakeLists.txt").is_file())
        self.assertTrue((ROOT / "protocol/plank-transport/include/plank.h").is_file())
        self.assertEqual(native.bundle_identifier("device"), delivery.PRODUCTS["vision"][2])
        self.assertEqual(native.bundle_identifier("macos"), "la.instinctual.PLANK.NativeMac")
        self.assertEqual(native.bundle_identifier("ios-device"), "com.instinctual.plank.ipadpilot")
        inputs = native.settings()
        self.assertNotIn("git", inputs)
        self.assertTrue((ROOT / "apps/avp-relay" / "drawing/src/client_enrollment.c").is_file())
        self.assertTrue((ROOT / "apps/avp-relay" / "src/pair_wire.c").is_file())
        self.assertIn(inputs["toolchain"]["rust"], (ROOT / "rust-toolchain.toml").read_text())
        self.assertEqual(inputs["toolchain"]["macos_deployment"], "26.7")

    def test_apple_and_relay_builds_have_one_sodium_pin(self):
        relay = ROOT / "apps/avp-relay"
        pin = json.loads((relay / "shared/archives/libsodium.json").read_text())
        source = native.settings()["archives"]["sodium"]
        self.assertEqual(pin, {key: source[key] for key in ("version", "sha256")})
        self.assertEqual(source["name"], f"libsodium-{pin['version']}.tar.gz")
        self.assertTrue(source["url"].endswith(f"/{pin['version']}-RELEASE/{source['name']}"))
        self.assertNotIn("sodium", json.loads((native.CLIENT / "scripts/apple-native/inputs.json").read_text())["archives"])
        for path in ("scripts/build-relay-deb.sh", "scripts/build-avp-relay.sh", "debian/rules"):
            script = (relay / path).read_text()
            self.assertIn("shared/archives/plank_archives.py", script)
            self.assertNotIn(source["sha256"], script)
            self.assertNotIn(source["version"], script)
        self.assertIn("--offline debian/vendor", (relay / "debian/rules").read_text())
        for project in (relay / "setup/CMakeLists.txt", native.CLIENT / "shared/Dependencies.cmake"):
            self.assertIn("plank_check_sodium(", project.read_text())

    def test_shared_sources_and_registration_vectors(self):
        shared = native.CLIENT / "shared"
        manifest = (shared / "Sources.cmake").read_text()
        names = re.findall(r'^\s*"\$\{PLANK_APPLE_SHARED\}/([^"]+)"', manifest, re.MULTILINE)
        self.assertEqual(len(names), len(set(names)))
        self.assertTrue(all((shared / name).is_file() for name in names))
        relay = ROOT / 'apps/avp-relay'
        registration = relay / 'shared/registration'
        setup = (relay / 'setup/CMakeLists.txt').read_text()
        for consumer in (setup, manifest):
            self.assertIn('/shared/registration/Sources.cmake', consumer)
            self.assertIn('${PLANK_REGISTRATION_SOURCES}', consumer)
        for model in ('DrawingRegistrationRequest.swift', 'DrawingRegistrationReceipt.swift'):
            self.assertTrue((registration / model).is_file())
            self.assertIn(model, (registration / 'Sources.cmake').read_text())
            self.assertFalse(list(shared.rglob(model)))
            self.assertFalse((relay / 'apple/RelaySetupKit' / model).exists())
        # Check every production Swift source, including newly extracted groups.
        source_files = {p.relative_to(shared).as_posix() for p in shared.glob("*/*.swift")
                        if p.parent != shared / "Tests"}
        self.assertEqual(source_files, {n for n in names if n.endswith(".swift") and not n.startswith("..")})
        for target in ("ios-native", "visionos-native", "apple-native"):
            source = (native.CLIENT / target / "CMakeLists.txt").read_text()
            self.assertIn("plank_link_native_transport(", source)
            self.assertIn("plank_link_drawing_client(", source)
            self.assertIn("include(../shared/Sources.cmake)", source)
        for path in native.CLIENT.rglob("*"):
            if path.suffix not in (".c", ".cpp", ".h", ".mm") or not path.is_file():
                continue
            for include in re.findall(r'^\s*#\s*(?:include|import)\s*"(\.\.?/[^"]+)"', path.read_text(), re.M):
                self.assertTrue((path.parent / include).is_file(), f"{path.name}: {include}")
        fixture = "plank-drawing-handoff-v1/MANIFEST.json"
        canonical = ROOT / "apps/avp-relay/tests/fixtures" / fixture
        self.assertEqual(hashlib.sha256(canonical.read_bytes()).hexdigest(),
                         "dd1125d8257f11431671fe116335c4e3c798c157207bdd576f3c44e724e95954")
        self.assertFalse((ROOT / "apps/avp-relay/drawing/tests/fixtures" / fixture).exists())
        self.assertFalse((native.CLIENT / "visionos-native/Tests/Fixtures" / fixture).exists())

    def test_download_cache_never_contains_products_or_credentials(self):
        text = (ROOT / ".github/workflows/apple-native.yml").read_text()
        self.assertEqual(text.count("key: ${{ steps.prepared.outputs.libraries }}"), 2)
        self.assertEqual(text.count("${{ env.PLANK_NATIVE_WORK }}/install\n"), 2)
        self.assertEqual(text.count("${{ env.PLANK_NATIVE_WORK }}/dependencies.json\n"), 2)
        self.assertIn("!inputs.testflight && inputs.scope != 'vision' && github.event_name != 'pull_request'", text)
        self.assertIn("if: ${{ !inputs.testflight && inputs.scope != 'vision' }}", text)
        self.assertLess(text.index("Build and verify unsigned"), text.index("Save verified native libraries"))
        self.assertIn("github.event_name != 'pull_request'", text)
        self.assertNotIn("restore-keys:", text)
        self.assertNotIn("/cargo/target", text)
        self.assertNotIn("path: ${{ runner.temp }}/", text.split("  testflight:\n")[0])

    def test_ipad_targets_keep_sdk_runtime_and_identity_separate(self):
        self.assertEqual(native.TARGETS["ios-device"], ("iphoneos", "aarch64-apple-ios"))
        self.assertEqual(native.TARGETS["ios-simulator"], ("iphonesimulator", "aarch64-apple-ios-sim"))
        self.assertEqual(native.TARGETS["macos"], ("macosx", "aarch64-apple-darwin"))
        env = {"PLANK_NATIVE_WORK": "/tmp/native-fixture", "PLANK_NATIVE_DOWNLOADS": "/tmp/archives-fixture",
               "PLANK_NATIVE_VERSION": native.native_version(), "PLANK_NATIVE_BUILD": "42.1", "PLANK_BUILD_BRANCH": "native-builds"}
        with patch.dict(os.environ, env, clear=True), patch.object(native, "run") as run:
            for target in native.TARGETS:
                native.recipe("build", target)
                args = run.call_args.args[0]
                self.assertEqual(args[args.index("--platform") + 1], target)
                self.assertNotIn("--version", args)
                self.assertEqual(args[args.index("--bundle-id") + 1],
                                 native.bundle_identifier(target))
                self.assertEqual(args[args.index("--configuration") + 1], "Release")
                self.assertEqual(args[args.index("--branch") + 1], "native-builds")

    def test_mac_sdk_fixtures_run_once_across_the_required_matrix(self):
        with patch.dict(os.environ, {"PLANK_NATIVE_WORK": "/tmp/native-fixture"}), \
                patch.object(native, "recipe") as recipe, patch.object(native, "run") as run:
            for target in native.TARGETS:
                native.dependencies(target)
                recipe.assert_called_with("deps", target)
                with patch.object(native, "build_product"):
                    native.build(target)
                suite = native.CLIENT / "scripts/apple-native/test.sh"
                self.assertEqual(sum(suite in call.args[0] for call in run.call_args_list),
                                 int(target == "macos"))
                run.reset_mock()
        workflow = (ROOT / ".github/workflows/apple-native.yml").read_text()
        self.assertIn("macos", native.build_platforms("standard"))
        self.assertIn("macos", native.build_platforms("full"))
        self.assertIn("needs: build", workflow.split("\n  testflight:\n")[1])

    def test_push_includes_cancelled_changes(self):
        base, head = "a"*40, "b"*40
        event = {"before": "c"*40, "ref": "refs/heads/feature"}
        with patch.dict(os.environ, {"GITHUB_REPOSITORY":"owner/repo"}), \
             patch.object(native.subprocess, "run", return_value=Mock(returncode=0)), \
             patch.object(native.subprocess, "check_output", side_effect=[
                 json.dumps({"workflow_runs":[{"head_sha":base}]}),
                 b"apps/apple-client/shared/Bookmarks/HostStore.swift\0apps/apple-client/visionos-native/Sources/View.swift\0"
             ]) as calls:
            self.assertEqual(native.automatic_scope(event, head), "standard")
            self.assertIn(base, calls.call_args.args[0])
        with patch.object(native, "tested_base", return_value=None):
            self.assertEqual(native.automatic_scope(event, head), "standard")

    def test_pilot_build_and_checks_fail_independently(self):
        with patch.dict(os.environ, {"PLANK_NATIVE_WORK":"/tmp/fixture"}):
            for failing in ("pilot_checks", "build_product"):
                with patch.object(native, "pilot_checks"), patch.object(native, "build_product"):
                    getattr(native, failing).side_effect = RuntimeError("failed check")
                    with self.assertRaisesRegex(RuntimeError,"failed check"):
                        native.build("macos")

    @patch.object(native, "tested_base", return_value="a"*40)
    def test_automatic_vision_checks_preserve_shared_consumers(self, tested_base):
        vision = "apps/apple-client/visionos-native/"
        view = vision + "Sources/Views/SettingsView.swift"
        base, head = "a" * 40, "b" * 40
        for event in ({"before": base}, {"pull_request": {"base": {"sha": base}}}):
            for extra in ("", "HANDOFF.md", vision + "Tests/PlankSessionToolbarTests.swift"):
                with patch.object(native.subprocess, "check_output", return_value=f"{view}\0{extra}\0".encode()) as git:
                    self.assertEqual(native.automatic_scope(event, head), "vision")
                    self.assertIn("--no-renames", git.call_args.args[0])
            for extra in ("packaging/VERSION", vision + "PrivacyInfo.xcprivacy",
                          "apps/apple-client/shared/Video/PlankMetalVideoView.swift",
                          "apps/apple-client/shared/Views/PlankPencilRelaySettings.swift",
                          "apps/apple-client/shared/Bookmarks/HostBookmark.swift", "unknown"):
                with patch.object(native.subprocess, "check_output", return_value=f"{view}\0{extra}\0".encode()):
                    self.assertEqual(native.automatic_scope(event, head), "standard")
        for folder, expected in (("apple-native", ["macos"]), ("ios-native", ["ios-device", "ipad-checks"])):
            with patch.object(native.subprocess, "check_output", return_value=f"apps/apple-client/{folder}/Sources/Main.swift".encode()):
                self.assertEqual(native.build_platforms(native.automatic_scope({}, head)), expected)
        with patch.object(native.subprocess, "check_output", side_effect=native.subprocess.CalledProcessError(1, "git")):
            self.assertEqual(native.automatic_scope({}, head), "standard")
        # A new shared view must receive the wider build even if it lives under Vision.
        for project in ("apple-native", "ios-native"):
            cmake = (native.CLIENT / project / "CMakeLists.txt").read_text()
            for file in re.findall(r"\$\{VISION\}/(Sources/[^\s\)\"]+)", cmake):
                with patch.object(native.subprocess, "check_output", return_value=(vision + file).encode()):
                    self.assertEqual(native.automatic_scope({"before": base}, head), "standard", file)

    def test_simulators_are_only_selected_on_demand(self):
        event = {"pull_request": {"base": {"sha": "a" * 40}}}
        for path in ("shared/Session/PlankCoreClient.swift", "ios-native/Sources/PlankIPadApp.swift",
                     "visionos-native/Sources/PlankVisionApp.swift"):
            with self.subTest(path=path), patch.object(
                    native.subprocess, "check_output", return_value=f"apps/apple-client/{path}\0".encode()):
                scope = native.automatic_scope(event, "b" * 40)
                self.assertTrue({"ios-simulator", "simulator"}.isdisjoint(native.build_platforms(scope)))
        self.assertIn("ios-simulator", native.build_platforms("full"))
        self.assertNotIn("ios-simulator", native.build_platforms("simulator"))

    def test_vision_dispatch_builds_only_headset_and_checks(self):
        self.assertEqual(native.build_platforms("vision"), ["device", "vision-checks"])
        self.assertEqual(native.build_platforms("simulator"), ["simulator"])
        self.assertEqual(native.build_platforms("standard"), ["macos", "device", "ios-device"])
        self.assertEqual(native.build_platforms("full"), list(native.TARGETS))
        with self.assertRaises(ValueError):
            native.build_platforms("skip-tests")
        workflow = (ROOT / ".github/workflows/apple-native.yml").read_text()
        self.assertIn("PLANK_VISION_CHECKS_ONLY: ${{ endsWith(matrix.platform, '-checks') }}", workflow)
        self.assertIn("endsWith(matrix.platform, '-checks') && 'macos' || matrix.platform", workflow)
        for marker in ("- name: Build and verify unsigned Release application", "- uses: actions/upload-artifact@"):
            step = workflow.split(marker, 1)[1].split("\n      - ", 1)[0]
            self.assertIn("if: ${{ !endsWith(matrix.platform, '-checks') }}", step)

    def test_vision_checks_run_shared_suites_without_building_a_pilot(self):
        env = {"PLANK_NATIVE_WORK": "/tmp/native-fixture", "PLANK_VISION_CHECKS_ONLY": "true"}
        with patch.dict(os.environ, env), patch.object(native, "recipe") as recipe, patch.object(native, "run") as run:
            native.dependencies("macos")
            recipe.assert_called_once_with("deps", "macos")
            commands = [list(map(str, call.args[0])) for call in run.call_args_list]
            for name in ("apple-native/test.sh", "test_audio_pipeline.c", "install/lib/libopus.a",
                         "test-apple-pencil.sh", "run-pencil-image-checks.sh",
                         "run-pencil-flow-diagnostics-checks.py", "run-transport-roundtrip.py"):
                self.assertEqual(sum(any(part.endswith(name) for part in cmd) for cmd in commands), 1, name)
            self.assertEqual(commands.count(["/tmp/native-fixture/policy-tests/audio-pipeline"]), 1)
            for name in ("test-macos-native.sh", "test-macos-relay.sh", "run-zoom-policy-checks.py", "xcodebuild"):
                self.assertFalse(any(part.endswith(name) for cmd in commands for part in cmd), name)
            cargo, = (cmd for cmd in commands if cmd[0] == "cargo")
            self.assertTrue({"--locked", "--offline", "--release", "aarch64-apple-darwin"} <= set(cargo))
            with self.assertRaisesRegex(RuntimeError, "Mac SDK"):
                native.dependencies("device")

    def test_either_vision_check_failure_prevents_delivery(self):
        env = {"PLANK_NATIVE_WORK": "/tmp/native-fixture", "PLANK_VISION_CHECKS_ONLY": "true"}
        with patch.dict(os.environ, env), patch.object(native, "recipe"):
            for failing in ("shared_checks", "transport_check"):
                with self.subTest(failing=failing), patch.object(native, "shared_checks"), patch.object(native, "transport_check"):
                    getattr(native, failing).side_effect = RuntimeError("failed check")
                    with self.assertRaisesRegex(RuntimeError, "failed check"):
                        native.dependencies("macos")

    def test_imported_component_tests_are_mandatory_and_fail_closed(self):
        with patch.dict(os.environ, {"PLANK_NATIVE_WORK": "/tmp/native-fixture"}), \
                patch.object(native, "recipe"), patch.object(native, "run") as run:
            native.pilot_checks(Path("/tmp/native-fixture"))
            commands = [list(map(str, call.args[0])) for call in run.call_args_list]
            for name in ("test-macos-native.sh", "test-macos-relay.sh", "run-pencil-image-checks.sh",
                         "test-apple-pencil.sh", "run-zoom-policy-checks.py", "run-zoom-input-integration-checks.py",
                         "run-finger-input-checks.py", "run-automatic-image-checks.py", "run-pencil-flow-diagnostics-checks.py"):
                self.assertTrue(any(any(part.endswith(name) for part in cmd) for cmd in commands), name)
            run.reset_mock()
            run.side_effect = native.subprocess.CalledProcessError(1, "fixture")
            with self.assertRaises(native.subprocess.CalledProcessError):
                native.pilot_checks(Path("/tmp/native-fixture"))
            self.assertEqual(run.call_count, 1)

    def test_archive_receipt_identifies_staged_executable(self):
        with tempfile.TemporaryDirectory() as temp:
            executable = Path(temp) / "PLANK"
            artifact = Path(temp) / "PlankVision.xcarchive.tar.gz"
            executable.write_bytes(b"stripped")
            artifact.write_bytes(b"archive")
            original = hashlib.sha256(b"unstripped").hexdigest()
            receipt = {"executable_sha256": original}
            native.record_artifact(receipt, artifact, executable)
            self.assertEqual(receipt["compiled_executable_sha256"], original)
            self.assertEqual(receipt["executable_sha256"], hashlib.sha256(b"stripped").hexdigest())
            self.assertEqual(receipt["artifact_sha256"], hashlib.sha256(b"archive").hexdigest())
            self.assertEqual(receipt["artifact"], artifact.name)

    def test_ipad_symbols_use_actual_app_name(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = root / "PlankIPad.xcarchive"
            archive.mkdir()
            generated = root / "PLANK iPad Pilot.app.dSYM"
            generated.mkdir()
            uuid = "UUID: AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE (arm64) fixture"
            import apple_archive
            with patch.object(apple_archive, "output", return_value=uuid) as output:
                apple_archive.collect_symbols(archive, generated, "PLANK iPad Pilot")
                self.assertEqual(output.call_args_list[0].args[0][-1],
                                 archive / "Products/Applications/PLANK iPad Pilot.app/PLANK iPad Pilot")
            self.assertTrue((archive / "dSYMs/PLANK iPad Pilot.app.dSYM").is_dir())

    def test_branch_label_and_build_identity(self):
        self.assertEqual(native.branch_name("codex/Vision-UI"), "codex-vision-ui")
        self.assertEqual(native.build_number("12.2"), "12.2")
        for bad in ("0.1", "10000.1", "12.100", "12;x", "\n12.2", "12.2\n"):
            with self.assertRaises(RuntimeError):
                native.build_number(bad)

    def test_signer_rejects_pr_local_and_wrong_repo(self):
        with tempfile.TemporaryDirectory() as temp:
            env = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
                   "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REPOSITORY": "instinctual/plank",
                   "GITHUB_REF": "refs/heads/main", "RUNNER_TEMP": temp}
            with patch.object(delivery.sys, "platform", "darwin"), patch.dict(os.environ, env, clear=True):
                self.assertEqual(delivery.runner_directory().parent, Path(temp))
                for key, bad in (("GITHUB_EVENT_NAME", "pull_request"), ("RUNNER_ENVIRONMENT", "self-hosted"),
                                 ("GITHUB_REPOSITORY", "fork/plank"), ("GITHUB_REF", "refs/heads/avp-dual-display"),
                                 ("GITHUB_REF", "refs/heads/native-builds"),
                                 ("GITHUB_REF", "refs/heads/apple-native-integration"),
                                 ("GITHUB_REF", "refs/heads/unapproved-vision-branch")):
                    with patch.dict(os.environ, {key: bad}), self.assertRaises(delivery.DeliveryError):
                        delivery.runner_directory()

    def test_cleanup_refuses_symlink(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "keep").mkdir()
            (root / "credentials").symlink_to(root / "keep", target_is_directory=True)
            with self.assertRaises(delivery.DeliveryError):
                delivery.cleanup(root / "credentials")
            self.assertTrue((root / "keep").is_dir())

    def test_es256_der_conversion_and_rejection(self):
        value = b"\x80" + b"\x11" * 31
        encoded = b"\x30\x46\x02\x21\x00" + value + b"\x02\x21\x00" + value
        self.assertEqual(delivery.raw_signature(encoded), value * 2)
        for bad in (b"", encoded[:-1], encoded + b"x", b"\x30\x06\x02\x01\xff\x02\x01\x01"):
            with self.assertRaises(delivery.DeliveryError):
                delivery.raw_signature(bad)

    def test_wrong_archive_rejected_before_apple_calls(self):
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "PlankVision.xcarchive.tar.gz"
            archive.write_bytes(b"fixture")
            with self.assertRaises(delivery.DeliveryError):
                delivery.verify_receipt({"signed": True}, archive, "a" * 40, "example.app", "0.1.0", "1.1")

    def test_archive_requires_matching_generated_crash_symbols(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = root / "Vision.xcarchive"
            archive.mkdir()
            generated = root / "PLANK.app.dSYM"
            generated.mkdir()
            uuid = "UUID: AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE (arm64) fixture"
            import apple_archive
            with patch.object(apple_archive, "output", return_value=uuid):
                apple_archive.collect_symbols(archive, generated)
            self.assertTrue((archive / "dSYMs/PLANK.app.dSYM").is_dir())
            with patch.object(apple_archive, "output", side_effect=[uuid, uuid.replace("AAAAAAAA", "FFFFFFFF")]):
                with self.assertRaisesRegex(RuntimeError, "UUID mismatch"):
                    apple_archive.collect_symbols(archive, generated)
            with patch.object(apple_archive, "output", return_value=""):
                with self.assertRaisesRegex(RuntimeError, "UUID mismatch"):
                    apple_archive.collect_symbols(archive, generated)

    def test_external_eligibility_is_explicit_for_each_headset_app(self):
        for product in ("vision", "avp-relay"):
            options = delivery.export_options(product, "false")
            self.assertIs(options["testFlightInternalTestingOnly"], True)
            delivery.validate_audience({"attributes": {"buildAudienceType": "INTERNAL_ONLY"}}, options)
            with self.assertRaises(delivery.DeliveryError):
                delivery.validate_audience({"attributes": {"buildAudienceType": "APP_STORE_ELIGIBLE"}}, options)
            external = delivery.export_options(product, "true")
            self.assertIs(external["testFlightInternalTestingOnly"], False)
            self.assertFalse(external["manageAppVersionAndBuildNumber"])
            self.assertEqual(external["destination"], "upload")
            delivery.validate_audience({"attributes": {"buildAudienceType": "APP_STORE_ELIGIBLE"}}, external)
            for attrs in ({}, {"buildAudienceType": "INTERNAL_ONLY"}):
                with self.assertRaises(delivery.DeliveryError):
                    delivery.validate_audience({"attributes": attrs}, external)
        for product, flag in (("other", "true"), ("vision", "yes"), ("avp-relay", "")):
            with self.assertRaises(delivery.DeliveryError):
                delivery.export_options(product, flag)
        for product, path in (("vision", "apple-native.yml"), ("avp-relay", "avp-relay-setup.yml")):
            workflow = (ROOT / ".github/workflows" / path).read_text()
            self.assertIn("inputs.external_eligible && !inputs.testflight", workflow)
            key = delivery.PRODUCTS[product][3] + "_EXTERNAL_ELIGIBLE"
            self.assertIn(key + ": ${{ inputs.external_eligible }}", workflow.split("\n  testflight:\n")[1])
            self.assertIn("default: false", workflow.split("      external_eligible:", 1)[1].split("permissions:", 1)[0])

    def test_export_policy_is_protected_and_not_a_fork_default(self):
        text = (ROOT / "scripts/ci/apple-native-testflight.py").read_text()
        self.assertNotIn('"ITSAppUsesNonExemptEncryption": False', text)
        self.assertIn('os.environ.get(config_key + "_EXPORT_POLICY", "")', text)
        self.assertIn('os.environ.get(config_key + "_EXTERNAL_ELIGIBLE", "false")', text)
        self.assertIn('"isInternalGroup") is True', text)
        workflow = (ROOT / ".github/workflows/apple-native.yml").read_text()
        setup = (ROOT / ".github/workflows/avp-relay-setup.yml").read_text()
        for product, name in ((workflow, "PLANK_VISION_EXPORT_POLICY"), (setup, "PLANK_AVP_RELAY_EXPORT_POLICY")):
            public, protected = product.split("\n  testflight:\n")
            self.assertNotIn(name, public)
            self.assertIn(name + ": ${{ vars." + name + " }}", protected)

    def compliance_build(self, value=None, **attrs):
        return {"id": "build-fixture", "attributes": {
            "processingState": "VALID", "expired": False,
            "usesNonExemptEncryption": value, **attrs}}

    def test_unconfirmed_or_unknown_compliance_policy_never_writes(self):
        store = Mock()
        for policy in ("", "unconfirmed", "false", "standard-no-france\n"):
            with self.assertRaises(delivery.DeliveryError):
                delivery.ensure_export_compliance(store, self.compliance_build(), policy)
        store.request.assert_not_called()
        for value in (False, True):
            item = self.compliance_build(value)
            self.assertIs(delivery.ensure_export_compliance(store, item, ""), item)
        store.request.assert_not_called()

    def test_confirmed_compliance_updates_only_selected_build_then_reads_back(self):
        store = Mock()
        verified = self.compliance_build(False)
        store.request.side_effect = [{}, {"data": verified}]
        self.assertEqual(delivery.ensure_export_compliance(store, self.compliance_build(),
                                                          "standard-no-france"), verified)
        first, second = store.request.call_args_list
        self.assertEqual(first.args, ("/builds/build-fixture", {"data": {
            "type": "builds", "id": "build-fixture", "attributes": {"usesNonExemptEncryption": False}}}))
        self.assertEqual(first.kwargs, {"method": "PATCH"})
        self.assertEqual(second.args, ("/builds/build-fixture",))
        self.assertFalse(second.kwargs)

    def test_confirmed_compliance_is_idempotent(self):
        store = Mock()
        item = self.compliance_build(False)
        store.request.return_value = {"data": item}
        for _ in range(2):
            self.assertEqual(delivery.ensure_export_compliance(store, item, "standard-no-france"), item)
        for call in store.request.call_args_list:
            self.assertEqual(call.args, ("/builds/build-fixture",))
            self.assertFalse(call.kwargs)

    def test_conflicting_expired_or_unprocessed_compliance_never_writes(self):
        store = Mock()
        for item in (self.compliance_build(True), self.compliance_build("false"), self.compliance_build(0),
                     self.compliance_build(expired=True), self.compliance_build(processingState="PROCESSING")):
            with self.assertRaises(delivery.DeliveryError):
                delivery.ensure_export_compliance(store, item, "standard-no-france")
        store.request.assert_not_called()

    def test_compliance_readback_rejects_unsaved_or_wrong_build(self):
        for saved in (self.compliance_build(), self.compliance_build(True), self.compliance_build(0),
                      self.compliance_build(False, expired=True),
                      self.compliance_build(False, processingState="FAILED"),
                      {**self.compliance_build(False), "id": "another-build"}):
            store = Mock()
            store.request.side_effect = [{}, {"data": saved}]
            with self.assertRaises(delivery.DeliveryError):
                delivery.ensure_export_compliance(store, self.compliance_build(), "standard-no-france")

    def test_store_uses_explicit_patch_and_refuses_credential_redirects(self):
        store = delivery.Store(Path("unused-fixture"), "test-key", "test-issuer")
        with patch.object(store, "token", return_value="fixture-token"), \
                patch.object(store.http, "open", return_value=io.BytesIO(b"{}")) as opened:
            store.request("/builds/build-fixture", {"data": {}}, method="PATCH")
            request = opened.call_args.args[0]
            self.assertEqual(request.get_method(), "PATCH")
            self.assertEqual(json.loads(request.data), {"data": {}})
            self.assertEqual(opened.call_args.kwargs, {"timeout": 30})
        with self.assertRaises(delivery.DeliveryError):
            delivery.NoRedirect().redirect_request(None, None, 302, None, None, "https://example.com/")
        with patch.object(store, "token") as token:
            for method, body in (("GET", {}), ("PATCH", None), ("DELETE", None)):
                with self.assertRaises(delivery.DeliveryError):
                    store.request("/builds/build-fixture", body, method=method)
            token.assert_not_called()

    def test_store_connection_errors_do_not_expose_account_metadata(self):
        store = delivery.Store(Path("unused-fixture"), "test-key", "test-issuer")
        with patch.object(store, "token", return_value="fixture-token"), \
                patch.object(store.http, "open", side_effect=delivery.urllib.error.URLError("EXAMPLE PRIVATE ACCOUNT")):
            with self.assertRaises(delivery.DeliveryError) as error:
                store.request("/builds/build-fixture")
            self.assertNotIn("EXAMPLE", str(error.exception))

    def test_apple_failures_do_not_publish_account_metadata(self):
        raw = 'error: exportArchive No signing certificate "EXAMPLE PRIVATE ACCOUNT" found. Code=42'
        summary = delivery.failure_summary(raw)
        self.assertIn('missing-signing-certificate', summary)
        self.assertIn('42', summary)
        self.assertNotIn('EXAMPLE', summary)
        self.assertEqual(delivery.failure_summary('EXAMPLE PRIVATE ACCOUNT'),
                         'Apple codes unavailable; categories unclassified')

    def test_assignment_is_not_claimed_as_installability(self):
        store = Mock()
        store.request.return_value = {'data': {'attributes': {'internalBuildState': 'IN_BETA_TESTING'}}}
        self.assertEqual(delivery.poll_internal_testing(store, 'fixture', float('inf')), 'IN_BETA_TESTING')
        for state in ('MISSING_EXPORT_COMPLIANCE', 'PROCESSING_EXCEPTION', 'EXPIRED', None):
            store.request.return_value = {'data': {'attributes': {'internalBuildState': state}}}
            with self.assertRaises(delivery.DeliveryError):
                delivery.poll_internal_testing(store, 'fixture', float('inf'))
        with self.assertRaises(delivery.DeliveryError):
            delivery.poll_internal_testing(store, 'fixture', 0)

    def test_group_assignment_reuses_auto_distribution_and_reads_all_pages(self):
        group = "/betaGroups/group/relationships/builds"
        next_page = "https://api.appstoreconnect.apple.com/v1" + group + "?cursor=next"
        store = Mock()
        store.request.side_effect = [
            {"data": [{"type": "builds", "id": "older"}], "links": {"next": next_page}},
            {"data": [{"type": "builds", "id": "new"}]},
            {"data": {"attributes": {"internalBuildState": "IN_BETA_TESTING"}}},
        ]
        self.assertEqual(delivery.ensure_internal_testing(store, "group", "new", float("inf")), "IN_BETA_TESTING")
        self.assertEqual([c.args for c in store.request.call_args_list],
                         [(group + "?limit=200",), (group + "?cursor=next",), ("/builds/new/buildBetaDetail",)])

    def test_automatic_group_waits_without_assigning_and_checks_state(self):
        store = Mock()
        store.request.side_effect = [
            {"data": [{"type": "builds", "id": "prior"}]},
            {"data": [{"type": "builds", "id": "new"}]},
            {"data": {"attributes": {"internalBuildState": "IN_BETA_TESTING"}}},
        ]
        with patch.object(delivery.time, "sleep"):
            state = delivery.ensure_internal_testing(store, "group", "new", float("inf"), automatic=True)
        self.assertEqual(state, "IN_BETA_TESTING")
        self.assertEqual([c.args for c in store.request.call_args_list],
                         [("/betaGroups/group/relationships/builds?limit=200",)] * 2
                         + [("/builds/new/buildBetaDetail",)])
        store.request.side_effect = [{"data": []}]
        with patch.object(delivery.time, "monotonic", side_effect=[0, 2]), patch.object(delivery.time, "sleep"):
            with self.assertRaises(delivery.DeliveryError):
                delivery.ensure_internal_testing(store, "group", "new", 1, automatic=True)

    def test_group_assignment_waits_for_apple_to_publish_membership_and_details(self):
        entry = {"type": "builds", "id": "new"}
        member = {"data": [entry]}
        empty = {"data": []}
        active = {"data": {"attributes": {"internalBuildState": "IN_BETA_TESTING"}}}
        for added in ({}, delivery.StoreHTTPError(404), delivery.StoreHTTPError(409)):
            with self.subTest(added=added), patch.object(delivery.time, "sleep"):
                store = Mock()
                store.request.side_effect = [empty, added, member, delivery.StoreHTTPError(404), member, active]
                self.assertEqual(delivery.ensure_internal_testing(store, "group", "new", float("inf")), "IN_BETA_TESTING")
                writes = [c.args for c in store.request.call_args_list if len(c.args) > 1]
                self.assertEqual(writes, [("/betaGroups/group/relationships/builds", {"data": [entry]})])

    def test_group_assignment_rejects_wrong_access_pagination_and_timeout(self):
        store = Mock()
        store.request.side_effect = delivery.StoreHTTPError(403)
        with self.assertRaises(delivery.StoreHTTPError):
            delivery.ensure_internal_testing(store, "group", "new", float("inf"))
        for target in ("https://example.com/v1/betaGroups/group/relationships/builds?cursor=1",
                       "https://api.appstoreconnect.apple.com/v1/betaGroups/other/relationships/builds?cursor=1",
                       "https://api.appstoreconnect.apple.com/v1/betaGroups/group/relationships/builds?limit=200"):
            with self.subTest(target=target):
                store = Mock()
                store.request.return_value = {"data": [], "links": {"next": target}}
                with self.assertRaises(delivery.DeliveryError):
                    delivery.ensure_internal_testing(store, "group", "new", float("inf"))
                self.assertEqual(store.request.call_count, 1)
        with self.assertRaises(delivery.DeliveryError):
            delivery.ensure_internal_testing(store, "group", "new", 0)

    def test_a_successful_assignment_requires_membership_readback(self):
        store = Mock()
        store.request.side_effect = [{"data": []}, {}, {"data": []}]
        with patch.object(delivery.time, "monotonic", side_effect=[0, 1, 2]), \
                patch.object(delivery.time, "sleep"), self.assertRaises(delivery.DeliveryError):
            delivery.ensure_internal_testing(store, "group", "new", 2)
        self.assertEqual(len([c for c in store.request.call_args_list if len(c.args) > 1]), 1)

    def test_signing_binds_drawing_receipts_to_distributing_account(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = root / "Vision.xcarchive"
            app = archive / "Products/Applications/PLANK.app"
            app.mkdir(parents=True)
            (app / "Info.plist").write_bytes(plistlib.dumps({"PLANKRegistrationAccessGroup": "unexpanded"}))
            with patch.object(delivery, "command") as command:
                delivery.stage_signing_entitlements(archive, root, "org.example.vision", "TEAM123456", "PREF123456")
                self.assertIn("--generate-entitlement-der", command.call_args.args[1])
            entitlements = plistlib.loads((root / "distribution-entitlements.plist").read_bytes())
            self.assertEqual(entitlements["application-identifier"], "PREF123456.org.example.vision")
            self.assertEqual(entitlements["com.apple.developer.team-identifier"], "TEAM123456")
            group = plistlib.loads((app / "Info.plist").read_bytes())["PLANKRegistrationAccessGroup"]
            self.assertIn(group, entitlements["keychain-access-groups"])
            self.assertFalse(entitlements["get-task-allow"])


if __name__ == "__main__":
    unittest.main()
