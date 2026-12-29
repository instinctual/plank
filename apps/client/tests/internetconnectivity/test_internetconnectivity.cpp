#include "test_internetconnectivity.h"
#include "../../app/backend/connectivitymonitor.h"

#include <QtTest>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QFontDatabase>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include "../../app/gui/plankquickstyle.h"
#include <QQuickWindow>
#include <QTemporaryDir>

using Monitor = ConnectivityMonitor;
using Settings = PlankClientPolicy::ConnectivityCheck;

static Monitor::PingCommand stub(int code, int delayMs = 0, const QString& error = QString(),
                                const QString& output = QString())
{
    return {QCoreApplication::applicationFilePath(),
            {QStringLiteral("--ping-stub"), QString::number(code), QString::number(delayMs), error, output}, 1};
}

static void showSummary(Monitor& monitor)
{
    monitor.setSummaryVisible(true);
    monitor.setWindowVisible(true);
}

static bool pingsFinished(const Monitor& monitor)
{
    for (auto* process : monitor.findChildren<QProcess*>())
        if (process->state() != QProcess::NotRunning) return false;
    return true;
}

static QQuickItem* findVisualItem(QQuickItem* parent, const QString& name)
{
    // Repeater delegates have visual parents distinct from QObject ownership.
    if (parent->objectName() == name) return parent;
    for (auto* child : parent->childItems())
        if (auto* found = findVisualItem(child, name)) return found;
    return nullptr;
}

void ConnectivityTest::policyDefaultsAndExplicitValues()
{
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const QString path = dir.filePath("client.conf");
    auto config = PlankClientPolicy(path).internetCheck();
    QVERIFY(config.enabled);
    QCOMPARE(config.hosts, QStringList({"8.8.8.8", "1.1.1.1", "9.9.9.9"}));
    QCOMPARE(config.intervalMs, 15000);
    QCOMPARE(config.timeoutMs, 1000);
    QVERIFY(config.error.isEmpty());
    QFile file(path);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("[network]\ninternet_check_hosts = 192.0.2.1, 198.51.100.1\n"
               "internet_check_interval_seconds = 30\ninternet_check_timeout_ms = 700\n");
    file.close();
    config = PlankClientPolicy(path).internetCheck();
    QCOMPARE(config.hosts, QStringList({"192.0.2.1", "198.51.100.1"}));
    QCOMPARE(config.intervalMs, 30000);
    QCOMPARE(config.timeoutMs, 700);
    QVERIFY(config.error.isEmpty());
}

void ConnectivityTest::invalidPolicy_data()
{
    QTest::addColumn<QByteArray>("line");
    QTest::newRow("empty targets") << QByteArray("internet_check_hosts =");
    QTest::newRow("option injection") << QByteArray("internet_check_hosts = -f");
    QTest::newRow("shell injection") << QByteArray("internet_check_hosts = \"192.0.2.1;exit 0\"");
    QTest::newRow("DNS name") << QByteArray("internet_check_hosts = example.com");
    QTest::newRow("multicast") << QByteArray("internet_check_hosts = 224.0.0.1");
    QTest::newRow("IPv6") << QByteArray("internet_check_hosts = 2001:db8::1");
    QTest::newRow("IPv4-mapped IPv6") << QByteArray("internet_check_hosts = ::ffff:192.0.2.1");
    QTest::newRow("unspecified") << QByteArray("internet_check_hosts = 0.0.0.0");
    QTest::newRow("broadcast") << QByteArray("internet_check_hosts = 255.255.255.255");
    QTest::newRow("scoped") << QByteArray("internet_check_hosts = fe80::1%eth0");
    QTest::newRow("empty entry") << QByteArray("internet_check_hosts = 192.0.2.1,,192.0.2.2");
    QTest::newRow("too many") << QByteArray("internet_check_hosts = 192.0.2.1,192.0.2.2,192.0.2.3,192.0.2.4,192.0.2.5,192.0.2.6,192.0.2.7,192.0.2.8,192.0.2.9");
    QTest::newRow("short interval") << QByteArray("internet_check_interval_seconds = 0");
    QTest::newRow("large interval") << QByteArray("internet_check_interval_seconds = 3601");
    QTest::newRow("overflow interval") << QByteArray("internet_check_interval_seconds = 4294967296");
    QTest::newRow("short timeout") << QByteArray("internet_check_timeout_ms = 99");
    QTest::newRow("long timeout") << QByteArray("internet_check_timeout_ms = 10001");
    QTest::newRow("invalid timeout") << QByteArray("internet_check_timeout_ms = forever");
}

void ConnectivityTest::invalidPolicy()
{
    QFETCH(QByteArray, line);
    QTemporaryDir dir;
    QFile file(dir.filePath("client.conf"));
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("[network]\n" + line + "\n");
    file.close();
    int attempts = 0;
    Monitor monitor(PlankClientPolicy(file.fileName()).internetCheck(), nullptr,
                    [&attempts](const QString&, int) { ++attempts; return stub(0); });
    monitor.setWindowVisible(true);
    monitor.checkNow();
    showSummary(monitor);
    QCOMPARE(monitor.state(), Monitor::Unavailable);
    QVERIFY(!monitor.summaryError().isEmpty());
    QVERIFY(!monitor.summaryRunning());
    QCOMPARE(attempts, 0); // Never fall back to public IPs after a config error.
}

void ConnectivityTest::disabledMakesNoProbes()
{
    Settings settings;
    settings.enabled = false;
    int attempts = 0;
    Monitor monitor(settings, nullptr, [&attempts](const QString&, int) { ++attempts; return stub(0); });
    monitor.setWindowVisible(true);
    monitor.checkNow();
    monitor.networkChanged();
    monitor.refreshIfStale();
    showSummary(monitor);
    QTest::qWait(300);
    QCOMPARE(monitor.state(), Monitor::Disabled);
    QCOMPARE(attempts, 0);
    QVERIFY(!monitor.summaryRunning());
    QVERIFY(!monitor.summaryError().isEmpty());
}

void ConnectivityTest::orderedFallbackAndPeriodicRestart()
{
    Settings settings;
    settings.intervalMs = 1100;
    QStringList attempted;
    Monitor monitor(settings, nullptr, [&attempted](const QString& host, int timeout) {
        attempted.append(host);
        Q_ASSERT(timeout == 1000);
        return stub(host == "1.1.1.1" ? 0 : 1);
    });
    QCOMPARE(monitor.state(), Monitor::Checking);
    monitor.setWindowVisible(true);
    QTRY_COMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(attempted, QStringList({"8.8.8.8", "1.1.1.1"}));
    QSignalSpy updates(&monitor, &Monitor::stateChanged);
    QTRY_COMPARE_WITH_TIMEOUT(attempted.size(), 4, 3000);
    QTest::qWait(50);
    QCOMPARE(attempted, QStringList({"8.8.8.8", "1.1.1.1", "8.8.8.8", "1.1.1.1"}));
    QCOMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(updates.size(), 0); // No Checking flicker between periodic rounds.
    monitor.stop();
}

void ConnectivityTest::noResponseRecoversWithoutInteraction()
{
    Settings settings;
    bool online = false;
    int attempts = 0;
    Monitor monitor(settings, nullptr, [&online, &attempts](const QString&, int) {
        ++attempts;
        return stub(online ? 0 : 1);
    });
    monitor.setWindowVisible(true);
    QTRY_COMPARE(monitor.state(), Monitor::NoResponse);
    QCOMPARE(attempts, 3);
    online = true;
    monitor.networkChanged();
    QTRY_COMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(attempts, 4);
    monitor.refreshIfStale();
    QCOMPARE(attempts, 4); // Focus changes cannot produce a ping storm.
}

void ConnectivityTest::deadlineDoesNotBlockUiOrLeaveChildren()
{
    Settings settings;
    settings.timeoutMs = 100;
    Monitor monitor(settings, nullptr, [](const QString&, int) { return stub(0, 60000); });
    QElapsedTimer elapsed;
    elapsed.start();
    monitor.setWindowVisible(true);
    bool responsiveWhilePending = false;
    QTimer::singleShot(0, &monitor, [&] { responsiveWhilePending = monitor.state() == Monitor::Checking; });
    QTRY_COMPARE_WITH_TIMEOUT(monitor.state(), Monitor::NoResponse, 2500);
    QVERIFY(elapsed.elapsed() < 2500);
    QVERIFY(responsiveWhilePending);
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
}

void ConnectivityTest::unavailableIsNotAnInternetOutage()
{
    Settings settings;
    settings.hosts = {"192.0.2.1"};
    Monitor monitor(settings, nullptr, [](const QString&, int) {
        return Monitor::PingCommand{QStringLiteral("/no-such-plank-test-ping"), {}, 1};
    });
    monitor.setWindowVisible(true);
    QTRY_COMPARE(monitor.state(), Monitor::Unavailable);
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
}

void ConnectivityTest::probeErrorCanFallBack()
{
    Settings settings;
    int attempts = 0;
    Monitor monitor(settings, nullptr, [&attempts](const QString&, int) {
        return stub(++attempts == 1 ? 64 : 0);
    });
    monitor.setWindowVisible(true);
    QTRY_COMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(attempts, 2);
}

void ConnectivityTest::networkErrorIsNotUtilityFailure_data()
{
    QTest::addColumn<QString>("error");
    QTest::addColumn<int>("expectedState");
    QTest::newRow("no route") << QStringLiteral("ping: connect: Network is unreachable") << int(Monitor::NoResponse);
    QTest::newRow("host unreachable") << QStringLiteral("ping: sendto: No route to host") << int(Monitor::NoResponse);
    QTest::newRow("permission denied") << QStringLiteral("ping: socket: Operation not permitted") << int(Monitor::Unavailable);
}

void ConnectivityTest::networkErrorIsNotUtilityFailure()
{
    QFETCH(QString, error);
    QFETCH(int, expectedState);
    Settings settings;
    settings.hosts = {"192.0.2.1"};
    Monitor monitor(settings, nullptr, [error](const QString&, int) { return stub(64, 0, error); });
    monitor.setWindowVisible(true);
    QTRY_COMPARE(int(monitor.state()), expectedState);
}

void ConnectivityTest::restartAndStopDiscardCancelledResults()
{
    Settings settings;
    settings.hosts = {"192.0.2.1"};
    settings.timeoutMs = 1000;
    int attempts = 0;
    Monitor monitor(settings, nullptr, [&attempts](const QString&, int) {
        return ++attempts == 1 ? stub(0, 500) : stub(1);
    });
    QSignalSpy updates(&monitor, &Monitor::stateChanged);
    monitor.setWindowVisible(true);
    QTest::qWait(50);
    monitor.checkNow();
    monitor.checkNow(); // Coalesces while cancellation is still in progress.
    QTRY_COMPARE(monitor.state(), Monitor::NoResponse);
    QCOMPARE(attempts, 2);
    QCOMPARE(updates.size(), 1);
    QTest::qWait(550);
    QCOMPARE(monitor.state(), Monitor::NoResponse);
    monitor.stop();
    monitor.checkNow();
    QCOMPARE(attempts, 2);
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());

    Monitor stopped(settings, nullptr, [](const QString&, int) { return stub(0, 60000); });
    QSignalSpy stoppedUpdates(&stopped, &Monitor::stateChanged);
    stopped.setWindowVisible(true);
    QTest::qWait(50);
    stopped.stop();
    QTRY_VERIFY(stopped.findChildren<QProcess*>().isEmpty());
    QCOMPARE(stoppedUpdates.size(), 0);
}

void ConnectivityTest::systemPingLoopback()
{
    Settings settings;
    settings.hosts = {"127.0.0.1"};
    settings.timeoutMs = 2000;
    // Use the actual OS utility as an ordinary runner account. No public
    // Internet dependency and no elevated process or new PLANK capability.
    Monitor monitor(settings);
    monitor.setWindowVisible(true);
    QTRY_COMPARE_WITH_TIMEOUT(monitor.state(), Monitor::Reachable, 4000);
    // Exercise varying real timings: macOS's unused single-sample standard
    // deviation can be NaN, even though the RTT is valid.
    for (int attempt = 0; attempt < 16; ++attempt) {
        showSummary(monitor);
        monitor.checkNow();
        QTRY_VERIFY_WITH_TIMEOUT(!monitor.summaryRunning(), 4000);
        QCOMPARE(monitor.summaryResults().size(), 1);
        const auto row = monitor.summaryResults().first().toMap();
        QCOMPARE(row.value("state").toInt(), int(Monitor::Reachable));
        QVERIFY(row.value("roundTripMs").toDouble() >= 0);
    }
}

void ConnectivityTest::summaryChecksEveryTargetConcurrently()
{
    Settings settings;
    settings.hosts = {"192.0.2.1", "192.0.2.2", "192.0.2.3"};
    QStringList attempted;
    Monitor monitor(settings, nullptr, [&attempted](const QString& address, int timeout) {
        attempted.append(address);
        Q_ASSERT(timeout == 1000);
        if (address.endsWith(".1")) return stub(0, 250, {}, "rtt min/avg/max/mdev = 12.125/12.125/12.125/0.000 ms\n");
        if (address.endsWith(".2")) return stub(1, 10);
        return stub(64, 50, "ping: socket: Operation not permitted");
    });
    QSignalSpy backgroundUpdates(&monitor, &Monitor::stateChanged);
    showSummary(monitor);
    QCOMPARE(attempted, settings.hosts); // All targets start before any result.
    QVERIFY(monitor.summaryRunning());
    QTRY_VERIFY(!monitor.summaryRunning());
    const auto rows = monitor.summaryResults();
    QCOMPARE(rows.size(), 3);
    for (int i = 0; i < rows.size(); ++i)
        QCOMPARE(rows[i].toMap().value("address").toString(), settings.hosts[i]);
    QCOMPARE(rows[0].toMap().value("state").toInt(), int(Monitor::Reachable));
    QCOMPARE(rows[0].toMap().value("roundTripMs").toDouble(), 12.125);
    QCOMPARE(rows[1].toMap().value("state").toInt(), int(Monitor::NoResponse));
    QCOMPARE(rows[1].toMap().value("roundTripMs").toDouble(), -1.0);
    QCOMPARE(rows[2].toMap().value("state").toInt(), int(Monitor::Unavailable));
    QCOMPARE(backgroundUpdates.size(), 1); // Live results also serve the main indicator.
    QCOMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(monitor.resultText(), QStringLiteral("OK"));
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
}

void ConnectivityTest::summaryRoundTripFormats_data()
{
    QTest::addColumn<QString>("output");
    QTest::addColumn<double>("expectedMs");
    QTest::newRow("iputils") << QString("PING example\n\nrtt min/avg/max/mdev = 8.125/8.125/8.125/0.000 ms\n") << 8.125;
    QTest::newRow("macOS") << QString("round-trip min/avg/max/stddev = 0.187/0.187/0.187/0.000 ms\n") << 0.187;
    QTest::newRow("macOS NaN deviation") << QString("round-trip min/avg/max/stddev = 0.187/0.187/0.187/nan ms\n") << 0.187;
    QTest::newRow("macOS negative NaN deviation") << QString("round-trip min/avg/max/stddev = 0.187/0.187/0.187/-nan ms\n") << 0.187;
    QTest::newRow("missing") << QString("reply received\n") << -1.0;
    QTest::newRow("malformed") << QString("rtt min/avg/max/mdev = 1.0/NaN/1.0/0.0 ms\n") << -1.0;
    QTest::newRow("negative RTT") << QString("rtt min/avg/max/mdev = 1.0/-1.0/1.0/0.0 ms\n") << -1.0;
    QTest::newRow("infinite RTT") << QString("rtt min/avg/max/mdev = 1.0/inf/1.0/0.0 ms\n") << -1.0;
    QTest::newRow("bounded output") << (QString(5000, 'x') + "\nrtt min/avg/max/mdev = 1/1/1/0 ms\n") << -1.0;
}

void ConnectivityTest::summaryRoundTripFormats()
{
    QFETCH(QString, output);
    QFETCH(double, expectedMs);
    Settings settings;
    settings.hosts = {"192.0.2.1"};
    Monitor monitor(settings, nullptr, [output](const QString&, int) { return stub(0, 80, {}, output); });
    showSummary(monitor);
    QTRY_VERIFY(!monitor.summaryRunning());
    const auto row = monitor.summaryResults().first().toMap();
    QCOMPARE(row.value("state").toInt(), int(Monitor::Reachable));
    QCOMPARE(row.value("roundTripMs").toDouble(), expectedMs);
}

void ConnectivityTest::summaryFailuresAndDeadlines()
{
    Settings settings;
    settings.hosts = {"192.0.2.1", "192.0.2.2", "192.0.2.3"};
    settings.timeoutMs = 200;
    Monitor monitor(settings, nullptr, [](const QString& address, int) {
        if (address.endsWith(".1")) return stub(0, 60000);
        if (address.endsWith(".2")) return Monitor::PingCommand{"/no-such-plank-test-ping", {}, 1};
        return stub(64, 0, "ping: sendto: No route to host");
    });
    showSummary(monitor);
    // Require an event-loop turn while the probe is pending. QTRY's wait
    // coalesces timer deliveries, so counting 10 ms ticks is not reliable.
    // A synchronous wait would finish the summary before this can run.
    bool responsiveWhilePending = false;
    QTimer::singleShot(0, &monitor, [&] { responsiveWhilePending = monitor.summaryRunning(); });
    QTRY_VERIFY_WITH_TIMEOUT(!monitor.summaryRunning(), 2500);
    QVERIFY(responsiveWhilePending);
    const auto rows = monitor.summaryResults();
    QCOMPARE(rows[0].toMap().value("state").toInt(), int(Monitor::NoResponse));
    QCOMPARE(rows[1].toMap().value("state").toInt(), int(Monitor::Unavailable));
    QCOMPARE(rows[2].toMap().value("state").toInt(), int(Monitor::NoResponse));
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
}

void ConnectivityTest::summaryCancellationAndReopen()
{
    Settings settings;
    settings.hosts = {"192.0.2.1", "192.0.2.2"};
    int attempts = 0;
    bool slow = true;
    Monitor monitor(settings, nullptr, [&attempts, &slow](const QString&, int) {
        ++attempts;
        return stub(0, slow ? 60000 : 10, {}, "rtt min/avg/max/mdev = 9/9/9/0 ms\n");
    });
    showSummary(monitor);
    QCOMPARE(attempts, 2);
    // Close/reopen/refresh immediately, including processes still starting.
    monitor.setSummaryVisible(false);
    slow = false;
    showSummary(monitor);
    monitor.checkNow();
    QTRY_VERIFY(!monitor.summaryRunning());
    QCOMPARE(attempts, 4);
    for (const auto& row : monitor.summaryResults()) {
        QCOMPARE(row.toMap().value("state").toInt(), int(Monitor::Reachable));
        QCOMPARE(row.toMap().value("roundTripMs").toDouble(), 9.0);
    }
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    slow = true;
    monitor.checkNow();
    monitor.stop();
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    QVERIFY(!monitor.summaryRunning());
    for (const auto& row : monitor.summaryResults())
        QCOMPARE(row.toMap().value("state").toInt(), int(Monitor::Reachable));
    QCOMPARE(attempts, 6);
}

void ConnectivityTest::hiddenWindowStopsAndResumes()
{
    Settings settings;
    settings.hosts = {"192.0.2.1", "192.0.2.2"};
    settings.intervalMs = 1100;
    settings.timeoutMs = 2500;
    int attempts = 0;
    bool slow = false;
    Monitor monitor(settings, nullptr, [&](const QString&, int) {
        ++attempts;
        return stub(0, slow ? 60000 : 10, {}, "rtt min/avg/max/mdev = 9/9/9/0 ms\n");
    });
    monitor.networkChanged();
    monitor.refreshIfStale();
    monitor.checkNow();
    QTest::qWait(300);
    QCOMPARE(attempts, 0);
    monitor.setWindowVisible(true);
    QTRY_COMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(attempts, 1);
    monitor.setWindowVisible(false);
    monitor.networkChanged();
    monitor.checkNow();
    QTest::qWait(1300);
    QCOMPARE(attempts, 1); // The prior periodic timer cannot restart hidden work.

    slow = true;
    monitor.setSummaryVisible(true);
    QCOMPARE(attempts, 1); // A dialog flag cannot override a hidden main window.
    monitor.setWindowVisible(true);
    QCOMPARE(attempts, 3);
    QVERIFY(monitor.summaryRunning());
    monitor.setWindowVisible(false);
    monitor.networkChanged();
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    QTest::qWait(1100);
    QCOMPARE(attempts, 3);
    slow = false;
    monitor.setWindowVisible(true);
    QTRY_VERIFY(!monitor.summaryRunning());
    QCOMPARE(attempts, 5);
    monitor.setSummaryVisible(false);
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    QCOMPARE(attempts, 6); // Closing live mode resumes the ordered background check.
    QTRY_COMPARE_WITH_TIMEOUT(attempts, 7, 2500);
    monitor.stop();
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
}

void ConnectivityTest::liveSummaryPreservesResultsAndDoesNotOverlap()
{
    Settings settings;
    settings.hosts = {"192.0.2.1", "192.0.2.2"};
    settings.timeoutMs = 2500;
    int attempts = 0;
    bool overlap = false, retainedResults = false;
    Monitor* observer = nullptr;
    Monitor monitor(settings, nullptr, [&](const QString&, int) {
        // A command is prepared when its target starts, after any DNS step.
        // Siblings in one live round intentionally run together. At the first
        // target of each round, all prior processes must have exited.
        if (attempts % settings.hosts.size() == 0) {
            for (auto* process : observer->findChildren<QProcess*>())
                overlap |= process->state() != QProcess::NotRunning;
        }
        const bool first = attempts < 2;
        if (attempts == 2) {
            const auto rows = observer->summaryResults();
            retainedResults = rows.size() == 2;
            for (const auto& row : rows)
                retainedResults &= row.toMap().value("state").toInt() == Monitor::Reachable &&
                    row.toMap().value("roundTripMs").toDouble() == 12;
        }
        ++attempts;
        return stub(0, first ? 1500 : 200, {}, first ?
            "rtt min/avg/max/mdev = 12/12/12/0 ms\n" : "rtt min/avg/max/mdev = 30/30/30/0 ms\n");
    });
    observer = &monitor;
    showSummary(monitor);
    QTest::qWait(1100);
    QCOMPARE(attempts, 2); // A slow round may exceed the one-second live cadence.
    QTRY_VERIFY_WITH_TIMEOUT(attempts >= 4, 4000);
    QVERIFY(!overlap && retainedResults);
    QTRY_COMPARE(monitor.summaryResults().first().toMap().value("roundTripMs").toDouble(), 30.0);
    monitor.stop();
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    const int stoppedAt = attempts;
    QTest::qWait(1100);
    QCOMPARE(attempts, stoppedAt);
}

void ConnectivityTest::vpnRequiresAllReplies_data()
{
    QTest::addColumn<bool>("live");
    QTest::addColumn<int>("firstExit");
    QTest::addColumn<int>("secondExit");
    QTest::addColumn<int>("expectedState");
    for (bool live : {false, true}) {
        const auto addCase = [live](const char* name, int first, int second, Monitor::State state) {
            QTest::addRow("%s-%s", live ? "live" : "launcher", name) << live << first << second << int(state);
        };
        addCase("all-reply", 0, 0, Monitor::Reachable);
        addCase("first-only", 0, 1, Monitor::Partial);
        addCase("second-only", 1, 0, Monitor::Partial);
        addCase("one-utility-error", 0, 64, Monitor::Partial);
        addCase("no-replies", 1, 1, Monitor::NoResponse);
        addCase("utility-error-without-replies", 64, 1, Monitor::Unavailable);
    }
}

void ConnectivityTest::vpnRequiresAllReplies()
{
    QFETCH(bool, live);
    QFETCH(int, firstExit);
    QFETCH(int, secondExit);
    QFETCH(int, expectedState);
    Settings settings{Settings::Kind::Vpn};
    settings.enabled = true;
    settings.hosts = {"192.0.2.1", "gateway.example.test"};
    settings.timeoutMs = 10000;
    Monitor::Resolved finishDns;
    QStringList pings;
    Monitor monitor(settings, nullptr, [&](const QString& address, int) {
        pings << address;
        return stub(address == settings.hosts.first() ? firstExit : secondExit);
    }, [&](QObject*, const QString&, Monitor::Resolved complete) { finishDns = complete; });
    QSignalSpy updates(&monitor, &Monitor::stateChanged);
    monitor.setSummaryVisible(live);
    monitor.setWindowVisible(true);

    // Hold the lookup until the numeric target finishes. Both probes must
    // start together and neither result alone can decide the VPN status.
    QVERIFY(finishDns);
    QCOMPARE(pings, QStringList{"192.0.2.1"});
    QTRY_VERIFY(pingsFinished(monitor));
    QCOMPARE(monitor.state(), Monitor::Checking);
    QCOMPARE(updates.size(), 0);
    finishDns("192.0.2.2");
    QTRY_COMPARE(int(monitor.state()), expectedState);
    QCOMPARE(updates.size(), 1);
    QCOMPARE(pings, QStringList({"192.0.2.1", "192.0.2.2"}));
    if (expectedState == Monitor::Partial) QCOMPARE(monitor.resultText(), QStringLiteral("1/2"));
    if (expectedState == Monitor::Reachable) QCOMPARE(monitor.resultText(), QStringLiteral("OK"));
    if (live) {
        const auto rowState = [](int code) {
            if (code == 0) return Monitor::Reachable;
            return code == 1 ? Monitor::NoResponse : Monitor::Unavailable;
        };
        const auto rows = monitor.summaryResults();
        QCOMPARE(rows.size(), 2);
        QCOMPARE(rows[0].toMap().value("state").toInt(), int(rowState(firstExit)));
        QCOMPARE(rows[1].toMap().value("state").toInt(), int(rowState(secondExit)));
    }
}

void ConnectivityTest::vpnCancelledRoundPreservesResults()
{
    Settings settings{Settings::Kind::Vpn};
    settings.enabled = true;
    settings.hosts = {"192.0.2.1", "192.0.2.2", "gateway.example.test"};
    settings.timeoutMs = 10000;
    QList<Monitor::Resolved> lookups;
    QStringList pings;
    bool numericOnline = false;
    Monitor monitor(settings, nullptr, [&](const QString& address, int) {
        pings << address;
        return stub(numericOnline || address == "192.0.2.3" ? 0 : 1);
    }, [&](QObject*, const QString&, Monitor::Resolved complete) { lookups << complete; });
    showSummary(monitor);
    QCOMPARE(lookups.size(), 1);
    lookups.takeFirst()("192.0.2.3");
    QTRY_COMPARE(monitor.state(), Monitor::Partial);
    QCOMPARE(monitor.resultText(), QStringLiteral("1/3"));
    const auto previous = monitor.summaryResults();
    QSignalSpy updates(&monitor, &Monitor::stateChanged);

    // The two new replies plus the old DNS target's reply would look like
    // complete success if results from different rounds were combined.
    numericOnline = true;
    pings.clear();
    monitor.checkNow();
    QCOMPARE(lookups.size(), 1);
    QCOMPARE(pings, settings.hosts.mid(0, 2));
    QTRY_VERIFY(pingsFinished(monitor));
    QCOMPARE(monitor.summaryResults(), previous);
    QCOMPARE(monitor.resultText(), QStringLiteral("1/3"));
    QCOMPARE(updates.size(), 0);

    monitor.setSummaryVisible(false);
    lookups.takeFirst()("192.0.2.99");
    QTRY_COMPARE(lookups.size(), 1);
    QVERIFY(!pings.contains("192.0.2.99"));
    QCOMPARE(monitor.summaryResults(), previous);
    QCOMPARE(updates.size(), 0);
    lookups.takeFirst()({});
    QTRY_COMPARE(monitor.resultText(), QStringLiteral("2/3"));
    QCOMPARE(monitor.state(), Monitor::Partial);
    QCOMPARE(updates.size(), 1); // The reply count changed while the state stayed Partial.
    QCOMPARE(monitor.summaryResults().last().toMap().value("state").toInt(), int(Monitor::DnsFailed));
}

void ConnectivityTest::vpnFreshDns()
{
    Settings settings{Settings::Kind::Vpn};
    settings.enabled = true;
    settings.hosts = {"first.example.org", "second.example.org", "third.example.org"};
    settings.intervalMs = 60000;
    QStringList queries, pings;
    QString answer = QStringLiteral("192.0.2.40");
    const auto resolve = [&](QObject* context, const QString& host, Monitor::Resolved complete) {
        queries << host;
        const auto result = host == settings.hosts.at(1) ? answer : QString();
        QTimer::singleShot(0, context, [complete, result] { complete(result); });
    };
    Monitor monitor(settings, nullptr, [&](const QString& address, int) {
        pings << address;
        return stub(0);
    }, resolve);
    monitor.setWindowVisible(true);
    QCOMPARE(queries, settings.hosts); // Every lookup starts before any of the callbacks run.
    QTRY_COMPARE(monitor.state(), Monitor::Partial);
    QCOMPARE(monitor.resultText(), QStringLiteral("1/3"));
    QCOMPARE(pings, QStringList{"192.0.2.40"});

    // A name that used to work must not fall back to a saved address.
    queries.clear();
    answer.clear();
    monitor.checkNow();
    QTRY_COMPARE(monitor.state(), Monitor::DnsFailed);
    QCOMPARE(queries, settings.hosts);
    QCOMPARE(pings.size(), 1);
    answer = QStringLiteral("2001:db8::1");
    monitor.setSummaryVisible(true);
    QTRY_VERIFY(!monitor.summaryRunning());
    QCOMPARE(monitor.state(), Monitor::DnsFailed);
    QCOMPARE(pings.size(), 1);
    answer = QStringLiteral("192.0.2.44");
    monitor.checkNow();
    QTRY_COMPARE(monitor.state(), Monitor::Partial);
    QCOMPARE(monitor.resultText(), QStringLiteral("1/3"));
    QCOMPARE(pings.last(), answer);
    const auto row = monitor.summaryResults().at(1).toMap();
    QCOMPARE(row.value("address").toString(), settings.hosts.at(1));
    QCOMPARE(row.value("dns").toString(), QStringLiteral("OK"));
    QVERIFY(!monitor.detail().contains(answer));
}

void ConnectivityTest::slowDnsIsBoundedAndCancellable()
{
    Settings settings{Settings::Kind::Vpn};
    settings.enabled = true;
    settings.timeoutMs = 100;
    settings.hosts = {"slow.example.org"};
    QList<Monitor::Resolved> callbacks;
    QStringList pings;
    Monitor monitor(settings, nullptr, [&](const QString& ip, int) {
        pings << ip;
        return stub(0);
    }, [&](QObject*, const QString&, Monitor::Resolved cb) { callbacks << cb; });
    showSummary(monitor);
    QTRY_COMPARE(monitor.state(), Monitor::DnsFailed);
    QCOMPARE(callbacks.size(), 1);
    for (int i = 0; i < 3; ++i) {
        monitor.checkNow();
        QTRY_VERIFY(!monitor.summaryRunning());
    }
    QCOMPARE(callbacks.size(), 1);
    monitor.stop();
    callbacks.takeFirst()("192.0.2.11");
    QVERIFY(pings.isEmpty());
    QVERIFY(callbacks.isEmpty());
    monitor.setWindowVisible(true);
    QCOMPARE(callbacks.size(), 1);
    monitor.setSummaryVisible(false);
    callbacks.takeFirst()("192.0.2.12");
    QVERIFY(pings.isEmpty());
    QTRY_COMPARE(callbacks.size(), 1);
    callbacks.takeFirst()("192.0.2.13");
    QTRY_COMPARE(monitor.state(), Monitor::Reachable);
    QCOMPARE(pings, QStringList{"192.0.2.13"});
}

void ConnectivityTest::vpnRejectsInvalidTargets()
{
    for (const QString& bad : QStringList{"", "relay", "2001:db8::42", "224.0.0.1", "0.0.0.0",
                                          "one..example.org", "bad host.example.org", "-a.example.org",
                                          "relay.example.org:443", "example.org/path", "a;echo.test", "VALID.EXAMPLE.ORG.",
                                          "999.999.999.999", "relay.example.org\n"}) {
        Settings vpn{Settings::Kind::Vpn};
        vpn.enabled = true;
        vpn.hosts = {"valid.example.org", bad};
        int attempts = 0;
        Monitor monitor(vpn, nullptr, [&](const QString&, int) { ++attempts; return stub(0); },
                        [&](QObject*, const QString&, Monitor::Resolved) { ++attempts; });
        showSummary(monitor);
        QCOMPARE(monitor.state(), Monitor::Unavailable);
        QVERIFY(monitor.summaryError().contains("VPN"));
        QCOMPARE(attempts, 0);
    }
}

void ConnectivityTest::statusUi()
{
    qmlRegisterUncreatableType<Monitor>("ConnectivityMonitor", 1, 0, "ConnectivityMonitor", "test");
    Settings settings;
    settings.hosts = {"192.0.2.1", "192.0.2.2", "192.0.2.3"};
    bool online = false;
    int attempts = 0;
    Monitor monitor(settings, nullptr, [&online, &attempts](const QString& address, int) {
        ++attempts;
        if (!online || address.endsWith(".2")) return stub(1, 10);
        if (address.endsWith(".3")) return stub(64, 20, "ping: socket: Operation not permitted");
        return stub(0, 250, {}, "rtt min/avg/max/mdev = 12.4/12.4/12.4/0 ms\n");
    });
    QQmlEngine engine;
    QSignalSpy warnings(&engine, &QQmlEngine::warnings);
    engine.rootContext()->setContextProperty("testMonitor", &monitor);
    QQmlComponent component(&engine);
    component.setData(R"(
        import QtQuick 2.15
        import QtQuick.Controls 2.15
        import QtQuick.Controls.Material 2.15
        import QtQuick.Layouts 1.15
        import "qrc:/gui"
        ApplicationWindow {
            width: 1000; height: 640; visible: true
            Material.theme: Material.Dark
            Material.background: "#2D3035"
            Item { id: stackView }
            header: ToolBar {
                height: 56
                background: Rectangle { color: "#393D43" }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                    Label { text: "1.4.05-client-live-connectivity"; font.pointSize: 9; color: "#B7BDC5" }
                    Label { text: "Computers"; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                    PlankConnectivityStatus { monitor: testMonitor }
                    ToolButton { text: "+" }
                    ToolButton { text: "Settings" }
                }
            }
        }
    )", QUrl("qrc:/connectivity-test.qml"));
    QScopedPointer<QObject> root(component.create());
    QVERIFY2(root, qPrintable(component.errorString()));
    auto* window = qobject_cast<QQuickWindow*>(root.data());
    QVERIFY(window);
    QVERIFY(QTest::qWaitForWindowExposed(window));
    auto* status = root->findChild<QQuickItem*>("internetStatus");
    auto* label = root->findChild<QQuickItem*>("internetStatusLabel");
    QVERIFY(status && label);
    QCOMPARE(label->property("text").toString(), QString("Internet: Checking"));
    QVERIFY(status->width() > 80);
    QVERIFY(status->height() <= 56);
    QVERIFY(monitor.windowVisible()); // Enabled by the production QML binding.
    QTRY_COMPARE(label->property("text").toString(), QString("Internet: No response"));
    window->resize(720, 640);
    QTest::qWait(50);
    QVERIFY(status->mapToScene(QPointF()).x() >= 0);
    QVERIFY(status->mapToScene(QPointF(status->width(), 0)).x() <= window->width());
    QVERIFY(label->property("contentWidth").toReal() <= label->width() + 1);
    const QString captureDirectory = qEnvironmentVariable("PLANK_CONNECTIVITY_CAPTURE_DIR");
    if (!captureDirectory.isEmpty()) {
        QVERIFY(QDir().mkpath(captureDirectory));
        QVERIFY(window->grabWindow().save(captureDirectory + "/internet-no-response.png"));
    }
    online = true;
    monitor.checkNow();
    QTRY_COMPARE(label->property("text").toString(), QString("Internet: OK"));
    if (!captureDirectory.isEmpty())
        QVERIFY(window->grabWindow().save(captureDirectory + "/internet-reachable.png"));

    const auto click = [window](QQuickItem* item) {
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
            item->mapToScene(QPointF(item->width() / 2, item->height() / 2)).toPoint());
    };
    auto* dialog = root->findChild<QObject*>("internetSummaryDialog");
    auto* refresh = root->findChild<QQuickItem*>("internetSummaryRefresh");
    auto* close = root->findChild<QQuickItem*>("internetSummaryClose");
    QVERIFY(dialog && !refresh && close);
    click(status);
    QTRY_VERIFY(dialog->property("opened").toBool());
    QTRY_COMPARE(monitor.summaryResults().size(), 3);
    QTRY_VERIFY(!monitor.summaryRunning());
    QQuickItem* firstRtt = nullptr;
    QQuickItem* secondStatus = nullptr;
    QQuickItem* thirdStatus = nullptr;
    QTRY_VERIFY((firstRtt = findVisualItem(window->contentItem(), "internetSummaryRtt0")));
    QTRY_VERIFY((secondStatus = findVisualItem(window->contentItem(), "internetSummaryStatus1")));
    QTRY_VERIFY((thirdStatus = findVisualItem(window->contentItem(), "internetSummaryStatus2")));
    QCOMPARE(firstRtt->property("text").toString(), QString("12 ms"));
    QCOMPARE(secondStatus->property("text").toString(), QString("No response"));
    QCOMPARE(thirdStatus->property("text").toString(), QString("Unavailable"));
    QVERIFY(firstRtt->mapToScene(QPointF(firstRtt->width(), 0)).x() <= window->width());
    // Results are published before Qt Quick polishes the new delegate layout.
    // Wait for geometry, retaining the same bounds. Resolve the current delegate
    // each time because live ping rounds can replace the Repeater's items.
    qreal footerGap = -1;
    QTRY_VERIFY2_WITH_TIMEOUT(([&] {
        auto* lastRow = findVisualItem(window->contentItem(), "internetSummaryStatus2");
        if (!lastRow) return false;
        footerGap = close->mapToScene(QPointF()).y() -
                lastRow->mapToScene(QPointF(0, lastRow->height())).y();
        return footerGap >= 0 && footerGap <= 40;
    })(), qPrintable(QStringLiteral("Footer gap after layout: %1").arg(footerGap)), 1000);
    QVERIFY(!root->findChild<QObject*>("internetSummaryCheckedAt"));
    if (!captureDirectory.isEmpty())
        QVERIFY(window->grabWindow().save(captureDirectory + "/internet-summary.png"));
    online = false;
    QTRY_COMPARE_WITH_TIMEOUT(monitor.state(), Monitor::NoResponse, 3000);
    for (const auto& row : monitor.summaryResults())
        QCOMPARE(row.toMap().value("state").toInt(), int(Monitor::NoResponse));
    click(close);
    QTRY_VERIFY(!dialog->property("visible").toBool());
    QTRY_VERIFY(status->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Return);
    QTRY_VERIFY(dialog->property("opened").toBool());
    QTest::keyClick(window, Qt::Key_Escape);
    QTRY_VERIFY(!dialog->property("visible").toBool());
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());

    // Exercise the production indicator's actual Window binding, not a test
    // copy of the visibility rule. Focus/network notifications cannot revive it.
    window->hide();
    QTRY_VERIFY(!monitor.windowVisible());
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    const int hiddenAt = attempts;
    monitor.networkChanged();
    monitor.refreshIfStale();
    QTest::qWait(1100);
    QCOMPARE(attempts, hiddenAt);
    window->show();
    QTRY_VERIFY(monitor.windowVisible());
    QTRY_VERIFY(attempts > hiddenAt);
    window->showMinimized();
    QTRY_VERIFY(!monitor.windowVisible());
    QTRY_VERIFY(monitor.findChildren<QProcess*>().isEmpty());
    const int minimizedAt = attempts;
    monitor.networkChanged();
    monitor.refreshIfStale();
    QTest::qWait(1100);
    QCOMPARE(attempts, minimizedAt);
    window->showNormal();
    QTRY_VERIFY(monitor.windowVisible());
    QTRY_VERIFY(attempts > minimizedAt);

    settings.hosts = {"192.0.2.1", "192.0.2.2", "192.0.2.3", "192.0.2.4",
                      "192.0.2.5", "192.0.2.6", "192.0.2.7", "192.0.2.8"};
    Monitor maximum(settings, nullptr, [](const QString&, int) {
        return stub(0, 30, {}, "round-trip min/avg/max/stddev = 0.1/0.1/0.1/0 ms\n");
    });
    status->setProperty("monitor", QVariant::fromValue(static_cast<QObject*>(&maximum)));
    status->forceActiveFocus();
    QTest::keyClick(window, Qt::Key_Space);
    QTRY_VERIFY(dialog->property("opened").toBool());
    QTRY_COMPARE(maximum.summaryResults().size(), 8);
    QTRY_VERIFY(!maximum.summaryRunning());
    QTest::qWait(50);
    QQuickItem* lastRtt = nullptr;
    QTRY_VERIFY((lastRtt = findVisualItem(window->contentItem(), "internetSummaryRtt7")));
    QCOMPARE(lastRtt->property("text").toString(), QString("<1 ms"));
    QVERIFY(dialog->property("height").toReal() <= window->height() - 32);
    QVERIFY(lastRtt->mapToScene(QPointF(0, lastRtt->height())).y() < close->mapToScene(QPointF()).y());
    if (!captureDirectory.isEmpty())
        QVERIFY(window->grabWindow().save(captureDirectory + "/internet-summary-eight.png"));
    click(close);
    QTRY_VERIFY(!dialog->property("visible").toBool());
    settings.enabled = false;
    Monitor disabled(settings);
    status->setProperty("monitor", QVariant::fromValue(static_cast<QObject*>(&disabled)));
    QTRY_VERIFY(!status->isVisible());
    QVERIFY(!maximum.windowVisible());
    QTRY_VERIFY(maximum.findChildren<QProcess*>().isEmpty());
    root.reset();
    QCOMPARE(warnings.size(), 0);
}

void ConnectivityTest::dualStatusUi()
{
    if (qmlTypeId("ConnectivityMonitor", 1, 0, "ConnectivityMonitor") < 0)
        qmlRegisterUncreatableType<Monitor>("ConnectivityMonitor", 1, 0, "ConnectivityMonitor", "test");

    const auto fontPath = QFINDTESTDATA("../../app/res/interface/Inter.ttf");
    const int fontId = QFontDatabase::addApplicationFont(fontPath);
    QVERIFY(fontId >= 0);
    const auto families = QFontDatabase::applicationFontFamilies(fontId);
    QVERIFY(!families.isEmpty());
    QFont font = QGuiApplication::font();
    font.setFamily(families.first());
    QGuiApplication::setFont(font);
    bool firstVpnOnline = false, remainingVpnOnline = false;
    bool internetOnline = false, holdProbes = false;
    const auto ping = [&](const QString& address, int) {
        if (holdProbes) return stub(0, 60000);
        if (internetOnline && address == "192.0.2.1") return stub(0);
        if ((firstVpnOnline && address == "198.51.100.1") ||
                (remainingVpnOnline && (address == "198.51.100.2" || address == "198.51.100.3")))
            return stub(0, 0, {}, "rtt min/avg/max/mdev = 7/7/7/0 ms\n");
        return stub(1);
    };
    const auto resolve = [&](QObject* context, const QString& host, Monitor::Resolved completed) {
        QString answer;
        if (host == "vpn.example.test") answer = QStringLiteral("198.51.100.1");
        else if (remainingVpnOnline) answer = QStringLiteral("198.51.100.3");
        QTimer::singleShot(0, context, [completed, answer] { completed(answer); });
    };
    Settings internet;
    internet.hosts = {"192.0.2.1"};
    internet.timeoutMs = 10000;
    Monitor internetMonitor(internet, nullptr, ping, resolve);
    Settings vpn{Settings::Kind::Vpn};
    vpn.enabled = true;
    vpn.timeoutMs = 10000;
    vpn.hosts = {"missing.example.test"};
    Monitor unresolved(vpn, nullptr, ping, resolve);
    vpn.hosts = {"vpn.example.test", "missing.example.test", "198.51.100.2"};
    Monitor vpnMonitor(vpn, nullptr, ping, resolve);

    // Load the actual toolbar, including the version and bookmark controls,
    // without starting the launcher's workstation discovery or session model.
    QFile source(":/gui/main.qml");
    QVERIFY(source.open(QIODevice::ReadOnly));
    const QByteArray page = source.readAll();
    const auto start = page.indexOf("    header: ToolBar {");
    const auto end = page.indexOf("\n    ErrorMessageDialog {", start);
    QVERIFY(start >= 0 && end > start);
    const QByteArray qml = R"(
        import QtQuick
        import QtQuick.Controls
        import QtQuick.Controls.Material
        import QtQuick.Layouts
        import "qrc:/gui"
        ApplicationWindow {
            id: window
            width: 775; height: 440; visible: true
            readonly property bool runConfigChecks: true
            readonly property color warningColor: theme.warning
            readonly property color successColor: theme.success
            Material.theme: Material.Dark
            Material.background: theme.canvas
            PlankTheme { id: theme }
            Item { id: stackView; readonly property int depth: 1 }
            Item { id: addPcDialog; visible: false }
    )" + page.mid(start, end - start) + "\n}";
    QQmlEngine engine;
    QSignalSpy warnings(&engine, &QQmlEngine::warnings);
    engine.rootContext()->setContextProperty("SystemProperties", QVariantMap{
        {"plankVersionString", "1.9.2-desktop-ins-ui"}, {"plankChangelog", ""}});
    engine.rootContext()->setContextProperty("internetConnectivity", &internetMonitor);
    engine.rootContext()->setContextProperty("vpnConnectivity", &unresolved);
    QQmlComponent component(&engine);
    component.setData(qml, QUrl("qrc:/dual-connectivity-test.qml"));
    QScopedPointer<QObject> root(component.create());
    QVERIFY2(root, qPrintable(component.errorString()));
    auto* window = qobject_cast<QQuickWindow*>(root.data());
    QVERIFY(window && QTest::qWaitForWindowExposed(window));
    auto* version = root->findChild<QQuickItem*>("plankVersionButton");
    auto* internetButton = root->findChild<QQuickItem*>("internetStatus");
    auto* vpnButton = root->findChild<QQuickItem*>("vpnStatus");
    auto* add = root->findChild<QQuickItem*>("addBookmark");
    auto* preferences = root->findChild<QQuickItem*>("clientPreferences");
    QVERIFY(version && internetButton && vpnButton && add && preferences);
    QTRY_COMPARE(internetButton->property("statusText").toString(), QString("Internet: No response"));
    QTRY_COMPARE(vpnButton->property("statusText").toString(), QString("VPN: DNS failed"));
    window->resize(550, 440);
    QTRY_COMPARE(window->width(), 550);
    auto* failedLabel = root->findChild<QQuickItem*>("vpnStatusLabel");
    QVERIFY(failedLabel);
    QTRY_VERIFY(!failedLabel->property("truncated").toBool() &&
                failedLabel->property("contentHeight").toReal() <= failedLabel->height() + 1);
    QVERIFY(vpnButton->setProperty("monitor", QVariant::fromValue(static_cast<QObject*>(&vpnMonitor))));
    QTRY_COMPARE(vpnButton->property("statusText").toString(), QString("VPN: No response"));
    QVERIFY(!unresolved.windowVisible());

    const QString captureDirectory = qEnvironmentVariable("PLANK_CONNECTIVITY_CAPTURE_DIR");
    if (!captureDirectory.isEmpty()) QVERIFY(QDir().mkpath(captureDirectory));
    const auto toolbarFits = [&] {
        qreal right = 0;
        for (auto* button : {version, internetButton, vpnButton, add, preferences}) {
            const auto bounds = button->mapRectToScene(button->boundingRect());
            if (!button->isVisible() || bounds.isEmpty() || bounds.left() < right ||
                    bounds.right() > window->width()) return false;
            right = bounds.right();
        }
        return true;
    };
    for (int width : {775, 550}) {
        window->resize(width, 440);
        QTRY_COMPARE(window->width(), width);
        QTRY_VERIFY(toolbarFits());
        for (auto* item : {internetButton, vpnButton}) {
            auto* label = item->findChild<QQuickItem*>(item->objectName() + "Label");
            QVERIFY(label);
            QTRY_VERIFY(!label->property("truncated").toBool() &&
                        label->property("contentHeight").toReal() <= label->height() + 1);
        }
        QTRY_COMPARE(add->property("text").toString().isEmpty(), width == 550);
        if (!captureDirectory.isEmpty())
            QVERIFY(window->grabWindow().save(captureDirectory + QString("/dual-status-%1.png").arg(width)));
    }

    auto* vpnDialog = root->findChild<QObject*>("vpnSummaryDialog");
    auto* internetDialog = root->findChild<QObject*>("internetSummaryDialog");
    QVERIFY(vpnDialog && internetDialog);
    // Live rounds may replace delegates while the dialog remains open.
    const auto cell = [window](const QString& name) {
        auto* label = findVisualItem(window->contentItem(), name);
        return label && label->isVisible() ? label->property("text").toString() : QString();
    };
    QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                      vpnButton->mapToScene(vpnButton->boundingRect().center()).toPoint());
    QTRY_VERIFY(vpnDialog->property("opened").toBool());
    QVERIFY(vpnMonitor.summaryVisible() && !internetMonitor.summaryVisible());
    QVERIFY(!internetDialog->property("visible").toBool());
    QTRY_COMPARE(cell("vpnSummaryStatus0"), QString("No response"));
    QCOMPARE(cell("vpnSummaryAddress0"), vpn.hosts.first());
    QCOMPARE(cell("vpnSummaryDns0"), QString("OK"));
    QTRY_COMPARE(cell("vpnSummaryDns1"), QString("Failed"));
    QCOMPARE(cell("vpnSummaryStatus1"), QString("—"));
    QTRY_COMPARE(cell("vpnSummaryStatus2"), QString("No response"));
    QCOMPARE(cell("vpnSummaryDns2"), QString("—"));
    firstVpnOnline = true;
    vpnMonitor.checkNow();
    QTRY_COMPARE(vpnButton->property("statusText").toString(), QString("VPN: 1/3"));
    QCOMPARE(vpnButton->property("statusColor"), root->property("warningColor"));
    QTRY_COMPARE(cell("vpnSummaryStatus0"), QString("Reachable"));
    QCOMPARE(cell("vpnSummaryRtt0"), QString("7 ms"));
    QCOMPARE(cell("vpnSummaryDns1"), QString("Failed"));
    QCOMPARE(cell("vpnSummaryStatus2"), QString("No response"));
    QCOMPARE(internetButton->property("statusText").toString(), QString("Internet: No response"));
    QVERIFY(internetMonitor.summaryResults().isEmpty());
    if (!captureDirectory.isEmpty())
        QVERIFY(window->grabWindow().save(captureDirectory + "/vpn-summary.png"));
    QTest::keyClick(window, Qt::Key_Escape);
    QTRY_VERIFY(!vpnDialog->property("visible").toBool() && vpnButton->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Left);
    QTRY_VERIFY(internetButton->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Return);
    QTRY_VERIFY(internetDialog->property("opened").toBool());
    QVERIFY(internetMonitor.summaryVisible() && !vpnMonitor.summaryVisible());
    QTRY_COMPARE(cell("internetSummaryStatus0"), QString("No response"));
    QCOMPARE(cell("internetSummaryAddress0"), internet.hosts.first());
    QVERIFY(cell("internetSummaryDns0").isEmpty());
    QCOMPARE(vpnButton->property("statusText").toString(), QString("VPN: 1/3"));

    QTest::keyClick(window, Qt::Key_Escape);
    QTRY_VERIFY(!internetDialog->property("visible").toBool());
    remainingVpnOnline = true;
    vpnMonitor.checkNow();
    QTRY_COMPARE(vpnButton->property("statusText").toString(), QString("VPN: OK"));
    QCOMPARE(vpnButton->property("statusColor"), root->property("successColor"));
    QCOMPARE(internetButton->property("statusText").toString(), QString("Internet: No response"));
    internetOnline = true;
    internetMonitor.checkNow();
    window->resize(775, 640);
    QTRY_COMPARE(internetButton->property("statusText").toString(), QString("Internet: OK"));
    QTRY_VERIFY(toolbarFits());
    if (!captureDirectory.isEmpty())
        QVERIFY(window->grabWindow().save(captureDirectory + "/dual-healthy.png"));
    QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                      vpnButton->mapToScene(vpnButton->boundingRect().center()).toPoint());
    QTRY_VERIFY(vpnDialog->property("opened").toBool());
    QTRY_COMPARE(cell("vpnSummaryStatus0"), QString("Reachable"));
    QTRY_COMPARE(cell("vpnSummaryStatus1"), QString("Reachable"));
    QTRY_COMPARE(cell("vpnSummaryStatus2"), QString("Reachable"));
    QCOMPARE(cell("vpnSummaryDns1"), QString("OK"));
    if (!captureDirectory.isEmpty())
        QVERIFY(window->grabWindow().save(captureDirectory + "/vpn-summary-wide.png"));

    // Interrupt real stub children in both live-summary and background mode.
    holdProbes = true;
    internetMonitor.checkNow();
    vpnMonitor.checkNow();
    const auto running = [](Monitor& monitor) {
        auto* process = monitor.findChild<QProcess*>();
        return process && process->state() == QProcess::Running;
    };
    for (auto visibility : {QWindow::Hidden, QWindow::Minimized}) {
        if (visibility == QWindow::Minimized) window->showNormal();
        QTRY_VERIFY(running(internetMonitor) && running(vpnMonitor));
        window->setVisibility(visibility);
        QTRY_VERIFY(!internetMonitor.windowVisible() && !vpnMonitor.windowVisible());
        QTRY_VERIFY(internetMonitor.findChildren<QProcess*>().isEmpty());
        QTRY_VERIFY(vpnMonitor.findChildren<QProcess*>().isEmpty());
    }
    root.reset();
    QCOMPARE(warnings.size(), 0);
}

int main(int argc, char** argv)
{
    // Deterministic child processes exercise the real QProcess/deadline/reaping
    // path. This mode exists only in this test binary, never the shipped Client.
    if (argc == 6 && QByteArray(argv[1]) == "--ping-stub") {
        QCoreApplication app(argc, argv);
        QFile error;
        if (error.open(stderr, QIODevice::WriteOnly)) {
            error.write(argv[4]);
            error.flush();
        }
        QFile output;
        if (output.open(stdout, QIODevice::WriteOnly)) {
            output.write(argv[5]);
            output.flush();
        }
        const int code = QByteArray(argv[2]).toInt();
        QTimer::singleShot(QByteArray(argv[3]).toInt(), &app, [code] { QCoreApplication::exit(code); });
        return app.exec();
    }
    applyPlankQuickStyle();
    QGuiApplication app(argc, argv);
    ConnectivityTest test;
    return QTest::qExec(&test, argc, argv);
}
