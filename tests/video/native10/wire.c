/* Exercise the actual local protocol and its fail-closed descriptor handling. */
#include "wire.h"
#include <assert.h>
#include <dirent.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>

static int fd_count(void) {
    DIR *dir = opendir("/proc/self/fd");
    assert(dir);
    int count = 0;
    while (readdir(dir)) ++count;
    closedir(dir);
    return count;
}

int main(void) {
    struct sockaddr_un a, b;
    socklen_t n = plank_capture_address(&a, 1234, ":2.0");
    assert(n && n == plank_capture_address(&b, 1234, ":2") && !memcmp(&a, &b, n));
    assert(n == plank_capture_address(&b, 4321, ":2") && memcmp(&a, &b, n));
    assert(!plank_capture_address(&a, 1, "remote:2") && !plank_capture_address(&a, 1, ":2.1"));
    struct plank_capture_record r = {.magic=PLANK_CAPTURE_MAGIC, .kind=PLANK_CAPTURE_OPEN,
        .width=5120, .height=2160, .desktop_width=5120, .desktop_height=2160};
    assert(plank_capture_geometry(&r));
    r.x = 1;
    assert(!plank_capture_geometry(&r));
    r.x = 0; r.desktop_height = r.height = 8192;
    assert(!plank_capture_geometry(&r));
    int s[2]; assert(socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, s) == 0);
    assert(plank_capture_peer(s[0], getuid()) && !plank_capture_peer(s[0], getuid() + 1));
    int fd = open("/dev/null", O_RDONLY | O_CLOEXEC), got = -1;
    assert(fd >= 0);
    struct plank_capture_record out;
    assert(plank_capture_send(s[0], &r, fd) && plank_capture_recv(s[1], &out, &got));
    assert(got >= 0 && (fcntl(got, F_GETFD) & FD_CLOEXEC)); close(got);
    int baseline = fd_count();
    assert(plank_capture_send(s[0], &r, fd) && !plank_capture_recv(s[1], &out, NULL));
    assert(fd_count() == baseline);
    assert(send(s[0], &r, 5, 0) == 5 && !plank_capture_recv(s[1], &out, &got));
    char large[sizeof(r)+1]; memset(large, 1, sizeof(large));
    assert(send(s[0], large, sizeof(large), 0) == sizeof(large) && !plank_capture_recv(s[1], &out, &got));
    r.reserved = 1;
    assert(plank_capture_send(s[0], &r, fd) && !plank_capture_recv(s[1], &out, &got));
    r.reserved = 0;
    r.magic = 0;
    assert(plank_capture_send(s[0], &r, fd) && !plank_capture_recv(s[1], &out, &got));
    assert(fd_count() == baseline);
    close(s[0]); assert(!plank_capture_recv(s[1], &out, &got)); close(s[1]); close(fd);
    puts("native10_private_wire_gate=pass");
    return 0;
}
