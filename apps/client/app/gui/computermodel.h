#include "backend/computermanager.h"
#include "streaming/session.h"

#include <QAbstractListModel>

class RelayWakeClient;

class ComputerModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool relayWakeEnabled READ relayWakeEnabled CONSTANT)
    Q_PROPERTY(QVariantMap relayWake READ relayWake NOTIFY relayWakeChanged)

    enum Roles
    {
        NameRole = Qt::UserRole,
        OnlineRole,
        AuthorizedRole,
        StatusUnknownRole,
        InSessionRole,
        SessionUserRole,
        PlankHostVersionRole,
        ManualBookmarkRole,
        AddressRole
    };

public:
    explicit ComputerModel(QObject* object = nullptr);

    // Must be called before any QAbstractListModel functions
    Q_INVOKABLE void initialize(ComputerManager* computerManager);

    QVariant data(const QModelIndex &index, int role) const override;

    int rowCount(const QModelIndex &parent) const override;

    virtual QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void deleteComputer(int computerIndex);

    Q_INVOKABLE void authenticateComputer(int computerIndex, QString username, QString password);
    Q_INVOKABLE QString rememberedUsername(int computerIndex) const;
    Q_INVOKABLE void respondToAuthenticationTakeover(bool accepted);
    Q_INVOKABLE void cancelDisplayPreparation();
    Q_INVOKABLE void respondToHostTrust(bool accepted);
    ~ComputerModel() override;

    Q_INVOKABLE void renameComputer(int computerIndex, QString name);

    Q_INVOKABLE void requestRelayWake(int computerIndex);
    Q_INVOKABLE void clearRelayWake();

    bool relayWakeEnabled() const;
    QVariantMap relayWake() const;

    Q_INVOKABLE Session* createSessionForPlankDesktop(int computerIndex);

    Q_INVOKABLE int plankScalingChoice(int computerIndex) const;
    Q_INVOKABLE bool plankStartWindowed(int computerIndex) const;
    Q_INVOKABLE QString plankClientDisplays(int computerIndex) const;
    Q_INVOKABLE QVariantMap plankTangentPanels(int computerIndex) const;

    Q_INVOKABLE int plankVideoProfile(int computerIndex) const;

    Q_INVOKABLE int plankCaptureSource(int computerIndex) const;

    Q_INVOKABLE QVariantList plankProfileBitratesKbps(
            int computerIndex) const;

    Q_INVOKABLE int plankHostLayoutChoice(int computerIndex) const;

    // -1 is unknown/offline, 0 is physical, and 1 is virtual.
    Q_INVOKABLE int plankHostDisplayPolicy(int computerIndex) const;
    Q_INVOKABLE QVariantMap lastPhysicalDisplayLayout(int computerIndex) const;

    Q_INVOKABLE int plankVirtualMode1Choice(int computerIndex) const;

    Q_INVOKABLE int plankVirtualMode2Choice(int computerIndex) const;

    Q_INVOKABLE bool editComputerBookmark(int computerIndex, QString address,
                                          QString nickname, int scalingChoice,
                                          int hostLayoutChoice,
                                          int virtualMode1Choice,
                                          int virtualMode2Choice,
                                          int videoProfile, int captureSource,
                                          const QVariantList& profileBitratesKbps,
                                          const QString& clientDisplays = QStringLiteral("current"),
                                          const QVariantMap& tangentPanels = QVariantMap(),
                                          bool startWindowed = false);

signals:
    void authenticationCompleted(QVariant error, int computerIndex, bool signInDenied);
    void authenticationTakeoverRequested(QString publishedSessionUser);
    void displayPreparationPending();
    void authenticationTrustRequested(QString endpoint, QString previousKey, QString replacementKey);
    void authenticationCancelled();

    void relayWakeChanged();
    void relayWakeFailed(QString error);

private slots:
    void handleComputerStateChanged(NvComputer* computer);

    void handleAuthenticationCompleted(NvComputer* computer, QString error, bool signInDenied);

private:
    QVector<NvComputer*> m_Computers;
    ComputerManager* m_ComputerManager;
    NvComputer* m_WakeComputer = nullptr;
    NvAddress m_WakeAddress;
    RelayWakeClient* m_WakeRequest = nullptr;
    NvComputer* m_AuthenticatingComputer = nullptr;
    QSharedPointer<PlankMacDisplayRetry::Wait> m_DisplayWait;
    AuthenticationTakeover m_AuthenticationTakeover;
    AuthenticationTakeover m_HostTrustDecision;
};
