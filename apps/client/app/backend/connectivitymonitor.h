#pragma once

#include "../settings/plankclientpolicy.h"

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QTimer>
#include <QVariantList>
#include <functional>

// Informational only. This monitor has no access to bookmarks, authentication,
// Host polling or session recovery; a failed ping can never gate a connection.
class ConnectivityMonitor : public QObject
{
    Q_OBJECT
    Q_PROPERTY(State state READ state NOTIFY stateChanged)
    Q_PROPERTY(bool vpn READ isVpn CONSTANT)
    Q_PROPERTY(QString name READ name CONSTANT)
    Q_PROPERTY(QString resultText READ resultText NOTIFY stateChanged)
    Q_PROPERTY(QString detail READ detail NOTIFY stateChanged)
    Q_PROPERTY(bool windowVisible READ windowVisible WRITE setWindowVisible NOTIFY modeChanged)
    Q_PROPERTY(bool summaryVisible READ summaryVisible WRITE setSummaryVisible NOTIFY modeChanged)
    Q_PROPERTY(QVariantList summaryResults READ summaryResults NOTIFY summaryChanged)
    Q_PROPERTY(bool summaryRunning READ summaryRunning NOTIFY summaryChanged)
    Q_PROPERTY(QString summaryError READ summaryError NOTIFY summaryChanged)

public:
    enum State { Disabled, Checking, Reachable, NoResponse, Unavailable, DnsFailed, Partial };
    Q_ENUM(State)

    struct PingCommand {
        QString program;
        QStringList arguments;
        int noResponseExitCode = 1;
    };
    using CommandFactory = std::function<PingCommand(const QString&, int)>;

    // The resolver invokes its completion on the context thread, only while
    // the context is alive. An empty result means no usable IPv4 answer.
    using Resolved = std::function<void(QString)>;
    using Resolver = std::function<void(QObject*, const QString&, Resolved)>;

    explicit ConnectivityMonitor(const PlankClientPolicy::ConnectivityCheck& settings,
                                  QObject* parent = nullptr,
                                  CommandFactory commandFactory = systemPingCommand,
                                 Resolver resolver = lookupIpv4);
    ~ConnectivityMonitor() override;

    State state() const { return m_State; }
    bool isVpn() const { return m_Settings.kind == PlankClientPolicy::ConnectivityCheck::Kind::Vpn; }
    QString name() const;
    QString resultText() const;
    QString detail() const { return m_Detail; }
    static PingCommand systemPingCommand(const QString& address, int timeoutMs);

    bool windowVisible() const { return m_WindowVisible; }
    bool summaryVisible() const { return m_SummaryVisible; }
    void setWindowVisible(bool visible);
    void setSummaryVisible(bool visible);
    void stop();
    void checkNow();
    void networkChanged();
    void refreshIfStale();

    QVariantList summaryResults() const;
    bool summaryRunning() const { return !m_SummaryProbes.isEmpty(); }
    QString summaryError() const { return m_SummaryError; }

signals:
    void stateChanged();
    void summaryChanged();
    void modeChanged();

private:
    static void lookupIpv4(QObject* context, const QString& host, Resolved completed);
    static QString stateLabel(State state);
    struct Probe;
    struct SummaryResult {
        QString address;
        State state = Checking;
        double roundTripMs = -1;
    };
    void beginRound();
    void beginSummaryRound();
    bool canProbe() const;
    void cancelProbes(bool restart);
    void startTarget();
    void targetFinished(Probe* probe, State state);
    void summaryFinished(Probe* probe, int row, State state, double roundTripMs);
    void completeSummaryRound();
    void completeRound(State state, const QString& address = {});
    void setState(State state, const QString& detail);

    const PlankClientPolicy::ConnectivityCheck m_Settings;
    const CommandFactory m_CommandFactory;
    const Resolver m_Resolver;
    // At most one native DNS job per configured name. A newer round may wait
    // for it to retire but cannot reuse its result.
    QHash<QString, QPointer<Probe>> m_Lookups;
    Probe* m_Probe = nullptr;
    QTimer m_Poll;
    QTimer m_NetworkChange;
    State m_State = Checking;
    QString m_Detail;
    int m_Target = 0;
    qint64 m_LastStartedMs = 0;
    bool m_WindowVisible = false;
    bool m_SummaryVisible = false;
    bool m_Cancelled = false;
    bool m_RestartPending = false;
    State m_RoundResult = DnsFailed;
    QString m_ConfigurationError;
    QList<Probe*> m_SummaryProbes;
    QList<SummaryResult> m_SummaryRows;
    QList<SummaryResult> m_PendingVpnRows;
    int m_VpnReplies = 0;
    QString m_SummaryError;
};
