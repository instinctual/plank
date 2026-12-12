"""Serve isolated PLANK-style test certificates to the native HTTP client."""
from contextlib import ExitStack
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import ssl
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread


def identity(directory, bits):
    cert = directory / f"{bits}.pem"
    key = directory / f"{bits}.key"
    subprocess.run(["openssl", "req", "-new", "-x509", "-nodes", "-newkey", f"rsa:{bits}",
                    "-sha256", "-days", "1", "-subj", "/CN=workstation.example",
                    "-keyout", key, "-out", cert], check=True, stderr=subprocess.PIPE)
    public = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"])
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_3
    context.load_cert_chain(cert, key)
    return context, hashlib.sha256(public).hexdigest()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.server.received.append((self.path, "Authorization" in self.headers))
        if self.path != "/serverinfo":
            self.send_error(404)
            return
        if self.server.mode == "redirect":
            self.send_response(302)
            self.send_header("Location", "/unexpected")
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/xml")
        self.end_headers()
        # No Content-Length. Enforce the limit during transfer, before XML parsing.
        padding = b" " * 65536 if self.server.mode == "large" else b""
        self.wfile.write(b'<root status_code="200"><PlankAuth>1</PlankAuth>' + padding + b'</root>')


def main(executable):
    with TemporaryDirectory() as folder, ExitStack() as stack:
        valid, pin = identity(Path(folder), 3072)
        weak, _ = identity(Path(folder), 2048)
        servers = []
        for mode in ("valid", "weak", "redirect", "large"):
            server = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Handler))
            server.mode, server.received = mode, []
            context = weak if mode == "weak" else valid
            server.socket = context.wrap_socket(server.socket, server_side=True)
            Thread(target=server.serve_forever, args=(0.05,), daemon=True).start()
            stack.callback(server.shutdown)
            servers.append(server)
        subprocess.run([executable, *(str(s.server_port) for s in servers), pin], check=True, timeout=30)
        for server, expected in zip(servers, (2, 0, 1, 1)):
            if server.received != [("/serverinfo", False)] * expected:
                raise RuntimeError(f"Unexpected pre-authentication HTTP request for {server.mode}")


if __name__ == "__main__":
    main(sys.argv[1])
