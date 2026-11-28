# Host Session Supervisor

PLANK revision 0.18 evolves the graphical-login host user service into
`plank-host.service`, a persistent machine-level Sender supervisor. The
supervisor starts at boot and asks `systemd-logind` for the active local X11
session on `seat0`. It accepts only `user` or `greeter` session classes in the
`active` state; remote, inactive, Wayland, TTY, lock-screen, and non-`seat0`
sessions are rejected.

No account, UID, display, or Xauthority path is fixed in code. For the selected
session, the supervisor resolves the UID through NSS and scans only processes
that logind assigns to that same session. It copies a small environment
whitelist (`DISPLAY`, `XAUTHORITY`, `XDG_RUNTIME_DIR`, and the session bus),
requires a local display, and verifies that the runtime directory and regular
Xauthority file belong to the selected UID.

The supervisor owns one machine-level Sender identity and launches its media
worker as root. The worker
keeps `HOME=/var/lib/plank`, clears the inherited environment, and
receives only the selected session's validated X11 and runtime values. For
audio it receives the selected account's owned PulseAudio socket and cookie;
neither path is reused after a logind transition. This follows the persistent
workstation-Sender lifecycle used by current RGS instead of creating a
different host identity for every desktop owner.

Sunshine accepts an account only after receiving a versioned attachment update
over an inherited `SOCK_SEQPACKET` channel whose peer credentials prove that the
root supervisor created it. Each bounded update includes a monotonic generation,
the logind session identity, and a validated environment whitelist. Sunshine
rechecks the active seat and path ownership before acknowledging the update.
Malformed, stale, inactive, remote, or non-seat0 updates are rejected.

At GDM any valid non-root PAM account is eligible. In a user session, the PAM
account UID must equal the active seat owner. When logind selects a different
graphical session, the supervisor deliberately replaces the Sunshine media
worker. A fresh process is required because NVIDIA NvFBC/GLX cannot be safely
reinitialized after the X server that created it has exited. The machine
supervisor, TLS identity, state file, and workstation UUID remain stable.

At boot the media worker qualifies capture and encoding before admitting a
session. If the graphics driver or X display starts late, discovery and PAM
authentication stay available. Authorized desktop requests return PLANK status
503 with a retry message. If the NVIDIA UVM device node is absent at startup,
the worker gives udev one second to create it before the first driver call.
Later attempts call the driver even on systems that create the node on demand.
The worker repeats capture discovery and real encoder
tests after 1, 2, 4, 8 and 16 seconds, then every 30 seconds until video is ready.
A successful probe publishes the capabilities together and ends the retries.

The client masks this bounded replacement. It retains the successful PAM
credentials only in memory for the active stream, displays a reconnect overlay,
stops the old transport, retries authentication for up to 20 seconds, and starts
a fresh Desktop stream. Passwords and one-use tokens are cleared when consumed
or when the session ends; they are never written to settings, arguments,
environment variables, or logs. A local disconnect does not trigger reconnect.

A new launch synchronously joins any stopped native media session before evaluating the
process-less Desktop reservation. If no accepted or running session still owns
the reservation, the host clears it and admits the replacement launch
immediately. Ownership remains explicit while native setup is queued or
negotiating, so a second client cannot enter through the interval before media
starts. A genuinely active owner returns a typed conflict immediately instead
of triggering a timed poll.

After explicit confirmation, the same authenticated desktop owner may transfer
the single controlling PLANK session to a different client. The Host revokes
old input first, sends a reliable displaced-session reason, joins the old
stream, and then applies the replacement client's display and media request.
The Host OS login and applications remain intact. The displaced client does
not reconnect and clearly reports the transfer. A different PAM account still
cannot take over a desktop it does not own, and unattended clients can never
initiate a transfer without local confirmation.

PLANK workers perform their NvFBC and encoder probe before opening the
HTTP interface. They do not repeat Sunshine's generic hotplug probe while a
Desktop launch or resume is beginning; the supervisor replaces the worker when
the graphical session changes. This prevents encoder probing from racing active
NvFBC capture during rapid or collaborative reconnects.

The Sender uses the root-managed state file
`/var/lib/plank/plank-state.json`. The former per-user
state would assign separate workstation UUIDs to GDM and the desktop owner,
causing the client to reject the post-login worker as a different computer.
The packaged launcher enforces the machine state path. The TLS identity is
likewise machine-scoped.

Worker options are system-wide in the sectioned INI file
`/etc/plank/host.conf`. The package generates a stable TLS
keypair under `/etc/plank/tls/`; its directory and private key are
`root:root` with modes `0700` and `0600`.

Stage B—creating a correctly registered graphical session directly after PAM
authentication—remains separate work. The supervisor does not replay a
password, inject GDM keystrokes, enable autologin, restart Xorg, or attach to a
desktop owned by another user. The client may briefly show its reconnect overlay
while logind and Xorg publish the replacement desktop.

PAM connections are now opened only by the supervisor at the fixed root-only
broker path. A separate inherited `SOCK_SEQPACKET` channel accepts only a
single-byte connection request and returns one connected broker descriptor
using `SCM_RIGHTS`. The worker checks the root supervisor peer and the root
broker peer, and receives descriptors close-on-exec. It sends credentials
directly through that socket; the supervisor never parses PAM messages. A
normal refusal leaves the channel usable; malformed, truncated, timed-out or
unexpected-descriptor exchanges fail closed. No socket permission is widened.

The Sunshine Sender still combines network, capture, media, and input functions
and therefore runs privileged. PAM remains a separate minimal broker. Root
remote login is denied by default and may be enabled only through the
root-owned `security.allow_root_login` setting; active-desktop ownership still
applies. Systemd limits the supervisor to
`CAP_DAC_READ_SEARCH` and `CAP_SYS_PTRACE`. Before `exec`, the child drops
`CAP_SYS_PTRACE`, leaving only `CAP_DAC_READ_SEARCH` for the selected user's
protected runtime and cookie paths. Read-only user homes, required address
families, and kernel/system protections apply to both. Collaboration can build
on this stable process identity, but still requires explicit viewer/controller
roles, input arbitration, and per-client lifecycle policy. Splitting
capture/input from the network-facing process remains a later hardening step.
