"""Exercise the actual Rust archive and Apple C bridge used by the native pilots."""
import hashlib
from pathlib import Path
import socket
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BRIDGE = HERE.parent / "Bridge"


def main(archive):
    with tempfile.TemporaryDirectory(prefix="plank-apple-transport-") as directory:
        scratch = Path(directory)
        binary = scratch / "roundtrip"
        subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-std=c11", "-D_DARWIN_C_SOURCE",
                        "-DPLANK_NATIVE_TRANSPORT=1", "-I", BRIDGE,
                        "-I", ROOT / "protocol/plank-transport/include", HERE / "transport-roundtrip.c",
                        BRIDGE / "PlankTransportBridge.c", BRIDGE / "PlankAddress.c", BRIDGE / "PlankRawHidFrame.c",
                        archive, "-framework", "Security", "-framework", "CoreFoundation",
                        "-framework", "SystemConfiguration", "-o", binary], check=True)
        config = scratch / "certificate.cnf"
        config.write_text((ROOT / "probes/macos/loopback-cert.cnf").read_text().replace("localhost", "plank"))
        certificate, key = scratch / "cert.pem", scratch / "key.pem"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                        "-config", config, "-keyout", key, "-out", certificate],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        der = subprocess.check_output(["openssl", "x509", "-in", certificate, "-outform", "DER"])
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        subprocess.run([binary, str(port), certificate, key, hashlib.sha256(der).hexdigest()],
                       check=True, timeout=40)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
