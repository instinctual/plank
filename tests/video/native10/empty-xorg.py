"""Check the reserved-display guard using an X server created solely for this test."""
import ctypes as c
from contextlib import ExitStack
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main(out):
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location("native10_runner", out / "run.py")
    runner = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(runner)
    with tempfile.TemporaryDirectory() as home, ExitStack() as stack:
        env = {**os.environ, "HOME": home}
        runner.start_xvfb(stack, env, 1024, 192)
        guard = [str(out / "x11-scene"), "--check-empty"]
        subprocess.run(guard, env=env, check=True)
        # Operate on this private server only.
        os.environ["XAUTHORITY"] = env["XAUTHORITY"]
        lib = c.CDLL("libX11.so.6")
        def function(name, result, *arguments):
            fn = getattr(lib, name)
            fn.restype, fn.argtypes = result, arguments
            return fn
        display = function("XOpenDisplay", c.c_void_p, c.c_char_p)(env["DISPLAY"].encode())
        assert display
        stack.callback(function("XCloseDisplay", c.c_int, c.c_void_p), display)
        root = function("XDefaultRootWindow", c.c_ulong, c.c_void_p)(display)
        window = function("XCreateSimpleWindow", c.c_ulong, c.c_void_p, c.c_ulong, c.c_int,
                          c.c_int, c.c_uint, c.c_uint, c.c_uint, c.c_ulong, c.c_ulong)(
                              display, root, 0, 0, 50, 50, 0, 0, 0)
        sync = function("XSync", c.c_int, c.c_void_p, c.c_int)
        def rejected():
            sync(display, 0)
            if subprocess.run(guard, env=env).returncode != 1:
                raise RuntimeError("guard accepted an occupied display")
        function("XMapWindow", c.c_int, c.c_void_p, c.c_ulong)(display, window)
        rejected()
        function("XUnmapWindow", c.c_int, c.c_void_p, c.c_ulong)(display, window)
        owner = function("XSetSelectionOwner", c.c_int, c.c_void_p, c.c_ulong, c.c_ulong, c.c_ulong)
        atom = function("XInternAtom", c.c_ulong, c.c_void_p, c.c_char_p, c.c_int)
        for name in (b"WM_S0", b"_NET_WM_CM_S0"):
            selection = atom(display, name, 0)
            owner(display, selection, window, 0)
            rejected()
            owner(display, selection, 0, 0)
        sync(display, 0)
        subprocess.run(guard, env=env, check=True)
        subprocess.run([sys.executable, str(out / "run.py"), "--backend", "xorg",
                        "--xorg-display", env["DISPLAY"], "--xorg-authority", env["XAUTHORITY"],
                        "--mode", "fixture", "--scene", "x11-overlap", "--frames", "12"], env=env, check=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
