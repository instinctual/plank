#pragma once

#include "pollingthread.h"

#include "nvcomputer.h"
#include "authenticationtakeover.h"
#include "macdisplayretry.h"
#include "settings/streamingpreferences.h"

#include <QSharedPointer>
#include <QThread>
#include <QReadWriteLock>
#include <QMutex>
#include <QSettings>
#include <QRunnable>
#include <QWaitCondition>

class ComputerManager;

class DelayedFlushThread : public QThread
{
    Q_OBJECT

public:
    DelayedFlushThread(ComputerManager* cm)
        : m_ComputerManager(cm)
    {
        setObjectName("CM Delayed Flush Thread");
    }

    void run();

private:
    ComputerManager* m_ComputerManager;
};

class ComputerPollingEntry
{
public:
    ComputerPollingEntry()
        : m_ActiveThread(nullptr)
    {

    }

    virtual ~ComputerPollingEntry()
    {
        interrupt();

        // interrupt() should have taken care of this
        Q_ASSERT(m_ActiveThread == nullptr);

        for (PollingThread* thread : std::as_const(m_InactiveList)) {
            thread->wait();
            delete thread;
        }
    }

    bool isActive()
    {
        cleanInactiveList();

        return m_ActiveThread != nullptr;
    }

    void setActiveThread(PollingThread* thread)
    {
        cleanInactiveList();

        Q_ASSERT(!isActive());
        m_ActiveThread = thread;
    }

    void interrupt()
    {
        cleanInactiveList();

        if (m_ActiveThread != nullptr) {
            // Interrupt the active thread
            m_ActiveThread->stop();

            // Place it on the inactive list awaiting death
            m_InactiveList.append(m_ActiveThread);

            m_ActiveThread = nullptr;
        }
    }

private:
    void cleanInactiveList()
    {
        QMutableListIterator<PollingThread*> i(m_InactiveList);

        // Reap any threads that have finished
        while (i.hasNext()) {
            i.next();

            PollingThread* thread = i.value();
            if (thread->isFinished()) {
                delete thread;
                i.remove();
            }
        }
    }

    PollingThread* m_ActiveThread;
    QList<PollingThread*> m_InactiveList;
};

class ComputerManager : public QObject
{
    Q_OBJECT

    friend class DeferredHostDeletionTask;
    friend class PendingAuthenticationTask;
    friend class DelayedFlushThread;

public:
    explicit ComputerManager(StreamingPreferences* prefs);

    virtual ~ComputerManager();

    Q_INVOKABLE void startPolling();

    Q_INVOKABLE void stopPollingAsync();

    Q_INVOKABLE QStringList plankVirtualModeChoices() const;
    Q_INVOKABLE QVariantMap localTangentPanels(const QVariantMap& selected) const;
    Q_INVOKABLE int probeHostPlatform(QString address);

    Q_INVOKABLE void addNewHostManually(QString address, QString nickname = QString(),
                                        int hostLayout = 0, int virtualMode1 = 9,
                                        int virtualMode2 = 1,
                                        int scaling = 0,
                                        int videoProfile = StreamingPreferences::PLANK_PROFILE_NVENC_HEVC_10BIT_444,
                                        int captureSource = 0,
                                        QVariantList profileBitratesKbps = QVariantList(),
                                        QString clientDisplays = QStringLiteral("current"),
                                        QVariantMap tangentPanels = QVariantMap(), bool startWindowed = false);

    bool editManualBookmark(NvComputer* computer, QString address, QString nickname,
                            QString scalingMode,
                            QString hostLayout, QString virtualMode1,
                            QString virtualMode2,
                            int videoProfile, int captureSource,
                            const QVariantList& profileBitratesKbps,
                            const QString& clientDisplays = QStringLiteral("current"),
                            const QVariantMap& tangentPanels = {}, bool startWindowed = false);

    void authenticateHost(NvComputer* computer, QString username, QString password,
                          bool allowTakeoverPrompt = false,
                          QSharedPointer<PlankMacDisplayRetry::Wait> displayWait = {});

    bool takePlankReconnectCredentials(NvComputer* computer,
                                                QString& username,
                                                QString& password);

    QVector<NvComputer*> getComputers();

    // computer is deleted inside this call
    void deleteHost(NvComputer* computer);

    void clientSideAttributeUpdated(NvComputer* computer);

signals:
    void hostPlatformDetected(int requestId, QString address, int platform, int displayPolicy);
    void computerStateChanged(NvComputer* computer);

    void authenticationCompleted(NvComputer* computer, QString error, bool signInDenied = false);
    void authenticationTakeoverRequested(NvComputer* computer, AuthenticationTakeover decision);
    void authenticationTrustRequested(NvComputer* computer, QString endpoint, QString previousKey,
                                      QString replacementKey, AuthenticationTakeover decision);
    void authenticationCancelled(NvComputer* computer);

    void computerAddCompleted(QVariant success);

private slots:
    void handleAboutToQuit();

    void handleComputerStateChanged(NvComputer* computer);

private:
    void saveHosts();

    void saveHost(NvComputer* computer);

    void startPollingComputer(NvComputer* computer);

    void rememberPlankReconnectCredentials(NvComputer* computer,
                                                     QString username,
                                                     QString password);

    StreamingPreferences* m_Prefs;
    bool m_HostPlatformProbePending = false;
    int m_HostPlatformProbeSequence = 0;
    int m_PollingRef;
    QReadWriteLock m_Lock;
    QMap<QString, NvComputer*> m_KnownHosts;
    QMutex m_ReconnectCredentialLock;
    QMap<NvComputer*, QPair<QString, QString>> m_ReconnectCredentials;
    QMap<QString, ComputerPollingEntry*> m_PollEntries;
    QHash<QString, NvComputer> m_LastSerializedHosts; // Protected by m_DelayedFlushMutex
    DelayedFlushThread* m_DelayedFlushThread;
    QMutex m_DelayedFlushMutex; // Lock ordering: Must never be acquired while holding NvComputer lock
    QWaitCondition m_DelayedFlushCondition;
    bool m_NeedsDelayedFlush;
};
