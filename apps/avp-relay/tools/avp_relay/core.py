# SPDX-License-Identifier: GPL-3.0-or-later
"""Single owner of tablet input, enrollment and identity across transports."""
import json
import time

from .capture import Capture
from .capture_lease import CaptureBusy
from . import drawing_status, drawing_enrollment
from .native import Native, ProtocolError
from .tablets import Tablets
from .usb_input import USBDevices
from .gadget_client import GadgetClient, GadgetBusy
from .wifi_protocol import FIELDS as WIFI_FIELDS, unavailable as wifi_unavailable


class RelayCore:
    transport = stats = None
    queued = staticmethod(lambda: None)

    def __init__(self, args, backend):
        self.native = Native(args.library, args.state_dir)
        self.tcp_port = None
        self.network_endpoints = lambda: []
        # The drawing handoff is read from the raw drawing service's local
        # public-status socket, at most once per authenticated status request
        # and never on a timer of its own. Injectable for tests.
        self.read_drawing_handoff = drawing_status.read_handoff
        self.read_drawing_handoff_v2 = drawing_status.read_handoff_v2
        self.owner = None
        self.direct_usb = None
        self.emit = self.busy = self.close_connection = None
        self.capture = Capture(args.tablet, self.button, fixed=bool(args.tablet))
        self.gadget = GadgetClient()
        self.wifi = GadgetClient('/run/plank-avp-relay/wifi/control.sock', 'wifi-status', wifi_unavailable, 'Wi-Fi')
        self.tablets = Tablets(backend, args.state_dir, lambda: self.native.has_clients,
            self.select, lambda: self.capture.available, args.tablet,
            enroll_headset=self.enroll_headset, usb_status=self.capture.usb_status,
            select_usb=self.capture.use_usb, require_capture=self.capture.require_lease,
            capture_active=lambda: self.capture.attached, capture_busy=lambda: self.capture.capture_busy)
        self.usb = USBDevices(args.state_dir)
        if getattr(args, 'notify_systemd', False):
            try:
                self.usb.start()
            except OSError:
                print('USB keyboard and mouse service unavailable.', flush=True)
        self.native.on_management = self.encrypted_request
        self.last_sample = 0
        self.transport = None
        self.queued = lambda: None
        self.reset_stats()

    def reset_stats(self, now=None):
        # Preview delivery measurements, logged once per second while observing.
        self.stats = dict(started=now, reports=self.capture.reports, records=0, writes=0,
                          bytes=0, oldest=0.0, pending=0, queued=0)

    def record_stats(self, now, force=False):
        stats = self.stats
        if stats is None or stats['started'] is None:
            self.reset_stats(now)
            return
        pending = self.capture.pending
        if pending:
            stats['oldest'] = max(stats['oldest'], now - pending[0][0])
        stats['pending'] = max(stats['pending'], len(pending))
        queued = self.queued()
        if queued is not None:
            stats['queued'] = max(stats['queued'], queued)
        if force or now - stats['started'] >= 1:
            elapsed = max(now - stats['started'], 0.001)
            print('Preview stats: link=%s reports/s=%.0f records/s=%.0f writes/s=%.0f bytes/s=%.0f '
                  'max-oldest-ms=%.0f max-pending=%d max-socket-queue=%d' % (
                      'bluetooth' if self.transport == 1 else 'network',
                      (self.capture.reports - stats['reports']) / elapsed, stats['records'] / elapsed,
                      stats['writes'] / elapsed, stats['bytes'] / elapsed, stats['oldest'] * 1000,
                      stats['pending'], stats['queued']), flush=True)
            self.reset_stats(now)

    def select(self, value):
        self.capture.close_nodes()
        self.capture.identity = None
        self.capture.detected_identity = None
        self.capture.selected = value.lower() if value else None
        self.capture.last_scan = 0

    def sync_capture(self):
        active = bool(self.owner and (self.native.observing or self.native.approval_pending))
        if active:
            self.capture.require_lease()
        self.capture.observe(bool(self.owner and self.native.observing))
        self.capture.poll(active=active)
        self.native.tablet(self.capture.attached if active else self.capture.available)
        if not active and self.tablets.phase not in ('scanning', 'pairing', 'connecting', 'verifying'):
            self.capture.deactivate()

    def encrypted_request(self, data):
        return self.request(data, self.owner, self.native.management_authorized,
                            self.native.enrolling, drawing_only=self.native.drawing_only)

    def prepare_usb_drawing(self, request, address):
        # No management key, pairing changes or capture. The drawing daemon
        # commits only after Vision proves possession of the requested key.
        if self.owner is not None or self.capture.capture_busy:
            raise ProtocolError('Tablet in use.')
        self.capture.discover(active=False)
        devices = self.capture.usb_status()
        if not (len(devices) == 1 and devices[0]['active']) and not self.usb.scan():
            raise ProtocolError('Connect a USB input device to the relay.')
        handoff = self.read_drawing_handoff()
        response = drawing_enrollment.prepare_usb(request, address, handoff)
        self.usb.remember_headset(request[17:].hex())
        return response

    def request(self, data, peer, authenticated=False, enrolling=False, *, drawing_only=False):
        command = json.loads(data)
        # Only the encrypted request callback supplies a role. Discovery is
        # read-only even while a different connection is authorized.
        can_draw = (authenticated or drawing_only) and self.owner is not None and peer == self.owner
        # Drawing-only registrations on a shared network do not establish
        # ownership of a physical keyboard. A verified USB cable does.
        usb_manager = can_draw and not enrolling and (authenticated and not drawing_only or
            getattr(self, 'direct_usb', None) and self.direct_usb())
        if isinstance(command, dict) and command.get('op') in ('usb-input', 'usb-preview'):
            reply = dict(version=1, id=1, ok=False)
            try:
                if not usb_manager or len(data) > 1024:
                    raise ValueError('Use the original authorized Setup app to manage USB devices.')
                payload = json.loads(data, object_pairs_hook=drawing_enrollment.unique)
                if payload['op'] == 'usb-preview':
                    result = self.usb.preview_request(payload, peer)
                else:
                    result = self.usb.request(payload)
                reply.update(result, ok=True)
            except ValueError as error:
                reply.update(error=str(error)[:128])
            except OSError:
                reply.update(error='USB device settings unavailable.')
            data = json.dumps(reply, ensure_ascii=False, separators=(',', ':')).encode()
            if len(data) > 4096:
                return b'{"version":1,"id":1,"ok":false,"error":"Too many USB devices."}'
            return data
        if isinstance(command, dict) and command.get('op') == 'drawing-enrollment':
            return drawing_enrollment.handle(data, peer, self.owner, can_draw, enrolling)
        if drawing_only and isinstance(command, dict) and command.get('op') != 'status':
            return json.dumps(dict(version=1, id=command.get('id', 0), ok=False,
                                   error='Use the original setup app to change relay settings.')).encode()
        if isinstance(command, dict) and isinstance(command.get('op'), str) and command['op'] in ('network-status', 'network-mode', *WIFI_FIELDS):
            response = {'version': 1, 'id': command.get('id', 0), 'ok': False}
            try:
                if not authenticated or peer != self.owner:
                    raise ValueError('An authorized headset is required to manage network settings.')
                if command.get('version') != 1 or type(command.get('id')) is not int or not 1 <= command['id'] <= 1000000:
                    raise ValueError('Invalid network request envelope.')
                expected = {'version', 'id', 'op'} | (WIFI_FIELDS[command['op']] if command['op'] in WIFI_FIELDS else
                    {'mode', 'requestID'} if command['op'] == 'network-mode' else set())
                if set(command) != expected:
                    raise ValueError('Invalid network command fields.')
                helper = self.wifi if command['op'] in WIFI_FIELDS else self.gadget
                result = helper.request({k: v for k, v in command.items() if k not in ('version', 'id')})
                if 'error' in result:
                    if result.get('code') == 'busy': raise GadgetBusy(result['error'])
                    raise ValueError(result['error'])
                response.update(result, ok=True)
                if command['op'] == 'wifi-status':
                    # The authenticated peer can reach the surviving Wi-Fi IP
                    # without a stale Bonjour hostname after Ethernet loss.
                    response['tcpPort'] = getattr(self, 'tcp_port', None)
            except GadgetBusy as error:
                response.update(error=str(error), code='busy')
            except (OSError, ValueError) as error:
                response['error'] = str(error)[:512]
            encoded = json.dumps(response, separators=(',', ':'), ensure_ascii=False).encode()
            if len(encoded) > 4096: raise ProtocolError('Management response exceeded its bound.')
            return encoded
        # The handoff version belongs to the optional drawing metadata, not
        # the tablet command. Consume only the bounded, recognized status
        # opt-in; malformed values and all other unknown fields still reach
        # the tablet validator and are refused.
        tablet_data = data
        if (isinstance(command, dict) and 2 <= len(data) <= 512 and command.get('op') == 'status' and
                type(command.get('drawingHandoffVersion')) is int and command['drawingHandoffVersion'] == 2):
            tablet_data = json.dumps({key: value for key, value in command.items()
                                      if key != 'drawingHandoffVersion'}, separators=(',', ':')).encode()
        # A new accessory may have no Wacom at all. Offer a separate, explicit
        # first setup over the isolated USB gadget. Discovery, Bluetooth, LAN
        # and drawing-only sessions cannot claim it or learn USB device names.
        can_setup_input = bool(enrolling and not (authenticated or drawing_only)
            and self.owner is not None and peer == self.owner and self.transport == 2
            and self.tablets.initial({}) and self.tablets.owner is None
            and self.direct_usb and self.direct_usb() and self.usb.scan())
        if isinstance(command, dict) and command.get('op') == 'setup-usb-input':
            try:
                request = json.loads(data, object_pairs_hook=drawing_enrollment.unique)
                if (not can_setup_input or len(data) > 512 or set(request) != {'version', 'id', 'op'}
                        or type(request['version']) is not int or request['version'] != 1
                        or type(request['id']) is not int or not 1 <= request['id'] <= 1000000):
                    raise ValueError()
                self.enroll_headset(peer)
            except (ValueError, RuntimeError):
                return b'{"version":1,"id":0,"ok":false,"error":"Connect this new relay directly by USB."}'
            # The next encrypted status check must confirm persisted approval.
            # No peripheral has been selected or opened at this point.
            tablet_data = json.dumps(dict(version=1, id=request['id'], op='status')).encode()
        response = json.loads(self.tablets.handle(tablet_data, peer, authenticated, enrolling))
        if response.get('ok'):
            response['enrollmentVersion'] = 1
            response['relayKey'] = self.native.public_key
            response['drawingAccessVersion'] = 1
            if can_setup_input and command.get('op') == 'status':
                response['canSetUpUSBInput'] = True
            if command.get('op') == 'status' and can_draw:
                if drawing_only:
                    if usb_manager:
                        response['canManageUSBInput'] = True
                    # Older Setup builds use headsetAuthorized to decide whether
                    # to offer Vision registration. canManage gates configuration.
                    response.update(headsetAuthorized=True, canManage=False)
                    if response['phase'] == 'idle':
                        response.update(phase='ready', message='Drawing access ready.')
                response['tcpPort'] = self.tcp_port
                response['networkAddresses'] = self.network_endpoints()
                # Public drawing metadata for the handoff Setup offers: the
                # drawing identity, its protocol and reachable routes, or an
                # explicit unavailable reason. Owner-only, exactly like the
                # endpoint hints above, whose semantics are unchanged.
                response['drawingHandoff'] = (self.read_drawing_handoff_v2()
                    if type(command.get('drawingHandoffVersion')) is int and command['drawingHandoffVersion'] == 2
                    else self.read_drawing_handoff())
        encoded = json.dumps(response, separators=(',', ':'), ensure_ascii=False).encode()
        if len(encoded) > 4096 and 'canManageUSBInput' in response:
            del response['canManageUSBInput']
            encoded = json.dumps(response, separators=(',', ':'), ensure_ascii=False).encode()
        if len(encoded) > 4096 and isinstance(response.get('drawingHandoff'), dict) and \
                response['drawingHandoff'].get('state') == 'ready':
            # Report the bound rather than truncating a descriptor, and shed the
            # convenience before shedding a tablet candidate.
            response['drawingHandoff'] = drawing_status.unavailable('response.tooLarge')
            encoded = json.dumps(response, separators=(',', ':'), ensure_ascii=False).encode()
        while len(encoded) > 4096 and response.get('candidates'):
            response['candidates'].pop()
            encoded = json.dumps(response, separators=(',', ':'), ensure_ascii=False).encode()
        if len(encoded) > 4096:
            raise ProtocolError('Tablet setup response exceeded its bound.')
        return encoded

    def claim(self, owner, transport, emit, busy, close, queued=None, direct_usb=None):
        if self.owner is not None:
            raise ProtocolError('The relay already has an active headset connection.')
        self.native.transport(transport)
        self.direct_usb = direct_usb
        self.transport, self.queued = transport, queued or (lambda: None)
        self.reset_stats()
        initial = self.tablets.initial({})
        self.native.allow_enrollment(initial)
        self.native.allow_drawing(not initial)
        self.owner, self.emit, self.busy, self.close_connection = owner, emit, busy, close
        print(('Network' if transport == 2 else 'Bluetooth') + ' headset connected; authenticating.', flush=True)

    def receive(self, owner, data):
        if owner != self.owner:
            raise ProtocolError('This connection does not own the session.')
        self.sync_capture()
        replies = self.native.receive(data)
        self.sync_capture()
        for reply in replies:
            self.emit(reply)

    def enroll_headset(self, owner):
        if owner != self.owner or not self.native.enrolling:
            raise RuntimeError('The initiating encrypted setup session has ended.')
        try:
            self.native.finish_enrollment()
        except ProtocolError as error:
            raise RuntimeError('Could not save headset ownership.') from error
        print('Initiating headset ownership saved.', flush=True)

    def cancel_setup(self, owner):
        if owner is None or owner != self.tablets.owner:
            return
        try:
            self.tablets.cancel(owner)
        except (OSError, RuntimeError, ValueError) as error:
            print('Tablet cleanup will retry after Bluetooth returns: ' + str(error), flush=True)
        if self.tablets.phase not in ('scanning', 'pairing', 'connecting', 'verifying') and not (
                self.owner and (self.native.observing or self.native.approval_pending)):
            self.capture.deactivate()

    def release(self, owner):
        if owner != self.owner or owner is None:
            return
        self.usb.stop_preview()
        self.cancel_setup(owner)
        self.native.disconnect()
        self.capture.observe(False)
        if self.tablets.phase not in ('scanning', 'pairing', 'connecting', 'verifying'):
            self.capture.deactivate()
        self.owner = self.emit = self.busy = self.close_connection = None
        self.direct_usb = None
        self.transport, self.queued = None, lambda: None
        print('Headset link closed; existing trust retained.', flush=True)

    def button(self, code, value):
        if self.owner:
            self.native.tablet(self.capture.attached)
            self.emit(self.native.button(code, value))

    def tick(self):
        self.usb.expire_preview()
        try:
            self.tablets.tick()
        except (OSError, RuntimeError, ValueError) as error:
            if self.tablets.owner:
                self.cancel_setup(self.tablets.owner)
            self.tablets.message = 'Bluetooth tablet management is unavailable; reconnect the adapter.'
        try:
            if self.owner and self.native.observing and self.usb.drawing_tablet.is_set():
                # Yield just the live preview. Pairing and administration
                # retain their existing exclusive lease.
                self.close_connection()
                return
            self.sync_capture()
            if not self.owner:
                return
            self.emit(self.native.tick())
            observing = self.native.observing
            now = time.monotonic()
            if observing:
                self.record_stats(now)
                self.capture.check_pending()
                if self.capture.dirty or (not self.capture.pending and now - self.last_sample >= 1):
                    self.capture.enqueue(self.capture.sample())
                if not self.busy():
                    samples = self.capture.take_samples()
                    if samples:
                        data = b''.join(self.native.sample(sample) for sample in samples)
                        self.emit(data)
                        self.last_sample = now
                        if self.stats:
                            self.stats['records'] += len(samples)
                            self.stats['writes'] += 1
                            self.stats['bytes'] += len(data)
        except (ProtocolError, BufferError, TimeoutError, OSError, CaptureBusy) as error:
            if not self.owner:
                raise
            if self.stats and self.stats['started'] is not None:
                self.record_stats(time.monotonic(), force=True)
            print('Headset session ended: ' + str(error), flush=True)
            self.close_connection()

    def close(self):
        self.release(self.owner)
        self.usb.close()
        self.capture.close()
        self.native.close()
