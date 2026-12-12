"""Single unsigned Xcode archive and provenance path for PLANK device applications."""
import hashlib
import re
import shutil
import subprocess
import tarfile


def archive_device(build, project, sdk, name, env):
    """Configure with CMake and compile directly into the deliverable."""
    platform = {"xros": "visionOS", "iphoneos": "iOS"}[sdk]
    archive = build.parent / f"{project}.xcarchive"
    require(not archive.exists(), "Use a fresh device archive path")
    subprocess.run(["xcodebuild", "-project", build / f"{project}.xcodeproj", "-scheme", project,
                    "-configuration", "Release", "-destination", "generic/platform=" + platform,
                    "-archivePath", archive, "archive", "CODE_SIGNING_ALLOWED=NO",
                    "CODE_SIGN_IDENTITY=", "DEVELOPMENT_TEAM="], env=env, check=True)
    app = archive / "Products/Applications" / f"{name}.app"
    require((app / name).is_file(), "Archive application is absent")
    collect_symbols(archive, build / f"Release-{sdk}" / f"{name}.app.dSYM", name)
    return app


def verify_unsigned(app):
    signature = subprocess.run(["codesign", "-dv", "--verbose=4", str(app)], capture_output=True, text=True)
    # Apple Silicon linkers may emit ad-hoc Mach-O signatures without using a
    # signing identity. Those are permitted; developer/distribution signing is not.
    require(signature.returncode != 0 or ("Signature=adhoc" in signature.stderr
            and "Authority=" not in signature.stderr), "Public build used a signing identity")
    require(not (app / "_CodeSignature").exists() and not (app / "Contents/_CodeSignature").exists(),
            "Public build unexpectedly has a signed resource envelope")


def package_archive(archive, destination):
    artifact = destination / (archive.name + ".tar.gz")
    with tarfile.open(artifact, "w:gz", compresslevel=3) as stream:
        stream.add(archive, arcname=archive.name)
    return artifact


def record_artifact(receipt, artifact, executable):
    if "executable_sha256" in receipt:
        receipt["compiled_executable_sha256"] = receipt["executable_sha256"]
    receipt.update(executable_sha256=sha(executable), artifact=artifact.name,
                   artifact_sha256=sha(artifact))


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def output(args):
    return subprocess.check_output([str(x) for x in args], text=True).strip()


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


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
