#include "sessionwindow.h"
#include "sessionshortcut.h"
#include "../../settings/streamingpreferences.h"

#include <QCloseEvent>
#include <QCoreApplication>
#include <QEnterEvent>
#include <QFocusEvent>
#include <QKeyEvent>
#include <QQmlContext>
#include <QQuickItem>
#include <QThread>
#include <QTabletEvent>
#include <cmath>

namespace {
constexpr int EdgeDwellMs = 1000;
constexpr int HideDelayMs = 5000;
constexpr int IdleReadoutDelayMs = 50;
constexpr int FullscreenRevealHeight = 3;
constexpr int WindowedRevealHeight = 12;
constexpr int SideDockTopRevealHeight = 16;
// Roughly the space occupied by the horizontal controls, even before the first reveal.
constexpr int TopCenterRevealWidth = 720;

bool inTopCenter(qreal x, int viewportWidth)
{
    return std::abs(x - viewportWidth / 2.0) <= TopCenterRevealWidth / 2.0;
}
}

QtSessionWindow::QtSessionWindow(QWindow* parent, QQuickRenderControl* renderControl)
    : QQuickWindow(renderControl), m_ControlWindow(parent), m_Redirected(renderControl != nullptr),
    m_BitrateKbps(StreamingPreferences::PlankBitrateMinimumKbps)
{
    Q_ASSERT(thread() == QCoreApplication::instance()->thread());
    if (!renderControl) setParent(parent);
    setTitle(QStringLiteral("PLANK Qt session qualification"));
    setColor(Qt::black);
    // A request only. The GPU integration gate must verify the actual swapchain.
    QSurfaceFormat surface = format();
    surface.setRedBufferSize(10);
    surface.setGreenBufferSize(10);
    surface.setBlueBufferSize(10);
    setFormat(surface);
    // Window chrome belongs to the top-level shell, not this native child.
    auto* window = controlWindow();
    m_Fullscreen = window->windowState() == Qt::WindowFullScreen;
    connect(window, &QWindow::windowStateChanged, this, [this](Qt::WindowState state) {
        const bool fullscreen = state == Qt::WindowFullScreen;
        if (m_Fullscreen == fullscreen) return;
        m_Fullscreen = fullscreen;
        m_SystemEdgeHovered = false;
        m_RevealTimer.stop();
        emit fullscreenChanged();
        emit toolbarChanged();
    });
    m_Engine.rootContext()->setContextProperty(QStringLiteral("sessionWindow"), this);
    m_Component.loadUrl(QUrl(QStringLiteral("qrc:/qt-session/SessionSurface.qml")), QQmlComponent::PreferSynchronous);
    if (m_Component.isReady()) {
        auto* object = m_Component.create(m_Engine.rootContext());
        m_Root = qobject_cast<QQuickItem*>(object);
        if (!m_Root) delete object;
        else {
            QQmlEngine::setObjectOwnership(m_Root, QQmlEngine::CppOwnership);
            m_Root->setParentItem(contentItem());
            if (size().isEmpty()) resize(qRound(m_Root->width()), qRound(m_Root->height()));
            m_Root->setSize(size());
        }
    }
    if (m_Component.isError()) qWarning() << m_Component.errors();
    m_ObservedSize = size();
    // Redirected render-control windows have no platform surface and therefore
    // no native resize event. The public geometry signals cover both modes.
    connect(this, &QWindow::widthChanged, this, &QtSessionWindow::synchronizeSceneSize);
    connect(this, &QWindow::heightChanged, this, &QtSessionWindow::synchronizeSceneSize);
    if (rootObject()) {
        m_StatisticsPanel = rootObject()->findChild<QQuickItem*>(QStringLiteral("performanceStatistics"));
        m_Toolbar = rootObject()->findChild<QQuickItem*>(QStringLiteral("sessionToolbar"));
        m_TabletCursor = new QtTabletCursorItem(rootObject());
        m_TabletCursor->setVisible(false);
    }
    m_RevealTimer.setSingleShot(true);
    m_RevealTimer.setInterval(EdgeDwellMs);
    m_HideTimer.setSingleShot(true);
    m_HideTimer.setInterval(HideDelayMs);
    m_ReadoutDeadline.setSingleShot(true);
    m_ReadoutDeadline.setInterval(IdleReadoutDelayMs);
    connect(&m_ReadoutDeadline, &QTimer::timeout, this, &QtSessionWindow::flushVideoReadouts);
    connect(&m_RevealTimer, &QTimer::timeout, this, [this] {
        const auto edge = toolbarRevealEdge();
        if (edge != Qt::Edge{} && edge == m_PendingRevealEdge) {
            setToolbarVisible(true);
            scheduleHide();
        }
    });
    connect(&m_HideTimer, &QTimer::timeout, this, [this] {
        if (!keepToolbarVisible()) setToolbarVisible(false);
    });
}

QtSessionWindow::~QtSessionWindow()
{
    releaseRemoteInput();
    // Retire QML while the derived object's properties and context still exist.
    m_TabletCursor = nullptr;
    delete m_Root;
    m_Root = nullptr;
}

QRectF QtSessionWindow::videoRect() const
{
    if (!m_Geometry.valid()) return {};
    const qreal sx = qreal(width()) / m_Geometry.drawableSize.width();
    const qreal sy = qreal(height()) / m_Geometry.drawableSize.height();
    const auto& d = m_Geometry.destinationPixels;
    return QRectF(d.x() * sx, d.y() * sy, d.width() * sx, d.height() * sy);
}

void QtSessionWindow::setPresentation(const QtSessionGeometry& geometry)
{
    Q_ASSERT(QThread::currentThread() == thread());
    releaseRemoteInput();
    m_Geometry = geometry.valid() && geometry.logicalSize == size() ? geometry : QtSessionGeometry{};
    emit presentationChanged();
    updateTabletCursor();
}

void QtSessionWindow::setRemoteInputEnabled(bool enabled)
{
    Q_ASSERT(QThread::currentThread() == thread());
    if (!enabled) releaseRemoteInput();
    m_RemoteInputEnabled = enabled;
    updateCursor();
}

void QtSessionWindow::setRemoteCursor(const QCursor& cursor)
{
    Q_ASSERT(QThread::currentThread() == thread());
    m_RemoteCursor = cursor;
    updateCursor();
}

void QtSessionWindow::setCursorShape(QImage image, QPoint hotspot, bool visible)
{
    m_CursorImage = std::move(image);
    m_CursorHotspot = hotspot;
    m_HostCursorVisible = visible;
    if (m_TabletCursor) m_TabletCursor->setImage(m_CursorImage);
    if (m_CursorImage.isNull()) m_RemoteCursor = QCursor(Qt::ArrowCursor);
    else m_RemoteCursor = QCursor(QPixmap::fromImage(m_CursorImage), hotspot.x(), hotspot.y());
    updateCursor();
}
void QtSessionWindow::setHostCursorPosition(QPointF position)
{
    m_HostCursorPosition = position; m_HostPositionValid = true;
    updateTabletCursor();
}
void QtSessionWindow::setTabletActive(bool active)
{
    m_TabletActive = active;
    if (!active) m_HostPositionValid = false;
    updateCursor();
}
void QtSessionWindow::setEmbeddedCursor(bool embedded) { m_EmbeddedCursor = embedded; updateCursor(); }

void QtSessionWindow::updateTabletCursor()
{
    if (!m_TabletCursor) return;
    QPointF point;
    const bool visible = m_RemoteInputEnabled && !m_Waiting && !m_ToolbarPopupOpen && m_TabletActive && !m_EmbeddedCursor &&
        m_HostCursorVisible && m_HostPositionValid && !m_CursorImage.isNull() &&
        m_Geometry.fromStream(m_HostCursorPosition, point);
    m_TabletCursor->setVisible(visible);
    if (!visible) return;
    const qreal sx = m_Geometry.destinationPixels.width() / m_Geometry.sourcePixels.width() * width() / m_Geometry.drawableSize.width();
    const qreal sy = m_Geometry.destinationPixels.height() / m_Geometry.sourcePixels.height() * height() / m_Geometry.drawableSize.height();
    m_TabletCursor->setPosition(point - QPointF(m_CursorHotspot.x() * sx, m_CursorHotspot.y() * sy));
    m_TabletCursor->setSize(QSizeF(m_CursorImage.width() * sx, m_CursorImage.height() * sy));
}

void QtSessionWindow::setPinned(bool pinned)
{
    if (m_Pinned == pinned) return;
    m_Pinned = pinned;
    if (pinned) {
        m_HideTimer.stop();
        setToolbarVisible(true);
    } else {
        scheduleHide();
    }
    emit toolbarChanged();
}

void QtSessionWindow::setWaiting(bool waiting)
{
    if (m_Waiting == waiting) return;
    cancelInput();
    m_Waiting = waiting;
    m_RevealTimer.stop();
    flushVideoReadouts();
    updateCursor();
    emit waitingChanged();
}

void QtSessionWindow::setBitrateKbps(int kbps)
{
    const int clamped = std::clamp(kbps, minimumBitrateKbps(), maximumBitrateKbps());
    const int step = bitrateStepKbps();
    const int quantized = ((clamped + step / 2) / step) * step;
    if (quantized == m_BitrateKbps) return;
    m_BitrateKbps = quantized;
    emit bitrateChanged();
    emit bitrateRequested(m_BitrateKbps);
}

int QtSessionWindow::minimumBitrateKbps() const { return StreamingPreferences::PlankBitrateMinimumKbps; }
int QtSessionWindow::maximumBitrateKbps() const { return StreamingPreferences::PlankBitrateMaximumKbps; }
int QtSessionWindow::bitrateStepKbps() const { return StreamingPreferences::PlankBitrateStepKbps; }

bool QtSessionWindow::setToolbarDock(Qt::Edge edge, qreal position)
{
    if ((edge != Qt::TopEdge && edge != Qt::LeftEdge && edge != Qt::RightEdge) ||
        !std::isfinite(position) || position < 0 || position > 1) return false;
    if (m_ToolbarDock == edge && m_ToolbarPosition == position) return false;
    m_ToolbarDock = edge;
    m_ToolbarPosition = position;
    m_RevealTimer.stop();
    emit toolbarChanged();
    scheduleHide();
    updateCursor();
    return true;
}

void QtSessionWindow::dockToolbar(Qt::Edge edge, qreal position)
{
    if (setToolbarDock(edge, position)) emit toolbarDockRequested(edge, position);
}

void QtSessionWindow::toggleFullscreen()
{
    cancelInput();
    if (m_LiveSession) { emit fullscreenRequested(); return; }
    auto* window = controlWindow();
    if (window->windowState() == Qt::WindowFullScreen) window->showNormal();
    else window->showFullScreen();
}

void QtSessionWindow::minimize()
{
    cancelInput();
    if (m_LiveSession) { emit minimizeRequested(); return; }
    controlWindow()->showMinimized();
}

void QtSessionWindow::setDisplayMode(bool canSpan, bool spanning)
{
    if (m_CanSpanDisplays == canSpan && m_SpanningDisplays == spanning) return;
    m_CanSpanDisplays = canSpan;
    m_SpanningDisplays = spanning;
    emit displayModeChanged();
}

void QtSessionWindow::setTelemetry(const QVariantMap& values)
{
    if (m_Telemetry == values) return;
    const auto changed = [&](const QString& key) { return m_Telemetry.value(key) != values.value(key); };
    const bool detailsChanged = changed(QStringLiteral("videoDetails")) || changed(QStringLiteral("bookmarkCapture"));
    // User actions and capability changes still update visible controls immediately.
    const bool controlsChanged = m_ToolbarVisible && (m_Telemetry.isEmpty() ||
        changed(QStringLiteral("bitrateEnabled")) || changed(QStringLiteral("bitrateConfirmed")) ||
        changed(QStringLiteral("microphoneSupported")) || changed(QStringLiteral("microphoneState")) ||
        changed(QStringLiteral("cameraSupported")) || changed(QStringLiteral("cameraState")));
    m_Telemetry = values;
    m_TelemetryPending = true;
    if (detailsChanged) emit videoDetailsChanged();
    if (controlsChanged) flushVideoReadouts();
    else scheduleVideoReadouts();
}

void QtSessionWindow::setStatistics(const QVariantMap& stats)
{
    if (m_Statistics == stats) return;
    m_Statistics = stats;
    m_StatisticsPending = true;
    scheduleVideoReadouts();
}

void QtSessionWindow::scheduleVideoReadouts()
{
    // Keep only the latest values. Redrawing the old picture for a counter
    // change can cost the next video frame its display interval.
    if (m_Waiting || (!m_ToolbarVisible && !m_StatisticsVisible)) return;
    if (!m_LiveSession) {
        flushVideoReadouts();
    } else if (!m_ReadoutDeadline.isActive() &&
               ((m_ToolbarVisible && m_TelemetryPending) || (m_StatisticsVisible && m_StatisticsPending))) {
        // A stationary desktop may have no incoming frame. Further updates
        // must not postpone this deadline.
        m_ReadoutDeadline.start();
    }
}

void QtSessionWindow::flushVideoReadouts()
{
    if (!m_TelemetryPending && !m_StatisticsPending) return;
    if (m_ReadoutDeadline.isActive()) m_ReadoutDeadline.stop();
    if (m_Waiting) return;
    if (m_ToolbarVisible && m_TelemetryPending) {
        m_TelemetryPending = false;
        emit telemetryChanged();
    }
    if (m_StatisticsVisible && m_StatisticsPending) {
        m_StatisticsPending = false;
        emit statisticsChanged();
    }
}

void QtSessionWindow::setToolbarPopupOpen(bool open)
{
    if (m_ToolbarPopupOpen == open) return;
    m_ToolbarPopupOpen = open;
    if (open) cancelInput();
    scheduleHide();
    updateCursor();
    emit toolbarPopupChanged();
}

QWindow* QtSessionWindow::controlWindow()
{
    QWindow* window = m_ControlWindow ? m_ControlWindow.data() : this;
    while (window->parent()) window = window->parent();
    return window;
}

void QtSessionWindow::disconnectSession()
{
    setRemoteInputEnabled(false);
    emit disconnectRequested();
}

bool QtSessionWindow::overToolbar(const QPointF& position) const
{
    return m_Toolbar && m_Toolbar->isVisible() &&
            m_Toolbar->contains(m_Toolbar->mapFromScene(position));
}

void QtSessionWindow::setStatisticsVisible(bool visible)
{
    if (m_StatisticsVisible == visible) return;
    m_StatisticsVisible = visible;
    emit statisticsVisibilityChanged(visible);
    flushVideoReadouts();
    updateCursor();
}

bool QtSessionWindow::localPointer(const QPointF& position) const
{
    const bool overStatistics = m_StatisticsPanel && m_StatisticsPanel->isVisible() &&
            m_StatisticsPanel->contains(m_StatisticsPanel->mapFromScene(position));
    return m_ToolbarPopupOpen || m_LocalButtons || (!m_RemoteButtons && (overToolbar(position) || overStatistics));
}

void QtSessionWindow::setToolbarVisible(bool visible)
{
    if (m_ToolbarVisible == visible) return;
    m_ToolbarVisible = visible;
    flushVideoReadouts();
    emit toolbarChanged();
    updateCursor();
}

bool QtSessionWindow::keepToolbarVisible() const
{
    return m_Pinned || m_ToolbarPopupOpen || m_LocalButtons || m_SystemEdgeHovered ||
           (m_PointerPresent && (overToolbar(m_Pointer) ||
            (m_ToolbarDock != Qt::TopEdge && toolbarRevealEdge() != Qt::Edge{})));
}

void QtSessionWindow::scheduleHide()
{
    if (keepToolbarVisible()) {
        m_HideTimer.stop();
    } else if (m_ToolbarVisible && !m_HideTimer.isActive()) {
        m_HideTimer.start();
    }
}

void QtSessionWindow::observePointer(const QPointF& position, bool mouseActivity)
{
    if (mouseActivity) emit physicalMouseActivity();
    m_PointerPresent = true;
    m_Pointer = position;
    updateToolbarReveal();
    scheduleHide();
    updateCursor();
}

bool QtSessionWindow::inTopRevealStrip(QPointF point, int viewportWidth) const
{
    if (point.x() < 0 || point.x() >= viewportWidth || point.y() < 0) return false;
    if (m_ToolbarDock == Qt::TopEdge)
        return point.y() < (m_Fullscreen ? FullscreenRevealHeight : WindowedRevealHeight);
    return point.y() < SideDockTopRevealHeight && inTopCenter(point.x(), viewportWidth);
}

Qt::Edge QtSessionWindow::toolbarRevealEdge() const
{
    if (m_Waiting || m_ToolbarPopupOpen || m_RemoteButtons || m_LocalButtons) return {};
#ifdef Q_OS_MACOS
    if (m_RemotePenDown) return {};
#endif
    if (m_SystemEdgeHovered) return Qt::TopEdge;
    if (!m_PointerPresent || m_Pointer.x() < 0 || m_Pointer.x() >= width() || m_Pointer.y() < 0 || m_Pointer.y() >= height()) return {};
    // All distances are Client logical coordinates, including any letterbox.
    const int edgeWidth = m_Fullscreen ? FullscreenRevealHeight : WindowedRevealHeight;
    if (m_ToolbarDock == Qt::LeftEdge && m_Pointer.x() < edgeWidth) return Qt::LeftEdge;
    if (m_ToolbarDock == Qt::RightEdge && m_Pointer.x() >= width() - edgeWidth) return Qt::RightEdge;
    if (inTopRevealStrip(m_Pointer, width())) return Qt::TopEdge;
#ifdef Q_OS_MACOS
    // The top toolbar's footprint is also a reveal target inside the picture,
    // so the pointer doesn't have to enter the macOS menu bar.
    if (m_Fullscreen && m_ToolbarDock == Qt::TopEdge && m_Toolbar &&
            m_Pointer.y() < toolbarTop() + m_Toolbar->height() &&
            m_Pointer.x() >= m_Toolbar->x() && m_Pointer.x() < m_Toolbar->x() + m_Toolbar->width())
        return Qt::TopEdge;
    if (toolbarTop() > 0 && m_ToolbarDock != Qt::TopEdge &&
            inTopRevealStrip(m_Pointer - QPointF(0, toolbarTop()), width()))
        return Qt::TopEdge;
#endif
    return {};
}

void QtSessionWindow::updateToolbarReveal()
{
    const auto edge = toolbarRevealEdge();
    if (edge == Qt::Edge{} || m_ToolbarVisible) m_RevealTimer.stop();
    else if (!m_RevealTimer.isActive() || edge != m_PendingRevealEdge) m_RevealTimer.start();
    m_PendingRevealEdge = edge;
}

#ifdef Q_OS_MACOS
void QtSessionWindow::setFullscreenToolbarInset(int points)
{
    if (points == m_FullscreenToolbarInset) return;
    m_FullscreenToolbarInset = points;
    emit toolbarChanged();
    updateToolbarReveal();
}

void QtSessionWindow::setSystemEdgeHovered(bool hovered)
{
    if (hovered == m_SystemEdgeHovered) return;
    m_SystemEdgeHovered = hovered;
    updateToolbarReveal();
    scheduleHide();
}
#endif

void QtSessionWindow::updateCursor()
{
    QPointF ignored;
    const bool local = !m_RemoteInputEnabled || m_Waiting || m_ToolbarPopupOpen ||
        (!m_TabletActive && (localPointer(m_Pointer) || !m_Geometry.toStream(m_Pointer, ignored)));
    const auto cursor = local ? QCursor(Qt::ArrowCursor) :
        (m_TabletActive || m_EmbeddedCursor || !m_HostCursorVisible) ? QCursor(Qt::BlankCursor) : m_RemoteCursor;
    setCursor(cursor);
    if (m_Redirected) controlWindow()->setCursor(cursor);
    updateTabletCursor();
}

bool QtSessionWindow::event(QEvent* event)
{
    // The session owns keys even during the compositor's popup focus handoff.
    if (m_ToolbarPopupOpen && (event->type() == QEvent::ShortcutOverride || event->type() == QEvent::KeyPress)) {
        auto* key = static_cast<QKeyEvent*>(event);
        if (key->key() == Qt::Key_Escape) {
            if (event->type() == QEvent::KeyPress && !key->isAutoRepeat()) emit dismissToolbarPopup();
            event->accept();
            return true;
        }
    }
    if (event->type() == QEvent::Enter) {
        // Entering through window chrome can be the last event before a stationary dwell.
        observePointer(static_cast<QEnterEvent*>(event)->position(), false);
    } else if (event->type() == QEvent::Leave) {
        m_PointerPresent = false;
        updateToolbarReveal();
        scheduleHide();
    } else if (event->type() == QEvent::ShortcutOverride && remoteKeyboard()) {
        event->accept();
        return true;
    } else if (event->type() == QEvent::Hide) {
        cancelInput();
    } else if (event->type() == QEvent::DevicePixelRatioChange) {
        releaseRemoteInput();
        m_Geometry = {};
        emit presentationChanged();
        emit surfaceSizeChanged();
    }
    return QQuickWindow::event(event);
}

void QtSessionWindow::mouseMoveEvent(QMouseEvent* event)
{
    if (event->source() != Qt::MouseEventNotSynthesized) { event->accept(); return; }
    observePointer(event->position());
    QPointF position;
    if (m_RemoteInputEnabled && !m_Waiting && !localPointer(event->position()) &&
            mapPointer(event->position(), position, bool(m_RemoteButtons))) {
        m_LastRemotePosition = position;
        emit remoteMotion(position);
        event->accept();
        return;
    }
    QQuickWindow::mouseMoveEvent(event);
}

void QtSessionWindow::mousePressEvent(QMouseEvent* event)
{
    if (event->source() != Qt::MouseEventNotSynthesized) { event->accept(); return; }
    observePointer(event->position());
    QPointF position;
    if (!m_RemoteInputEnabled && !m_Waiting && !localPointer(event->position()) &&
            m_Geometry.toStream(event->position(), position)) {
        // Recapturing is local: never forward this initial click to the Host.
        emit inputRecaptureRequested();
        event->accept();
        return;
    }
    if (m_RemoteInputEnabled && !m_Waiting && !localPointer(event->position()) &&
            m_Geometry.toStream(event->position(), position, bool(m_RemoteButtons))) {
        m_RemoteButtons |= event->button();
        m_LastRemotePosition = position;
        emit remoteButton(event->button(), true, position);
        event->accept();
        return;
    }
    m_LocalButtons |= event->button();
    m_RevealTimer.stop();
    m_HideTimer.stop();
    QQuickWindow::mousePressEvent(event);
}

void QtSessionWindow::mouseDoubleClickEvent(QMouseEvent* event)
{
    if (event->source() != Qt::MouseEventNotSynthesized) { event->accept(); return; }
    // A double-click is also the second physical down, not a separate remote
    // command. Local controls still receive their ordinary Qt double-click.
    if (!localPointer(event->position()) && m_RemoteInputEnabled && !m_Waiting) {
        mousePressEvent(event);
    } else {
        QQuickWindow::mouseDoubleClickEvent(event);
    }
}

void QtSessionWindow::mouseReleaseEvent(QMouseEvent* event)
{
    if (event->source() != Qt::MouseEventNotSynthesized) { event->accept(); return; }
    observePointer(event->position());
    if (m_RemoteButtons.testFlag(event->button())) {
        QPointF position = m_LastRemotePosition;
        mapPointer(event->position(), position, true);
        m_RemoteButtons &= ~event->button();
        m_LastRemotePosition = position;
        emit remoteButton(event->button(), false, position);
        updateToolbarReveal();
        scheduleHide();
        updateCursor();
        event->accept();
        return;
    }
    if (m_LocalButtons.testFlag(event->button())) {
        m_LocalButtons &= ~event->button();
        QQuickWindow::mouseReleaseEvent(event);
    } else {
        // A late release after focus/connection cancellation must not operate
        // a newly focused local control or create an unmatched remote up.
        event->accept();
    }
    updateToolbarReveal();
    scheduleHide();
    updateCursor();
}

void QtSessionWindow::wheelEvent(QWheelEvent* event)
{
    observePointer(event->position());
    QPointF position;
    if (m_RemoteInputEnabled && !m_Waiting && !localPointer(event->position()) &&
            m_Geometry.toStream(event->position(), position)) {
        // The input owner positions only when needed. Repeating absolute
        // motion before every notch switches the Linux Host between XTEST
        // and its wheel device, resetting applications' smooth-scroll state.
        emit remoteWheel(position, event->angleDelta(), event->pixelDelta(), event->inverted());
        event->accept();
        return;
    }
    QQuickWindow::wheelEvent(event);
}

bool QtSessionWindow::remoteKeyboard() const
{
    // Toolbar controls explicitly use NoFocus. Recovery dialog keys remain local.
    return m_RemoteInputEnabled && !m_Waiting && !m_ToolbarPopupOpen;
}

quint64 QtSessionWindow::keyIdentity(const QKeyEvent* event)
{
#ifdef Q_OS_MACOS
    // A (Cocoa key code zero) is a real physical key, not a missing scan code.
    return (quint64(1) << 32) | qtPhysicalKey(event);
#else
    return event->nativeScanCode() ? (quint64(1) << 32) | event->nativeScanCode() : quint32(event->key());
#endif
}

void QtSessionWindow::keyPressEvent(QKeyEvent* event)
{
    if (m_NativeKeyCapture && m_NativeKeyCapture()) { event->accept(); return; }
    if (!remoteKeyboard()) {
        const int shortcut = qtSessionShortcut(qtPhysicalKey(event), event->key(), qtPhysicalModifiers(event->modifiers()));
        // Disconnect is local even during startup, released input or a Host
        // timeout. It must not depend on a healthy remote input channel.
        if (shortcut == Qt::Key_Q || (!m_Waiting && shortcut == Qt::Key_Z)) {
            if (!event->isAutoRepeat()) {
                if (shortcut == Qt::Key_Q) disconnectSession();
                else emit inputRecaptureRequested();
            }
            event->accept();
            return;
        }
        QQuickWindow::keyPressEvent(event);
        return;
    }
    const auto id = keyIdentity(event);
    if (!m_RemoteKeys.contains(id) && event->isAutoRepeat()) {
        event->accept();
        return;
    }
    m_RemoteKeys.insert(id, {qtPhysicalKey(event), event->key(), qtPhysicalModifiers(event->modifiers())});
    emit remoteKey(qtPhysicalKey(event), event->key(), true, event->isAutoRepeat(), qtPhysicalModifiers(event->modifiers()));
    event->accept();
}

void QtSessionWindow::keyReleaseEvent(QKeyEvent* event)
{
    if (m_NativeKeyCapture && m_NativeKeyCapture()) { event->accept(); return; }
    const auto id = keyIdentity(event);
    if (m_RemoteKeys.contains(id)) {
        // X11 auto-repeat can synthesize release/press pairs; held ownership
        // lasts until the real release on both X11 and Wayland.
        if (!event->isAutoRepeat()) {
            m_RemoteKeys.remove(id);
            emit remoteKey(qtPhysicalKey(event), event->key(), false, false, qtPhysicalModifiers(event->modifiers()));
        }
        event->accept();
    } else if (!remoteKeyboard()) {
        QQuickWindow::keyReleaseEvent(event);
    } else {
        event->accept();
    }
}

void QtSessionWindow::releaseRemoteInput()
{
#ifdef Q_OS_MACOS
    cancelPen();
#endif
    const auto buttons = m_RemoteButtons;
    m_RemoteButtons = {};
    for (unsigned bit = 1; bit <= unsigned(Qt::MaxMouseButton); bit <<= 1) {
        if (buttons.testFlag(Qt::MouseButton(bit))) emit remoteButton(int(bit), false, m_LastRemotePosition);
    }
    const auto keys = std::move(m_RemoteKeys);
    m_RemoteKeys.clear();
    for (const auto& key : keys) emit remoteKey(key.scanCode, key.key, false, false, key.modifiers);
}

void QtSessionWindow::cancelInput()
{
    Q_ASSERT(QThread::currentThread() == thread());
    releaseRemoteInput();
    if (auto* grabber = mouseGrabberItem()) grabber->ungrabMouse();
    m_LocalButtons = {};
    m_PointerPresent = false;
    m_SystemEdgeHovered = false;
    m_RevealTimer.stop();
    scheduleHide();
}

void QtSessionWindow::focusOutEvent(QFocusEvent* event)
{
    cancelInput();
    QQuickWindow::focusOutEvent(event);
}

void QtSessionWindow::synchronizeSceneSize()
{
    if (m_ObservedSize == size()) return;
    m_ObservedSize = size();
    releaseRemoteInput();
    m_Geometry = {};
    if (m_Root) m_Root->setSize(size());
    emit presentationChanged();
    emit surfaceSizeChanged();
}

void QtSessionWindow::closeEvent(QCloseEvent* event)
{
    disconnectSession();
    QQuickWindow::closeEvent(event);
}

void QtSessionWindow::tabletEvent(QTabletEvent* event)
{
#ifdef Q_OS_MACOS
    // Qt supplies normalized pen events only if native raw-HID is unavailable
    // on this Host. The input owner chooses exactly one path for the session.
    QPointF position;
    // A stroke started remotely owns its release, even when the tip is lifted
    // over a toolbar or letterbox. Do not leave the Host with a held pen tip.
    if (m_RemoteInputEnabled && !m_Waiting && (m_RemotePenDown || !localPointer(event->position())) &&
            mapPointer(event->position(), position, m_RemotePenDown)) {
        m_RemotePenDown = event->buttons().testFlag(Qt::LeftButton);
        emit remotePen(position, float(event->pressure()), float(event->rotation()),
            event->xTilt(), event->yTilt(), event->pointerType() == QPointingDevice::PointerType::Eraser,
            int(event->buttons()));
    }
#endif
    // The existing raw-HID/normalized readers own tablet forwarding. Qt's
    // tablet event must not synthesize a duplicate mouse click or pressure.
    event->accept();
}

#ifdef Q_OS_MACOS
void QtSessionWindow::cancelPen()
{
    m_RemotePenDown = false;
    emit remotePenCancelled();
}
#endif

bool QtSessionWindow::mapPointer(QPointF logical, QPointF& stream, bool drag) const
{
    if (drag && m_DragMapper) return m_DragMapper(logical, stream);
    return m_Geometry.toStream(logical, stream, drag);
}
