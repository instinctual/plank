"""Exercise the shipped kernel-ceiling guards without touching the real OS."""
from pathlib import Path
import os
import shlex
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class SocketBufferPolicyTests(unittest.TestCase):
    def test_packages_ship_only_the_allowed_maximum_in_each_file(self):
        spec = (ROOT / 'packaging/host/linux/rpm/plank-host.spec').read_text()
        for name, assignment in (('10-plank-receive-buffer.conf', 'net.core.rmem_max = 4194304'),
                                 ('10-plank-send-buffer.conf', 'net.core.wmem_max = 2097152')):
            with self.subTest(policy=name):
                source = 'packaging/common/linux/' + name
                assignments = [line.strip() for line in (ROOT / source).read_text().splitlines()
                               if line.strip() and not line.lstrip().startswith('#')]
                self.assertEqual(assignments, [assignment])
                self.assertIn('%config(noreplace) /etc/sysctl.d/' + name, spec.splitlines())
                for builder in ('build-host-rpm.sh', 'build-client-deb.sh'):
                    self.assertIn(source, (ROOT / 'scripts/package' / builder).read_text())

    def run_hook(self, product, receive, send, *, isolated=False, sysctl_status=0):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for name in ('proc/sys/net/core', 'usr/lib/systemd', 'var/log/plank'):
                (base / name).mkdir(parents=True)
            for key, ceiling in (('rmem_max', receive), ('wmem_max', send)):
                if ceiling is not None:
                    (base / 'proc/sys/net/core' / key).write_text(str(ceiling) + '\n')
            invocation = base / 'invocation'
            command = base / 'usr/lib/systemd/systemd-sysctl'
            command.write_text('#!/bin/sh\nprintf "%s\\n" "$@" >> ' + shlex.quote(str(invocation)) +
                               f'\nexit {sysctl_status}\n')
            command.chmod(0o755)
            if product == 'client':
                script = (ROOT / 'packaging/client/linux/deb/postinst').read_text()
            else:
                spec = (ROOT / 'packaging/host/linux/rpm/plank-host.spec').read_text()
                script = spec[spec.index('if [ -r /proc/sys/net/core/'):spec.index('/usr/bin/udevadm control')]
            # Remap every absolute system path; execute the actual package hook
            # conditional and arguments, not a reimplementation of its policy.
            for prefix in ('/etc/', '/proc/', '/usr/', '/var/'):
                script = script.replace(prefix, str(base) + prefix)
            hook = base / 'hook'
            hook.write_text(script)
            env = {**os.environ, 'DPKG_ROOT': str(base / 'isolated') if isolated else ''}
            subprocess.run(['sh', str(hook), 'configure'], env=env, check=True,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            return invocation.read_text().splitlines() if invocation.exists() else []

    def test_installation_applies_only_the_ceilings_below_their_own_limits(self):
        receive = '--prefix=/net/core/rmem_max'
        send = '--prefix=/net/core/wmem_max'
        for product in ('host', 'client'):
            with self.subTest(product=product):
                self.assertEqual(self.run_hook(product, 212992, 212992), [receive, send])
                self.assertEqual(self.run_hook(product, 4194303, 16777216), [receive])
                self.assertEqual(self.run_hook(product, 16777216, 2097151), [send])
                self.assertEqual(self.run_hook(product, 4194304, 2097152), [])
                self.assertEqual(self.run_hook(product, 16777216, 16777216), [])
                self.assertEqual(self.run_hook(product, None, 212992), [send])
                self.assertEqual(self.run_hook(product, 212992, None), [receive])
                self.assertEqual(self.run_hook(product, 212992, 212992, sysctl_status=1), [receive, send])

    def test_isolated_debian_installation_does_not_change_the_running_kernel(self):
        self.assertEqual(self.run_hook('client', 212992, 212992, isolated=True), [])


if __name__ == '__main__':
    unittest.main()
