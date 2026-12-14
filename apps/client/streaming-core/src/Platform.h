#pragma once

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "plank_client_stream.h"

#define Limelog(...) do { \
    if (ListenerCallbacks.logMessage) ListenerCallbacks.logMessage(__VA_ARGS__); \
} while (0)

#ifdef LC_DEBUG
#define LC_ASSERT(x) assert(x)
#else
#define LC_ASSERT(x) ((void)0)
#endif

int initializePlatform(void);
void cleanupPlatform(void);
uint64_t PltGetMicroseconds(void);
uint64_t PltGetMillis(void);
