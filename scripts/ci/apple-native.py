#!/usr/bin/env python3
"""GitHub-hosted orchestration of the Client's pinned, unsigned native recipe."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "apps/apple-client/scripts/apple-native"))
from source_inputs import CLIENT, bundle_identifier, native_version, settings

RECIPE = CLIENT / "scripts/apple-native/build.py"
TARGETS = {
    "macos": ("macosx", "aarch64-apple-darwin"),
    "device": ("xros", "aarch64-apple-visionos"),
    "simulator": ("xrsimulator", "aarch64-apple-visionos-sim"),
    "ios-device": ("iphoneos", "aarch64-apple-ios"),
    "ios-simulator": ("iphonesimulator", "aarch64-apple-ios-sim"),
}


def automatic_scope(event, head):
    """Skip pilots when only the headset sources or tests changed."""
    base = event.get("pull_request", {}).get("base", {}).get("sha") or event.get("before")
    try:
        if base == "0" * 40 and event.get("created"):
            default = event.get("repository", {}).get("default_branch")
            if not default or event.get("ref") == "refs/heads/" + default:
                return "standard"
            base = subprocess.check_output(["git", "merge-base", "origin/" + default, head],
                                           text=True, stderr=subprocess.PIPE).strip()
        if not base or not re.fullmatch(r"[a-f0-9]{40}", base):
            return "standard"
        diff = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "-z", base, head],
                                       stderr=subprocess.PIPE)
        paths = {p for p in diff.decode().split("\0") if p and not p.endswith(".md")}
    except (subprocess.CalledProcessError, UnicodeError):
        return "standard"

    vision = "apps/apple-client/visionos-native/"
    # These views also compile into the iPad and Mac pilots respectively.
    shared = {vision + "Sources/Views/" + name for name in
              ("PlankMetalVideoView.swift", "PlankPencilRelaySettings.swift")}
    if paths and paths.isdisjoint(shared) and all(p.startswith((vision + "Sources/", vision + "Tests/"))
                                                 for p in paths):
        return "vision"
    return "standard"


def build_platforms(scope):
    # TestFlight and its unsigned rehearsal run the same two independent jobs.
    if scope == "vision":
        return ["device", "vision-checks"]
    if scope == "simulator":
        return ["simulator"]
    if scope == "standard":
        return [target for target in TARGETS if target != "simulator"]
    if scope == "full":
        return list(TARGETS)
    raise ValueError("Unknown native build scope")


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def run(args, **kwargs):
    subprocess.run([str(x) for x in args], check=True, **kwargs)


def output(args):
    return subprocess.check_output([str(x) for x in args], text=True).strip()


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def branch_name(value):
    branch = re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")
    require(bool(branch) and len(branch) <= 100, "Invalid source branch")
    return branch


def build_number(value):
    require(re.fullmatch(r"[1-9][0-9]{0,3}\.[0-9]{1,2}", value),
            "Run number/attempt exceeds Apple's version fields; advance the version deliberately")
    return value


def runner():
    require(platform.system() == "Darwin" and platform.machine() == "arm64"
            and os.environ.get("GITHUB_ACTIONS") == "true"
            and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted",
            "Native automation requires a GitHub-hosted Apple Silicon runner")
    require(sys.version_info >= (3, 12), "Native recipe requires Python 3.12+")


def context(target):
    require(output(["git", "rev-parse", "HEAD"]) == os.environ["EXPECTED_SOURCE_SHA"],
            "Checkout does not match the requested parent SHA")
    require(not output(["git", "status", "--porcelain"]), "Parent source is dirty")
    inputs = settings()
    scratch = Path(os.environ["RUNNER_TEMP"]).resolve()
    require(scratch.is_dir(), "Missing runner scratch directory")
    sdk = TARGETS[target][0]
    require(int(output(["xcrun", "--sdk", sdk, "--show-sdk-version"]).split(".")[0]) >= 27,
            "SDK 27+ is required")
    env = {
        "PLANK_NATIVE_VERSION": native_version(),
        "PLANK_NATIVE_WORK": str(scratch / f"plank-native-{target}"),
        "PLANK_NATIVE_DOWNLOADS": str(scratch / "plank-native-downloads"),
        "PLANK_NATIVE_ARTIFACTS": str(scratch / f"plank-native-artifacts-{target}"),
        "PLANK_BUILD_BRANCH": branch_name(os.environ.get("GITHUB_HEAD_REF") or os.environ["GITHUB_REF_NAME"]),
        "RUSTUP_HOME": str(scratch / "plank-native-rustup"),
    }
    build_number(os.environ["PLANK_NATIVE_BUILD"])
    with open(os.environ["GITHUB_ENV"], "a") as stream:
        for key, value in env.items():
            require("\n" not in value and "\r" not in value, "Invalid environment path")
            stream.write(f"{key}={value}\n")
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        stream.write(f"version={env['PLANK_NATIVE_VERSION']}\n")
        stream.write(f"inputs={sha(CLIENT / 'scripts/apple-native/inputs.json')}\n")
        stream.write(f"rust={inputs['toolchain']['rust']}\n")
        stream.write(f"cargo={sha(ROOT / 'protocol/plank-transport/Cargo.lock')}\n")


def recipe(stage, target):
    run([sys.executable, RECIPE, stage, "--platform", target,
         "--work", os.environ["PLANK_NATIVE_WORK"],
         "--cache", os.environ["PLANK_NATIVE_DOWNLOADS"], "--jobs", "3",
         "--configuration", "Release",
         "--build-number", build_number(os.environ["PLANK_NATIVE_BUILD"]),
         "--bundle-id", bundle_identifier(target),
         "--branch", os.environ["PLANK_BUILD_BRANCH"]])


def prepare(target):
    inputs = settings()
    rust = inputs["toolchain"]["rust"]
    triple = TARGETS[target][1]
    run(["rustup", "toolchain", "install", rust, "--profile", "minimal", "--target", triple])
    recipe("prepare", target)
    from build import library_key, toolchain
    versions = toolchain(inputs, target)[-1]
    key = library_key(target, Path(os.environ["PLANK_NATIVE_WORK"]), versions)
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        stream.write(f"libraries=native-apple-libraries-v1-{target}-{key}\n")


def shared_checks(work):
    # These Swift and C fixtures run on the build Mac without launching a pilot.
    run(["bash", CLIENT / "scripts/apple-native/test.sh", work / "policy-tests"])
    bridge = CLIENT / "shared/Bridge"
    opus = work / "install"
    audio = work / "policy-tests/audio-pipeline"
    run(["xcrun", "--sdk", "macosx", "clang", "-std=c11", "-O2", "-DPLANK_OPUS_AUDIO=1",
         "-fsanitize=address,undefined", "-fno-omit-frame-pointer", "-I", bridge, "-I", opus / "include/opus",
         CLIENT / "visionos-native/Tests/test_audio_pipeline.c", bridge / "PlankAudioDecoder.c",
         bridge / "PlankAudioRing.c", opus / "lib/libopus.a", "-o", audio])
    run([audio])
    run(["bash", CLIENT / "apple-native/Tests/run-pencil-image-checks.sh", work, work / "image-tests"])
    run(["bash", CLIENT / "scripts/test-apple-pencil.sh", work, work / "pencil-tests"])
    run([sys.executable, CLIENT / "visionos-native/Tests/run-pencil-flow-diagnostics-checks.py",
         "--output", work / "pencil-flow-diagnostics-tests"])


def transport_check(work):
    # The headset library cannot execute on the runner. Build only its host
    # counterpart for the shared C bridge and loopback test.
    inputs = settings()["toolchain"]
    triple = TARGETS["macos"][1]
    output_dir = work / "transport-check"
    transport = ROOT / "protocol/plank-transport"
    env = dict(os.environ, RUSTUP_TOOLCHAIN=inputs["rust"], CARGO_HOME=str(work / "cargo"),
               MACOSX_DEPLOYMENT_TARGET=inputs["macos_deployment"], CARGO_PROFILE_RELEASE_STRIP="none")
    run(["cargo", "build", "--locked", "--offline", "--release", "--jobs", "2",
         "--target", triple, "--target-dir", output_dir, "--manifest-path", transport / "Cargo.toml"],
        cwd=transport, env=env)
    run([sys.executable, CLIENT / "shared/Tests/run-transport-roundtrip.py",
         output_dir / triple / "release/libplank_transport.a"])


def dependencies(target):
    work = Path(os.environ["PLANK_NATIVE_WORK"])
    checks_only = os.environ.get("PLANK_VISION_CHECKS_ONLY") == "true"
    require(not checks_only or target == "macos", "Vision checks require the Mac SDK")
    recipe("deps", target)
    if target != "macos":
        return
    if checks_only:
        # Use independent output directories. Both failures block signing.
        with ThreadPoolExecutor(max_workers=1) as worker:
            transport = worker.submit(transport_check, work)
            shared_checks(work)
            transport.result()
        return

    shared_checks(work)
    run(["bash", CLIENT / "scripts/test-macos-native.sh", work / "mac-tests"])
    env = dict(os.environ, PLANK_RELAY_SODIUM_PREFIX=str(work / "install"))
    run(["bash", CLIENT / "scripts/test-macos-relay.sh", work / "relay-tests"], env=env)
    for name in ("zoom-policy", "zoom-input-integration", "finger-input", "automatic-image"):
        run([sys.executable, CLIENT / "ios-native/Tests" / f"run-{name}-checks.py",
             "--output", work / f"{name}-tests"])


def collect_symbols(archive, generated, name="PLANK"):
    executable = archive / "Products/Applications" / f"{name}.app" / name
    symbols = archive / "dSYMs" / f"{name}.app.dSYM"
    # CMake overrides DWARF_DSYM_FOLDER_PATH to its configuration directory.
    # Xcode therefore generates symbols but does not copy them into .xcarchive.
    if not symbols.exists():
        require(generated.is_dir(), "CMake did not generate the required crash symbols")
        symbols.parent.mkdir(exist_ok=True)
        shutil.copytree(generated, symbols)
    def uuids(path):
        return set(re.findall(r"UUID: ([A-Fa-f0-9-]+) \(([^)]+)\)", output(["dwarfdump", "--uuid", path])))
    expected = uuids(executable)
    require(expected and expected == uuids(symbols), "Archive crash-symbol UUID mismatch")


def record_artifact(receipt, artifact, executable):
    # Xcode archives and ad-hoc staging can both rewrite the binary produced
    # by the first compile. Identify the bytes in the downloadable bundle.
    receipt["compiled_executable_sha256"] = receipt["executable_sha256"]
    receipt["executable_sha256"] = sha(executable)
    receipt["artifact"] = artifact.name
    receipt["artifact_sha256"] = sha(artifact)


def build(target):
    inputs = settings()
    work = Path(os.environ["PLANK_NATIVE_WORK"])
    destination = Path(os.environ["PLANK_NATIVE_ARTIFACTS"])
    destination.mkdir()
    recipe("build", target)
    receipt = json.loads((work / "application.json").read_text())
    require(receipt["source_commit"] == os.environ["EXPECTED_SOURCE_SHA"],
            "Native build used an unexpected PLANK commit")
    require(receipt["version"] == os.environ["PLANK_NATIVE_VERSION"] == native_version(),
            "Native app version differs from the shared PLANK version")
    receipt.update(parent_commit=os.environ["EXPECTED_SOURCE_SHA"], inputs=inputs,
                   bundle_id=bundle_identifier(target))
    if target in ("device", "ios-device"):
        ipad = target == "ios-device"
        project = "PlankIPad" if ipad else "PlankVision"
        name = "PLANK iPad Pilot" if ipad else "PLANK"
        archive = work / f"{project}.xcarchive"
        env = dict(os.environ, CARGO_HOME=str(work / "cargo"), CARGO_NET_OFFLINE="true",
                   RUSTUP_TOOLCHAIN=inputs["toolchain"]["rust"], CARGO_PROFILE_RELEASE_STRIP="none")
        run(["xcodebuild", "-project", work / "app-build" / f"{project}.xcodeproj", "-scheme", project,
             "-configuration", "Release", "-destination", "generic/platform=" + ("iOS" if ipad else "visionOS"), "-archivePath", archive,
             "archive", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGN_IDENTITY=", "DEVELOPMENT_TEAM="], env=env)
        executable = archive / "Products/Applications" / f"{name}.app" / name
        require(executable.is_file(), "Archive application is absent")
        from build import verify_app_version, verify_video_backend
        verify_app_version(archive / "Products/Applications" / f"{name}.app/Info.plist",
                           receipt["version"], receipt["build_number"])
        verify_video_backend(executable)
        collect_symbols(archive, work / "app-build" / f"Release-{TARGETS[target][0]}" / f"{name}.app.dSYM", name)
        artifact = destination / f"{project}.xcarchive.tar.gz"
        with tarfile.open(artifact, "w:gz") as stream:
            stream.add(archive, arcname=archive.name)
    else:
        sdk = TARGETS[target][0]
        app = work / "app-build" / ("Release" if target == "macos" else "Release-" + sdk) / (
            "PLANK Native Pilot.app" if target == "macos" else
            "PLANK iPad Pilot.app" if target.startswith("ios-") else "PLANK.app")
        if target == "macos":
            library = (work / "app-build/transport" / inputs["toolchain"]["macos_deployment"] /
                       TARGETS[target][1] / "release/libplank_transport.a")
            run([sys.executable, CLIENT / "shared/Tests/run-transport-roundtrip.py", library])
            staged = work / "staged/PLANK Native Pilot.app"
            run([sys.executable, CLIENT / "scripts/stage-macos-native.py", "--app", app, "--output", staged,
                 "--opus-license", work / "source" / inputs["archives"]["opus"]["directory"] / "COPYING",
                 "--sodium-license", work / "source" / inputs["archives"]["sodium"]["directory"] / "LICENSE", "--identity", "-"])
            app = staged
        executable = app / "Contents/MacOS" / app.stem if target == "macos" else app / app.stem
        artifact = destination / f"plank-native-{target}-{os.environ['PLANK_NATIVE_VERSION']}-{os.environ['PLANK_BUILD_BRANCH']}-{os.environ['PLANK_NATIVE_BUILD']}-unsigned.zip"
        run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app, artifact])
    record_artifact(receipt, artifact, executable)
    (destination / "provenance.json").write_text(json.dumps(receipt, indent=2) + "\n")
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as stream:
        stream.write(f"### Native {target}\n\nUnsigned Release build and component tests passed. "
                     "No hardware acceptance or production release is implied.\n\n"
                     f"Parent `{receipt['parent_commit']}`; Client tree `{receipt['client_tree']}`.\n")


if __name__ == "__main__":
    if sys.argv[1:] == ["plan"]:
        scope = os.environ["PLANK_NATIVE_SCOPE"]
        if scope == "auto":
            event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
            scope = automatic_scope(event, os.environ["GITHUB_SHA"])
        platforms = build_platforms(scope)
        with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
            stream.write(f"platforms={json.dumps(platforms)}\n")
        sys.exit(0)
    try:
        runner()
        target = os.environ["PLANK_NATIVE_PLATFORM"]
        require(target in TARGETS, "Invalid target")
        {"context": context, "prepare": prepare, "dependencies": dependencies, "build": build}[sys.argv[1]](target)
    except (RuntimeError, subprocess.CalledProcessError, KeyError) as error:
        raise SystemExit(f"Native build stopped: {error}")
