/** @file Bounded Unix-domain capture transport. */
#define _GNU_SOURCE
#include "wire.h"
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>

socklen_t plank_capture_address(struct sockaddr_un *address, uid_t uid, const char *display) {
    if (!display || *display++ != ':') return 0;
    size_t digits = strspn(display, "0123456789");
    if (!digits || digits > 5 || (display[digits] && strcmp(display + digits, ".0"))) return 0;
    memset(address, 0, sizeof(*address));
    address->sun_family = AF_UNIX;
    int n = snprintf(address->sun_path + 1, sizeof(address->sun_path) - 1,
                     "plank-native10-v1-%u-%.*s", (unsigned)uid, (int)digits, display);
    return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + n);
}

bool plank_capture_peer(int socket, uid_t uid) {
    struct ucred peer;
    socklen_t len = sizeof(peer);
    return getsockopt(socket, SOL_SOCKET, SO_PEERCRED, &peer, &len) == 0 &&
           len == sizeof(peer) && peer.pid > 0 && peer.uid == uid;
}

bool plank_capture_geometry(const struct plank_capture_record *r) {
    return r->width > 0 && r->height > 0 && r->width <= 8192 && r->height <= 8192 &&
           (uint64_t)r->width * r->height <= 16777216 &&
           r->desktop_width >= r->width && r->desktop_height >= r->height &&
           r->x >= 0 && r->y >= 0 && r->x <= r->desktop_width - r->width &&
           r->y <= r->desktop_height - r->height;
}

_Static_assert(sizeof(struct plank_capture_record) == 48 && offsetof(struct plank_capture_record, monotonic_us) == 40,
               "unexpected Native10 wire layout");

bool plank_capture_send(int socket, const struct plank_capture_record *record, int fd) {
    union { struct cmsghdr align; char data[CMSG_SPACE(sizeof(int))]; } control = {0};
    struct iovec io = {(void *)record, sizeof(*record)};
    struct msghdr msg = {.msg_iov = &io, .msg_iovlen = 1};
    if (fd >= 0) {
        msg.msg_control = control.data;
        msg.msg_controllen = sizeof(control.data);
        struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
        c->cmsg_level = SOL_SOCKET;
        c->cmsg_type = SCM_RIGHTS;
        c->cmsg_len = CMSG_LEN(sizeof(fd));
        memcpy(CMSG_DATA(c), &fd, sizeof(fd));
    }
    ssize_t n;
    do { n = sendmsg(socket, &msg, MSG_DONTWAIT | MSG_NOSIGNAL); } while (n < 0 && errno == EINTR);
    return n == (ssize_t)sizeof(*record);
}

bool plank_capture_recv(int socket, struct plank_capture_record *record, int *fd) {
    union { struct cmsghdr align; char data[CMSG_SPACE(sizeof(int) * 2)]; } control;
    struct iovec io = {record, sizeof(*record)};
    struct msghdr msg = {.msg_iov = &io, .msg_iovlen = 1, .msg_control = control.data,
                         .msg_controllen = sizeof(control.data)};
    if (fd) *fd = -1;
    ssize_t n;
    do { n = recvmsg(socket, &msg, MSG_DONTWAIT | MSG_CMSG_CLOEXEC); } while (n < 0 && errno == EINTR);
    if (n < 0) return false;
    bool valid = n == (ssize_t)sizeof(*record) && !(msg.msg_flags & (MSG_TRUNC | MSG_CTRUNC)) &&
                 record->magic == PLANK_CAPTURE_MAGIC && record->reserved == 0;
    int first = -1;
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&msg); c; c = CMSG_NXTHDR(&msg, c)) {
        if (c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS) { valid = false; continue; }
        size_t count = (c->cmsg_len - CMSG_LEN(0)) / sizeof(int);
        int *descriptors = (int *)CMSG_DATA(c);
        for (size_t i = 0; i < count; ++i) {
            if (first < 0) first = descriptors[i];
            else { close(descriptors[i]); valid = false; }
        }
    }
    if (first >= 0 && (!valid || !fd)) { close(first); return false; }
    if (fd) *fd = first;
    return valid;
}
