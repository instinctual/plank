#include "connectivitymonitor.h"

#include <QDateTime>
#include <QDnsLookup>
#include <QHostAddress>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSet>
#include <QtDebug>

namespace {
bool unicastIpv4(const QHostAddress& address)
{
    return address.protocol() == QAbstractSocket::IPv4Protocol && !address.isMulticast() &&
           address != QHostAddress::Broadcast && address != QHostAddress::AnyIPv4;
}

bool dnsName(const QString& target)
{
    // Dotted ASCII hostnames only. A numeric final label could be a malformed
    // IP address and must not turn into a DNS query.
    static const QRegularExpression pattern(QStringLiteral(
        R"(\A(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.?\z)"));
    return target.size() <= 253 && pattern.match(target).hasMatch();
}

// Only report a DNS failure when none of the targets could be resolved.
// Once a ping ran, distinguish a missing tool from a network timeout.
ConnectivityMonitor::State failureState(ConnectivityMonitor::State prior, ConnectivityMonitor::State result)
{
    if (prior == ConnectivityMonitor::Unavailable || result == ConnectivityMonitor::Unavailable)
        return ConnectivityMonitor::Unavailable;
    if (prior == ConnectivityMonitor::NoResponse || result == ConnectivityMonitor::NoResponse)
        return ConnectivityMonitor::NoResponse;
    return ConnectivityMonitor::DnsFailed;
}
}

void ConnectivityMonitor::lookupIpv4(QObject* context, const QString& host, Resolved completed)
{
    // Resolve each name again on its next round. Never retain a previous
    // answer as a fallback, and never pass a hostname to the ping utility.
    auto* lookup = new QDnsLookup(QDnsLookup::A, host, context);
    connect(lookup, &QDnsLookup::finished, context, [lookup, completed = std::move(completed)] {
        lookup->deleteLater();
        if (lookup->error() == QDnsLookup::NoError) {
            const auto records = lookup->hostAddressRecords();
            for (const auto& record : records) {
                if (unicastIpv4(record.value())) {
                    completed(record.value().toString());
                    return;
                }
            }
        }
        completed({});
    });
    lookup->lookup();
}

// One probe has a bounded optional DNS step followed by a bounded ping.
// Ordered checks and live dialogs use exactly the same code.
struct ConnectivityMonitor::Probe : QObject
{
    using Completion = std::function<void(Probe*, State, double)>;

    Probe(ConnectivityMonitor* owner, const QString& target, Completion completion)
        : QObject(owner), owner(owner), target(target), completion(std::move(completion)), process(this)
    {
        deadline.setSingleShot(true);
        deadline.setTimerType(Qt::PreciseTimer);
        deadline.setInterval(owner->m_Settings.timeoutMs);
        auto environment = QProcessEnvironment::systemEnvironment();
        environment.insert(QStringLiteral("LC_ALL"), QStringLiteral("C"));
        process.setProcessEnvironment(environment);
        process.setStandardInputFile(QProcess::nullDevice());
        connect(&process, &QProcess::readyReadStandardOutput, this, [this] { drain(); });
        connect(&process, &QProcess::readyReadStandardError, this, [this] { drain(); });
        connect(&deadline, &QTimer::timeout, this, [this] {
            if (resolving) {
                complete(DnsFailed);
                return;
            }
            timedOut = true;
            process.kill();
        });
        connect(&process, &QProcess::started, this, [this] {
            if (cancelled || timedOut) process.kill();
        });
        connect(&process, &QProcess::finished, this,
                [this](int code, QProcess::ExitStatus status) { finish(code, status); });
        connect(&process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) finish(-1, QProcess::CrashExit);
            // Killed/crashed children also emit finished; consume them once.
        });
    }

    ~Probe() override
    {
        // The parent monitor may already be in QObject destruction. Do not call
        // its captured completion while QProcess reaps a child during shutdown.
        process.disconnect(this);
        process.kill();
    }

    void start()
    {
        if (cancelled) { complete(NoResponse); return; }
        if (!QHostAddress(target).isNull()) {
            ping(target);
            return;
        }
        resolving = true;
        deadline.start();
        startLookup();
    }

    void startLookup()
    {
        if (finished || cancelled) return;
        // The system resolver may still be busy after the UI deadline. Never
        // let a slow DNS server build up one more queued job each second.
        auto active = owner->m_Lookups.find(target);
        if (active != owner->m_Lookups.end()) {
            active.value() = this;
            return;
        }
        owner->m_Lookups.insert(target, nullptr);
        owner->m_Resolver(owner, target, [monitor = owner, host = target, probe = QPointer<Probe>(this)]
                          (const QString& ip) {
            auto waiting = monitor->m_Lookups.take(host);
            if (waiting) waiting->startLookup();
            if (!probe || probe->finished || probe->cancelled) return;
            probe->resolving = false;
            const QHostAddress answer(ip);
            if (unicastIpv4(answer)) probe->ping(answer.toString());
            else probe->complete(DnsFailed);
        });
    }

    void ping(const QString& address)
    {
        const auto command = owner->m_CommandFactory(address, owner->m_Settings.timeoutMs);
        noResponseExitCode = command.noResponseExitCode;
        deadline.start();
        process.start(command.program, command.arguments);
    }

    void cancel()
    {
        if (finished || cancelled) return;
        cancelled = true;
        deadline.stop();
        if (resolving) {
            // Keep cancellation asynchronous like QProcess so a rapid reopen
            // cannot start a new round inside the old cancellation loop.
            QTimer::singleShot(0, this, [this] { complete(DnsFailed); });
        }
        else process.kill();
    }

    void drain()
    {
        if (!process.isOpen()) return;
        output.append(process.readAllStandardOutput().left(4096 - output.size()));
        error.append(process.readAllStandardError().left(1024 - error.size()));
    }

    double roundTripMs() const
    {
        // -q -c 1 emits this summary on both iputils and macOS ping. Parse the
        // actual ICMP RTT, never process startup/exit time. Success without a
        // recognized timing line remains reachable with no RTT available.
        // Read only the average. macOS can print NaN for the unused standard
        // deviation when its single-sample variance rounds below zero.
        static const QRegularExpression summary(QStringLiteral(
            R"((?:^|\n)(?:rtt|round-trip) min/avg/max/(?:mdev|stddev) = [0-9]+(?:\.[0-9]+)?/([0-9]+(?:\.[0-9]+)?)/)"));
        const auto match = summary.match(QString::fromLatin1(output));
        if (!match.hasMatch()) return -1;
        bool ok = false;
        const double value = match.captured(1).toDouble(&ok);
        return ok && qIsFinite(value) && value >= 0 ? value : -1;
    }

    void finish(int exitCode, QProcess::ExitStatus exitStatus)
    {
        if (finished) return;
        drain();
        State state = NoResponse;
        if (!cancelled && !timedOut) {
            const bool routeUnavailable = error.contains("Network is unreachable") ||
                    error.contains("No route to host") || error.contains("Network is down") ||
                    error.contains("Host is down") || error.contains("Host is unreachable");
            if (exitStatus == QProcess::NormalExit && exitCode == 0) state = Reachable;
            else if (exitStatus != QProcess::NormalExit ||
                     (exitCode != noResponseExitCode && !routeUnavailable)) state = Unavailable;
        }
        complete(state, state == Reachable ? roundTripMs() : -1);
    }

    void complete(State state, double rtt = -1)
    {
        if (finished) return;
        finished = true;
        deadline.stop();
        const auto notify = completion;
        deleteLater();
        notify(this, state, rtt);
    }

    ConnectivityMonitor* const owner;
    const QString target;
    int noResponseExitCode = 1;
    bool resolving = false;
    const Completion completion;
    QProcess process;
    QTimer deadline;
    QByteArray output;
    QByteArray error;
    bool cancelled = false;
    bool timedOut = false;
    bool finished = false;
};

ConnectivityMonitor::ConnectivityMonitor(const PlankClientPolicy::ConnectivityCheck& settings,
                                           QObject* parent, CommandFactory commandFactory, Resolver resolver)
    : QObject(parent), m_Settings(settings), m_CommandFactory(std::move(commandFactory)),
      m_Resolver(std::move(resolver)), m_ConfigurationError(settings.error)
{
    if (settings.hosts.isEmpty() || settings.hosts.size() > 8) {
        m_ConfigurationError = tr("Specify between 1 and 8 targets for the %1 check.").arg(name());
    }
    else {
        QSet<QString> names;
        for (const auto& host : settings.hosts) {
            const QHostAddress address(host);
            if (unicastIpv4(address)) continue;
            if (isVpn() && address.isNull() && dnsName(host)) {
                auto key = host.toLower();
                if (key.endsWith('.')) key.chop(1);
                if (names.contains(key)) {
                    m_ConfigurationError = tr("Specify each VPN hostname only once.");
                    break;
                }
                names.insert(key);
                continue;
            }
            m_ConfigurationError = isVpn() ?
                tr("VPN targets must be DNS hostnames or unicast IPv4 addresses.") :
                tr("Internet targets must be unicast IPv4 addresses.");
            break;
        }
    }
    if (!settings.enabled) {
        m_State = Disabled;
        m_SummaryError = tr("%1 checks are disabled in client.conf.").arg(name());
    }
    else if (!m_ConfigurationError.isEmpty()) {
        m_State = Unavailable;
        m_Detail = m_ConfigurationError;
        m_SummaryError = m_ConfigurationError;
    }
    else m_Detail = tr("Checking the configured %1 addresses.").arg(name());

    m_Poll.setSingleShot(true);
    m_NetworkChange.setSingleShot(true);
    connect(&m_Poll, &QTimer::timeout, this, &ConnectivityMonitor::checkNow);
    connect(&m_NetworkChange, &QTimer::timeout, this, &ConnectivityMonitor::checkNow);
}

ConnectivityMonitor::~ConnectivityMonitor()
{
    stop();
}

QString ConnectivityMonitor::name() const
{
    return isVpn() ? tr("VPN") : tr("Internet");
}

QString ConnectivityMonitor::stateLabel(State state)
{
    switch (state) {
    case Disabled: return tr("Disabled");
    case Checking: return tr("Checking");
    case Reachable: return tr("Reachable");
    case NoResponse: return tr("No response");
    case Unavailable: return tr("Unavailable");
    case DnsFailed: return tr("DNS failed");
    case Partial: return tr("Partial");
    }
    return {};
}

QString ConnectivityMonitor::resultText() const
{
    if (m_State == Partial) return tr("%1/%2").arg(m_VpnReplies).arg(m_Settings.hosts.size());
    return m_State == Reachable ? tr("OK") : stateLabel(m_State);
}

ConnectivityMonitor::PingCommand ConnectivityMonitor::systemPingCommand(const QString& host, int timeoutMs)
{
    const QHostAddress address(host);
    const QString deadline = QString::number((timeoutMs + 999) / 1000);
#ifdef Q_OS_MACOS
    return {QStringLiteral("/sbin/ping"),
            {QStringLiteral("-n"), QStringLiteral("-q"), QStringLiteral("-c"), QStringLiteral("1"),
             QStringLiteral("-t"), deadline, address.toString()}, 2};
#elif defined(Q_OS_LINUX)
    return {QStringLiteral("/usr/bin/ping"),
            {QStringLiteral("-4"), QStringLiteral("-n"), QStringLiteral("-q"), QStringLiteral("-c"), QStringLiteral("1"),
             QStringLiteral("-w"), deadline, address.toString()}, 1};
#else
    Q_UNUSED(deadline)
    return {};
#endif
}

bool ConnectivityMonitor::canProbe() const
{
    return m_WindowVisible && m_Settings.enabled && m_ConfigurationError.isEmpty();
}

void ConnectivityMonitor::setWindowVisible(bool visible)
{
    if (m_WindowVisible == visible) return;
    m_WindowVisible = visible;
    if (canProbe()) checkNow();
    else cancelProbes(false);
    emit modeChanged();
}

void ConnectivityMonitor::setSummaryVisible(bool visible)
{
    if (m_SummaryVisible == visible) return;
    m_SummaryVisible = visible;
    if (canProbe()) checkNow();
    emit modeChanged();
}

void ConnectivityMonitor::stop()
{
    setWindowVisible(false);
}

void ConnectivityMonitor::cancelProbes(bool restart)
{
    m_Poll.stop();
    m_NetworkChange.stop();
    m_RestartPending = restart;
    m_Cancelled = true;
    if (m_Probe) m_Probe->cancel();
    const auto probes = m_SummaryProbes;
    for (auto* probe : probes) probe->cancel();
}

void ConnectivityMonitor::networkChanged()
{
    // Coalesce bursts of platform notifications. Neither OS reachability nor
    // transport type is itself proof that a configured destination responds.
    if (canProbe()) m_NetworkChange.start(250);
}

void ConnectivityMonitor::refreshIfStale()
{
    // Wall time includes suspend; activation need not generate another ping if
    // the normal periodic check has just run following resume.
    const int interval = m_SummaryVisible ? 1000 : m_Settings.intervalMs;
    if (canProbe() && !m_Probe && m_SummaryProbes.isEmpty() &&
            QDateTime::currentMSecsSinceEpoch() - m_LastStartedMs >= interval)
        checkNow();
}

void ConnectivityMonitor::checkNow()
{
    if (!canProbe()) return;
    m_Poll.stop();
    if (m_Probe || !m_SummaryProbes.isEmpty()) {
        cancelProbes(true);
        return; // Reap every old child before switching modes or restarting.
    }
    m_LastStartedMs = QDateTime::currentMSecsSinceEpoch();
    m_RestartPending = false;
    m_Cancelled = false;
    // Internet targets are alternatives. Every VPN target is required, so use
    // the same concurrent probes for the launcher and the live VPN dialog.
    if (isVpn() || m_SummaryVisible) beginSummaryRound();
    else beginRound();
}

void ConnectivityMonitor::beginRound()
{
    m_RoundResult = DnsFailed;
    m_Target = 0;
    startTarget();
}

void ConnectivityMonitor::startTarget()
{
    m_Probe = new Probe(this, m_Settings.hosts.at(m_Target), [this](Probe* probe, State state, double) {
        targetFinished(probe, state);
    });
    m_Probe->start();
}

void ConnectivityMonitor::targetFinished(Probe* probe, State state)
{
    if (probe != m_Probe) return;
    m_Probe = nullptr;
    if (!canProbe()) return;
    if (m_Cancelled) {
        if (m_RestartPending) checkNow();
        return;
    }
    if (state == Reachable) {
        completeRound(Reachable, m_Settings.hosts.at(m_Target));
        return;
    }
    m_RoundResult = failureState(m_RoundResult, state);
    if (++m_Target < m_Settings.hosts.size()) {
        startTarget();
        return;
    }
    completeRound(m_RoundResult);
}

QVariantList ConnectivityMonitor::summaryResults() const
{
    QVariantList results;
    for (const auto& row : m_SummaryRows) {
        const bool usesDns = isVpn() && QHostAddress(row.address).isNull();
        const QString dnsStatus = !usesDns ? QStringLiteral("—") :
                row.state == Checking ? tr("Checking") : row.state == DnsFailed ? tr("Failed") : tr("OK");
        results.append(QVariantMap{{QStringLiteral("address"), row.address},
                                  {QStringLiteral("usesDns"), usesDns},
                                  {QStringLiteral("dns"), dnsStatus},
                                  {QStringLiteral("state"), int(row.state)},
                                  {QStringLiteral("status"), row.state == DnsFailed ? QStringLiteral("—") : stateLabel(row.state)},
                                  {QStringLiteral("roundTripMs"), row.roundTripMs}});
    }
    return results;
}

void ConnectivityMonitor::beginSummaryRound()
{
    // Keep previous results visible while the next round runs. In particular,
    // don't recreate all rows as Checking once per second.
    if (m_SummaryRows.isEmpty()) {
        for (const auto& address : m_Settings.hosts)
            m_SummaryRows.append(SummaryResult{address, Checking, -1});
    }
    if (isVpn()) m_PendingVpnRows = m_SummaryRows;
    for (int row = 0; row < m_SummaryRows.size(); ++row) {
        m_SummaryProbes.append(new Probe(this, m_SummaryRows.at(row).address,
                                        [this, row](Probe* probe, State state, double rtt) {
            summaryFinished(probe, row, state, rtt);
        }));
    }
    emit summaryChanged();
    // Copy the list because FailedToStart/finished may remove its own probe.
    const auto probes = m_SummaryProbes;
    for (auto* probe : probes) probe->start();
}

void ConnectivityMonitor::summaryFinished(Probe* probe, int row, State state, double roundTripMs)
{
    if (!m_SummaryProbes.removeOne(probe)) return;
    if (!m_Cancelled && canProbe()) {
        auto& rows = isVpn() ? m_PendingVpnRows : m_SummaryRows;
        rows[row].state = state;
        rows[row].roundTripMs = roundTripMs;
        // Publish all VPN rows with their count. A cancelled or incomplete
        // round must never combine replies from two different checks.
        if (isVpn() && !m_SummaryProbes.isEmpty()) return;
    }
    if (m_SummaryProbes.isEmpty()) {
        if (m_Cancelled) {
            if (m_RestartPending && canProbe()) checkNow();
        }
        else if (canProbe()) completeSummaryRound();
    }
    emit summaryChanged();
}

void ConnectivityMonitor::completeSummaryRound()
{
    if (isVpn()) m_SummaryRows = std::move(m_PendingVpnRows);
    State failure = DnsFailed;
    int replies = 0;
    for (const auto& item : m_SummaryRows) {
        if (item.state == Reachable) {
            if (!isVpn()) {
                completeRound(Reachable, item.address);
                return;
            }
            ++replies;
        }
        else failure = failureState(failure, item.state);
    }
    m_VpnReplies = replies;
    if (!replies) completeRound(failure);
    else completeRound(replies == m_Settings.hosts.size() ? Reachable : Partial);
}

void ConnectivityMonitor::completeRound(State state, const QString& address)
{
    QString detail;
    if (state == Reachable) {
        detail = isVpn() ?
            tr("All configured VPN targets replied.") :
            tr("Internet target %1 replied. VPN and workstation status are checked separately.").arg(address);
    }
    else if (state == Partial) {
        detail = tr("%1 of %2 VPN targets replied.").arg(m_VpnReplies).arg(m_Settings.hosts.size());
    }
    else if (state == DnsFailed) {
        detail = tr("No VPN hostname resolved to an IPv4 address. Check DNS or the configured names.");
    }
    else if (state == Unavailable) {
        detail = tr("The %1 check could not run. Check the ping utility and client.conf.").arg(name());
    }
    else {
        detail = tr("No %1 target replied. The network may be unreachable or may block ping.").arg(name());
    }
    setState(state, detail);
    // A synchronous state observer may hide the window or switch modes.
    if (!canProbe() || m_Probe || !m_SummaryProbes.isEmpty()) return;
    // Start-to-start cadence, without concurrent rounds or accumulating work.
    const qint64 elapsed = QDateTime::currentMSecsSinceEpoch() - m_LastStartedMs;
    const qint64 interval = m_SummaryVisible ? 1000 : m_Settings.intervalMs;
    const qint64 minimumDelay = m_SummaryVisible ? 0 : 1000;
    m_Poll.start(static_cast<int>(qBound(minimumDelay, interval - elapsed, interval)));
}

void ConnectivityMonitor::setState(State state, const QString& detail)
{
    if (state == m_State && detail == m_Detail) return;
    if (state != m_State) qInfo().noquote() << name() << "connectivity:" << state;
    m_State = state;
    m_Detail = detail;
    emit stateChanged();
}
