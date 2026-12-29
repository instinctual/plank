# PLANK

PLANK (Playa Connekt) is an open-source remote desktop for video editing,
color grading, and visual effects. Your applications and footage stay on
your Linux or Mac workstation while you work from another computer or
an Apple Vision Pro.

[Download PLANK](https://github.com/instinctual/plank/releases) ·
[Changelog (plain text)](CHANGELOG.txt) ·
[Client guide](docs/user/client-interface.md) ·
[Documentation](docs/README.md) ·
[Build from source](docs/development/build/from-source.md) ·
[Contribute](CONTRIBUTING.md)

For everyday use, start with the [latest published release](https://github.com/instinctual/plank/releases/latest).
Its notes list the installers and upgrade steps for that version. The guides
on `main` may describe changes still in testing.

## What you can do

- Sign in to a workstation with no monitor attached or pick up a session you
  left open at the studio.
- Save different setups for the same workstation. For example, use one
  bookmark for your laptop and another for two monitors at your desk.
- Wake an offline workstation from its bookmark when your administrator
  has enabled [Wake PC](docs/user/client-interface.md#wake-an-offline-workstation).
- Stream up to 10-bit 4:4:4 video on supported hardware to preserve fine
  color detail in text, graphics, and footage.
- Use a Wacom tablet with pen pressure, listen to desktop audio, and copy
  and paste text between computers.

## What you need

Install **PLANK Host** on the workstation that runs your applications.
Install **PLANK Client** on the computer in front of you. You can mix Linux
and macOS.

| Install | Linux | Mac |
| --- | --- | --- |
| **Host** | Rocky Linux 9.7 or compatible RHEL 9, x86-64, NVIDIA graphics and X11 | Apple Silicon, macOS 26.7 or newer |
| **Client** | Ubuntu 26.04, x86-64, Wayland | Apple Silicon, macOS 26.7 or newer |

The Client needs to reach the Host, usually over your local network or VPN.
PLANK encrypts the connection and uses **port 28989** for both TCP and UDP
by default.

## Install and connect

1. [Download the Host and Client](https://github.com/instinctual/plank/releases)
   from the same release. Check the release notes for any upgrade instructions.
2. Install each package on its computer.
   - **Mac** — Choose the signed, notarized `plank-host` or `plank-client`
     `.pkg`. The Host requires FileVault to be off. Follow the
     [permission prompts](docs/user/permissions.md).
   - **Linux** — Use the commands below. Reboot the Rocky workstation after
     installing or upgrading the Host.
3. Open PLANK Client, click **+**, enter the workstation’s address, and
   check the bookmark name. Choose **Save bookmark**.
4. Click the bookmark and sign in with your workstation username and password.

Click **Internet** or **VPN** in the launcher to see [which checks passed](docs/user/client-internet-connectivity.md).
VPN appears when your administrator enables it. **VPN: 4/5** means four
of five targets replied. All five must reply for **VPN: OK**.

During a session, pause the pointer at the top center of the window to reveal
the toolbar. You can adjust video quality or switch between fullscreen and
windowed mode.

On a Mac Host with a monitor, PLANK shows the main display during sign-in.
After sign-in, the physical monitor and your remote desktop can show
different windows. An administrator can enable
[display mirroring](docs/user/macos-configuration.md) to show the same
desktop on both. Anyone looking at the monitor can then see your session.
Mirroring is off by default. PLANK restores the previous layout when the
session ends.

<details>
<summary>Linux installation commands</summary>

Run the command for your computer from the folder where you saved the
installer. Replace the example filename with the one you downloaded.

**Rocky Linux Host** — keep the workstation’s existing kernel.

For versions 1.5.03 through 1.6.6, follow the release’s ELRepo instructions
first. Those versions require the panel driver even if you don’t use a panel.

```bash
sudo dnf --exclude='kernel*' install ./plank-host-VERSION-RELEASE.el9.x86_64.rpm
```

Upgrading the Rocky Host keeps your settings in `/etc/plank/host.conf`.
Leave that file in place. Starting with 1.8.5, the installer also supplies
a [clean copy of the defaults](packaging/README.md#host-rpm) at
`/usr/share/plank/host.conf.default`.

**Ubuntu Client**

```bash
sudo apt install ./plank-client_VERSION_amd64.deb
```

If Ubuntu asks about a customized `/etc/plank/client.conf`, keep the local
version to preserve your settings. The installer adds missing connectivity
settings automatically.

</details>

<details>
<summary>Optional Tangent Element panels on Linux</summary>

To use a panel connected to an Ubuntu Client, install the USB/IP driver on
the Rocky Host and select the panel in the bookmark’s **USB devices** tab.

Choose a driver that matches the kernel you intend to boot. If ELRepo carries
the matching driver, run these commands on the Host. For a pinned kernel,
follow the [driver selection guide](packaging/README.md#tangent-element-panels).

```bash
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-elrepo.org
sudo rpm --import https://www.elrepo.org/RPM-GPG-KEY-v2-elrepo.org
sudo dnf install -y https://www.elrepo.org/elrepo-release-9.el9.elrepo.noarch.rpm
sudo dnf --exclude='kernel*' install kmod-usbip
```

Install the driver before rebooting, or restart `plank-host.service` between
sessions if you add it later.

</details>

## Apple Vision Pro

[PLANK Vision](apps/apple-client/visionos-native/) connects to Linux and Mac
Hosts. Open different workstations in separate windows, or show two Linux
displays side by side in one window.

The optional [PLANK AVP Relay](apps/avp-relay/) connects a Wacom tablet,
USB keyboard or USB mouse to your session. Install the
[Linux relay package](apps/avp-relay/docs/complete-relay-installation.md)
on the relay hardware. Invited testers install Vision and Relay Setup
on the headset through TestFlight.

The [native Mac and iPad pilots](apps/apple-client/) share code with Vision.
For everyday Mac desktop use, install the **PLANK Client** PKG.

## Credits and licensing

PLANK builds on [Sunshine](https://github.com/LizardByte/Sunshine),
[Moonlight Qt](https://github.com/moonlight-stream/moonlight-qt),
[Kyber](https://gitlab.com/kyber), and other open-source projects.

Each component retains its own license and copyright notices. The
[PLANK transport library](protocol/plank-transport/) is licensed under
AGPL-3.0-or-later.
