# SPDX-License-Identifier: GPL-3.0-or-later
"""Opt-in USB peripherals for a single authenticated PLANK drawing peer."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import select
import socket
import stat
import struct
import threading
import time

from .drawing_status import resolve_service_uid
from .tablets import save

ENDPOINT = '\0plank-relay-usb-input-v1'
KINDS = {'keyboard': 2, 'mouse': 4}
PREVIEW_VERSION = 2
WACOM = 1
PACKET = struct.Struct('<BBhhhh')
EVENT = struct.Struct('@llHHi')
# Linux evdev key positions -> USB HID keyboard-page usages. No text conversion.
KEYS = {1: 41, 12: 45, 13: 46, 14: 42, 15: 43, 26: 47, 27: 48, 28: 40, 29: 224,
        39: 51, 40: 52, 41: 53, 42: 225, 43: 49, 51: 54, 52: 55, 53: 56,
        54: 229, 55: 85, 56: 226, 57: 44, 58: 57, 69: 83, 70: 71, 74: 86,
        78: 87, 82: 98, 83: 99, 86: 100, 87: 68, 88: 69, 96: 88, 97: 228,
        98: 84, 99: 70, 100: 230, 102: 74, 103: 82, 104: 75, 105: 80, 106: 79,
        107: 77, 108: 81, 109: 78, 110: 73, 111: 76, 119: 72, 125: 227,
        126: 231, 127: 101}
for start, sequence in ((2, range(30, 40)), (59, range(58, 68)), (71, range(95, 98)),
                        (75, range(92, 95)), (79, range(89, 92)), (183, range(104, 116))):
    KEYS.update(enumerate(sequence, start))
for start, row in ((16, 'qwertyuiop'), (30, 'asdfghjkl'), (44, 'zxcvbnm')):
    KEYS.update(enumerate((ord(letter) - ord('a') + 4 for letter in row), start))


def inventory():
    """Only USB HID event nodes classified by udev. No built-in or virtual input."""
    result = {}
    for node in sorted(Path('/sys/class/input').glob('event[0-9]*')):
        try:
            resolved = node.resolve(strict=True)
            usb = next(p for p in resolved.parents if (p / 'idVendor').is_file())
            if (usb / 'idVendor').read_text().strip().lower() == '056a':
                continue
            if (node / 'device/id/bustype').read_text().strip() != '0003':
                continue
            dev = (node / 'dev').read_text().strip()
            props = dict(line[2:].split('=', 1) for line in
                         Path('/run/udev/data/c' + dev).read_text().splitlines()
                         if line.startswith('E:') and '=' in line)
            classes = [k for k in KINDS if props.get('ID_INPUT_' + k.upper()) == '1']
            if len(classes) != 1 or any(props.get('ID_INPUT_' + k) == '1'
                                        for k in ('TOUCHPAD', 'TABLET', 'TOUCHSCREEN', 'JOYSTICK')):
                continue
            kind = classes[0]
            name = ' '.join((node / 'device/name').read_text().split())[:56]
            port = usb.name
            # Bind to the interface and physical port, even for identical keyboards.
            identity = [kind, port, props.get('ID_PATH', ''), name, props.get('ID_SERIAL', ''),
                        (usb / 'idVendor').read_text(), (usb / 'idProduct').read_text()]
            token = hashlib.sha256(json.dumps(identity).encode()).hexdigest()
            result[token] = (kind, name, port, '/dev/input/' + node.name, dev)
        except (StopIteration, OSError, UnicodeError, ValueError):
            continue
    return result


def bounded(n):
    return max(-32768, min(32767, n))


class Reports:
    """One report per mouse SYN_REPORT. Preserve key and button edges."""
    def __init__(self, kind):
        self.kind = kind
        self.buttons = self.sent = 0
        self.axes = {}
        self.down = set()

    def event(self, action, code, value):
        if action == 0 and code == 3:  # SYN_DROPPED: retire state before reopening
            raise OSError('Input synchronization lost.')
        if self.kind == 'keyboard':
            if action != 1 or code not in KEYS or value not in (0, 1):
                return
            if (code in self.down) == bool(value):
                return
            (self.down.add if value else self.down.discard)(code)
            return PACKET.pack(2, value, KEYS[code], 0, 0, 0)
        if action == 1 and 272 <= code <= 274 and value in (0, 1):
            bit = (1, 4, 2)[code - 272]
            self.buttons = self.buttons | bit if value else self.buttons & ~bit
        elif action == 2 and code in (0, 1, 6, 8, 11, 12):
            self.axes[code] = self.axes.get(code, 0) + value
        elif action == 0 and code == 0 and (self.axes or self.buttons != self.sent):
            a, self.axes = self.axes, {}
            self.sent = self.buttons
            return PACKET.pack(4, self.buttons, bounded(a.get(0, 0)), bounded(a.get(1, 0)),
                               bounded(a.get(11, a.get(8, 0) * 120)), bounded(a.get(12, a.get(6, 0) * 120)))


def open_device(entry, token, scan):
    fd = os.open(entry[3], os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC | os.O_NOFOLLOW)
    try:
        st = os.fstat(fd)
        if not stat.S_ISCHR(st.st_mode) or f'{os.major(st.st_rdev)}:{os.minor(st.st_rdev)}' != entry[4]:
            raise OSError('Device changed')
        # Linux can reuse both the event number and the device number on
        # hotplug. Recheck the full approved identity after opening the fd.
        if scan().get(token) != entry:
            raise OSError('Device changed')
        fcntl.ioctl(fd, 0x40044590, 1)  # EVIOCGRAB, exclusive while explicitly routed
        return fd
    except Exception:
        os.close(fd)
        raise


class USBPreview:
    """One visible tab on a single authenticated Setup connection."""
    def __init__(self, owner, kind, fd, now):
        self.owner, self.kind, self.fd = owner, kind, fd
        self.deadline = now + 2
        self.reports = Reports(kind)

    def expired(self, now):
        return now >= self.deadline

    def sample(self, now):
        # One bounded reply per poll. The focused field in Setup owns text.
        # Keep each press in order, including repeats between two polls.
        strokes = []
        pressed = 0
        axes = [0, 0, 0, 0]
        for _ in range(8):
            try:
                data = os.read(self.fd, EVENT.size * 64)
            except BlockingIOError:
                break
            if not data or len(data) % EVENT.size:
                raise OSError('USB device disconnected')
            for _, _, action, code, value in EVENT.iter_unpack(data):
                packet = self.reports.event(action, code, value)
                if not packet:
                    continue
                kind, buttons, x, y, wheel, horizontal = PACKET.unpack(packet)
                if kind == KINDS['keyboard']:
                    if not buttons or x >= 224 or self.reports.down.intersection((29, 97, 56, 100, 125, 126)):
                        continue  # No control, option or command shortcuts in the typing field.
                    if len(strokes) == 128:
                        raise OSError('Too many input events')
                    shifted = 42 in self.reports.down or 54 in self.reports.down
                    strokes.append(x | (256 if shifted else 0))
                else:
                    pressed |= buttons
                    for i, step in enumerate((x, y, wheel, horizontal)):
                        axes[i] += step
        self.deadline = now + 2
        if self.kind == 'keyboard':
            return dict(strokes=strokes)
        return dict(buttons=self.reports.sent, pressed=pressed, motion=list(map(bounded, axes)))


class USBDevices:
    """The authenticated Vision client owns the route, independent of USB ports."""
    def __init__(self, directory, scan=inventory):
        self.path = Path(directory) / 'usb-devices.json'
        self.scan = scan
        self.clients = set()
        self.running = threading.Event()
        self.thread = None
        self.lock = threading.Lock()
        self.test = None
        self.preview = None
        self.detected = None
        self.busy = set()
        self.drawing_tablet = threading.Event()
        try:
            data = json.loads(self.path.read_bytes())
            if isinstance(data, dict):
                # 1.7.10 recorded [device, Vision public key] for each input.
                # Keep the headset identities when the hub or device changes.
                clients = data.get('clients', [v[1] for k, v in data.items()
                    if k in KINDS and isinstance(v, list) and len(v) == 2 and self.valid_id(v[0])])
                if isinstance(clients, list):
                    self.clients = {key for key in clients if self.valid_id(key)}
        except (OSError, ValueError):
            pass

    @staticmethod
    def valid_id(value):
        return isinstance(value, str) and re.fullmatch('[a-f0-9]{64}', value) and int(value, 16) != 0

    def remember_headset(self, client):
        # Called only from the authenticated administrator or an isolated
        # cable setup. The drawing service must still verify the private key.
        if not self.valid_id(client):
            raise ValueError('Open PLANK Vision on this headset first.')
        with self.lock:
            if client in self.clients:
                return
            if len(self.clients) >= 16:
                raise ValueError('Headset registration limit reached.')
            updated = self.clients | {client}
            save(self.path, {'clients': sorted(updated)})
            self.clients = updated

    @staticmethod
    def connected(devices, kind):
        choices = [token for token, entry in devices.items() if entry[0] == kind]
        return choices[0] if len(choices) == 1 else None

    def _end_preview(self):
        if self.preview:
            os.close(self.preview.fd)
            self.preview = None

    def stop_preview(self):
        with self.lock:
            self._end_preview()

    def expire_preview(self):
        if self.preview is not None:
            with self.lock:
                if self.preview and self.preview.expired(time.monotonic()):
                    self._end_preview()

    def preview_request(self, cmd, owner):
        if (not owner or type(cmd.get('version')) is not int or cmd['version'] != 1 or
                type(cmd.get('id')) is not int or cmd['id'] != 1 or cmd.get('op') != 'usb-preview'):
            raise ValueError('Invalid input test.')
        action = cmd.get('action')
        if type(cmd.get('previewVersion')) is not int or cmd['previewVersion'] != PREVIEW_VERSION:
            raise ValueError('Update the relay and Setup app to use live previews.')
        fields = {'version', 'id', 'op', 'action', 'previewVersion'}
        with self.lock:
            now = time.monotonic()
            if self.preview and self.preview.expired(now):
                self._end_preview()
            if action == 'start' and set(cmd) == fields | {'kind', 'device'}:
                kind, token = cmd['kind'], cmd['device']
                if not isinstance(kind, str) or kind not in KINDS or not self.valid_id(token):
                    raise ValueError('Choose a connected keyboard or mouse.')
                if self.preview or self.busy or self.test:
                    raise ValueError('USB input is in use. Disconnect the desktop and refresh.')
                devices = self.scan()
                if token != self.connected(devices, kind):
                    raise ValueError('Connect one device of this type and refresh.')
                fd = open_device(devices[token], token, self.scan)
                self.preview = USBPreview(owner, kind, fd, now)
            elif set(cmd) != fields or action not in ('read', 'stop'):
                raise ValueError('Unknown input test command.')
            preview = self.preview
            if not preview or owner != preview.owner:
                raise ValueError('Preview ended. Refresh when the device is available.')
            if action == 'stop':
                self._end_preview()
                return dict(stopped=True)
            try:
                return dict(kind=preview.kind, sample=preview.sample(now))
            except OSError:
                self._end_preview()
                raise ValueError('USB device disconnected. Reconnect it and refresh.') from None

    def request(self, cmd):
        if (set(cmd) != {'version', 'id', 'op', 'action', 'kind', 'device', 'clientIdentity'} or
                cmd['version'] != 1 or type(cmd['version']) is not int or
                cmd['id'] != 1 or type(cmd['id']) is not int or
                not all(isinstance(cmd[k], str) for k in ('action', 'kind', 'device', 'clientIdentity'))):
            raise ValueError('Invalid USB device request.')
        action, kind, selected, client = (cmd[k] for k in ('action', 'kind', 'device', 'clientIdentity'))
        if client and not self.valid_id(client):
            raise ValueError('Invalid headset identity.')
        devices = self.scan()
        if action in ('list', 'sync') and not kind and not selected:
            if action == 'sync':
                self.remember_headset(client)
        elif action == 'test' and kind in KINDS and selected == self.connected(devices, kind):
            with self.lock:
                if self.busy or self.preview:
                    raise ValueError('Pause desktop input before testing.')
                self.detected = None
                self.test = (kind, selected, time.monotonic() + 5)
        else:
            raise ValueError('Refresh the connected USB devices.')
        with self.lock:
            rows = [dict(id=token, kind=k, name=n, port=port,
                         approved=client in self.clients, active=k in self.busy and client in self.clients)
                    for token, (k,n,port,_,_) in devices.items()]
            return dict(devices=rows[:8], previewVersion=PREVIEW_VERSION, tested=self.detected,
                        testing=self.test[0] if self.test else None)

    def start(self):
        listener = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        listener.bind(ENDPOINT)
        listener.listen(1)
        listener.setblocking(False)
        self.running.set()
        self.thread = threading.Thread(target=self._run, args=(listener,), daemon=True)
        self.thread.start()

    def close(self):
        self.stop_preview()
        self.running.clear()
        if self.thread:
            self.thread.join(timeout=2)

    def _run(self, listener):
        with listener:
            while self.running.is_set():
                try:
                    if select.select([listener], [], [], 0.2)[0]:
                        channel, _ = listener.accept()
                        with channel:
                            uid = struct.unpack('3i', channel.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))[1]
                            if resolve_service_uid() != (uid, None):
                                continue
                            channel.settimeout(0.4)
                            request = channel.recv(34)
                            if len(request) == 33 and 1 <= request[0] <= 7:
                                channel.setblocking(False)
                                self._serve(channel, request[0], request[1:].hex())
                    elif self.test:
                        self._serve(None, 0, '')
                except (OSError, ValueError):
                    continue

    def _serve(self, channel, mask, client):
        opened, next_scan = {}, 0
        last = -1
        # The drawing service already authenticated the session. A Wacom
        # route may release a preview, never authorize keyboard/mouse input.
        if channel and mask & WACOM:
            self.drawing_tablet.set()
        def drop(k):
            os.close(opened.pop(k)[0])
            with self.lock:
                self.busy.discard(k)
        try:
            while self.running.is_set():
                now = time.monotonic()
                with self.lock:
                    if self.test and self.test[2] <= now:
                        self.test = None
                    test = self.test
                    requested = {k for k, bit in KINDS.items() if mask & bit} if client in self.clients else set()
                    if requested and self.preview:
                        # A live desktop always takes priority over a test.
                        self._end_preview()
                if test and not channel:
                    requested = {test[0]}
                if channel and test and not requested:
                    return
                if not channel and not test:
                    return
                for k in list(opened):
                    if k not in requested or (not channel and opened[k][1] != test[1]):
                        drop(k)
                if now >= next_scan and requested.difference(opened):
                    next_scan = now + 0.5
                    devices = self.scan()
                    for k in requested.difference(opened):
                        token = self.connected(devices, k) if channel else test[1]
                        if token in devices and devices[token][0] == k:
                            try:
                                fd = open_device(devices[token], token, self.scan)
                            except OSError:
                                continue
                            opened[k] = (fd, token, Reports(k))
                            with self.lock:
                                self.busy.add(k)
                state = sum(KINDS[k] for k in opened)
                if channel and mask & ~WACOM and state != last:
                    channel.sendall(PACKET.pack(0, state, 0, 0, 0, 0))
                    last = state
                readers = [f[0] for f in opened.values()]
                if channel:
                    readers.append(channel)
                ready = select.select(readers, [], [], 0.05)[0]
                if channel and channel in ready:
                    return
                for k, (fd, token, report) in list(opened.items()):
                    if fd not in ready:
                        continue
                    try:
                        events = os.read(fd, EVENT.size * 32)
                        if not events or len(events) % EVENT.size:
                            raise OSError('Input disconnected')
                        packets = [packet for _,_,a,c,v in EVENT.iter_unpack(events)
                                   if (packet := report.event(a, c, v))]
                    except OSError:
                        drop(k)
                        next_scan = now + 0.5
                        continue
                    if not packets:
                        continue
                    with self.lock:
                        if channel and client in self.clients:
                            for packet in packets:
                                channel.sendall(packet)
                        elif not channel and test == self.test:
                            self.detected, self.test = k, None
        finally:
            self.drawing_tablet.clear()
            for k in list(opened):
                drop(k)
