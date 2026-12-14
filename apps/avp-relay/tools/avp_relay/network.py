# SPDX-License-Identifier: GPL-3.0-or-later
"""Fresh bounded TCP adapter for the current relay core; no raw-HID service."""
import fcntl
import itertools
import json
from pathlib import Path
import selectors
import socket
import struct
import termios
import time

from .native import ProtocolError
from .gadget_config import USB_ONLY_NETWORK
from .network_routes import local_addresses, usable_addresses

PREFACE = b'PLTRTCP1'
SERVICE_TYPE = '_plank-avp-relay._tcp'
MAX_PENDING = 16384


def direct_usb_peer(sock, interface=Path('/sys/class/net/plankusb0')):
    """Check both endpoints and the unbridged gadget for cable-only operations."""
    if sock.family != socket.AF_INET or sock.getsockname()[0] != str(USB_ONLY_NETWORK[1]) or \
            sock.getpeername()[0] != str(USB_ONLY_NETWORK[2]):
        return False
    try:
        if (interface / 'master').exists() or (interface / 'carrier').read_text().strip() != '1':
            return False
        info = fcntl.ioctl(sock.fileno(), 0x8915, struct.pack('256s', interface.name.encode()))
        return info[20:24] == USB_ONLY_NETWORK[1].packed
    except OSError:
        return False


class Connection:
    preface = PREFACE
    link_type = 2
    owner_prefix = 'tcp'
    channels = (0, 1, 2, 4)

    def __init__(self, server, sock):
        self.server, self.sock = server, sock
        self.owner = self.owner_prefix + ':' + str(next(server.identifiers))
        self.channel = None
        self.input, self.output = bytearray(), bytearray()
        self.started = self.last_progress = time.monotonic()
        self.closed = self.claimed = False
        self.received = self.requests = 0
        sock.setblocking(False)
        self.configure_socket()
        server.selector.register(sock, selectors.EVENT_READ, self)

    def configure_socket(self):
        self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)

    def send_chunk(self):
        return self.sock.send(self.output)

    def read_chunk(self):
        return self.sock.recv(4096)

    def socket_queue(self):
        # Diagnostic only: bytes accepted by the kernel but not yet sent.
        try:
            return struct.unpack('i', fcntl.ioctl(self.sock.fileno(), termios.TIOCOUTQ, b'\0' * 4))[0]
        except Exception:  # Never let a measurement end the session.
            return None

    def readable(self):
        return True

    def update_events(self):
        if self.closed:
            return
        events = (selectors.EVENT_READ if self.readable() else 0) | (selectors.EVENT_WRITE if self.output else 0)
        registered = self.sock.fileno() in self.server.selector.get_map()
        if events:
            if registered:
                self.server.selector.modify(self.sock, events, self)
            else:
                self.server.selector.register(self.sock, events, self)
        elif registered:
            self.server.selector.unregister(self.sock)

    def append(self, data):
        if not data:
            return
        if self.closed or len(self.output) + len(data) > MAX_PENDING:
            raise BufferError('Network peer is not consuming the bounded stream.')
        if not self.output:
            self.last_progress = time.monotonic()
        self.output.extend(data)
        self.update_events()
        self.flush()

    def flush(self):
        # A writable socket can accept newly captured input immediately. A
        # partial/nonblocking write stays queued for the existing selector.
        if not self.output:
            return
        try:
            count = self.send_chunk()
        except BlockingIOError:
            return
        if count:
            del self.output[:count]
            self.last_progress = time.monotonic()
        if not self.output:
            self.update_events()

    def receive(self, data):
        if self.channel is None:
            self.input.extend(data)
            if len(self.input) < 9:
                return
            if self.input[:8] != self.preface or self.input[8] not in self.channels:
                raise ProtocolError('Unsupported network relay protocol.')
            self.channel = self.input[8]
            data = bytes(self.input[9:])
            self.input.clear()
        if self.channel == 0:
            if not data:
                return
            if not self.claimed:
                if self.server.busy():
                    raise ProtocolError('Relay setup is already in use.')
                self.server.core.claim(self.owner, self.link_type, self.append, lambda: bool(self.output), self.close,
                                       queued=self.socket_queue,
                                       direct_usb=lambda: self.link_type == 2 and direct_usb_peer(self.sock))
                self.claimed = True
            self.server.core.receive(self.owner, data)
        elif self.channel == 1:
            self.input.extend(data)
            if len(self.input) > 514:
                raise ProtocolError('Oversized discovery request.')
            if len(self.input) < 2:
                return
            size = int.from_bytes(self.input[:2], 'little')
            if not 2 <= size <= 512 or len(self.input) > size + 2:
                raise ProtocolError('Invalid discovery request.')
            if len(self.input) != size + 2:
                return
            # Bootstrap is strictly read-only, including no cancel operation.
            payload = bytes(self.input[2:])
            request = json.loads(payload)
            if not isinstance(request, dict) or request.get('op') != 'status' or self.requests:
                raise ProtocolError('Discovery supports one status request only.')
            reply = self.server.core.request(payload, self.owner)
            self.requests += 1
            self.input.clear()
            self.append(len(reply).to_bytes(2, 'little') + reply)
        elif self.channel == 3:
            self.receive_raw(data)
        elif self.channel == 4:
            # Independent of read-only discovery. One fixed-size prepare,
            # followed by the standard encrypted drawing proof on the raw port.
            self.input.extend(data)
            if self.requests or len(self.input) > 49:
                raise ProtocolError('Invalid direct USB request.')
            if len(self.input) < 49:
                return
            if not direct_usb_peer(self.sock) or self.server.busy():
                raise ProtocolError('Direct USB drawing unavailable.')
            self.requests = 1
            self.append(self.server.core.prepare_usb_drawing(bytes(self.input), self.sock.getsockname()[0]))
        else:
            self.received += len(data)
            if self.received > 4096:
                raise ProtocolError('Network byte test exceeded its limit.')
            self.append(data)

    def ready(self, events):
        try:
            if events & selectors.EVENT_READ:
                data = self.read_chunk()
                if not data:
                    self.close()
                    return
                self.receive(data)
            if events & selectors.EVENT_WRITE and self.output:
                self.flush()
        except BlockingIOError:
            pass
        except (OSError, ValueError, ProtocolError, BufferError, TimeoutError):
            self.close()

    def tick(self, now):
        if ((not self.claimed and now - self.started > (30 if self.channel == 2 else 5)) or
                (self.output and now - self.last_progress > 10)):
            self.close()

    def close(self):
        if self.closed:
            return
        self.closed = True
        if self.claimed:
            self.server.core.release(self.owner)
        if self.sock.fileno() in self.server.selector.get_map():
            self.server.selector.unregister(self.sock)
        self.sock.close()
        self.server.connections.discard(self)


class TCPServer:
    connection_type = Connection

    def __init__(self, core, port, busy=lambda: False, host=None):
        self.core, self.busy = core, busy
        self.host = host
        self.selector = selectors.DefaultSelector()
        self.connections = set()
        self.identifiers = itertools.count()
        self.listeners = []
        try:
            addresses = [(socket.AF_INET, host)] if host else [(socket.AF_INET6, '::'), (socket.AF_INET, '0.0.0.0')]
            for family, address in addresses:
                sock = socket.socket(family, socket.SOCK_STREAM)
                try:
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                    if family == socket.AF_INET6:
                        sock.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
                    sock.bind((address, port))
                    if port == 0:
                        port = sock.getsockname()[1]
                    sock.listen(8)
                    sock.setblocking(False)
                    self.selector.register(sock, selectors.EVENT_READ, None)
                    self.listeners.append(sock)
                except OSError:
                    sock.close()
                    if family != socket.AF_INET6:
                        raise
            self.port = port
            self.core.tcp_port = port
            self.core.network_endpoints = self.endpoint_addresses
        except Exception:
            self.close()
            raise

    def endpoint_addresses(self):
        families = {listener.family for listener in self.listeners}
        if self.host and self.host != '0.0.0.0':
            return usable_addresses([self.host], families)
        return local_addresses(families)

    def at_capacity(self):
        return len(self.connections) >= 8

    def poll(self):
        for key, events in self.selector.select(0):
            if key.data:
                key.data.ready(events)
            else:
                # Bounded accept/read work keeps tablet capture responsive.
                for _ in range(8):
                    try:
                        sock, _ = key.fileobj.accept()
                    except BlockingIOError:
                        break
                    if self.at_capacity():
                        sock.close()
                    else:
                        try:
                            self.connections.add(self.connection_type(self, sock))
                        except OSError:
                            sock.close()
        now = time.monotonic()
        for connection in list(self.connections):
            connection.tick(now)

    def close(self):
        self.core.tcp_port = None
        self.core.network_endpoints = lambda: []
        for connection in list(self.connections):
            connection.close()
        for sock in self.listeners:
            self.selector.unregister(sock)
            sock.close()
        self.listeners.clear()
        self.selector.close()
