#include <QtTest>

#include <stdexcept>

#include "macdisplayretry.h"

namespace {
// Shapes of GfeHttpResponseException and MacSessionActiveException, without the
// network stack. The policy only reads the status and must rethrow the original.
class StatusError : public std::exception
{
public:
    explicit StatusError(int status) : m_Status(status) {}
    int getStatusCode() const { return m_Status; }
private:
    int m_Status;
};

class ConflictError : public StatusError
{
public:
    ConflictError() : StatusError(409) {}
};

// Simulated monotonic clock. A request and a retry delay both advance it.
struct Run
{
    qint64 clock = 0;
    int requests = 0;
    QVector<int> sleeps;
    qint64 requestCostMs = 0;
    bool cancelled = false;

    template <typename Request>
    int prepare(Request request)
    {
        return PlankMacDisplayRetry::prepare<StatusError>(
            [&] { ++requests; clock += requestCostMs; return request(requests); },
            [&] { return clock; },
            [&](int delayMs) { sleeps.append(delayMs); clock += delayMs; return !cancelled; });
    }
};
}

class TestMacDisplayRetry : public QObject
{
    Q_OBJECT

private slots:
    // Alan's case 4: a preparation that fails once and then succeeds finishes
    // with the same NvHTTP session. Nothing in the policy re-authenticates.
    void temporaryFailureRecoversWithoutSecondSignIn()
    {
        Run run;
        const int topology = run.prepare([](int attempt) {
            if (attempt == 1) throw StatusError(503);
            return 42;
        });
        QCOMPARE(topology, 42);
        QCOMPARE(run.requests, 2);
        QCOMPARE(run.sleeps, QVector<int>{PlankMacDisplayRetry::RetryIntervalMs});
    }

    void otherStatusesAreNotRetried_data()
    {
        QTest::addColumn<int>("status");
        for (const int status : {400, 401, 403, 409, 423, 425, 426, 500})
            QTest::addRow("%d", status) << status;
    }

    void otherStatusesAreNotRetried()
    {
        QFETCH(int, status);
        Run run;
        try {
            run.prepare([status](int) -> int { throw StatusError(status); });
            QFAIL("expected the request's own error");
        } catch (const StatusError& error) {
            QCOMPARE(error.getStatusCode(), status);
        }
        QCOMPARE(run.requests, 1);
        QVERIFY(run.sleeps.isEmpty());
    }

    // The takeover prompt depends on the conflict's derived type and session id.
    void sessionConflictKeepsItsType()
    {
        Run run;
        bool conflict = false;
        try {
            run.prepare([](int) -> int { throw ConflictError(); });
        } catch (const ConflictError&) {
            conflict = true;
        }
        QVERIFY(conflict);
        QCOMPARE(run.requests, 1);
    }

    void unrelatedExceptionsPassThrough()
    {
        Run run;
        QVERIFY_THROWS_EXCEPTION(std::runtime_error,
            run.prepare([](int) -> int { throw std::runtime_error("network"); }));
        QCOMPARE(run.requests, 1);
    }

    void persistentUnavailabilityIsBounded()
    {
        Run run;
        QVERIFY_THROWS_EXCEPTION(StatusError, run.prepare([](int) -> int { throw StatusError(503); }));
        // The first request plus one per retry interval in the 30-second window.
        QCOMPARE(run.requests, PlankMacDisplayRetry::MaximumWaitMs / PlankMacDisplayRetry::RetryIntervalMs + 1);
        QVERIFY(run.clock <= PlankMacDisplayRetry::MaximumWaitMs);
    }

    // Each real /plank/display request can take up to its 10-second timeout.
    void slowRequestsShareTheSameBound()
    {
        Run run;
        run.requestCostMs = 10000;
        QVERIFY_THROWS_EXCEPTION(StatusError, run.prepare([](int) -> int { throw StatusError(503); }));
        QCOMPARE(run.requests, 3);
        QCOMPARE(run.sleeps.size(), 2);
    }

    void shutdownStopsWaiting()
    {
        Run run;
        run.cancelled = true;
        QVERIFY_THROWS_EXCEPTION(StatusError, run.prepare([](int) -> int { throw StatusError(503); }));
        QCOMPARE(run.requests, 1);
        QCOMPARE(run.sleeps.size(), 1);
    }
};

QTEST_APPLESS_MAIN(TestMacDisplayRetry)
#include "test_macdisplayretry.moc"
