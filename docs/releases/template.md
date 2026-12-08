# PLANK @VERSION@

<!-- Summarize the changes since the previous public release. -->

## Client

<!-- Add user-visible Client changes, or remove this heading. -->

## Host

<!-- Add user-visible Host changes, or remove this heading. -->

## Install or upgrade the Rocky Linux 9 Host

Every Rocky 9 Host installation requires `kmod-usbip`, the driver PLANK uses
to forward Tangent panels. If the standard ELRepo repository is already enabled,
skip to the Host install command. Otherwise, enable ELRepo once before installing
or upgrading PLANK.

```bash
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-elrepo.org
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-v2-elrepo.org
sudo dnf install -y https://www.elrepo.org/elrepo-release-9.el9.elrepo.noarch.rpm
```

Download the Rocky Host RPM from this release and install it from the directory
where you saved it.

```bash
sudo dnf install ./plank-host-@VERSION@-1.el9.x86_64.rpm
```

Reboot the workstation after installing or upgrading PLANK Host.

DNF installs the driver as a dependency. For workstations pinned to an older
Rocky kernel, make the compatible ELRepo driver available to DNF before the
upgrade. [ELRepo setup and signing keys](https://www.elrepo.org/wiki/doku.php?id=start#get_started)
