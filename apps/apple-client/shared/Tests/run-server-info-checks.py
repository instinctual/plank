"""Serve isolated PLANK-style test certificates to the native HTTP client."""
from contextlib import ExitStack
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import ssl
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
from urllib.parse import parse_qs, urlsplit


GREETER = "e43a94bd-52c4-4f83-b416-000000000001"
DESKTOP = "e43a94bd-52c4-4f83-b416-000000000002"
ACTIVE = "12345678-abcd-45ef-9567-123456789abc"
# Number of display preparations or launch attempts the client may issue.
MAC_TAKEOVERS = {"transfer": 2, "cancel": 1, "changed": 2, "denied": 2,
                 "no-consent": 1, "malformed": 1, "zero": 1, "missing-id": 1,
                 "wrong-conflict": 1, "trust-changed": 1, "busy-again": 2}
LINUX_TAKEOVERS = {"linux-transfer": 2, "linux-cancel": 1, "linux-no-consent": 1,
                   "linux-unsupported": 1, "linux-stale": 1, "linux-denied": 2}
MAC_FAILURES = {
    "negotiate-busy": ("negotiate", 503),
    "display-expired": ("display", 401),
    "display-conflict": ("display", 409),
    "launch-busy": ("launch", 503),
}


def openssl(*args):
    return subprocess.check_output(["openssl", *args], stderr=subprocess.PIPE)


def tls(cert, key):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_3
    context.load_cert_chain(cert, key)
    return context


def identity(directory, name, bits=3072):
    cert = directory / f"{name}.pem"
    key = directory / f"{name}.key"
    options = []
    if name == "machine":
        profile = directory / "machine.cnf"
        profile.write_text("[req]\ndistinguished_name=dn\n[dn]\n[ca]\n"
                           "basicConstraints=critical,CA:TRUE,pathlen:0\n"
                           "keyUsage=critical,digitalSignature,keyCertSign\nsubjectAltName=DNS:plank-host\n")
        options = ["-config", profile, "-extensions", "ca"]
    common_name = "PLANK Host Machine" if name == "machine" else "workstation.example"
    openssl("req", "-new", "-x509", "-nodes", "-newkey", f"rsa:{bits}", "-sha256", "-days", "1",
            "-subj", f"/CN={common_name}", "-keyout", key, "-out", cert, *options)
    public = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"])
    return tls(cert, key), hashlib.sha256(public).hexdigest()


def worker(directory, serial, dns="plank-host"):
    """Use the same direct authority → desktop profile as the Mac Host."""
    key, csr = directory / "worker.key", directory / "worker.csr"
    cert, profile = directory / "worker.pem", directory / "worker.cnf"
    profile.write_text("basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\n"
                       f"extendedKeyUsage=serverAuth\nsubjectAltName=DNS:{dns}\n")
    openssl("req", "-new", "-nodes", "-newkey", "rsa:3072", "-subj", "/CN=PLANK Host",
            "-keyout", key, "-out", csr)
    openssl("x509", "-req", "-in", csr, "-CA", directory / "machine.pem",
            "-CAkey", directory / "machine.key", "-set_serial", str(serial), "-days", "1",
            "-sha256", "-extfile", profile, "-out", cert)
    digest = hashlib.sha256(openssl("x509", "-in", cert, "-outform", "DER")).hexdigest()
    leaf_only = tls(cert, key)
    cert.write_bytes(cert.read_bytes() + (directory / "machine.pem").read_bytes())
    return tls(cert, key), digest, leaf_only


class Fixture(ThreadingHTTPServer):
    def get_request(self):
        connection, peer = super().get_request()
        return self.context.wrap_socket(connection, server_side=True), peer


class Handler(BaseHTTPRequestHandler):
    def handle(self):
        try:
            super().handle()
        except (ConnectionResetError, BrokenPipeError):
            # Rejected certificates and oversized replies can close a socket early.
            pass

    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urlsplit(self.path).path
        self.server.received.append((path, "Authorization" in self.headers))
        if self.server.mode in LINUX_TAKEOVERS and path == "/launch":
            query = parse_qs(urlsplit(self.path).query, keep_blank_values=True)
            attempts = sum(p == path for p, _ in self.server.received)
            if (self.headers.get("Authorization") != "Bearer fixture" or
                    query.get("plankTakeover") != (["1"] if attempts == 2 else None)):
                self.send_error(400)
                return
            if attempts == 2 and self.server.mode == "linux-transfer":
                self.serve_greeter(path)
                return
            reason = ("PLANK topology generation changed" if self.server.mode == "linux-stale"
                      else "PLANK workstation session is active")
            self.send_response(200)
            self.end_headers()
            self.wfile.write(f'<root status_code="409" status_message="{reason}"/>'.encode())
            return
        if self.server.mode.startswith("greeter-"):
            self.serve_greeter(path)
            return
        if self.server.next_context is not None:
            self.server.context = self.server.next_context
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
        features = b""
        if self.server.mode in ("handoff", "mac-resume") or self.server.mode in MAC_FAILURES or self.server.mode in MAC_TAKEOVERS:
            features += b"<PlankFeatureFlags>7897201</PlankFeatureFlags>"
        if self.server.mode in ("handoff", "mac-resume", "linux-resume") or self.server.mode in MAC_FAILURES or self.server.mode in MAC_TAKEOVERS:
            features += b"<PlankSleepResume>1</PlankSleepResume>"
        self.wfile.write(b'<root status_code="200"><PlankAuth>1</PlankAuth>' + features + padding + b'</root>')

    def serve_greeter(self, path):
        # Only record request paths and the presence of an authorization header.
        if path == "/plank/topology":
            # The first worker has already applied the two-display layout.
            # Its replacement cannot accept a token from the previous process.
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'<root status_code="401"/>')
            return
        elif path == "/launch":
            fields = dict(PlankTransportPort=1234, PlankTransportToken="a" * 64,
                          PlankTransportCertificateSha256=self.server.digest.upper(),
                          PlankWorkerInstance=GREETER, PlankQuicUdpPayloadMtu=1344,
                          PlankEncodingMode="hevc-10-444-nvenc", PlankCaptureSource="nvfbc",
                          PlankEncoderBackend="nvenc-direct")
        elif path == "/serverinfo":
            count = sum(p == path for p, _ in self.server.received)
            if count == 3:
                self.send_error(503)
                return
            fields = dict(uniqueid="fixture", PlankAuth=1, PlankFeatureFlags=0x70000,
                          PlankEncoderBackends="" if count == 4 else "nvenc-direct",
                          PlankWorkerInstance=GREETER if count < 4 else DESKTOP)
            if count == 5 and self.server.mode == "greeter-rotated":
                # Same trusted machine key, new leaf between the probe and PAM.
                self.server.context = self.server.next_context
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/xml")
        self.end_headers()
        elements = "".join(f"<{k}>{v}</{k}>" for k, v in fields.items())
        self.wfile.write(f'<root status_code="200">{elements}</root>'.encode())

    def do_POST(self):
        self.server.received.append((self.path, "Authorization" in self.headers))
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path in ("/plank/negotiate", "/plank/display", "/plank/launch"):
            if self.headers.get("Authorization") != "Bearer fixture":
                self.send_error(403)
                return
            failure = MAC_FAILURES.get(self.server.mode)
            if failure and self.path == "/plank/" + failure[0]:
                self.send_error(failure[1])
                return
        if self.path == "/plank/auth/wake":
            fields = json.loads(body)
            if (set(fields) != {"version", "ticket", "verifier"} or fields["version"] != 1 or
                    len(fields["ticket"]) != (44 if self.server.mode == "mac-resume" else 64) or
                    len(fields["verifier"]) != 64):
                self.send_error(400)
                return
            attempt = len(self.server.received) - 1
            if attempt == 1:
                self.send_error(503)
                return
            token = "A" * 43 + "=" if self.server.mode == "mac-resume" else "b" * 64
            reply = ({"state": "busy"} if attempt == 2 else
                     {"state": "authenticated", "session_token": token})
        elif self.path == "/plank/negotiate":
            reply = json.loads(body)
            reply["features"] = {key: offers[0] for key, offers in reply["features"].items()}
            reply["launch_schema"] = 7
        elif self.path == "/plank/display":
            display = json.loads(body)
            if display["width"] != 1920 or display["height"] != 1080:
                self.send_error(400)
                return
            if self.server.mode == "handoff" and sum(p == self.path for p, _ in self.server.received) == 1:
                self.send_error(503)
                return
            if self.server.mode in MAC_TAKEOVERS:
                attempt = sum(p == self.path for p, _ in self.server.received)
                expected = {"schema_version": 3, "width": 1920, "height": 1080, "scale": 1,
                            "encoding_mode": "hevc-10-444-videotoolbox"}
                if attempt == 2:
                    expected["takeover_session_id"] = ACTIVE
                if display != expected:
                    self.send_error(400)
                    return
                mode = self.server.mode
                if attempt == 1 or mode != "transfer":
                    conflict = {"state": "conflict", "error": "session_active", "session_id": ACTIVE}
                    if mode == "malformed":
                        conflict["session_id"] = ACTIVE.upper()
                    elif mode == "zero":
                        conflict["session_id"] = "00000000-0000-0000-0000-000000000000"
                    elif mode == "missing-id":
                        del conflict["session_id"]
                    elif mode == "wrong-conflict":
                        conflict["error"] = "display_changed"
                    elif attempt == 2 and mode == "changed":
                        conflict = {"state": "denied", "error": "session_changed"}
                    elif attempt == 2 and mode == "busy-again":
                        conflict["session_id"] = DESKTOP
                    self.send_response(403 if mode == "denied" and attempt == 2 else 409)
                    self.send_header("Content-Type", "application/json")
                    self.end_headers()
                    self.wfile.write(json.dumps(conflict).encode())
                    return
            self.server.capture = {
                "id": "screen", "width": 1920, "height": 1080,
                "logical_bounds": {"x": 0, "y": 0, "width": 1920, "height": 1080},
                "encoding_profile": {"capture_source": "screencapturekit", "encoder_backend": "videotoolbox",
                    "encoding_mode": "hevc-10-444-videotoolbox", "codec": "hevc", "profile": "rext", "bit_depth": 10,
                    "chroma": "4:4:4", "matrix": "bt709", "range": "full", "rgb_identity": False,
                    "primaries": "bt709", "transfer": "srgb"}}
            reply = {"schema_version": 13, "feature_flags": 7897201, "capture": self.server.capture,
                     "generation": "01020304-1111-4444-8888-000000000001"}
        elif self.path == "/plank/launch":
            reply = json.loads(body)
            if reply["max_udp_payload_size"] != 1344 or len(reply.pop("sleep_resume_v1", "")) != 64:
                self.send_error(400)
                return
            reply.update(state="connecting", udp_port=self.server.server_port,
                         capture=self.server.capture, transport_token="A" * 43 + "=", wake_ticket="B" * 42 + "A=")
        elif self.path == "/plank/auth/start":
            reply = {"state": "challenge", "conversation_id": "fixture", "messages": [{"style": 1}]}
            self.server.context = self.server.after_username
        else:
            reply = {"state": "authenticated", "session_token": "fixture"}
            if self.server.mode.startswith("greeter-"):
                launched = any(path == "/launch" for path, _ in self.server.received)
                reply["desktop_stage"] = "user" if launched else "greeter"
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(reply).encode())


def main(executable):
    with TemporaryDirectory() as folder, ExitStack() as stack:
        directory = Path(folder)
        valid, pin = identity(directory, "linux")
        weak, _ = identity(directory, "weak", bits=2048)
        machine, machine_pin = identity(directory, "machine")
        first, first_leaf, missing = worker(directory, 1)
        second, leaf, _ = worker(directory, 2)
        wrong, _, _ = worker(directory, 3, dns="unrelated.example")
        info, start, answer = "/serverinfo", "/plank/auth/start", "/plank/auth/respond"
        resume = [info] + ["/plank/auth/wake"] * 3
        login = [info, start, answer, "/plank/topology", start, answer, "/launch", info, info, info, info]
        # Each transition uses a single bookmark and port, including the
        # change between two credentials. Record only paths, never bodies.
        scenarios = [
            ("valid", valid, None, None, [info, info]),
            ("weak", weak, None, None, []),
            ("redirect", valid, None, None, [info]),
            ("large", valid, None, None, [info]),
            ("handoff", machine, first, second, [info, start, answer]),
            *((mode, machine, first, second, [info, start, answer]) for mode in MAC_FAILURES),
            *((mode, machine, first, second, [info, start, answer]) for mode in MAC_TAKEOVERS),
            *((mode, first, None, first, [info, start, answer] + ["/launch"] * count)
              for mode, count in LINUX_TAKEOVERS.items()),
            ("missing", missing, None, None, []),
            ("wrong", wrong, None, None, []),
            ("swapped", valid, valid, machine, [info, start]),
            ("linux-resume", valid, None, None, resume),
            ("mac-resume", first, second, None, resume),
            ("changed-resume", valid, machine, None, [info]),
            ("greeter-ok", first, None, first, login + [start, answer]),
            ("greeter-rotated", first, second, first, login),
        ]
        servers = []
        for mode, initial, next_context, after_username, paths in scenarios:
            server = stack.enter_context(Fixture(("127.0.0.1", 0), Handler))
            server.mode, server.received = mode, []
            server.context, server.next_context, server.after_username = initial, next_context, after_username
            server.digest = first_leaf
            server.expected = [(path, path in ("/plank/topology", "/launch")) for path in paths]
            if mode == "handoff":
                server.expected += [("/plank/" + operation, True)
                                    for operation in ("negotiate", "display", "display", "launch")]
            if mode in MAC_TAKEOVERS:
                server.expected += [("/plank/negotiate", True)]
                server.expected += [("/plank/display", True)] * MAC_TAKEOVERS[mode]
                if mode == "transfer":
                    server.expected.append(("/plank/launch", True))
            if mode in MAC_FAILURES:
                for operation in ("negotiate", "display", "launch"):
                    server.expected.append(("/plank/" + operation, True))
                    if operation == MAC_FAILURES[mode][0]:
                        break
            Thread(target=server.serve_forever, args=(0.05,), daemon=True).start()
            stack.callback(server.shutdown)
            servers.append(server)
        ports = {s.mode: s.server_port for s in servers}
        subprocess.run([executable, json.dumps(ports), pin, machine_pin, leaf], check=True, timeout=45)
        for server in servers:
            if server.received != server.expected:
                raise RuntimeError(f"Unexpected HTTP request for {server.mode}")


if __name__ == "__main__":
    main(sys.argv[1])
