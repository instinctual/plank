"""Inputs to the installed Apple libraries. Application packaging is independent."""
import os
from pathlib import Path
import subprocess

import apple_sodium


def clean_environment():
    env = dict(os.environ)
    for name in ("SDKROOT", "MACOSX_DEPLOYMENT_TARGET", "XROS_DEPLOYMENT_TARGET", "IPHONEOS_DEPLOYMENT_TARGET",
                 "CC", "CXX", "CFLAGS", "CPPFLAGS", "LDFLAGS", "LIBRARY_PATH",
                 "CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "PKG_CONFIG_PATH",
                 "RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "RUSTC", "RUSTC_WRAPPER",
                 "RUSTC_WORKSPACE_WRAPPER", "CARGO_BUILD_TARGET", "CARGO_NET_OFFLINE"):
        env.pop(name, None)
    return env


def install(inputs, args, sdk, minimum, flags, env):
    def run(command):
        subprocess.run([str(x) for x in command], check=True, env=env)

    build = args.work / "dependencies-build"
    prefix = args.work / "install"
    prefix_flags = f"-ffile-prefix-map={args.work}=/build/apple-native -ffile-prefix-map={Path.home()}=/build/user"
    build.mkdir()
    prefix.mkdir()
    opus = args.work / "source" / inputs["archives"]["opus"]["directory"]
    opus_build = build / "opus"
    cmake_args = ["cmake", "-S", opus, "-B", opus_build, "-G", "Ninja",
                  "-DCMAKE_BUILD_TYPE=Release", f"-DCMAKE_INSTALL_PREFIX={prefix}",
                  "-DCMAKE_OSX_ARCHITECTURES=arm64", f"-DCMAKE_OSX_SYSROOT={sdk}",
                  f"-DCMAKE_OSX_DEPLOYMENT_TARGET={minimum}", f"-DCMAKE_C_FLAGS={prefix_flags}"]
    if args.platform != "macos":
        cmake_args += ["-DCMAKE_SYSTEM_NAME=" + ("iOS" if args.platform.startswith("ios-") else "visionOS")]
    cmake_args += [f"-D{name}=OFF" for name in ("OPUS_BUILD_SHARED_LIBRARY", "OPUS_BUILD_PROGRAMS",
                  "OPUS_BUILD_TESTING", "OPUS_DRED", "OPUS_OSCE", "OPUS_CUSTOM_MODES", "OPUS_FIXED_POINT")]
    run(cmake_args + ["-DOPUS_ENABLE_FLOAT_API=ON"])
    run(["cmake", "--build", opus_build, "--parallel", args.jobs])
    run(["cmake", "--install", opus_build])
    sodium = args.work / "source" / inputs["archives"]["sodium"]["directory"]
    apple_sodium.install(sodium, build / "sodium", prefix, args.jobs, sdk, flags, env,
                         disable_asm=args.platform == "macos", prefix_flags=prefix_flags)
