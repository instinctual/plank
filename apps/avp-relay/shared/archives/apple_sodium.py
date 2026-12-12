"""Apple static libsodium recipe shared by the native clients and Relay Setup."""
import os
from pathlib import Path
import subprocess
import sys


def install(source, build, prefix, jobs, sdk, flags, env, disable_asm, prefix_flags=""):
    build.mkdir()
    compiler = subprocess.check_output(["xcrun", "--sdk", sdk, "--find", "clang"], text=True).strip()
    env = dict(env, CC=compiler, CFLAGS=f"-O2 {flags} {prefix_flags}".strip(), LDFLAGS=flags)
    args = [source / "configure", "--host=aarch64-apple-darwin", f"--prefix={prefix}",
            "--disable-shared", "--enable-static"]
    if disable_asm:
        args.append("--disable-asm")
    for command in (args, ["make", f"-j{jobs}"], ["make", "install"]):
        subprocess.run(command, cwd=build, env=env, check=True)


if __name__ == "__main__":
    folder, jobs, sdk, target, sysroot = sys.argv[1:]
    root = Path(folder)
    install(root / "source", root / "objects", root / "install", jobs, sdk,
            f"-target {target} -isysroot {sysroot}", os.environ, disable_asm=True)
