# Quinn UDP receive backport

The base is the published `quinn-udp 0.5.16` crate. Its archive SHA-256 is
`af66907df18639dcf4db56ca65490cabc4b27a97dbadd96f2926cca73298f016`.
Commit `196018f7` contains that archive's original 16 files, including both
licenses and the upstream test suite.

PLANK backports upstream commit `6fd482f89daec43911b028e285ba54a34442f7d1`.
In this release the Linux batch, Apple batch and single-datagram paths all
live in `src/unix.rs`. Each initializes its source-address storage before the
receive syscall. The decoder borrows the initialized storage directly for
IPv4 and IPv6. [Upstream PR #3043](https://github.com/quinn-rs/quinn/pull/3043)

The two truncation tests allow up to two seconds for loopback delivery. The
nonblocking test peeks at the datagram before asserting how an empty queue is
handled. A successful send can precede socket readability on macOS.

The production Cargo lock resolves Quinn 0.11.12 to this directory. Bootstrap
and package preflight check that resolution and the backported source digest.
The crate's own lockfile is for running upstream tests. When a compatible
release includes the fix, qualify it with the UDP receive tests and the PLANK
loss matrices before removing the override.
