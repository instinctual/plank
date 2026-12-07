/** @file Receive a bounded publication notice and keep all GPU addresses Host-owned. */
#include "receiver.h"
#include <errno.h>
#include <poll.h>
#include <unistd.h>
#include <time.h>
#include <fcntl.h>

static int64_t now_us(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

static bool frame(struct plank_capture_receiver *r, int timeout_ms) {
    const int64_t deadline = now_us() + timeout_ms * 1000;
    struct pollfd p = {.fd = r->peer, .events = POLLIN};
    int ms = timeout_ms;
    int ready;
    while ((ready = poll(&p, 1, ms)) < 0 && errno == EINTR) {
        ms = (int)((deadline - now_us() + 999) / 1000);
        if (ms <= 0) return false;
    }
    struct plank_capture_record response;
    if (ready != 1 || !(p.revents & POLLIN) || !plank_capture_recv(r->peer, &response, NULL) ||
        response.kind != PLANK_CAPTURE_FRAME || response.sequence != r->sequence) return false;
    /* Only local monotonic capture timestamps inside this request are meaningful. */
    int64_t now = now_us();
    r->captured_us = response.monotonic_us > 0 && response.monotonic_us <= now &&
                     response.monotonic_us >= deadline - timeout_ms * 1000 - 1000 ?
                     response.monotonic_us : now;
    return true;
}

void plank_capture_receiver_disconnect(struct plank_capture_receiver *r) {
    if (r->peer >= 0) close(r->peer);
    r->peer = -1;
}

int plank_capture_receiver_open(struct plank_capture_receiver *r, uid_t uid, const char *display,
                               struct plank_capture_record geometry) {
    *r = (struct plank_capture_receiver){.peer = -1};
    struct sockaddr_un address;
    socklen_t len = plank_capture_address(&address, uid, display);
    if (!len || !plank_capture_geometry(&geometry)) return 0;
    r->peer = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (r->peer < 0) return -1;
    if (connect(r->peer, (struct sockaddr *)&address, len)) {
        int absent = errno == ECONNREFUSED || errno == ENOENT;
        plank_capture_receiver_disconnect(r);
        return absent ? 0 : -1;
    }
    if (!plank_capture_peer(r->peer, uid)) goto fail;
    int fd = -1;
    r->gpu = plank_capture_gpu_create((size_t)geometry.width * geometry.height * 4, &fd);
    if (!r->gpu) goto fail;
    /* CUDA supplies an OS file descriptor. Do not inherit it across exec. */
    int flags = fcntl(fd, F_GETFD);
    geometry.magic = PLANK_CAPTURE_MAGIC;
    geometry.kind = PLANK_CAPTURE_OPEN;
    geometry.sequence = 0;
    bool sent = flags >= 0 && !fcntl(fd, F_SETFD, flags | FD_CLOEXEC) &&
                plank_capture_send(r->peer, &geometry, fd);
    close(fd);
    if (sent && frame(r, 1500)) return 1;
fail:
    plank_capture_receiver_disconnect(r);
    plank_capture_gpu_free(r->gpu);
    r->gpu = NULL;
    return -1;
}

bool plank_capture_receiver_next(struct plank_capture_receiver *r) {
    struct plank_capture_record request = {.magic = PLANK_CAPTURE_MAGIC,
        .kind = PLANK_CAPTURE_NEXT, .sequence = ++r->sequence};
    if (r->peer >= 0 && plank_capture_send(r->peer, &request, -1) && frame(r, 500)) return true;
    plank_capture_receiver_disconnect(r);
    return false;
}
