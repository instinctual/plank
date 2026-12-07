/* No GPU is required to exercise reply validation and renderer disappearance. */
#include "receiver.h"
#include <assert.h>
#include <poll.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

struct plank_capture_gpu *plank_capture_gpu_create(size_t bytes, int *fd) {
    (void)bytes; (void)fd;
    assert(!"unreachable desktop must not trigger a GPU allocation");
    return NULL;
}
void plank_capture_gpu_free(struct plank_capture_gpu *gpu) { assert(!gpu); }

static void check_response(unsigned kind, unsigned seq, bool success) {
    int s[2];
    assert(socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, s) == 0);
    pid_t child = fork();
    assert(child >= 0);
    if (!child) {
        close(s[0]);
        struct pollfd p = {.fd = s[1], .events = POLLIN};
        assert(poll(&p, 1, 1000) == 1);
        struct plank_capture_record r;
        assert(plank_capture_recv(s[1], &r, NULL) && r.kind == PLANK_CAPTURE_NEXT && r.sequence == 1);
        r.kind = kind; r.sequence = seq;
        if (kind) assert(plank_capture_send(s[1], &r, -1));
        close(s[1]);
        _exit(0);
    }
    close(s[1]);
    struct plank_capture_receiver r = {.peer = s[0]};
    assert(plank_capture_receiver_next(&r) == success);
    if (success) assert(r.captured_us > 0);
    else assert(r.peer == -1);
    plank_capture_receiver_disconnect(&r);
    assert(r.peer == -1);
    int status;
    assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && !WEXITSTATUS(status));
}

int main(void) {
    check_response(PLANK_CAPTURE_FRAME, 1, true);
    check_response(PLANK_CAPTURE_FRAME, 0, false);
    check_response(PLANK_CAPTURE_NEXT, 1, false);
    check_response(0, 1, false);
    int s[2]; assert(socketpair(AF_UNIX, SOCK_SEQPACKET, 0, s) == 0);
    struct plank_capture_receiver r = {.peer = s[0]};
    assert(!plank_capture_receiver_next(&r));  /* Stalled compositor gets a bounded deadline. */
    assert(r.peer == -1 && !plank_capture_receiver_next(&r));
    plank_capture_receiver_disconnect(&r); close(s[1]);
    struct plank_capture_record geom = {.width=100, .height=100, .desktop_width=100, .desktop_height=100};
    assert(plank_capture_receiver_open(&r, getuid(), "invalid", geom) == 0);
    puts("native10_receiver_recovery_gate=pass");
    return 0;
}
