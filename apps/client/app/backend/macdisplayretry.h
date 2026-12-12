#pragma once

#include <utility>

// A Mac Host answers /plank/display with 503 while a display is not ready yet,
// for example while a previous owner is still restoring the local layout. The
// Host keeps that authorized setup token valid for polling and does not extend
// its expiry. Poll with the same NvHTTP session instead of discarding the token,
// so a temporary preparation failure never asks the user to sign in again.
// Any other status, including a session conflict, is returned to the caller.
namespace PlankMacDisplayRetry
{
constexpr int RetryIntervalMs = 1000;
// Covers the Host's 30-second bound on a stalled restoration, well inside the
// setup token's lifetime. Each request has its own 10-second Client timeout.
constexpr int MaximumWaitMs = 30000;

inline bool retryable(int status)
{
    return status == 503;
}

// Error: exception type with getStatusCode(). Prepare: performs one request.
// Now: monotonic milliseconds. Sleep(ms): returns false when cancelled.
template <typename Error, typename Prepare, typename Now, typename Sleep>
auto prepare(Prepare&& request, Now&& now, Sleep&& sleep) -> decltype(request())
{
    const auto start = now();
    for (;;) {
        try {
            return request();
        } catch (const Error& error) {
            if (!retryable(error.getStatusCode()) ||
                    now() - start + RetryIntervalMs > MaximumWaitMs ||
                    !sleep(RetryIntervalMs)) {
                throw;
            }
        }
    }
}
}
