/* No GPU is required to exercise reply validation and renderer disappearance. */
#include "receiver.h"
#include <assert.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

struct plank_capture_gpu { int allocated; };
static struct plank_capture_gpu slot;
static bool allow_slot;

struct plank_capture_gpu *plank_capture_gpu_create(size_t bytes, int *fd) {
    assert(allow_slot && !slot.allocated && bytes == 100 * 100 * 4);
    *fd = open("/dev/null", O_RDONLY | O_CLOEXEC);
    assert(*fd >= 0);
    slot.allocated = 1;
    return &slot;
}
void plank_capture_gpu_free(struct plank_capture_gpu *gpu) {
    if (!gpu) return;
    assert(gpu == &slot && slot.allocated);
    slot.allocated = 0;
}

/* A real private control connection with a test allocation exercises the late
 * producer's first-frame check and descriptor ownership independently of CUDA. */
static void check_first_frame(struct plank_capture_record geometry, bool valid) {
    int pair[2];
    assert(socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair) == 0);
    pid_t child = fork();
    assert(child >= 0);
    if (!child) {
        close(pair[0]);
        struct pollfd ready = {.fd = pair[1], .events = POLLIN};
        assert(poll(&ready, 1, 1000) == 1);
        int fd = -1;
        struct plank_capture_record open_request;
        assert(plank_capture_recv(pair[1], &open_request, &fd));
        assert(fd >= 0 && open_request.kind == PLANK_CAPTURE_OPEN && open_request.sequence == 0);
        close(fd);
        open_request.kind = PLANK_CAPTURE_FRAME;
        open_request.sequence = valid ? 0 : 1;
        assert(plank_capture_send(pair[1], &open_request, -1));
        close(pair[1]);
        _exit(0);
    }
    close(pair[1]);
    allow_slot = true;
    struct plank_capture_receiver receiver;
    assert((plank_capture_receiver_start(&receiver, pair[0], geometry) > 0) == valid);
    assert((receiver.peer >= 0) == valid && (receiver.gpu != NULL) == valid);
    if (valid) {
        assert(receiver.captured_us > 0);
        plank_capture_receiver_disconnect(&receiver);
        plank_capture_gpu_free(receiver.gpu);
    }
    assert(!slot.allocated && fcntl(pair[0], F_GETFD) < 0);
    allow_slot = false;
    int status;
    assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && !WEXITSTATUS(status));
}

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
    check_first_frame(geom, true);
    check_first_frame(geom, false);
    puts("native10_receiver_recovery_gate=pass");
    return 0;
}
