# PLANK Client header snapshot

Source repository: `instinctual/plank-client` (GPL-3.0-or-later)

Source commit: `4b0b569b847a708d0b55535c715f8e16ef906b65`

CMake verifies these unmodified headers before building on Linux.

| Vendored file | Upstream path |
| --- | --- |
| `wacomidentity.h` | `app/streaming/input/wacomidentity.h` |
| `plank.h` | `moonlight-common-c/moonlight-common-c/src/plank.h` |

The Linux reader in ../../src/linuxrawwacom.cpp and its header derive from
the same commit's app/streaming/input/linuxrawwacom.cpp and linuxrawwacom.h.
PLANK now maintains the reader here under GPL-3.0-or-later. It uses a Linux
event descriptor for wakeups and suspends forwarding across tablet outages.
