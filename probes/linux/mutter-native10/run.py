#!/usr/bin/env python3
"""Exercise an isolated Mutter instance. An existing display is never a target."""
import argparse
from contextlib import ExitStack
import os
from pathlib import Path
import secrets
import select
import signal
import socket
import struct
import subprocess
import sys
import tempfile


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def start_xvfb(stack, env, width, height):
    # A wildcard display field lets Xvfb allocate an unused display number.
    def field(value):
        return struct.pack(">H", len(value)) + value
    authority = Path(env["HOME"]) / "Xauthority"
    authority.write_bytes(struct.pack(">H", 65535) + field(b"") + field(b"") +
                          field(b"MIT-MAGIC-COOKIE-1") + field(secrets.token_bytes(16)))
    env["XAUTHORITY"] = str(authority)
    read_fd, write_fd = os.pipe()
    try:
        process = subprocess.Popen(["Xvfb", "-displayfd", str(write_fd), "-screen", "0",
                                    f"{width}x{height}x30", "-nolisten", "tcp", "-noreset",
                                    "-auth", str(authority)], env=env, pass_fds=(write_fd,))
        stack.callback(stop, process)
    finally:
        os.close(write_fd)
    with os.fdopen(read_fd, "rb") as pipe:
        if not select.select([pipe], [], [], 10)[0]:
            raise RuntimeError("private Xvfb startup timed out")
        display = pipe.readline(32).strip()
        if not display.isdigit():
            raise RuntimeError("private Xvfb did not start")
        env["DISPLAY"] = ":" + display.decode("ascii")


def run(args):
    out = Path(__file__).resolve().parent
    env = os.environ.copy()
    with ExitStack() as stack:
        if args.backend == "xvfb":
            start_xvfb(stack, env, args.width, args.height)
            backend = ["--x11"]
        else:
            backend = ["--headless", "--wayland", "--no-x11",
                       "--virtual-monitor", f"{args.width}x{args.height}@60"]
        sender, receiver = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        stack.callback(sender.close)
        stack.callback(receiver.close)
        env.update(PLANK_PROBE_WIDTH=str(args.width), PLANK_PROBE_HEIGHT=str(args.height),
                   PLANK_PROBE_SCENE=args.scene)
        shared = ()
        if args.mode == "fixture":
            fd = os.memfd_create("native10-synthetic-pixels")
            stack.callback(os.close, fd)
            os.ftruncate(fd, args.width * args.height * 4)
            env["PLANK_PROBE_PIXELS"] = str(fd)
            shared = (fd,)
        producer = subprocess.Popen(["mutter", "--sm-disable", *backend,
                                     f"--mutter-plugin={out / (args.mode + '.so')}"],
                                    env={**env, "PLANK_PROBE_PEER": str(sender.fileno())},
                                    pass_fds=(sender.fileno(), *shared))
        stack.callback(stop, producer)
        sender.close()
        consumer = subprocess.Popen([str(out / ("verify-" + args.mode)), str(args.width),
                                     str(args.height), str(args.frames), args.scene, str(args.hold_ms)],
                                    env={**env, "PLANK_PROBE_PEER": str(receiver.fileno())},
                                    pass_fds=(receiver.fileno(), *shared))
        stack.callback(stop, consumer)
        receiver.close()
        if consumer.wait(timeout=15 + args.frames / 5) != 0:
            raise RuntimeError("frame verification failed")
        if producer.wait(timeout=5) != 0:
            raise RuntimeError("compositor cleanup failed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend", choices=["xvfb", "headless"], required=True)
    parser.add_argument("--mode", choices=["fixture", "cuda"], required=True)
    parser.add_argument("--scene", choices=["full", "overlap"], default="full")
    parser.add_argument("--width", type=int, default=1024)
    parser.add_argument("--height", type=int, default=192)
    parser.add_argument("--frames", type=int, default=12)
    parser.add_argument("--hold-ms", type=int, default=100)
    parser.add_argument("--private-bus", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if not (1024 <= args.width <= 5120 and 64 <= args.height <= 2160 and
            args.width % 4 == args.height % 4 == 0 and 4 <= args.frames <= 36000 and
            0 <= args.hold_ms <= 2000):
        parser.error("invalid fixture geometry, frame count or hold duration")
    if args.private_bus:
        if "DISPLAY" in os.environ or "WAYLAND_DISPLAY" in os.environ:
            parser.error("expected an isolated display environment")
        run(args)
        return
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="plank-mutter-probe-") as temp:
        env = {k: v for k, v in os.environ.items() if k not in (
            "DISPLAY", "XAUTHORITY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS",
            "DBUS_STARTER_ADDRESS", "SESSION_MANAGER", "XDG_SESSION_ID")}
        env.update(HOME=temp, XDG_RUNTIME_DIR=temp, XDG_CONFIG_HOME=temp + "/config",
                   XDG_DATA_HOME=temp + "/data", XDG_CACHE_HOME=temp + "/cache",
                   GSETTINGS_BACKEND="memory", GIO_USE_VFS="local", NO_AT_BRIDGE="1")
        child = subprocess.Popen(["dbus-run-session", "--", sys.executable, __file__,
                                  *sys.argv[1:], "--private-bus"], env=env, start_new_session=True)
        try:
            return child.wait()
        finally:
            if child.poll() is None:
                os.killpg(child.pid, signal.SIGTERM)
                stop(child)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        sys.exit(str(exc))
