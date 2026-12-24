# PLANK Package Layout

Use the exact machine-specific workflow in
`docs/development/build/release-build-runbook.md` for candidate builds and validation. This file
defines package contents; the runbook defines the repeatable release procedure
and known failure signatures.

Build scripts first assemble into a candidate work directory, then collect
gated packages under `artifacts/packages/{releases,candidates}/<version>/<os>/`.
See [artifact collection](../artifacts/README.md). Do not write flat package
copies or rename a feature package to look like a mainline release.

## Host RPM

The RHEL/Rocky package is named `plank-host` and installs:

- `/usr/bin/plank-host`, the public host launcher;
- `/usr/libexec/plank/plank-host`,
  `/usr/libexec/plank/plank-host-supervisor`, and
  `/usr/libexec/plank/plank-pam-broker` as private service
  implementations, plus assets under `/usr/share/plank/`;
- system units, `/etc/pam.d/plank-host`, the active `/etc/plank/host.conf`
  and the factory template `/usr/share/plank/host.conf.default`,
  Wacom udev and module-load rules, and the firewalld service definition;
- GPL/source-build metadata and all applicable third-party notices.

Starting with 1.8.5, the RPM installs the same defaults at both paths on
a fresh installation. Upgrades preserve local changes in `/etc/plank/host.conf`
and refresh the factory template. The Host reads only the active file.
When the same package is already installed, `dnf install` can do nothing.
Use `dnf reinstall` with that RPM to restore a missing factory template.

To intentionally reset all Host settings, run this after DNF succeeds
and before applying site overrides. Keep the existing file until the
template is available.

```bash
sudo install -o root -g root -m 0644 /usr/share/plank/host.conf.default /etc/plank/host.conf
```

The certificate, private key and workstation identity are separate files.
Reboot the workstation after installation to apply the settings.

Compile Sunshine with its asset path set to `/usr/share/plank`. The
application media libraries are linked into the qualified binary; ordinary OS
libraries are RPM requirements. The NVIDIA kernel/user driver, CUDA driver
interface, Xorg, and PAM remain platform-owned prerequisites and are not
bundled. Installation must not enable the firewalld service in a default zone
or add an interactive user to an authorization group automatically.

The production host omits Sunshine's browser configuration server, frontend
assets, Node/npm build dependency, and legacy RTSP setup listener. Required
client-facing NVHTTP/HTTPS authentication and native QUIC session, media,
input, event, and control services remain present. Sunshine's native
configuration file uses INI-style section headers with one globally scoped
`key = value` setting per line. The complete accepted-option
reference is in `apps/host/linux/docs/configuration.md`.

The RPM loads Linux `uhid` after reloading its udev rules so the active local
session receives the `/dev/uhid` ACL before Sunshine advertises exact Wacom
redirection. The module-load configuration repeats this setup at boot.

`plank-host.service` starts at boot and runs one root-owned machine
Sender. It follows logind's active local X11 session on `seat0` and attaches
the Sender to that session's validated display, Xauthority, and audio paths.
It never assumes a UID, display number, or Xauthority path. The service uses a
small capability set and read-only user homes; PAM remains in its own broker.
The RPM creates a stable local TLS keypair; its directory and private key are
readable only by root.
The certificate helper validates self-signing, RSA strength, validity dates,
matching key material, and the required DNS-only SAN profile. An upgrade
replaces an invalid certificate atomically but leaves an already-valid keypair
unchanged.

The PLANK workstation UUID is stored separately in
`/var/lib/plank/plank-state.json`. The root-only file is forced on
the machine Sender, so GDM and the logged-in desktop cannot appear
as different computers merely because they have different home directories.
The helper preserves an existing valid machine state and atomically replaces
invalid state. Pairing remains disabled and the file is not client trust state.

Host streaming diagnostics are written to the private persistent file
`/var/log/plank/host.log`. Supervisor, PAM-broker, and display-preparation
output is written to separate files in `/var/log/plank`; routine application
output is not duplicated into the system journal. The service creates the log
directory with mode `0700`, and both the internal logger and packaged
logrotate policy cap product logs at 10 MiB with 10 retained generations. The
explicit `log_path` in `plank-host.conf` prevents the machine Sender's private
`HOME` from selecting a hidden legacy Sunshine path.

Use the [Rocky build procedure](../docs/development/build/release-build-runbook.md)
to build an RPM. `scripts/package/build-host-rpm.sh` already runs
`scripts/build/build-host-package-binaries.sh`, including the checks for
development asset paths and unresolved runtime dependencies. Run the binary
builder separately only when you need the binaries alone.

### Tangent Element panels

Starting with Host 1.6.7, install ELRepo's `kmod-usbip` separately on Rocky
workstations that forward Tangent panels. DNF can install the base Host
without ELRepo. ELRepo owns the modules and their kernel compatibility links.
[Rocky installation and signing keys](https://github.com/instinctual/plank#install-and-connect)

Choose the driver for the kernel you intend to boot. For example, the tested
driver for `5.14.0-611.55.1.el9_7.x86_64` is `0.0-12.el9_7.elrepo`.
After importing the ELRepo keys, DNF can fetch and verify that exact package:

```bash
sudo dnf --exclude='kernel*' --setopt=localpkg_gpgcheck=1 install https://mirrors.liquidweb.com/ELRepo/archive/elrepo/el9/x86_64/RPMS/kmod-usbip-0.0-12.el9_7.elrepo.x86_64.rpm
```

At Host startup systemd tries to load `vhci_hcd` before PLANK opens the
controller. A workstation without the module starts ordinary sessions.
If you add the driver later, restart `plank-host.service` between sessions
or reboot into the intended kernel. To check an installation on that kernel,
run `modinfo -k "$(uname -r)" -n vhci-hcd` and `sudo modprobe vhci-hcd`.

Upgrading from a PLANK-bundled driver removes its RPM-owned files under
`extra/plank/`. ELRepo's files live under `extra/usbip/`. A loaded controller
stays in use until a controlled reload or reboot. An unmanaged driver at a
competing path requires administrator review. If a module is present during PLANK installation and
loading fails, the installer records it in `/var/log/plank/host-install.log`.

Panel traffic uses the authenticated PLANK session. The Ubuntu Client uses
system libusb and the active-seat udev rule for the four Element models.
[Panel forwarding and qualification](../docs/development/plans/tangent-panel-forwarding.plan)

## Client DEB

The Ubuntu package is named `plank-client` and installs the user-facing
executable directly at `/usr/bin/plank-client`, plus root-owned administrator
policy, desktop metadata, and third-party notices.
The [desktop FFmpeg lock](../scripts/build/desktop-ffmpeg.lock) selects the
private libraries installed in `/usr/lib/plank/`. The executable's
`$ORIGIN`-relative RUNPATH selects them without changing Ubuntu's loader
configuration or system FFmpeg. `BUILD-INFO` records the PLANK commit,
Client, streaming core and Kymux tree IDs, FFmpeg version and source checksum.
The package includes Kyber's AGPL and third-party notices. KyProto owns media FEC.
Qt Quick's QML modules are distribution-owned runtime dependencies and must be
declared explicitly because ELF dependency scanners cannot discover QML
imports. A fresh Ubuntu installation requires the Qt Quick, Controls, Layouts,
and Window QML module packages. It also requires Ubuntu's
`intel-media-va-driver-non-free`, which provides the `iHD_drv_video.so`
implementation behind the generic VA-API libraries used for Intel hardware
decoding. This package conflicts with and replaces the open variant.

Use the [Ubuntu Client job](../docs/development/build/github-builds.md#ubuntu-qt-client-qualification)
for a DEB. For a source build, follow the [dependency bootstrap](../docs/development/build/builder-vm-bootstrap.md)
and [package runbook](../docs/development/build/release-build-runbook.md).
The FFmpeg bootstrap prepares libraries. The Client build produces the executable.
`scripts/package/build-client-deb.sh` stages both and audits the packaged runtime.

The client is an interactive application and deliberately ships no systemd
user service or desktop autostart entry. Launch it from the PLANK
Client application icon or the `plank-client` command. Package
installation does not inspect or modify arbitrary user home directories.
Administrator-enforced client policy lives only in root-owned
`/etc/plank/client.conf`; the package registers it as a
Debian conffile. Its active `network.port` value defines the TCP/UDP port used
when a bookmark address omits an explicit port. Clients connect to workstations
by hostname or IP address. Apply any deployment boundary on the host firewall.

For a direct workstation launch, pass the host and username while supplying
the password on standard input:

```bash
plank-client stream 192.0.2.104 Desktop \
  --plank-user operator --plank-password-stdin
```

An interactive terminal disables echo while reading the password. For
automation, connect standard input to a protected credential provider. Never
put a password in the argument list, environment, URL, service file, or shell
history. An explicit CLI resolution such as `--resolution 2560x1440` overrides
native-display selection for that process only.

## Release Gates

For both packages, test clean install, upgrade, rollback, and uninstall in a
fresh target-OS image. Verify package signatures, file ownership/modes, unit
sandboxing, configuration preservation, no unresolved libraries, no files
outside the manifest, and no leftover service, PAM, udev, or virtual-input
state after removal. The host must also reject unsupported SELinux modes and
missing GPU prerequisites before starting a remote session.
