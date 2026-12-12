#!/usr/bin/env python3
"""Real TLS/QUIC and Host runtime; synthetic displays/input, no installed service."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import select
import subprocess
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('fixture', ROOT / 'tests/auth/macos-https-auth.py')
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


class Host:
    def __init__(self, binary, directory, mode, port):
        self.directory = Path(directory)
        self.cert = self.directory / 'cert.pem'
        self.marker = self.directory / 'display-retiring'
        self.marker.unlink(missing_ok=True)
        self.errors = tempfile.TemporaryFile(mode='w+')
        self.process = subprocess.Popen([binary, directory, 'display-lease'],
            env={**os.environ, 'PLANK_TEST_DISPLAY_TRANSACTION': mode, 'PLANK_TEST_DISPLAY_RETIREMENT': '1',
                 'PLANK_TEST_LISTEN_PORT': str(port)},
            stdout=subprocess.PIPE, stderr=self.errors, text=True)
        assert select.select([self.process.stdout], [], [], 7)[0], 'synthetic Host did not start'
        line = self.process.stdout.readline()
        match = re.search(r'macos_https_auth_ready port=(\d+)', line)
        assert match, line
        self.port = int(match[1])

    def post(self, value, token, path):
        body = json.dumps(value).encode()
        raw = (f'POST {path} HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n'
            f'Authorization: Bearer {token}\r\nContent-Length: {len(body)}\r\n\r\n').encode() + body
        return fixture.request(self.cert, self.port, {}, raw=raw)

    def auth(self):
        return fixture.authenticate(self.cert, self.port, 'synthetic', 'test')

    def prepare(self, token, width=3840, height=2160, **extra):
        return self.post(dict(schema_version=3, width=width, height=height, scale=1,
            encoding_mode='hevc-10-420-videotoolbox', **extra), token, '/plank/display')

    def launch(self, token, topology):
        status, stream = self.post(fixture.media_launch(topology), token, '/plank/launch')
        assert status == 200, (status, stream)
        return stream

    def alive(self):
        assert self.process.poll() is None and not self.marker.exists(), 'retired a surviving/replacement lease'

    def wait_for_restoration(self):
        marker = self.directory / 'display-restoring'
        deadline = time.monotonic() + 3
        while not marker.exists():
            assert time.monotonic() < deadline, 'worker never entered display restoration'
            time.sleep(.01)

    def denied_after_retirement(self, request):
        try:
            status, _ = request()
        except AssertionError as error:
            # Normal immediate drain may close TLS before an HTTP response.
            assert str(error) == 'TLS response ended before its complete Content-Length body', error
        else:
            assert status != 200, 'retiring owner admitted another lease'

    def retired(self):
        try:
            assert self.process.wait(timeout=5) == 0, 'Host retirement did not drain normally'
        except subprocess.TimeoutExpired as error:
            raise AssertionError('ended display lease left its owner alive') from error
        output = self.process.stdout.read()
        assert output.count('macos_display_owner_retiring=1') == 1, output
        assert output.count('macos_host_runtime_drained=1') == 1, output
        assert output.index('macos_display_released') < output.index('macos_display_owner_retiring=1'), output
        assert 'display_lock_held' not in output, output

    def close(self):
        if self.process.poll() is None:
            self.process.terminate()  # Only this fixture's synthetic loopback child.
            self.process.wait(timeout=10)
        self.process.stdout.close()
        self.errors.close()


@contextmanager
def host(binary, directory, mode='lock', port=0):
    owner = Host(binary, directory, mode, port)
    try:
        yield owner
    except BaseException:
        # A deliberately stalled graphical queue cannot process SIGTERM.
        owner.process.kill()
        owner.process.wait(timeout=5)
        owner.errors.seek(0)
        print(owner.errors.read()[-8000:], flush=True)
        raise
    finally:
        owner.close()


def receive(receiver, directory, stream):
    fingerprint = hashlib.sha256(Path(directory, 'cert.der').read_bytes()).hexdigest()
    result = subprocess.run([receiver, fingerprint, '--no-media'], input=json.dumps(stream).encode(),
        capture_output=True, timeout=15)
    assert result.returncode == 0, result.stderr.decode(errors='replace')


def disconnect_and_new_owner(server, receiver):
    with tempfile.TemporaryDirectory(prefix='plank-display-retirement-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory) as owner:
            token, _ = owner.auth()
            owner.alive()  # Discovery/authentication alone does not create a display lifetime.
            status, topology = owner.prepare(token)
            assert status == 200
            stream = owner.launch(token, topology)
            stale_token, _ = owner.auth()
            receive(receiver, directory, stream)
            deadline = time.monotonic() + 3
            while not owner.marker.exists():
                assert time.monotonic() < deadline, 'ended display lease left its owner alive'
                time.sleep(.01)
            owner.denied_after_retirement(lambda: owner.prepare(stale_token))
            owner.denied_after_retirement(lambda: owner.post(fixture.media_launch(topology), stale_token, '/plank/launch'))
            owner.retired()
        # Same certificate/identity, entirely new worker and auth registry.
        with host(server, directory) as owner:
            assert owner.prepare(stale_token)[0] == 401
            token, _ = owner.auth()
            status, topology = owner.prepare(token)
            assert status == 200
            receive(receiver, directory, owner.launch(token, topology))
            owner.retired()
    print('display_retirement_disconnect_admission_and_fresh_auth=PASS', flush=True)


def failed_setup(server, receiver):
    with tempfile.TemporaryDirectory(prefix='plank-display-retirement-failed-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory, 'retry') as owner:
            token, _ = owner.auth()
            assert owner.prepare(token)[0] == 503
            owner.alive()
            # No second credentials or artificial retirement delay: retry the
            # exact request with the original setup token, then stream normally.
            status, topology = owner.prepare(token)
            assert status == 200
            receive(receiver, directory, owner.launch(token, topology))
            owner.retired()
    print('display_retirement_failed_setup_same_auth_retry=PASS', flush=True)


def headless_reconnect(server, receiver):
    with tempfile.TemporaryDirectory(prefix='plank-display-headless-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory, 'headless') as owner:
            for _ in range(2):
                # authenticate explicitly reads topology before /display, as
                # the Desktop Client does. The sole output survives disconnect.
                token, _ = owner.auth()
                status, topology = owner.prepare(token)
                assert status == 200
                receive(receiver, directory, owner.launch(token, topology))
                time.sleep(.5)
                owner.alive()
    print('display_retirement_headless_topology_first_reconnect=PASS', flush=True)


def late_restoration(server, receiver):
    with tempfile.TemporaryDirectory(prefix='plank-display-late-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory, 'late') as owner:
            token, _ = owner.auth()
            status, topology = owner.prepare(token)
            assert status == 200
            stream = owner.launch(token, topology)
            setup_token, _ = owner.auth()
            receive(receiver, directory, stream)
            owner.wait_for_restoration()
            # The production wait times out at seven seconds. Until the late
            # success at nine seconds, no new request can replace its ownership.
            time.sleep(7.25)
            owner.alive()
            assert owner.prepare(setup_token)[0] == 503
            assert owner.post(fixture.media_launch(topology), setup_token, '/plank/launch')[0] != 200
            owner.retired()
    print('display_retirement_late_success_excludes_new_request_and_retires_once=PASS', flush=True)


def stalled_restoration(server, receiver):
    with tempfile.TemporaryDirectory(prefix='plank-display-stalled-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory, 'stalled') as owner:
            token, _ = owner.auth()
            status, topology = owner.prepare(token)
            assert status == 200
            stream = owner.launch(token, topology)
            setup_token, _ = owner.auth()
            receive(receiver, directory, stream)
            owner.wait_for_restoration()
            time.sleep(7.25)
            owner.alive()
            assert owner.prepare(setup_token)[0] == 503
            assert owner.process.wait(timeout=30) == os.EX_TEMPFAIL, 'stalled owner must exit as a failure'
            assert not owner.marker.exists(), 'stalled owner reported planned retirement'
            port = owner.port
        # Reuse the same listener address and machine identity after the old
        # process exits. Its unused setup token cannot authorize the new worker.
        with host(server, directory, port=port) as replacement:
            assert replacement.port == port
            assert replacement.prepare(setup_token)[0] == 401
            token, _ = replacement.auth()
            status, topology = replacement.prepare(token)
            assert status == 200
            receive(receiver, directory, replacement.launch(token, topology))
            replacement.retired()
    print('display_retirement_stalled_graphical_queue_exits_and_same_port_reconnects=PASS', flush=True)


def abandoned_failure(server):
    with tempfile.TemporaryDirectory(prefix='plank-display-abandoned-failure-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory, 'retry') as owner:
            token, _ = owner.auth()
            assert owner.prepare(token)[0] == 503
            owner.alive()
            time.sleep(58)
            owner.alive()
            owner.retired()
    print('display_retirement_failed_setup_abandoned_60_seconds=PASS', flush=True)


def abandoned_replacement(server):
    with tempfile.TemporaryDirectory(prefix='plank-display-retirement-abandoned-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory) as owner:
            token, _ = owner.auth()
            assert owner.prepare(token)[0] == 200
            first = time.monotonic()
            time.sleep(4)
            assert owner.prepare(token, 3420, 2214)[0] == 200
            # The old preparation's actual 60-second timer must not release
            # the replacement. No accelerated production clock/test branch.
            time.sleep(max(0, first + 61 - time.monotonic()))
            owner.alive()
            _, topology = owner.auth()
            assert topology['capture']['width'] == 3420
            owner.retired()  # The replacement's own 60-second timer expires.
    print('display_retirement_abandoned_and_stale_generation=PASS', flush=True)


def active_and_takeover(server, receiver):
    with tempfile.TemporaryDirectory(prefix='plank-display-retirement-active-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory) as owner:
            token, _ = owner.auth()
            status, topology = owner.prepare(token)
            assert status == 200
            time.sleep(44)
            # Launch just before the preparation deadline. A real surviving
            # stream remains owned while the user is away from the Client UI.
            token, topology = owner.auth()
            stream = owner.launch(token, topology)
            fingerprint = hashlib.sha256(Path(directory, 'cert.der').read_bytes()).hexdigest()
            old = subprocess.Popen([receiver, fingerprint, '--wait-takeover'],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            try:
                old.stdin.write(json.dumps(stream).encode())
                old.stdin.close()
                assert select.select([old.stdout], [], [], 7)[0]
                assert old.stdout.readline() == b'takeover_receiver_ready=1\n'
                time.sleep(20)
                owner.alive()
                assert old.poll() is None, 'surviving stream stopped while Client UI was absent'
                token, _ = owner.auth()
                status, conflict = owner.prepare(token, 1920, 1080)
                assert status == 409 and conflict['error'] == 'session_active'
                assert owner.prepare(token, takeover_session_id=str(uuid.uuid4()))[0] == 409
                token, _ = owner.auth()
                status, topology = owner.prepare(token, 1920, 1080, takeover_session_id=conflict['session_id'])
                assert status == 200
                assert old.wait(timeout=7) == 0
                assert old.stdout.read() == b'takeover_receiver_terminal=1\n'
                owner.alive()  # Old stream's didStop must not retire the new lease.
                receive(receiver, directory, owner.launch(token, topology))
                owner.retired()
            finally:
                if old.poll() is None:
                    old.terminate()  # Only our synthetic receiver child.
                    old.wait(timeout=5)
                old.stdout.close()
                old.stderr.close()
    print('display_retirement_surviving_stream_and_takeover=PASS', flush=True)


def resume_after_transport_loss(server, receiver):
    """Only the synthetic client disappears. The Host must see a real QUIC timeout."""
    with tempfile.TemporaryDirectory(prefix='plank-wake-') as directory:
        fixture.create_identity(directory, ROOT / 'probes/macos/https-cert.cnf')
        with host(server, directory) as owner:
            token, _ = owner.auth()
            status, topology = owner.prepare(token)
            assert status == 200
            proof = os.urandom(32).hex()
            request = fixture.media_launch(topology)
            request['features']['video_details'] = None
            request['sleep_resume_v1'] = hashlib.sha256(proof.encode()).hexdigest()
            status, stream = owner.post(request, token, '/plank/launch')
            assert status == 200 and 'wake_ticket' in stream
            fingerprint = hashlib.sha256(Path(directory, 'cert.der').read_bytes()).hexdigest()
            with subprocess.Popen([receiver, fingerprint, '--wait-takeover'],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as current:
                try:
                    current.stdin.write(json.dumps(stream).encode())
                    current.stdin.close()
                    assert select.select([current.stdout], [], [], 7)[0]
                    assert current.stdout.readline() == b'takeover_receiver_ready=1\n'
                    time.sleep(.5)
                finally:
                    if current.poll() is None:
                        current.kill()
                    current.wait(timeout=5)
            # Wait for actual restoration, including the synthetic physical monitor.
            assert select.select([owner.process.stdout], [], [], 15)[0]
            assert owner.process.stdout.readline().strip() == 'macos_display_released'
            owner.alive()
            def wake(value):
                return fixture.request(owner.cert, owner.port, dict(version=1, ticket=stream['wake_ticket'],
                                                                    verifier=value), '/plank/auth/wake')
            assert wake('0' * 64) == (200, {'state': 'denied'})
            status, reply = wake(proof)
            assert status == 200 and reply['state'] == 'authenticated'
            assert wake(proof) == (200, {'state': 'denied'})
            status, topology = owner.prepare(reply['session_token'])
            assert status == 200
            receive(receiver, directory, owner.launch(reply['session_token'], topology))
            owner.retired()
    print('vision_wake_real_quic_timeout_restore_and_replay=PASS', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--server', required=True)
    parser.add_argument('--receiver', required=True)
    parser.add_argument('--disconnect-only', action='store_true', help='Focused negative-control comparison')
    args = parser.parse_args()
    disconnect_and_new_owner(args.server, args.receiver)
    if not args.disconnect_only:
        failed_setup(args.server, args.receiver)
        headless_reconnect(args.server, args.receiver)
        late_restoration(args.server, args.receiver)
        with ThreadPoolExecutor(max_workers=5) as executor:
            pending = [executor.submit(resume_after_transport_loss, args.server, args.receiver),
                executor.submit(abandoned_replacement, args.server),
                executor.submit(active_and_takeover, args.server, args.receiver),
                executor.submit(abandoned_failure, args.server),
                executor.submit(stalled_restoration, args.server, args.receiver)]
            for result in pending:
                result.result()
    print('display_retirement=PASS actual_runtime=1 real_tls_quic=1 physical_display=0', flush=True)


if __name__ == '__main__':
    main()
