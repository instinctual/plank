#pragma once

#include <QCoreApplication>
#include <QSemaphore>
#include <QSharedPointer>
#include <atomic>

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

// One per sign-in. Qt tears the application down *after* draining the worker
// pool. Latch aboutToQuit before the worker starts, including for CLI logins.
class Wait final : public QObject
{
    Q_OBJECT
public:
    static QSharedPointer<Wait> create()
    {
        auto wait = QSharedPointer<Wait>(new Wait, &QObject::deleteLater);
        connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit,
                wait.data(), &Wait::cancel, Qt::DirectConnection);
        return wait;
    }

    void cancel()
    {
        State expected = Pending;
        if (m_State.compare_exchange_strong(expected, Cancelled)) {
            m_Wakeup.release();
            emit interrupted();
        }
    }

    bool cancelled() const { return m_State.load() == Cancelled; }

    // Commit or cancel exactly once, even when the last response races Cancel.
    bool finish()
    {
        State expected = Pending;
        return m_State.compare_exchange_strong(expected, Finished);
    }

    bool pause(int delayMs)
    {
        if (cancelled()) return false;
        m_Wakeup.tryAcquire(1, delayMs);
        return !cancelled();
    }

signals:
    void waiting();
    void interrupted();

private:
    enum State { Pending, Cancelled, Finished };
    QSemaphore m_Wakeup;
    std::atomic<State> m_State{Pending};
};

// Both readiness endpoints share the same monotonic time budget. An
// already started HTTP request may finish after the deadline.
template <typename Error, typename Prepare, typename Elapsed, typename Sleep>
auto prepare(Prepare&& request, Elapsed&& elapsed, Sleep&& sleep) -> decltype(request())
{
    for (;;) {
        try {
            return request();
        } catch (const Error& error) {
            if (error.getStatusCode() != 503 ||
                    elapsed() + RetryIntervalMs >= MaximumWaitMs ||
                    !sleep(RetryIntervalMs) || elapsed() >= MaximumWaitMs) {
                throw;
            }
        }
    }
}
}
