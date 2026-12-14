#include "computermodel.h"
#include "backend/relaywakeclient.h"
#include "settings/plankclientpolicy.h"

#include <utility>

namespace {
QString hostLayoutFromChoice(int choice)
{
    switch (choice) {
    case 0: return QString::fromLatin1(NvOutputTopology::MatchClientHostLayout);
    case 1: return QString::fromLatin1(NvOutputTopology::PhysicalHostLayout);
    case 2: return QString::fromLatin1(NvOutputTopology::SingleHostLayout);
    case 3: return QString::fromLatin1(NvOutputTopology::DualHorizontalHostLayout);
    default: return QString();
    }
}

QString virtualModeFromChoice(int choice)
{
    return NvOutputTopology::qualifiedVirtualModes().value(choice);
}
}

ComputerModel::ComputerModel(QObject* object)
    : QAbstractListModel(object) {}

ComputerModel::~ComputerModel()
{
    cancelDisplayPreparation();
    if (m_AuthenticationTakeover) m_AuthenticationTakeover->respond(false);
    if (m_HostTrustDecision) m_HostTrustDecision->respond(false);
}

void ComputerModel::initialize(ComputerManager* computerManager)
{
    m_ComputerManager = computerManager;
    connect(m_ComputerManager, &ComputerManager::computerStateChanged,
            this, &ComputerModel::handleComputerStateChanged);
    connect(m_ComputerManager, &ComputerManager::authenticationCompleted,
            this, &ComputerModel::handleAuthenticationCompleted);
    connect(m_ComputerManager, &ComputerManager::authenticationTakeoverRequested,
            this, [this](NvComputer* computer, AuthenticationTakeover decision) {
        if (computer != m_AuthenticatingComputer || !m_DisplayWait || m_DisplayWait->cancelled()) return;
        if (m_AuthenticationTakeover) m_AuthenticationTakeover->respond(false);
        m_AuthenticationTakeover = decision;
        emit authenticationTakeoverRequested(data(index(m_Computers.indexOf(computer), 0), SessionUserRole).toString());
    });
    connect(m_ComputerManager, &ComputerManager::authenticationCancelled,
            this, [this](NvComputer* computer) {
        if (computer != m_AuthenticatingComputer) return;
        m_AuthenticatingComputer = nullptr;
        m_DisplayWait.clear();
        m_AuthenticationTakeover.clear();
        m_HostTrustDecision.clear();
        emit authenticationCancelled();
    });

    connect(m_ComputerManager, &ComputerManager::authenticationTrustRequested, this,
            [this](NvComputer* computer, QString endpoint, QString previous, QString replacement,
                   AuthenticationTakeover decision) {
        if (computer != m_AuthenticatingComputer) return;
        if (m_HostTrustDecision) m_HostTrustDecision->respond(false);
        m_HostTrustDecision = decision;
        emit authenticationTrustRequested(endpoint, previous, replacement);
    });

    m_Computers = m_ComputerManager->getComputers();
}

QVariant ComputerModel::data(const QModelIndex& index, int role) const
{
    if (!index.isValid()) {
        return QVariant();
    }

    Q_ASSERT(index.row() < m_Computers.count());

    NvComputer* computer = m_Computers[index.row()];
    QReadLocker lock(&computer->lock);

    switch (role) {
    case NameRole:
        return computer->name;
    case OnlineRole:
        return computer->state == NvComputer::CS_ONLINE;
    case AuthorizedRole:
        return computer->authorizationState == NvComputer::AS_AUTHORIZED;
    case StatusUnknownRole:
        return computer->state == NvComputer::CS_UNKNOWN;
    case InSessionRole:
        return computer->state == NvComputer::CS_ONLINE && computer->plankOccupied;
    case SessionUserRole:
        return computer->state == NvComputer::CS_ONLINE && computer->plankOccupied ?
                    computer->plankSessionUser : QString();
    case PlankHostVersionRole:
        return computer->plankHostMetadataVersion >= 1 ?
                    computer->plankHostVersion : QString();
    case ManualBookmarkRole:
        return computer->manualBookmark;
    case AddressRole:
        // New PLANK bookmarks have a durable manual address, but
        // workstation records created before bookmarks do not. Never expose
        // NvAddress's diagnostic <NULL> sentinel in the main workstation row.
        if (!computer->manualAddress.isNull()) {
            return computer->manualAddress.toString();
        }
        if (!computer->activeAddress.isNull()) {
            return computer->activeAddress.toString();
        }
        if (!computer->localAddress.isNull()) {
            return computer->localAddress.toString();
        }
        if (!computer->remoteAddress.isNull()) {
            return computer->remoteAddress.toString();
        }
        if (!computer->ipv6Address.isNull()) {
            return computer->ipv6Address.toString();
        }
        return QString();
    default:
        return QVariant();
    }
}

int ComputerModel::rowCount(const QModelIndex& parent) const
{
    // We should not return a count for valid index values,
    // only the parent (which will not have a "valid" index).
    if (parent.isValid()) {
        return 0;
    }

    return m_Computers.count();
}

QHash<int, QByteArray> ComputerModel::roleNames() const
{
    QHash<int, QByteArray> names;

    names[NameRole] = "name";
    names[OnlineRole] = "online";
    names[AuthorizedRole] = "authorized";
    names[StatusUnknownRole] = "statusUnknown";
    names[InSessionRole] = "inSession";
    names[SessionUserRole] = "sessionUser";
    names[PlankHostVersionRole] = "plankHostVersion";
    names[ManualBookmarkRole] = "manualBookmark";
    names[AddressRole] = "address";

    return names;
}

Session* ComputerModel::createSessionForPlankDesktop(int computerIndex)
{
    Q_ASSERT(computerIndex < m_Computers.count());

    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    for (NvApp& app : computer->appList) {
        if (app.name == QStringLiteral("Desktop")) {
            return new Session(computer, app, nullptr, m_ComputerManager);
        }
    }

    return nullptr;
}

int ComputerModel::plankScalingChoice(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    return computer->plankScalingMode == NvOutputTopology::NativeScalingMode ? 0 : 1;
}

QVariantMap ComputerModel::plankTangentPanels(int computerIndex) const
{
    if (computerIndex < 0 || computerIndex >= m_Computers.count()) return {};
    QReadLocker lock(&m_Computers[computerIndex]->lock);
    return m_Computers[computerIndex]->plankTangentPanels;
}

bool ComputerModel::plankStartWindowed(int computerIndex) const
{
    if (computerIndex < 0 || computerIndex >= m_Computers.size()) return false;
    QReadLocker lock(&m_Computers[computerIndex]->lock);
    return m_Computers[computerIndex]->plankStartWindowed;
}

QString ComputerModel::plankClientDisplays(int computerIndex) const
{
    if (computerIndex < 0 || computerIndex >= m_Computers.size()) return QStringLiteral("current");
    QReadLocker lock(&m_Computers[computerIndex]->lock);
    return m_Computers[computerIndex]->plankClientDisplays;
}

int ComputerModel::plankVideoProfile(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    return computer->plankVideoProfile;
}

int ComputerModel::plankCaptureSource(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    return computer->plankCaptureSource;
}

QVariantList ComputerModel::plankProfileBitratesKbps(
        int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    return StreamingPreferences::plankProfileBitratesToVariantList(
                computer->plankProfileBitratesKbps);
}

int ComputerModel::plankHostLayoutChoice(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    if (computer->plankHostLayout == NvOutputTopology::PhysicalHostLayout) {
        return 1;
    }
    if (computer->plankHostLayout == QStringLiteral("fixed")) {
        return 1; // Mac model: Match Client, then fixed virtual display.
    }
    if (computer->plankHostLayout == NvOutputTopology::SingleHostLayout) {
        return 2;
    }
    if (computer->plankHostLayout == NvOutputTopology::DualHorizontalHostLayout) {
        return 3;
    }
    return 0;
}

int ComputerModel::plankHostDisplayPolicy(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    if (computer->advertisedDisplayPolicy >= 0) return computer->advertisedDisplayPolicy;
    // The last authenticated topology is also useful while editing offline.
    // This is a UI hint; launch always validates the fresh authenticated policy.
    if (!computer->outputTopology.displayPolicyKnown()) {
        return -1;
    }
    return computer->outputTopology.allowedLayoutKinds.contains(
                NvOutputTopology::PhysicalHostLayout) ? 1 : 0;
}

QVariantMap ComputerModel::lastPhysicalDisplayLayout(int computerIndex) const
{
    if (computerIndex < 0 || computerIndex >= m_Computers.size()) return {};
    auto* computer = m_Computers.at(computerIndex);
    QReadLocker lock(&computer->lock);
    const auto& topology = computer->outputTopology;
    if (topology.layoutKind != NvOutputTopology::PhysicalHostLayout || topology.virtualLayout ||
            topology.outputs.isEmpty()) return {};
    QVariantList rects;
    for (const auto& output : topology.outputs)
        rects.append(QRect(output.sourceX, output.sourceY, output.sourceWidth, output.sourceHeight));
    return {{QStringLiteral("size"), QSize(topology.desktopWidth, topology.desktopHeight)},
            {QStringLiteral("rects"), rects}};
}

int ComputerModel::plankVirtualMode1Choice(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    return NvOutputTopology::qualifiedVirtualModes().indexOf(
                computer->plankVirtualMode1);
}

int ComputerModel::plankVirtualMode2Choice(int computerIndex) const
{
    Q_ASSERT(computerIndex >= 0 && computerIndex < m_Computers.count());
    NvComputer* computer = m_Computers[computerIndex];
    QReadLocker lock(&computer->lock);
    return NvOutputTopology::qualifiedVirtualModes().indexOf(
                computer->plankVirtualMode2);
}

bool ComputerModel::editComputerBookmark(int computerIndex, QString address,
                                         QString nickname, int scalingChoice,
                                         int hostLayoutChoice,
                                         int virtualMode1Choice,
                                         int virtualMode2Choice,
                                         int videoProfile, int captureSource,
                                         const QVariantList& profileBitratesKbps,
                                         const QString& clientDisplays, const QVariantMap& tangentPanels,
                                         bool startWindowed)
{
    if (computerIndex < 0 || computerIndex >= m_Computers.count()) {
        return false;
    }

    NvComputer* computer = m_Computers[computerIndex];
    const QString hostLayout = hostLayoutFromChoice(hostLayoutChoice);
    const QString virtualMode1 = virtualModeFromChoice(virtualMode1Choice);
    const QString virtualMode2 = virtualModeFromChoice(virtualMode2Choice);
    if (hostLayout.isEmpty() || virtualMode1.isEmpty() || virtualMode2.isEmpty()) {
        return false;
    }
    if (scalingChoice < 0 || scalingChoice > 1) {
        return false;
    }
    const QString scalingMode = scalingChoice == 0 ?
                QString::fromLatin1(NvOutputTopology::NativeScalingMode) :
                QString::fromLatin1(NvOutputTopology::ScaledSpanMode);

    return m_ComputerManager->editManualBookmark(computer, std::move(address),
                                                  std::move(nickname), scalingMode,
                                                  hostLayout,
                                                  virtualMode1, virtualMode2,
                                                  videoProfile, captureSource,
                                                  profileBitratesKbps, clientDisplays, tangentPanels, startWindowed);
}

void ComputerModel::deleteComputer(int computerIndex)
{
    Q_ASSERT(computerIndex < m_Computers.count());

    if (m_Computers[computerIndex] == m_WakeComputer) clearRelayWake();
    beginRemoveRows(QModelIndex(), computerIndex, computerIndex);

    // m_Computer[computerIndex] will be deleted by this call
    m_ComputerManager->deleteHost(m_Computers[computerIndex]);

    // Remove the now invalid item
    m_Computers.removeAt(computerIndex);

    endRemoveRows();
}

void ComputerModel::renameComputer(int computerIndex, QString name)
{
    Q_ASSERT(computerIndex < m_Computers.count());

    m_ComputerManager->renameHost(m_Computers[computerIndex], name);
}

bool ComputerModel::relayWakeEnabled() const
{
    return PlankClientPolicy().relayWakeEnabled();
}

QVariantMap ComputerModel::relayWake() const
{
    if (!m_WakeComputer) return {};

    QReadLocker lock(&m_WakeComputer->lock);
    const bool online = m_WakeComputer->state == NvComputer::CS_ONLINE;
    return {{QStringLiteral("name"), m_WakeComputer->name},
            {QStringLiteral("pending"), m_WakeRequest != nullptr},
            {QStringLiteral("online"), online},
            {QStringLiteral("inSession"), online && m_WakeComputer->plankOccupied}};
}

void ComputerModel::clearRelayWake()
{
    if (!m_WakeComputer) return;
    if (m_WakeRequest) {
        m_WakeRequest->disconnect(this);
        m_WakeRequest->deleteLater();
        m_WakeRequest = nullptr;
    }
    m_WakeComputer = nullptr;
    emit relayWakeChanged();
}

void ComputerModel::requestRelayWake(int computerIndex)
{
    if (m_WakeRequest) return;
    clearRelayWake();

    // Recheck policy at dispatch, even if an already-open menu is still visible.
    if (!relayWakeEnabled()) {
        emit relayWakeFailed(tr("Wake PC is disabled by administrator policy."));
        return;
    }

    if (computerIndex < 0 || computerIndex >= m_Computers.count()) {
        emit relayWakeFailed(tr("The selected workstation bookmark is unavailable."));
        return;
    }

    NvComputer* computer = m_Computers[computerIndex];
    {
        QReadLocker lock(&computer->lock);
        if (!computer->manualBookmark || computer->manualAddress.isNull()) {
            lock.unlock();
            emit relayWakeFailed(tr("Wake PC requires a manually configured bookmark."));
            return;
        }
        if (computer->state != NvComputer::CS_OFFLINE) {
            lock.unlock();
            emit relayWakeFailed(tr("Wake PC requires an offline workstation."));
            return;
        }
        m_WakeAddress = computer->manualAddress;
    }

    // A relay acknowledgement and an online status are separate observations.
    // Follow the chosen bookmark even if another row has the same address.
    m_WakeComputer = computer;
    m_WakeRequest = new RelayWakeClient(m_WakeAddress.address(), PlankClientPolicy().relayWakePort(), this);
    connect(m_WakeRequest, &RelayWakeClient::completed, this, [this](const QVariant& error) {
        m_WakeRequest = nullptr; // RelayWakeClient deletes itself on completion.
        if (error.isValid()) {
            clearRelayWake();
            emit relayWakeFailed(error.toString());
        }
        else {
            emit relayWakeChanged();
        }
    });
    emit relayWakeChanged();
    if (m_WakeRequest) m_WakeRequest->start();
}

QString ComputerModel::rememberedUsername(int computerIndex) const
{
    if (computerIndex < 0 || computerIndex >= m_Computers.count()) return QString();
    return m_Computers[computerIndex]->rememberedUsername();
}

void ComputerModel::authenticateComputer(int computerIndex, QString username,
                                         QString password)
{
    Q_ASSERT(computerIndex < m_Computers.count());
    if (m_AuthenticatingComputer) return;
    m_AuthenticatingComputer = m_Computers[computerIndex];
    m_DisplayWait = PlankMacDisplayRetry::Wait::create();
    connect(m_DisplayWait.data(), &PlankMacDisplayRetry::Wait::waiting, this,
            [this, wait = m_DisplayWait.data()] {
        if (m_DisplayWait.data() == wait && !wait->cancelled()) emit displayPreparationPending();
    }, Qt::QueuedConnection);
    m_ComputerManager->authenticateHost(m_Computers[computerIndex],
                                        std::move(username), std::move(password), true, m_DisplayWait);
}

void ComputerModel::cancelDisplayPreparation()
{
    if (m_DisplayWait) m_DisplayWait->cancel();
}

void ComputerModel::handleAuthenticationCompleted(NvComputer* computer, QString error, bool signInDenied)
{
    if (computer != m_AuthenticatingComputer) return;
    m_AuthenticatingComputer = nullptr;
    m_DisplayWait.clear();
    m_AuthenticationTakeover.clear();
    m_HostTrustDecision.clear();
    const int index = m_Computers.indexOf(computer);
    if (index < 0 && error.isEmpty()) error = tr("The bookmark was removed during sign-in.");
    emit authenticationCompleted(error.isEmpty() ? QVariant() : error, index, signInDenied);
}

void ComputerModel::respondToAuthenticationTakeover(bool accepted)
{
    if (m_AuthenticationTakeover) m_AuthenticationTakeover->respond(accepted);
}

void ComputerModel::respondToHostTrust(bool accepted)
{
    if (m_HostTrustDecision) m_HostTrustDecision->respond(accepted);
}

void ComputerModel::handleComputerStateChanged(NvComputer* computer)
{
    QVector<NvComputer*> newComputerList = m_ComputerManager->getComputers();

    if (m_WakeComputer && !newComputerList.contains(m_WakeComputer)) {
        clearRelayWake();
    }
    else if (m_WakeComputer && computer == m_WakeComputer) {
        QReadLocker lock(&computer->lock);
        const bool sameTarget = computer->manualAddress == m_WakeAddress;
        lock.unlock();
        if (sameTarget) emit relayWakeChanged();
        else clearRelayWake();
    }

    // Reset the model if the structural layout of the list has changed
    if (m_Computers != newComputerList) {
        beginResetModel();
        m_Computers = newComputerList;
        endResetModel();
    }
    else {
        // Let the view know that this specific computer changed
        int index = m_Computers.indexOf(computer);
        emit dataChanged(createIndex(index, 0), createIndex(index, 0));
    }
}
