#define _GNU_SOURCE
#include "PlatformThreads.h"

#include <errno.h>
#include <signal.h>

static void* threadProc(void* opaque) {
    PLT_THREAD* worker = opaque;
#if defined(__APPLE__)
    pthread_setname_np(worker->name);
#elif defined(__linux__)
    pthread_setname_np(pthread_self(), worker->name);
#endif
    worker->entry(worker->context);
    return NULL;
}

int PltCreateThread(const char* name, ThreadEntry entry, void* context, PLT_THREAD* thread) {
    thread->entry = entry;
    thread->context = context;
    thread->name = name;
    return pthread_create(&thread->thread, NULL, threadProc, thread);
}

void PltJoinThread(PLT_THREAD* thread) {
    pthread_join(thread->thread, NULL);
}

void PltSleepMs(int ms) {
    if (ms <= 0) return;
    struct timespec delay = {ms / 1000, (ms % 1000) * 1000000L};
    while (nanosleep(&delay, &delay) != 0 && errno == EINTR) {}
}

struct timespec PltDeadlineAfterMs(unsigned ms) {
    struct timespec deadline;
    clock_gettime(CLOCK_MONOTONIC, &deadline);
    deadline.tv_sec += ms / 1000;
    deadline.tv_nsec += (ms % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) {
        deadline.tv_nsec -= 1000000000L;
        deadline.tv_sec++;
    }
    return deadline;
}

int PltWaitUntil(pthread_cond_t* condition, pthread_mutex_t* mutex,
                 const struct timespec* deadline) {
#ifdef __APPLE__
    // Darwin takes a relative interval. A spurious wake must not renew it.
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    struct timespec remaining = {deadline->tv_sec - now.tv_sec, deadline->tv_nsec - now.tv_nsec};
    if (remaining.tv_nsec < 0) {
        remaining.tv_nsec += 1000000000L;
        remaining.tv_sec--;
    }
    if (remaining.tv_sec < 0) return ETIMEDOUT;
    return pthread_cond_timedwait_relative_np(condition, mutex, &remaining);
#else
    return pthread_cond_clockwait(condition, mutex, CLOCK_MONOTONIC, deadline);
#endif
}

// Keep media timing independent of wall-clock adjustments and the queue
// timeout clock. The process-wide epoch must also work before session startup.
static uint64_t mediaTicks(void) {
    struct timespec ts;
#ifdef __APPLE__
    clock_gettime(CLOCK_UPTIME_RAW, &ts);
#else
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
#endif
    return (uint64_t)ts.tv_sec * 1000000000ULL + ts.tv_nsec;
}

static pthread_once_t epochOnce = PTHREAD_ONCE_INIT;
static uint64_t epoch;
static void initEpoch(void) { epoch = mediaTicks(); }

uint64_t PltGetMicroseconds(void) {
    pthread_once(&epochOnce, initEpoch);
    return (mediaTicks() - epoch) / 1000;
}

uint64_t PltGetMillis(void) {
    return PltGetMicroseconds() / 1000;
}

int initializePlatform(void) {
    pthread_once(&epochOnce, initEpoch);
    struct sigaction sa = {0};
    sigemptyset(&sa.sa_mask);
    sa.sa_handler = SIG_IGN;
    return sigaction(SIGPIPE, &sa, NULL);
}

void cleanupPlatform(void) {
    // Worker and queue lifetimes belong to their respective streams.
}
