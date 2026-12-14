# PLANK @VERSION@

<!-- Summarize the changes since the previous public release. -->

[Full PLANK changelog (plain text)](https://raw.githubusercontent.com/instinctual/plank/v@VERSION@/CHANGELOG.txt)

## Client

<!-- Add user-visible Client changes, or remove this heading. -->

## Host

<!-- Add user-visible Host changes, or remove this heading. -->

## Install or upgrade the Rocky Linux 9 Host

Download the Rocky Host RPM and run this command from the directory where you
saved it. The exclusion keeps DNF on the workstation's existing kernel.

```bash
sudo dnf --exclude='kernel*' install ./plank-host-@VERSION@-1.el9.x86_64.rpm
```

Reboot the workstation after installing or upgrading PLANK Host.

### Optional Tangent Element panels

Only Hosts forwarding panels need ELRepo's `kmod-usbip`. Provision ELRepo once
and choose a driver for the kernel you intend to boot. If the enabled repository
has that build, install it as follows. On a pinned kernel, substitute the exact
signed RPM for `kmod-usbip` in the last command.
[Pinned-kernel installation](https://github.com/instinctual/plank/blob/main/packaging/README.md#tangent-element-panels) · [ELRepo setup and signing keys](https://www.elrepo.org/wiki/doku.php?id=start#get_started)

```bash
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-elrepo.org
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-v2-elrepo.org
sudo dnf install -y https://www.elrepo.org/elrepo-release-9.el9.elrepo.noarch.rpm
sudo dnf --exclude='kernel*' install kmod-usbip
```

Install the driver before the planned reboot, or restart `plank-host.service`
between sessions if you add it later.
