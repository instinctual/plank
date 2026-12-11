/** @file Private, local interface between the active GNOME desktop and PLANK. */
#pragma once

#include <stdint.h>
#include <stdbool.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

enum { PLANK_CAPTURE_MAGIC = 0x50431001, PLANK_CAPTURE_OPEN = 1,
       PLANK_CAPTURE_NEXT, PLANK_CAPTURE_FRAME };

/** One fixed-size SOCK_SEQPACKET record. Only OPEN carries a descriptor. */
struct plank_capture_record {
    uint32_t magic, kind, sequence;
    int32_t x, y, width, height, desktop_width, desktop_height;
    uint32_t reserved;  ///< Keep the wire layout explicit across the local privilege boundary.
    int64_t monotonic_us;
};

/** Build a Linux abstract socket address scoped to a local X display and UID. */
socklen_t plank_capture_address(struct sockaddr_un *address, uid_t uid, const char *display);
/** Authenticate a connected local socket by Linux kernel credentials. */
bool plank_capture_peer(int socket, uid_t uid);
/** Validate geometry and cap a single dedicated RGB10 allocation. */
bool plank_capture_geometry(const struct plank_capture_record *record);
/** Send exactly one nonblocking record, optionally with an owned-by-caller FD. */
bool plank_capture_send(int socket, const struct plank_capture_record *record, int fd);
/** Receive one complete record. Close unexpected or truncated ancillary rights. */
bool plank_capture_recv(int socket, struct plank_capture_record *record, int *fd);

#ifdef __cplusplus
}
#endif
