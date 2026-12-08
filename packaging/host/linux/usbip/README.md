# Tangent USB/IP controller for Rocky Linux

The PLANK Host RPM includes the signed `vhci-hcd` driver that lets TangentHub
see a forwarded Element panel as a USB device. The RPM carries two builds for
the Rocky Linux 9.7 and 9.9 kernel families. Installing the Host works offline.

| Kernel family | Driver build | Kernel used to build the module |
| --- | --- | --- |
| EL9.7 | `0.0-12.el9_7.elrepo` | `5.14.0-611.5.1.el9_7.x86_64` |
| EL9.9 | `0.0-14.el9_9.elrepo` | `5.14.0-741.20.1.el9_9.x86_64` |

On installation, Rocky's `weak-modules` checks each driver against the
versioned symbols exported by each installed kernel. A compatible update can
use the module even when its patch version differs. The running kernel then
loads the selected module. If neither build matches or loading fails, the
installer reports which kernel is affected in `/var/log/plank/host-install.log`.
Ordinary remote desktop sessions remain available. Secure Boot remains an
outstanding installed qualification.

For each build, the RPM includes the complete corresponding ELRepo source RPM
in `/usr/share/doc/plank-host/usbip/` and the GPLv2 license in
`/usr/share/licenses/plank-host/`. The binary and source RPM signatures were
verified with the published ELRepo key before pinning their digests. The
packager extracts only the selected module and preserves its signed bytes
through lossless XZ compression. Finished-RPM checks verify each module and
its corresponding source. [Build inputs](inputs.json) · [ELRepo signing key](https://www.elrepo.org/wiki/doku.php?id=key)
