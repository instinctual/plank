#include <QtGlobal>
#include <QDebug>
#include "../monotonicclock.h"
#include "sessionruntime.h"
#include "../session.h"
#include "../plankpresentation.h"
#include "../../backend/hostrecovery.h"
#include "../../backend/clientdisplays.h"
#include "../../backend/nvhttp.h"
#include "../../settings/plankclientpolicy.h"
#include "../../settings/toolbarplacement.h"
#include "../audio/microphone.h"
#include "../camera/camera.h"
#ifdef Q_OS_MACOS
#include "../../macapplication.h"
#include "../macclipboardsync.h"
#endif

#include <QEvent>
#include <QGuiApplication>
#include <QScreen>
#include <QScopedValueRollback>
#include <algorithm>
#include <tuple>
#include <utility>

QtSessionRuntime::QtSessionRuntime(Session* session) : QObject(session), m_Session(session)
{
    m_Input = std::make_unique<QtSessionInput>();
#ifdef Q_OS_LINUX
    m_WindowGuard = std::make_unique<QtWaylandSessionGuard>();
    if (PlankClientPolicy().metrics().enabled) {
        m_Input->setPenObserver([session](const PlankPenActivity& activity) { session->publishPenMetrics(activity); });
    }
#endif
    m_TargetBitrate = session->m_PlankBitrateKbps;
    m_CapturePolicy = session->m_Preferences->captureSysKeysMode;
    m_Fullscreen = session->m_IsFullScreen;
    m_RecoveryBitrate.store(m_TargetBitrate);
    connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, [this] { updateFocus(); });
#ifdef Q_OS_MACOS
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this] { updateFocus(); });
    m_Input->setNativeFocus([this] {
        if (m_Session->m_Lifecycle.stopping()) return false;
        for (const auto& shell : m_Windows)
            if (!shell->surface().toolbarPopupOpen() && shell->ownsKeyboard()) return true;
        return false;
    });
#endif
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, [this](QScreen* removed) {
        bool inUse = false;
        for (int i = 0; i < m_Screens.size(); ++i)
            inUse |= m_Screens[i] == removed && (i == 0 || (m_Fullscreen && m_SpanDisplays));
        if (inUse) {
            emit m_Session->displayLaunchError(tr("A session display was disconnected. Reconnect using the current Client display layout."));
            stop(); return;
        }
        for (auto& shell : m_Windows) shell->surface().setDisplayMode(false, false);
    });
    connect(m_Input.get(), &QtSessionInput::shortcutRequested, this, &QtSessionRuntime::handleShortcut);
    connect(session, &Session::qtStatisticsUpdated, this, [this](const QVariantMap& stats) {
        for (auto& shell : m_Windows) shell->surface().setStatistics(stats);
    });
    connect(session, &Session::activeSessionTakeoverRequested, this, [this] {
        // The existing launcher owns the authenticated takeover dialog. Never
        // bury it under a fullscreen stream surface while startup is waiting.
        for (auto& shell : m_Windows) shell->hide();
        if (m_Launcher) { m_Launcher->show(); m_Launcher->raise(); m_Launcher->requestActivate(); }
    });
    connect(session, &Session::connectionStarted, this, [this] {
        if (m_Session->m_Lifecycle.stopping()) return;
        showPresentationWindows();
        updateGeometry();
    });
#ifdef Q_OS_MACOS
    connect(static_cast<MacApplication*>(qGuiApp), &MacApplication::exitRequested, this, &QtSessionRuntime::stop);
#endif
    connect(session, &Session::qtQuitRequested, this, &QtSessionRuntime::stop, Qt::QueuedConnection);
    connect(session, &Session::qtDecoderResetRequested, this, [this] { request(Command::ResetDecoder); }, Qt::QueuedConnection);
    connect(session, &Session::qtReconnectRequested, this, [this] { request(Command::Reconnect); }, Qt::QueuedConnection);
    connect(session, &Session::qtReconnectStatusChanged, this,
            [this](const QString& text, bool) { setStatus(text); }, Qt::QueuedConnection);
    m_Tick.setInterval(100);
    connect(&m_Tick, &QTimer::timeout, this, &QtSessionRuntime::tick);
    m_StartupDeadline.setSingleShot(true);
    m_StartupDeadline.setInterval(10000);
    connect(&m_StartupDeadline, &QTimer::timeout, this, [this] {
        emit m_Session->displayLaunchError(tr("The Qt video surface did not become ready."));
        stop();
    });
}

QtSessionRuntime::~QtSessionRuntime()
{
    // Session is retained until readyForDeletion, emitted only after this
    // worker has exited. Never join network or GPU work in the GUI destructor.
    Q_ASSERT(!m_Worker);
    QCoreApplication::instance()->removeEventFilter(this);
}

bool QtSessionRuntime::snapshotDisplays()
{
    const auto screens = QGuiApplication::screens();
    auto& session = *m_Session;
    session.m_ClientDisplays.clear();
    session.m_TargetDisplayId = 0;
    ClientDisplays::Selection selection;
    {
        QReadLocker lock(&session.m_Computer->lock);
        selection.names = session.m_Computer->plankSessionClientDisplays;
        selection.target = session.m_Computer->plankSessionTargetDisplay;
        selection.notice = session.m_Computer->plankSessionDisplayNotice;
        if (selection.names.isEmpty()) {
            auto* target = m_Launcher ? m_Launcher->screen() : QGuiApplication::primaryScreen();
            selection = ClientDisplays::resolve(session.m_Computer->plankClientDisplays,
                ClientDisplays::snapshot(), target ? target->name() : QString());
        }
    }
    m_DisplayNotice = selection.notice;
    for (int index = 0; index < screens.size(); ++index) {
        auto* screen = screens[index];
        if (!selection.names.contains(screen->name())) continue;
        const auto bounds = screen->geometry();
        const auto pixels = QSize(qRound(bounds.width() * screen->devicePixelRatio()),
                                  qRound(bounds.height() * screen->devicePixelRatio()));
        const auto mode = ClientDisplays::sessionMode(bounds, pixels, screen->name() == selection.target, m_Fullscreen);
        if (!mode.bounds.isValid() || mode.nativeSize.isEmpty()) return false;
        if (m_Fullscreen && !mode.backingSize.isEmpty())
            qInfo("PLANK Mac display: fullscreen viewport=%dx%d backing=%dx%d top-inset=%d",
                  mode.bounds.width(), mode.bounds.height(), mode.backingSize.width(), mode.backingSize.height(),
                  mode.bounds.y() - bounds.y());
        Session::ClientDisplaySnapshot display;
        // One-based index into the current Qt screen snapshot.
        display.displayId = index + 1;
        display.logicalBounds = {bounds.x(), bounds.y(), bounds.width(), bounds.height()};
        display.nativeSize = mode.nativeSize;
        display.macBackingSize = mode.backingSize;
        display.macMatchedBounds = mode.bounds;
        display.primary = mode.primary;
        if (display.primary) session.m_TargetDisplayId = display.displayId;
        session.m_ClientDisplays.append(display);
    }
    auto& displays = session.m_ClientDisplays;
    if (displays.isEmpty() || displays.size() != selection.names.size()) return false;
    std::sort(displays.begin(), displays.end(), [](const auto& a, const auto& b) {
        return std::make_pair(a.logicalBounds.x(), a.logicalBounds.y()) < std::make_pair(b.logicalBounds.x(), b.logicalBounds.y());
    });
    if (!session.m_TargetDisplayId) session.m_TargetDisplayId = displays.first().displayId;
    session.m_MultiDisplayPresentationAvailable = displays.size() == 2;
    if (displays.size() == 2) {
        const auto& a = displays[0].logicalBounds;
        const auto& b = displays[1].logicalBounds;
        session.m_MultiDisplayPresentationAvailable = a.x() + a.width() <= b.x() && a.y() < b.y() + b.height() && b.y() < a.y() + a.height();
    }
    m_SpanDisplays = session.m_MultiDisplayPresentationAvailable;
    int x = 0;
    for (auto& display : displays) {
        display.canvasRect = QRect(QPoint(x, 0), display.nativeSize);
        x += display.nativeSize.width();
    }
    return true;
}

void QtSessionRuntime::start(QWindow* launcher)
{
    Q_ASSERT(QThread::currentThread() == thread());
    if (m_Started) return;
    m_Started = true;
    m_Launcher = launcher;
    m_PreviousQuitOnLastWindow = QGuiApplication::quitOnLastWindowClosed();
    QGuiApplication::setQuitOnLastWindowClosed(false);
    QCoreApplication::instance()->installEventFilter(this);
    if (!snapshotDisplays()) {
        emit m_Session->displayLaunchError(tr("Unable to read the Client display layout."));
        stop(); return;
    }
#ifdef Q_OS_MACOS
    // Allocate once on the GUI thread before workers can start/stop the sync
    // state. Its internal mutex then protects polling across reconnections.
    m_Session->createClipboardSync();
#endif
    m_Presenter = std::make_unique<QtVideoPresenter>();
    const auto screens = QGuiApplication::screens();
    // Primary first: device creation and the A/V presentation clock use this
    // same output. Canvas coordinates retain physical left-to-right order.
    auto presentationScreens = screens;
    auto* target = screens[int(m_Session->m_TargetDisplayId) - 1];
    const bool canSpan = ClientDisplays::canSpan(ClientDisplays::snapshot());
    const auto toolbar = ToolbarPlacement::load(QSettings());
    if (!canSpan) presentationScreens = {target};
    QSize desktop;
    {
        QReadLocker lock(&m_Session->m_Computer->lock);
        desktop = QSize(m_Session->m_Computer->outputTopology.desktopWidth,
                        m_Session->m_Computer->outputTopology.desktopHeight);
    }
    std::stable_sort(presentationScreens.begin(), presentationScreens.end(), [target](const auto* a, const auto* b) {
        return (a == target) > (b == target);
    });
    for (auto* screen : presentationScreens) {
        const bool primary = screen == target;
        auto shell = std::make_unique<QtPlatformSessionShell>();
        shell->setScreen(screen);
        m_Screens.append(shell->screen());
        shell->setTitle(m_Session->m_Computer->name + QStringLiteral(" — PLANK Client"));
#ifdef Q_OS_MACOS
        shell->setKeepAwake(primary && m_Session->m_Preferences->keepAwake);
        connect(shell.get(), &QtMetalSessionShell::renderingFailed, this, [this](QString reason) {
            emit m_Session->displayLaunchError(reason); stop();
        });
#endif
        shell->prepareForSession(desktop, m_Fullscreen && (primary || m_SpanDisplays));
        if (m_Session->m_Lifecycle.stopping()) return;
        auto& surface = shell->surface();
        surface.setDisplayMode(canSpan, m_SpanDisplays);
        surface.setLiveSession(true);
        surface.setStatusText(tr("Connecting to workstation…"));
        surface.setBitrateKbps(m_Session->m_PlankBitrateKbps);
        surface.setToolbarDock(toolbar.edge, toolbar.position);
        connect(&surface, &QtSessionWindow::toolbarDockRequested, this, [this](Qt::Edge dock, qreal position) {
            QSettings settings;
            ToolbarPlacement{dock, position}.save(settings);
            for (auto& output : m_Windows) output->surface().setToolbarDock(dock, position);
        });
        surface.setPinned(m_Session->m_Preferences->plankToolbarPinned);
        surface.setStatisticsVisible(primary && m_Session->m_Preferences->showPerformanceOverlay);
        connect(&surface, &QtSessionWindow::statisticsVisibilityChanged, this, [this, &surface](bool visible) {
            if (visible) {
                for (auto& output : m_Windows)
                    if (&output->surface() != &surface) output->surface().setStatisticsVisible(false);
            }
        });
        surface.setDragMapper([this, &surface](QPointF logical, QPointF& stream) {
            if (!m_Fullscreen || !m_SpanDisplays || m_Windows.size() < 2 || !surface.screen())
                return surface.presentation().toStream(logical, stream, true);
            QVector<QtSessionOutputGeometry> outputs;
            for (const auto& window : m_Windows) {
                if (window->isVisible() && window->screen())
                    outputs.append({QRectF(window->screen()->geometry().topLeft(), window->surface().size()),
                                    window->surface().presentation()});
            }
            return qtMapDraggedPointer(outputs, QPointF(surface.screen()->geometry().topLeft()) + logical, stream);
        });
        connect(&surface, &QtSessionWindow::physicalMouseActivity, m_Input.get(), &QtSessionInput::activateMouse);
        connect(&surface, &QtSessionWindow::remoteMotion, m_Input.get(), &QtSessionInput::mouseMotion);
        connect(&surface, &QtSessionWindow::remoteButton, m_Input.get(), &QtSessionInput::mouseButton);
        connect(&surface, &QtSessionWindow::remoteWheel, m_Input.get(), &QtSessionInput::wheel);
        connect(&surface, &QtSessionWindow::remoteKey, m_Input.get(), &QtSessionInput::key);
#ifdef Q_OS_MACOS
        connect(&surface, &QtSessionWindow::remotePen, m_Input.get(), &QtSessionInput::normalizedPen);
        connect(&surface, &QtSessionWindow::remotePenCancelled, m_Input.get(), &QtSessionInput::penLeave);
        surface.setNativeKeyCapture([this] { return m_Input->capturesNativeKeys(); });
#endif
        connect(m_Input.get(), &QtSessionInput::cursorShape, &surface, &QtSessionWindow::setCursorShape);
        connect(m_Input.get(), &QtSessionInput::cursorPosition, &surface, &QtSessionWindow::setHostCursorPosition);
        connect(m_Input.get(), &QtSessionInput::tabletActive, &surface, &QtSessionWindow::setTabletActive);
        connect(&surface, &QtSessionWindow::toolbarChanged, this, [&surface, this] {
            auto& preferences = *m_Session->m_Preferences;
            if (preferences.plankToolbarPinned != surface.pinned()) {
                preferences.plankToolbarPinned = surface.pinned(); preferences.save();
                for (auto& window : m_Windows) window->surface().setPinned(surface.pinned());
            }
        });
        connect(&surface, &QtSessionWindow::bitrateRequested, this, [this](int bitrate) {
            if (bitrate == m_TargetBitrate) return;
            m_TargetBitrate = bitrate; m_RecoveryBitrate.store(bitrate);
            m_BitrateChanged = PlankClock::milliseconds();
            for (auto& window : m_Windows) window->surface().setBitrateKbps(bitrate);
        });
        connect(&surface, &QtSessionWindow::microphoneRequested, this, [this] {
            m_Session->m_MicrophoneRequested.store(!m_Session->m_MicrophoneRequested.load());
        });
        connect(&surface, &QtSessionWindow::cameraRequested, this, [this] {
            m_Session->m_CameraRequested.store(!m_Session->m_CameraRequested.load());
        });
        connect(&surface, &QtSessionWindow::disconnectRequested, this, &QtSessionRuntime::stop);
        connect(&surface, &QtSessionWindow::fullscreenRequested, this, &QtSessionRuntime::toggleFullscreen);
        connect(&surface, &QtSessionWindow::fullscreenDisplaysRequested, this, [this, owner = shell.get()](bool span) {
            selectFullscreenDisplays(span, owner);
        });
        connect(&surface, &QtSessionWindow::toolbarPopupChanged, this, &QtSessionRuntime::updateFocus);
        connect(&surface, &QtSessionWindow::minimizeRequested, this, &QtSessionRuntime::minimize);
        connect(&surface, &QtSessionWindow::inputRecaptureRequested, this, [this] {
            if (!m_Session->m_Lifecycle.streaming() || m_Session->m_Lifecycle.stopping() || m_ReconnectNoticeDeadline) return;
            m_InputGrabbed = true;
            setInputEnabled(true);
        });
        connect(&surface, &QtSessionWindow::surfaceSizeChanged, this, &QtSessionRuntime::updateGeometry);
        connect(shell.get(), &QWindow::windowStateChanged, this, [this] { updateGeometry(); });
        connect(m_Presenter.get(), &QtVideoPresenter::liveFrameDelivered,
                &surface, &QtSessionWindow::flushVideoReadouts);
        m_Presenter->addOutput(&surface, {}, primary);
        m_Windows.push_back(std::move(shell));
    }
    connect(m_Presenter.get(), &QtVideoPresenter::deviceReady, this, [this](bool available, const QString& reason) {
        m_StartupDeadline.stop();
        if (m_Session->m_Lifecycle.stopping()) return;
        if (!available) {
            emit m_Session->displayLaunchError(tr("No exact-format Qt video device is available: %1").arg(reason));
            stop(); return;
        }
#ifdef Q_OS_MACOS
        m_Factory = std::make_unique<QtDecodedVideoRendererFactory>(m_Presenter->deliveryFactory());
#else
        m_Factory = std::make_unique<QtDecodedVideoRendererFactory>(m_Presenter->softwareDevice(),
            m_Presenter->vaapiRenderNode(), m_Presenter->deliveryFactory());
#endif
        m_Worker = QThread::create([this] { workerMain(); });
        m_Worker->setObjectName(QStringLiteral("Qt Session Worker"));
        connect(m_Worker, &QThread::finished, this, &QtSessionRuntime::finishWorker);
        m_Worker->start();
    });
    connect(m_Presenter.get(), &QtVideoPresenter::presentationFailed, this, [this](const QString& reason) {
        emit m_Session->displayLaunchError(reason); stop();
    });
    showPresentationWindows();
    m_Tick.start();
#ifdef Q_OS_LINUX
    m_WindowGuard->setIdleWindow(&m_Windows.front()->surface());
#endif
    m_StartupDeadline.start();
    m_Presenter->initializeDevice();
}

bool QtSessionRuntime::eventFilter(QObject* object, QEvent* event)
{
#ifdef Q_OS_MACOS
    if (event->type() == QEvent::TabletLeaveProximity)
        for (auto& shell : m_Windows) shell->surface().cancelPen();
#endif
#ifdef Q_OS_LINUX
    if (object == QCoreApplication::instance() && event->type() == QEvent::Quit && !m_Finished) {
        m_ExitApplication = true;
        stop();
        return true;
    }
#endif
    return QObject::eventFilter(object, event);
}

void QtSessionRuntime::request(Command command)
{
    if (m_Session->m_Lifecycle.stopping()) return;
    if (command == Command::ResetDecoder && !m_Session->m_Lifecycle.streaming()) return;
    if (command == Command::Reconnect) {
        if (m_Session->m_Lifecycle.state() != PlankSessionLifecycle::State::RecoveryQueued) return;
        setInputEnabled(false);
        beginRecovery();
    }
    {
        std::lock_guard<std::mutex> lock(m_CommandMutex);
        if (int(command) > int(m_Command)) m_Command = command;
    }
    m_CommandChanged.notify_all();
}

void QtSessionRuntime::stop()
{
    if (m_Closing) return;
    m_Closing = true;
    m_Session->m_ReconnectPolicy.allowUntil(0);
    m_Session->cancelConnectionStart();
    m_Session->m_CanReconnect.store(false);
    m_StartupDeadline.stop();
    m_Tick.stop();
    setInputEnabled(false);
#ifdef Q_OS_LINUX
    m_WindowGuard->setIdleWindow(nullptr);
#endif
    for (auto& shell : m_Windows) shell->hide();
    if (m_Presenter) m_Presenter->stop(); // also wakes test-frame qualification
    {
        std::lock_guard<std::mutex> lock(m_CommandMutex);
        m_Command = Command::Stop;
    }
    m_CommandChanged.notify_all();
    if (!m_Worker) QTimer::singleShot(0, this, &QtSessionRuntime::finishWorker);
}

bool QtSessionRuntime::resetDecoder()
{
    auto& s = *m_Session;
    {
        std::lock_guard<std::mutex> decoderLock(s.m_DecoderLock);
        delete s.m_VideoDecoder;
        s.m_VideoDecoder = nullptr;
    }
    if (m_Session->m_Lifecycle.stopping()) return false;
    IVideoDecoder* decoder = nullptr;
    const bool ready = Session::chooseDecoder(s.m_ActiveVideoFormat, s.m_ActiveVideoWidth, s.m_ActiveVideoHeight,
        s.m_ActiveVideoFrameRate, true, false, decoder, s.isIdentityGbrEnabledForFormat(s.m_ActiveVideoFormat),
        s.decoderCaptureSource(), s.decoderEncoderBackend(), m_Factory.get());
    if (!ready || m_Session->m_Lifecycle.stopping()) {
        delete decoder;
        if (!m_Session->m_Lifecycle.stopping())
            emit s.displayLaunchError(Session::decoderFailureMessage(s.m_ActiveVideoFormat));
        return false;
    }
    {
        std::lock_guard<std::mutex> decoderLock(s.m_DecoderLock);
        s.m_VideoDecoder = decoder;
    }
    LiRequestIdrFrame();
    return true;
}

void QtSessionRuntime::workerMain()
{
    auto& s = *m_Session;
    for (;;) {
        if (m_Session->m_Lifecycle.stopping()) return;
        if (Session::s_ActiveSessionSemaphore.tryAcquire(1, 50)) break;
    }
    m_OwnsSession = true;
    Session::s_ActiveSession = &s;
    s.m_QtInputCallbacks.publish(m_Input.get());
    bool ready = !m_Session->m_Lifecycle.stopping() && s.initialize(m_Factory.get()) && !m_Session->m_Lifecycle.stopping();
    if (ready) {
        m_Input->setStreamSize(QSize(s.m_StreamConfig.width, s.m_StreamConfig.height));
        ready = s.startConnectionAsync() && !m_Session->m_Lifecycle.stopping();
    }
    if (ready) {
        m_Input->startTablets(LiGetHostFeatureFlags());
        ready = resetDecoder() && s.m_Lifecycle.started();
    }
    const auto publishStreaming = [this, &s] {
        const QSize size(s.m_ActiveVideoWidth, s.m_ActiveVideoHeight);
        QMetaObject::invokeMethod(this, [this, size] { setStreaming(size); }, Qt::QueuedConnection);
    };
    if (ready) publishStreaming();
    // Initialization, connection and decoder failure sites report their own
    // actionable error. Do not replace it with a second generic format error.
    quint64 nextProbe = 0;
    while (ready && !m_Session->m_Lifecycle.stopping()) {
        Command command;
        {
            std::unique_lock<std::mutex> lock(m_CommandMutex);
            m_CommandChanged.wait_for(lock, std::chrono::milliseconds(100), [this] { return m_Session->m_Lifecycle.stopping() || m_Command != Command::None; });
            command = m_Command;
            m_Command = Command::None;
        }
        if (m_Session->m_Lifecycle.stopping()) break;
        if (command == Command::Reconnect) {
            m_Input->beginReconnect();
            Session::PlankReconnectState state;
            if (!s.beginPlankReconnect(state) || m_Session->m_Lifecycle.stopping()) break;
            m_Input->resetCursorEpoch();
            s.m_StreamConfig.bitrate = m_RecoveryBitrate.load();
            const bool connected = s.runPlankReconnect() && !m_Session->m_Lifecycle.stopping();
            // Use the established recovery state machine. It requests a
            // decoder reset only if format/size changed; otherwise retain it.
            bool needsReset = false;
            ready = s.finishPlankReconnect(connected, state, &needsReset) && !m_Session->m_Lifecycle.stopping();
            if (ready) m_Input->finishReconnect();
            if (ready && needsReset) ready = resetDecoder();
            if (ready) ready = s.m_Lifecycle.recovered();
            if (ready) publishStreaming();
        } else if (command == Command::ResetDecoder && s.m_Lifecycle.streaming()) {
            ready = resetDecoder();
            if (ready) publishStreaming();
        }
        if (!ready || m_Session->m_Lifecycle.stopping()) break;
        const auto now = PlankClock::milliseconds();
        if (now >= nextProbe && !s.m_Lifecycle.recoveryPending() && s.m_CanReconnect.load() &&
                PlankHostRecovery::videoSilent(now, s.m_LastPlankVideoReceived.load()) && !s.m_PlankWorkerInstance.isEmpty()) {
            nextProbe = now + PlankHostRecovery::ProbeIntervalMs;
            try {
                NvHTTP http(s.m_Computer->activeAddress);
                if (http.probeWorkerReplacement(s.m_PlankWorkerInstance, s.m_PlankHostCertificateSha256))
                    Session::clConnectionTerminated(-2);
            } catch (const GfeHttpResponseException&) {
            } catch (const QtNetworkReplyException&) {}
        }
    }
    // All shared media state is retired on this worker, before releasing the
    // active-session token or allowing another session to start.
    s.m_CanReconnect.store(false);
    s.m_Lifecycle.stop();
    QMetaObject::invokeMethod(this, [this] { setInputEnabled(false); }, Qt::QueuedConnection);
    s.m_QtInputCallbacks.clear();
    m_Input->shutdown();
    s.stopPlankTransportMediaReceivers();
    {
        std::lock_guard<std::mutex> decoderLock(s.m_DecoderLock);
        delete s.m_VideoDecoder;
        s.m_VideoDecoder = nullptr;
    }
    LiStopConnection();
    s.stopPlankTransportDataPlane();
    s.clearPlankReconnectCredentials();
    {
        QWriteLocker lock(&s.m_Computer->lock);
        s.m_Computer->sessionToken.fill(QChar('\0'));
        s.m_Computer->sessionToken.clear();
        s.m_Computer->authorizationState = NvComputer::AS_UNAUTHORIZED;
    }
}

void QtSessionRuntime::finishWorker()
{
    if (m_Finished) return;
    if (m_Worker && !m_Worker->wait(0)) {
        QTimer::singleShot(10, this, &QtSessionRuntime::finishWorker); return;
    }
#ifdef Q_OS_MACOS
    // GPU work is retired asynchronously. Never join a drawable/GPU wait while
    // the GUI owns input, a permission dialog or the application Quit sequence.
    for (auto& shell : m_Windows) shell->stopRendering();
    for (const auto& shell : m_Windows) if (!shell->renderingStopped()) {
        QTimer::singleShot(10, this, &QtSessionRuntime::finishWorker); return;
    }
#endif
    m_Finished = true;
    m_Session->m_Lifecycle.finished();
    m_StartupDeadline.stop(); m_Tick.stop();
    setInputEnabled(false);
#ifdef Q_OS_LINUX
    m_WindowGuard->setIdleWindow(nullptr);
#endif
    delete m_Worker; m_Worker = nullptr;
    if (m_Presenter) m_Presenter->stop();
    m_Factory.reset();
    m_Presenter.reset();
    // Destroying a key window can synchronously re-enter updateFocus(), even
    // on failed startup. Detach every shell before the first surface goes away.
    std::exchange(m_Windows, {}).clear();
    if (m_OwnsSession) {
        m_Session->m_RendererFactory = nullptr;
        Session::s_ActiveSession = nullptr;
        Session::s_ActiveSessionSemaphore.release();
        m_OwnsSession = false;
    }
    QCoreApplication::instance()->removeEventFilter(this);
    QGuiApplication::setQuitOnLastWindowClosed(m_PreviousQuitOnLastWindow);
    // Do not access this after readyForDeletion: QML may collect Session.
    if (m_ExitApplication) QTimer::singleShot(0, QCoreApplication::instance(), &QCoreApplication::quit);
    const QPointer<Session> session(m_Session);
    emit session->sessionFinished();
    if (session) emit session->readyForDeletion();
}

void QtSessionRuntime::setStreaming(QSize size)
{
    if (!m_Session->m_Lifecycle.streaming() || m_Closing) return;
    m_StreamSize = size;
    if (!m_DisplayNotice.isEmpty() && !m_DisplayNoticeDeadline)
        m_DisplayNoticeDeadline = PlankClock::milliseconds() + 12000;
    m_Input->setStreamSize(size);
    m_ReconnectNoticeDeadline = 0;
    updateGeometry();
    setStatus(m_Presenter->hasPresentedLiveFrame() ? QString() : tr("Connecting to workstation…"));
    for (auto& shell : m_Windows) {
        shell->surface().setWaiting(false);
        shell->surface().setEmbeddedCursor(!(LiGetHostFeatureFlags() & LI_FF_LOCAL_CURSOR));
    }
    setInputEnabled(m_InputGrabbed);
}

void QtSessionRuntime::updateGeometry()
{
    if (m_ChangingPresentation || !m_Presenter || m_Windows.empty() || !m_StreamSize.isValid()) return;
    QScopedValueRollback<bool> updating(m_ChangingPresentation, true);
    const bool fullscreen = m_Windows.front()->windowState() == Qt::WindowFullScreen;
    const bool multi = fullscreen && m_SpanDisplays && m_Windows.size() > 1;
    if (m_Windows.front()->windowState() == Qt::WindowMinimized) {
        for (size_t i = 1; i < m_Windows.size(); ++i) m_Windows[i]->hide();
        updateFocus();
        return;
    }
    QSize canvas(0, 0);
    QMap<QtPlatformSessionShell*, QRect> outputRects;
    if (multi) {
        std::vector<QtPlatformSessionShell*> ordered;
        for (const auto& shell : m_Windows) {
            if (!shell->screen()) return; // screenRemoved owns controlled teardown
            ordered.push_back(shell.get());
        }
        std::stable_sort(ordered.begin(), ordered.end(), [](const auto* a, const auto* b) {
            return a->screen()->geometry().x() < b->screen()->geometry().x();
        });
        for (auto* shell : ordered) {
            const auto& surface = shell->surface();
            const QSize pixels(qRound(surface.width() * shell->devicePixelRatio()), qRound(surface.height() * shell->devicePixelRatio()));
            outputRects.insert(shell, QRect(QPoint(canvas.width(), 0), pixels));
            canvas.rwidth() += pixels.width();
            canvas.setHeight(qMax(canvas.height(), pixels.height()));
        }
    }
    for (size_t index = 0; index < m_Windows.size(); ++index) {
        auto& shell = *m_Windows[index];
        if (index && !multi) {
            if (shell.surface().statisticsVisible()) m_Windows.front()->surface().setStatisticsVisible(true);
            shell.hide();
            continue;
        }
        if (index && !shell.isVisible()) shell.showSession(true);
        auto& surface = shell.surface();
        const QSize drawable(qRound(surface.width() * shell.devicePixelRatio()), qRound(surface.height() * shell.devicePixelRatio()));
        if (!drawable.isValid()) continue;
        QRect output(QPoint(), drawable);
        if (multi) output = outputRects.value(&shell);
        const auto slice = PlankPresentation::sliceForDrawable(m_StreamSize, multi ? canvas : drawable, output, drawable);
        const QtSessionGeometry geometry{m_StreamSize, slice.sourceRect, slice.destinationRect, drawable, surface.size()};
        surface.setPresentation(geometry);
        m_Presenter->setGeometry(&surface, geometry);
    }
    updateFocus();
}

void QtSessionRuntime::setStatus(const QString& text)
{
    const auto visible = text.isEmpty() && PlankClock::milliseconds() < m_DisplayNoticeDeadline ? m_DisplayNotice : text;
    for (auto& shell : m_Windows) shell->surface().setStatusText(visible);
}

void QtSessionRuntime::beginRecovery()
{
    m_ReconnectNoticeDeadline = PlankClock::milliseconds() + quint64(m_Session->m_Preferences->plankUnreachableTimeoutSeconds) * 1000;
    if (m_Session->m_Preferences->plankUnreachableAction == StreamingPreferences::PLANK_UNREACHABLE_DISCONNECT)
        m_Session->m_ReconnectPolicy.allowUntil(m_ReconnectNoticeDeadline);
    else
        // The timeout reveals a status dialog; it does not suspend recovery.
        // The shared worker retains cancellation, bounded requests, retry delay,
        // terminal authentication errors and protection against silent takeover.
        m_Session->m_ReconnectPolicy.allowContinuously();
    for (auto& shell : m_Windows) shell->surface().setWaiting(false);
}

void QtSessionRuntime::setInputEnabled(bool enabled)
{
    for (auto& shell : m_Windows) shell->surface().setRemoteInputEnabled(enabled);
    m_Input->setEnabled(enabled);
    updateFocus();
}

void QtSessionRuntime::updateFocus()
{
    auto* focused = QGuiApplication::focusWindow();
    bool active = false;
    for (const auto& shell : m_Windows)
        active |= !shell->surface().toolbarPopupOpen() &&
                  (focused == shell.get() || focused == &shell->surface());
    m_Input->setFocused(active && !m_Session->m_Lifecycle.stopping());
#ifdef Q_OS_MACOS
    m_Session->m_QtClipboardFocused.store(active && m_Session->m_Lifecycle.streaming() && !m_Session->m_Lifecycle.stopping());
#endif
    const auto policy = m_CapturePolicy;
    const bool fullscreen = !m_Windows.empty() && m_Windows.front()->windowState() == Qt::WindowFullScreen;
    const bool captureAllowed = m_Session->m_Lifecycle.streaming() && m_InputGrabbed && !m_Session->m_Lifecycle.stopping() &&
        (policy == StreamingPreferences::CSK_ALWAYS || (policy == StreamingPreferences::CSK_FULLSCREEN && fullscreen));
#ifdef Q_OS_MACOS
    // Keep policy separate from cached Qt focus. The native tap and Quit
    // guard recheck AppKit's key window/Space on the first returned key.
    m_Input->setSystemKeys(captureAllowed);
#else
    const bool grab = active && captureAllowed;
    m_Input->setSystemKeys(grab);
#endif
#ifdef Q_OS_LINUX
    QtPlatformSessionShell* focusedShell = nullptr;
    for (auto& shell : m_Windows)
        if (focused == shell.get() || focused == &shell->surface()) focusedShell = shell.get();
    m_WindowGuard->setWindows(focusedShell, focusedShell ? &focusedShell->surface() : nullptr);
    m_WindowGuard->setPolicy(grab, active && m_Session->m_Lifecycle.streaming() && m_InputGrabbed && m_ConfinePointer &&
        fullscreen && QGuiApplication::screens().size() == 1);
    // The Wayland shortcut inhibitor is attached separately to Qt's surface.
    // XCB implements this public Qt API directly.
    if (QGuiApplication::platformName() != QStringLiteral("wayland"))
        for (auto& shell : m_Windows) shell->setKeyboardGrabEnabled(grab && shell.get() == focusedShell);
#endif
}

void QtSessionRuntime::toggleFullscreen()
{
    if (m_Windows.empty()) return;
    m_Fullscreen = !m_Fullscreen;
    showPresentationWindows();
    updateGeometry();
    updateFocus();
}

void QtSessionRuntime::showPresentationWindows()
{
    QScopedValueRollback<bool> changing(m_ChangingPresentation, true);
    for (size_t i = 0; i < m_Windows.size(); ++i) {
        m_Windows[i]->surface().cancelInput();
        if (!i || (m_Fullscreen && m_SpanDisplays)) m_Windows[i]->showSession(m_Fullscreen);
        else m_Windows[i]->hide();
    }
}

void QtSessionRuntime::selectFullscreenDisplays(bool span, QtPlatformSessionShell* source)
{
    if (m_Session->m_Lifecycle.stopping() || m_Windows.empty() || !source || !source->screen()) return;
    const bool canSpan = m_Windows.size() == 2 && ClientDisplays::canSpan(ClientDisplays::snapshot());
    if (span && !canSpan) return;
    // Presentation-only override. Keep the authentication/Host-layout snapshot
    // immutable while the network worker uses it for launch and reconnect.
    auto* target = source->screen();
    {
        QScopedValueRollback<bool> changing(m_ChangingPresentation, true);
        m_Input->setFocused(false);
        for (auto& shell : m_Windows) { shell->surface().cancelInput(); shell->hide(); }
        m_Windows.front()->setScreen(target);
        m_Screens[0] = target;
        if (canSpan) {
            for (auto* other : QGuiApplication::screens()) if (other != target) {
                m_Windows[1]->setScreen(other);
                m_Screens[1] = other;
            }
        }
        m_SpanDisplays = span;
        m_Fullscreen = true;
        for (auto& shell : m_Windows) shell->surface().setDisplayMode(canSpan, span);
    }
    showPresentationWindows();
    updateGeometry();
    m_Windows.front()->requestActivate();
    updateFocus();
}

void QtSessionRuntime::minimize()
{
    for (auto& shell : m_Windows) shell->surface().cancelInput();
    if (!m_Windows.empty()) m_Windows.front()->showMinimized();
    for (size_t i = 1; i < m_Windows.size(); ++i) m_Windows[i]->hide();
}

void QtSessionRuntime::handleShortcut(int key)
{
    if (m_Windows.empty()) return;
    auto& surface = m_Windows.front()->surface();
    switch (key) {
    case Qt::Key_Q: stop(); break;
    case Qt::Key_Z: m_InputGrabbed = !m_InputGrabbed; setInputEnabled(m_Session->m_Lifecycle.streaming() && m_InputGrabbed); break;
    case Qt::Key_X: surface.toggleFullscreen(); break;
    case Qt::Key_S:
        for (auto& shell : m_Windows) {
            if (shell->surface().statisticsVisible()) {
                shell->surface().setStatisticsVisible(false);
                return;
            }
        }
        surface.setStatisticsVisible(true);
        break;
    case Qt::Key_D: surface.minimize(); break;
    case Qt::Key_V: m_Input->pasteText(); break;
    case Qt::Key_K:
        m_CapturePolicy = m_CapturePolicy == StreamingPreferences::CSK_OFF ?
            StreamingPreferences::CSK_ALWAYS : StreamingPreferences::CSK_OFF;
        updateFocus(); break;
    case Qt::Key_L: m_ConfinePointer = !m_ConfinePointer; updateFocus(); break;
    default: break;
    }
}

void QtSessionRuntime::tick()
{
    if (m_Session->m_Lifecycle.stopping()) return;
#ifdef Q_OS_MACOS
    for (auto& shell : m_Windows) {
        if (shell->surface().fullscreen() && shell->isVisible())
            shell->updateFullscreenToolbarHover(QCursor::pos());
    }
    if (m_Session->m_ClipboardSync) {
        m_Session->m_ClipboardSync->applyPendingHostTextOnMainThread();
        m_Session->m_ClipboardSync->pollLocalClipboardOnMainThread();
    }
#endif
    if (m_Session->m_ReconnectGreeterConfirmed.exchange(false)) setStatus(tr("Returning to the sign-in screen…"));
    if (m_ReconnectNoticeDeadline && PlankClock::milliseconds() >= m_ReconnectNoticeDeadline) {
        m_ReconnectNoticeDeadline = 0;
        if (m_Session->m_Preferences->plankUnreachableAction == StreamingPreferences::PLANK_UNREACHABLE_DISCONNECT) {
            stop();
            return;
        } else {
            qInfo("PLANK Qt waiting for workstation; automatic recovery remains active");
            setInputEnabled(false);
            for (auto& shell : m_Windows) shell->surface().setWaiting(true);
        }
    }
    if (m_Session->m_Lifecycle.streaming()) {
        // A healthy Host may send no new frames while its desktop is idle.
        // Only transport failure or a confirmed worker replacement enters
        // recovery; the lifecycle then leaves Streaming so its status
        // and timeout notice remain owned by that recovery path.
        setStatus(m_Presenter->hasPresentedLiveFrame() ? QString() : tr("Connecting to workstation…"));
    }
    const auto now = PlankClock::milliseconds();
    const auto requested = m_Session->m_ConfirmedBitrateRequestKbps.load();
    const auto applied = m_Session->m_ConfirmedBitrateAppliedKbps.load();
    if (requested == m_TargetBitrate && applied > 0 && applied != m_TargetBitrate) {
        m_TargetBitrate = applied; m_RecoveryBitrate.store(applied);
        for (auto& shell : m_Windows) shell->surface().setBitrateKbps(applied);
    }
    const auto flags = LI_FF_DYNAMIC_VIDEO_BITRATE | LI_FF_ENCODER_TARGET_ACK;
    const bool rateSupported = (LiGetHostFeatureFlags() & flags) == flags;
    if (m_Session->m_Lifecycle.streaming() && rateSupported && m_TargetBitrate != applied && now >= m_BitrateChanged + 250 &&
        now >= m_BitrateSent + (m_LastSentBitrate == m_TargetBitrate ? 1000 : 250)) {
        if (LiSetVideoBitrate(m_TargetBitrate) == 0) { m_LastSentBitrate = m_TargetBitrate; m_BitrateSent = now; }
    }
    QVariantMap telemetry{{QStringLiteral("fps"), m_Session->m_CurrentRenderedFps.load()},
        {QStringLiteral("videoMbps"), m_Session->m_CurrentVideoMbps.load()},
        {QStringLiteral("loss"), m_Session->currentVideoFecLoss().before},
        {QStringLiteral("rtt"), m_Session->currentNetworkRttMs()},
        {QStringLiteral("bitrateEnabled"), rateSupported && m_Session->m_Lifecycle.streaming()},
        {QStringLiteral("bitrateConfirmed"), requested == m_TargetBitrate && applied == m_TargetBitrate},
        {QStringLiteral("peakKbps"), m_Session->m_ConfirmedBitratePeakKbps.load()}};
    {
        std::unique_lock<std::mutex> lock(m_Session->m_MicrophoneMutex, std::try_to_lock);
        if (lock.owns_lock()) {
            telemetry.insert(QStringLiteral("microphoneSupported"), m_Session->m_Microphone != nullptr);
            telemetry.insert(QStringLiteral("microphoneState"), int(m_Session->m_Microphone ? m_Session->m_Microphone->state() : PlankMicrophone::State::Off));
        }
    }
    {
        std::unique_lock<std::mutex> lock(m_Session->m_CameraMutex, std::try_to_lock);
        if (lock.owns_lock()) {
            telemetry.insert(QStringLiteral("cameraSupported"), m_Session->m_Camera != nullptr);
            telemetry.insert(QStringLiteral("cameraState"), int(m_Session->m_Camera ? m_Session->m_Camera->state() : PlankCamera::State::Off));
        }
    }
    {
        std::lock_guard<std::mutex> lock(m_Session->m_VideoDetailsMutex);
        telemetry.insert(QStringLiteral("videoDetails"), m_Session->m_VideoDetails);
    }
    telemetry.insert(QStringLiteral("bookmarkCapture"), m_Session->m_PlankCaptureSource == StreamingPreferences::PLANK_CAPTURE_X11_NATIVE10
        ? QStringLiteral("Native X11") : m_Session->m_PlankCaptureSource == StreamingPreferences::PLANK_CAPTURE_SCREENCAPTUREKIT
        ? QStringLiteral("ScreenCaptureKit") : QStringLiteral("NvFBC"));
    for (auto& shell : m_Windows) shell->surface().setTelemetry(telemetry);
}
