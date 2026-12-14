# SPDX-License-Identifier: GPL-3.0-or-later
"""Run on synthetic device pipes only. Never open the runner's USB devices."""
import json
import os
from pathlib import Path
import socket
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from avp_relay.core import RelayCore
from avp_relay.usb_input import USBDevices, Reports, PACKET, EVENT

TOKEN, PEER = 'a'*64, 'b'*64


class InputTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.usb = USBDevices(self.temp.name, lambda: {TOKEN: ('keyboard', 'Keyboard', '1-1', '', '')})
        self.cmd = dict(version=1, id=1, op='usb-input', action='sync', kind='',
                        device='', clientIdentity=PEER)

    def test_approval(self):
        core = RelayCore.__new__(RelayCore)
        core.usb = self.usb
        core.owner = 'setup'
        for owner, auth, enrolling, draw in [('other', True, False, False), ('setup', False, False, True),
                                              ('setup', False, False, False), ('setup', True, True, False)]:
            self.assertFalse(json.loads(core.request(json.dumps(self.cmd), owner, auth, enrolling,
                                                    drawing_only=draw))['ok'])
        self.assertEqual(self.usb.clients, set())
        data = json.dumps(self.cmd).encode()
        self.assertEqual(json.loads(core.request(data, 'setup', True))['previewVersion'], 2)
        self.assertEqual(USBDevices(self.temp.name).clients, {PEER})
        self.assertFalse(json.loads(core.request(data[:-1]+b',"id":2}', 'setup', True))['ok'])
        with self.assertRaises(ValueError):
            self.usb.request(dict(self.cmd, kind='mouse'))
        with self.assertRaises(ValueError):
            self.usb.request(dict(self.cmd, clientIdentity='0'*64))

    def test_old_port_selection_keeps_only_its_headset(self):
        self.usb.path.write_text(json.dumps({'keyboard': ['e'*64, PEER], 'mouse': ['bad', 'd'*64]}))
        upgraded = USBDevices(self.temp.name)
        self.assertEqual(upgraded.clients, {PEER})
        self.assertEqual(upgraded.connected(self.usb.scan(), 'keyboard'), TOKEN)
        self.assertIsNone(upgraded.connected({}, 'keyboard'))
        multiple = dict(self.usb.scan())
        multiple['e'*64] = ('keyboard', 'Second', '1-2', '', '')
        self.assertIsNone(upgraded.connected(multiple, 'keyboard'))

    def test_hotplug_does_not_require_setup_or_a_fixed_usb_port(self):
        self.usb.request(self.cmd)
        self.usb.running.set()
        inventory = {}
        self.usb.scan = lambda: inventory.copy()
        with patch('avp_relay.usb_input.open_device') as acquire:
            left, right = socket.socketpair(type=socket.SOCK_SEQPACKET)
            with left, right:
                worker = threading.Thread(target=self.usb._serve, args=(left,2,PEER), daemon=True)
                right.settimeout(3)
                worker.start()
                try:
                    self.assertEqual(right.recv(10), bytes(10))
                    for port, token in [('1-1', TOKEN), ('1-2', 'e'*64)]:
                        reader, writer = os.pipe()
                        acquire.return_value = reader
                        inventory[token] = ('keyboard','Test',port,'','')
                        try:
                            self.assertEqual(right.recv(10), PACKET.pack(0,2,0,0,0,0))
                            os.write(writer, EVENT.pack(0,0,1,42,1))
                            self.assertEqual(right.recv(10), PACKET.pack(2,1,225,0,0,0))
                        finally:
                            inventory.clear()
                            os.close(writer)
                        self.assertEqual(right.recv(10), bytes(10))
                finally:
                    right.shutdown(socket.SHUT_RDWR)
                    worker.join(2)
                    self.usb.close()
                self.assertEqual(acquire.call_count, 2)
                self.assertFalse(self.usb.busy)

    def open_preview(self, kind='keyboard'):
        reader, writer = os.pipe2(os.O_NONBLOCK)
        self.addCleanup(os.close, writer)
        self.addCleanup(self.usb.close)
        self.usb.scan = lambda: {TOKEN: (kind, 'Synthetic', '1-1', '', '')}
        self.base = dict(op='usb-preview', version=1, previewVersion=2, id=1)
        with patch('avp_relay.usb_input.open_device', return_value=reader):
            reply = self.usb.preview_request(dict(self.base, action='start', device=TOKEN, kind=kind), 'setup')
        self.assertEqual(reply['kind'], kind)
        return reader, writer

    def sample(self, owner='setup'):
        return self.usb.preview_request(dict(self.base, action='read'), owner)['sample']

    def test_live_keyboard_snapshot_is_ephemeral_and_owner_bound(self):
        reader, writer = self.open_preview()
        for code, value in [(42,1), (30,1), (30,2), (30,0), (42,0), (48,1), (48,0), (48,1), (48,0), (14,1)]:
            os.write(writer, EVENT.pack(0,0,1,code,value))
        with self.assertRaises(ValueError):
            self.sample('second connection')
        self.assertEqual(self.sample(), dict(strokes=[260, 5, 5, 42]))
        self.assertEqual(self.sample(), dict(strokes=[]))
        for code, value in [(29,1), (46,1), (46,0), (29,0)]:
            os.write(writer, EVENT.pack(0,0,1,code,value))
        self.assertEqual(self.sample(), dict(strokes=[]))
        self.usb.preview_request(dict(self.base, action='stop'), 'setup')
        self.assertIsNone(self.usb.preview)
        with self.assertRaises(OSError):
            os.fstat(reader)
        with self.assertRaises(ValueError):
            self.sample()

    def test_live_mouse_coalesces_axes_and_reports_taps_and_both_wheels(self):
        _, writer = self.open_preview('mouse')
        for action, code, value in [(2,0,3), (2,1,-2), (1,272,1), (2,8,1), (2,11,120),
                                    (0,0,0), (2,0,4), (1,272,0), (1,273,1), (2,6,-1), (0,0,0)]:
            os.write(writer, EVENT.pack(0,0,action,code,value))
        self.assertEqual(self.sample(), dict(buttons=4, pressed=5, motion=[7,-2,120,-120]))
        self.assertEqual(self.sample(), dict(buttons=4, pressed=0, motion=[0,0,0,0]))
        os.write(writer, EVENT.pack(0,0,0,3,0))
        with self.assertRaises(ValueError):
            self.sample()
        self.assertIsNone(self.usb.preview)

    def test_preview_requires_continuous_foreground_reads(self):
        with patch('avp_relay.usb_input.time.monotonic') as clock:
            clock.return_value = 100
            reader, _ = self.open_preview()
            for second in range(101, 165):
                clock.return_value = second
                self.assertEqual(self.sample(), dict(strokes=[]))
            clock.return_value = 166
            self.usb.expire_preview()
            self.assertIsNone(self.usb.preview)
            with self.assertRaises(OSError):
                os.fstat(reader)

    def test_tablet_only_route_yields_preview_without_opening_usb_devices(self):
        self.usb.running.set()
        left, right = socket.socketpair(type=socket.SOCK_SEQPACKET)
        with left, right, patch('avp_relay.usb_input.open_device') as acquire:
            worker = threading.Thread(target=self.usb._serve, args=(left, 1, PEER), daemon=True)
            worker.start()
            try:
                self.assertTrue(self.usb.drawing_tablet.wait(timeout=1))
                with self.assertRaises(BlockingIOError):
                    right.recv(10, socket.MSG_DONTWAIT)
                acquire.assert_not_called()
            finally:
                right.shutdown(socket.SHUT_RDWR)
                worker.join(timeout=1)
                self.usb.close()
            self.assertFalse(self.usb.drawing_tablet.is_set())

    def test_preview_invalid_device_and_desktop_ownership(self):
        cmd = dict(op='usb-preview', version=1, previewVersion=2, id=1, action='start', device=TOKEN, kind='keyboard')
        with patch('avp_relay.usb_input.open_device') as acquire:
            for change in [dict(kind='tablet'), dict(id=True), dict(version=2), dict(previewVersion=1), dict(device='b'*64),
                           dict(kind=['mouse']), dict(other=True)]:
                with self.assertRaises(ValueError):
                    self.usb.preview_request(dict(cmd, **change), 'setup')
            self.usb.busy.add('mouse')
            with self.assertRaises(ValueError):
                self.usb.preview_request(cmd, 'setup')
            acquire.assert_not_called()

    def test_button_motion_scroll_and_keys(self):
        mouse = Reports('mouse')
        for a,c,v in [(1,274,1),(2,0,3),(2,1,-2),(2,6,1),(2,12,120)]:
            self.assertIsNone(mouse.event(a,c,v))
        self.assertEqual(mouse.event(0,0,0), bytes([4,2,3,0,254,255,0,0,120,0]))
        self.assertIsNone(mouse.event(0,0,0))
        mouse.event(1,274,0)
        self.assertEqual(mouse.event(0,0,0), bytes([4])+bytes(9))
        keyboard = Reports('keyboard')
        self.assertIsNone(keyboard.event(1,42,0))
        self.assertEqual(keyboard.event(1,42,1), bytes([2,1,225])+bytes(7))
        self.assertIsNone(keyboard.event(1,42,2))
        self.assertEqual(keyboard.event(1,42,0), bytes([2,0,225])+bytes(7))
        with self.assertRaises(OSError):
            mouse.event(0,3,0)

    def test_source_binding_and_disconnect(self):
        self.usb.request(self.cmd)
        self.usb.running.set()
        for peer in ('c'*64, PEER):
            with self.subTest(peer=peer):
                left,right = socket.socketpair(type=socket.SOCK_SEQPACKET)
                with left,right:
                    reader,writer = os.pipe()
                    with patch('avp_relay.usb_input.open_device', return_value=reader) as acquire:
                        right.settimeout(2)
                        worker=threading.Thread(target=self.usb._serve,args=(left,2,peer),daemon=True)
                        worker.start()
                        try:
                            state=right.recv(10)
                            if peer != PEER:
                                acquire.assert_not_called()
                                os.close(reader)
                                self.assertEqual(state,bytes(10))
                            else:
                                self.assertEqual(state,PACKET.pack(0,2,0,0,0,0))
                                os.write(writer,EVENT.pack(0,0,1,42,1))
                                self.assertEqual(right.recv(10),PACKET.pack(2,1,225,0,0,0))
                        finally:
                            os.close(writer)
                        if peer == PEER:
                            self.assertEqual(right.recv(10),bytes(10))
                        right.shutdown(socket.SHUT_RDWR)
                        worker.join(1)
                        self.assertFalse(worker.is_alive())
        self.usb.close()


if __name__ == '__main__':
    unittest.main()
