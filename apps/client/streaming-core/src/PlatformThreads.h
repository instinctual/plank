#pragma once

#include "Platform.h"
#include <pthread.h>
#include <time.h>

typedef void (*ThreadEntry)(void* context);

// The caller retains the thread record through PltJoinThread().
typedef struct {
    pthread_t thread;
    ThreadEntry entry;
    void* context;
    const char* name;
} PLT_THREAD;

int PltCreateThread(const char* name, ThreadEntry entry, void* context, PLT_THREAD* thread);
void PltJoinThread(PLT_THREAD* thread);
void PltSleepMs(int ms);

// An absolute monotonic deadline is shared by all retries of one operation.
struct timespec PltDeadlineAfterMs(unsigned ms);
int PltWaitUntil(pthread_cond_t* condition, pthread_mutex_t* mutex,
                 const struct timespec* deadline);
