// Exercise the actual control workers without a session or transport.
#include "client_stream_internal.h"
#include <stdatomic.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "check failed at %d\n", __LINE__); exit(1); } } while (0)

static atomic_uint requests;
static atomic_uint callbacks;

static int sendControl(void* ctx, uint32_t type, uint32_t x, uint32_t y) {
    (void)ctx;
    CHECK(type == LI_SC_NATIVE_CONTROL_REQUEST_IDR && !x && !y);
    atomic_fetch_add(&requests, 1);
    return 0;
}

static void receivePosition(const unsigned char* data, unsigned int length) {
    CHECK(length == sizeof(PLANK_CURSOR_POSITION_WIRE_MESSAGE));
    CHECK(data[0] == 42);
    atomic_fetch_add(&callbacks, 1);
}

static void waitFor(unsigned count) {
    for (int i = 0; i < 3000 && requests < count; ++i) PltSleepMs(1);
    CHECK(requests == count);
}

int main(void) {
    CHECK(!initializePlatform());
    LiSetPlankNativeControlSender(sendControl, NULL);
    ListenerCallbacks.cursorPosition = receivePosition;
    // Early requests outside a session must not carry into the next one.
    for (unsigned pass = 0; pass < 2; ++pass) {
        LiRequestIdrFrame();
        requests = 0;
        CHECK(!initializeControlStream());
        CHECK(!startControlStream());
        PltSleepMs(20);
        CHECK(!requests);
        LiRequestIdrFrame();
        waitFor(1);
        for (int i = 0; i < 100; ++i) LiRequestIdrFrame();
        PltSleepMs(25);
        CHECK(requests == 1);
        if (!pass) {
            // A storm becomes one deferred request while connected.
            waitFor(2);
            LiRequestIdrFrame();
            PltSleepMs(25);
        }
        unsigned char position[sizeof(PLANK_CURSOR_POSITION_WIRE_MESSAGE)] = {42};
        LiNotifyPlankCursorPosition(position, sizeof(position));
        position[0] = 0;
        uint64_t start = PltGetMillis();
        CHECK(!stopControlStream());
        // Never sleep out the one-second recovery throttle on disconnect.
        CHECK(PltGetMillis() - start < 500);
        CHECK(requests == 2 - pass && callbacks == pass + 1);
        destroyControlStream();
    }
    LiSetPlankNativeControlSender(NULL, NULL);
    cleanupPlatform();
    puts("control recovery: coalescing, cancel, callback drain and restart passed");
    return 0;
}
