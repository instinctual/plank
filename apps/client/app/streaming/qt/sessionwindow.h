#pragma once

#include "sessiongeometry.h"
#include "cursoritem.h"

#include <QCursor>
#include <QMap>
#include <QPointer>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QTimer>
#include <QVariantMap>
#include <functional>

// Shared GUI-thread scene and input policy. An ordinary Qt window drives it on
// Linux; a render control can drive the same scene into an exact Metal target.
// No network call or decoder is owned by this component.
class QtSessionWindow : public QQuickWindow
{
    Q_OBJECT
    Q_PROPERTY(bool toolbarVisible READ toolbarVisible NOTIFY toolbarChanged)
    Q_PROPERTY(bool fullscreen READ fullscreen NOTIFY fullscreenChanged)
    Q_PROPERTY(bool canSpanDisplays READ canSpanDisplays NOTIFY displayModeChanged)
    Q_PROPERTY(bool spanningDisplays READ spanningDisplays NOTIFY displayModeChanged)
    Q_PROPERTY(bool toolbarPopupOpen READ toolbarPopupOpen WRITE setToolbarPopupOpen NOTIFY toolbarPopupChanged)
    Q_PROPERTY(bool pinned READ pinned WRITE setPinned NOTIFY toolbarChanged)
    Q_PROPERTY(qreal toolbarPosition READ toolbarPosition NOTIFY toolbarChanged)
    Q_PROPERTY(Qt::Edge toolbarDock READ toolbarDock NOTIFY toolbarChanged)
    Q_PROPERTY(int toolbarTop READ toolbarTop NOTIFY toolbarChanged)
    Q_PROPERTY(bool waiting READ waiting WRITE setWaiting NOTIFY waitingChanged)
    Q_PROPERTY(int bitrateKbps READ bitrateKbps WRITE setBitrateKbps NOTIFY bitrateChanged)
    Q_PROPERTY(int minimumBitrateKbps READ minimumBitrateKbps CONSTANT)
    Q_PROPERTY(int maximumBitrateKbps READ maximumBitrateKbps CONSTANT)
    Q_PROPERTY(int bitrateStepKbps READ bitrateStepKbps CONSTANT)
    Q_PROPERTY(QRectF videoRect READ videoRect NOTIFY presentationChanged)
    Q_PROPERTY(bool liveSession READ liveSession WRITE setLiveSession NOTIFY statusChanged)
    Q_PROPERTY(QString statusText READ statusText WRITE setStatusText NOTIFY statusChanged)
    Q_PROPERTY(QVariantMap telemetry READ telemetry WRITE setTelemetry NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantMap videoDetails READ videoDetails NOTIFY videoDetailsChanged)
    Q_PROPERTY(QString bookmarkCapture READ bookmarkCapture NOTIFY videoDetailsChanged)
    Q_PROPERTY(QVariantMap statistics READ statistics NOTIFY statisticsChanged)
    Q_PROPERTY(bool statisticsVisible READ statisticsVisible WRITE setStatisticsVisible NOTIFY statisticsVisibilityChanged)
public:
    explicit QtSessionWindow(QWindow* parent = nullptr, QQuickRenderControl* renderControl = nullptr);
    ~QtSessionWindow() override;

    QQuickItem* rootObject() const { return m_Root; }
    QQmlComponent::Status status() const { return m_Component.status(); }

    bool toolbarVisible() const { return m_ToolbarVisible; }
    int toolbarTop() const { return m_Fullscreen ? m_FullscreenToolbarInset : 0; }
#ifdef Q_OS_MACOS
    void setFullscreenToolbarInset(int points);
    void setSystemEdgeHovered(bool hovered);
#endif
    bool fullscreen() const { return m_Fullscreen; }
    bool canSpanDisplays() const { return m_CanSpanDisplays; }
    bool spanningDisplays() const { return m_SpanningDisplays; }
    bool toolbarPopupOpen() const { return m_ToolbarPopupOpen; }
    void setDisplayMode(bool canSpan, bool spanning);
    void setToolbarPopupOpen(bool open);
    bool pinned() const { return m_Pinned; }
    qreal toolbarPosition() const { return m_ToolbarPosition; }
    Qt::Edge toolbarDock() const { return m_ToolbarDock; }
    bool setToolbarDock(Qt::Edge edge, qreal position = 0.5);
    Q_INVOKABLE void dockToolbar(Qt::Edge edge, qreal position);
    bool inTopRevealStrip(QPointF point, int viewportWidth) const;
    bool waiting() const { return m_Waiting; }
    int bitrateKbps() const { return m_BitrateKbps; }
    int minimumBitrateKbps() const;
    int maximumBitrateKbps() const;
    int bitrateStepKbps() const;
    QRectF videoRect() const;
    bool liveSession() const { return m_LiveSession; }
    QString statusText() const { return m_StatusText; }
    void setLiveSession(bool live) { m_LiveSession = live; emit statusChanged(); }
    void setStatusText(const QString& text) { if (text != m_StatusText) { m_StatusText = text; emit statusChanged(); } }
    QVariantMap telemetry() const { return m_Telemetry; }
    QVariantMap videoDetails() const { return m_Telemetry.value(QStringLiteral("videoDetails")).toMap(); }
    QString bookmarkCapture() const { return m_Telemetry.value(QStringLiteral("bookmarkCapture")).toString(); }
    void setTelemetry(const QVariantMap& values);
    QVariantMap statistics() const { return m_Statistics; }
    void setStatistics(const QVariantMap& stats);
    void flushVideoReadouts();
    bool statisticsVisible() const { return m_StatisticsVisible; }
    void setStatisticsVisible(bool visible);
    void setCursorShape(QImage image, QPoint hotspot, bool visible);
    void setHostCursorPosition(QPointF position);
    void setTabletActive(bool active);
    void setEmbeddedCursor(bool embedded);

    void setPresentation(const QtSessionGeometry& geometry);
    const QtSessionGeometry& presentation() const { return m_Geometry; }
    // During a compositor mouse grab, coordinates can leave this window. The
    // session maps that event through the visible outputs' existing viewports.
    void setDragMapper(std::function<bool(QPointF, QPointF&)> mapper) { m_DragMapper = std::move(mapper); }
    void setNativeKeyCapture(std::function<bool()> captured) { m_NativeKeyCapture = std::move(captured); }
    void setRemoteInputEnabled(bool enabled);
#ifdef Q_OS_MACOS
    void cancelPen();
#endif
    void setRemoteCursor(const QCursor& cursor);
    void setPinned(bool pinned);
    void setWaiting(bool waiting);
    void setBitrateKbps(int kbps);
    void cancelInput();
    Q_INVOKABLE void toggleFullscreen();
    Q_INVOKABLE void fullscreenDisplays(bool span) { cancelInput(); emit fullscreenDisplaysRequested(span); }
    Q_INVOKABLE void minimize();
    Q_INVOKABLE void disconnectSession();
    Q_INVOKABLE void toggleMicrophone() { emit microphoneRequested(); }
    Q_INVOKABLE void toggleCamera() { emit cameraRequested(); }
    Q_INVOKABLE void toggleStatistics() { setStatisticsVisible(!statisticsVisible()); }

signals:
    void statusChanged();
    void telemetryChanged();
    void videoDetailsChanged();
    void statisticsChanged();
    void statisticsVisibilityChanged(bool visible);
    void physicalMouseActivity();
    void inputRecaptureRequested();
    void fullscreenRequested();
    void fullscreenChanged();
    void displayModeChanged();
    void toolbarPopupChanged();
    void dismissToolbarPopup();
    void fullscreenDisplaysRequested(bool span);
    void minimizeRequested();
    void microphoneRequested();
    void cameraRequested();
    void toolbarChanged();
    void toolbarDockRequested(Qt::Edge edge, qreal position);
    void waitingChanged();
    void bitrateChanged();
    void presentationChanged();
    // Receiver recomputes the actual viewport before enabling input again.
    void surfaceSizeChanged();
    void remoteMotion(QPointF streamPosition);
    void remoteButton(int button, bool down, QPointF streamPosition);
    void remoteWheel(QPointF streamPosition, QPoint angleDelta, QPoint pixelDelta, bool inverted);
    void remoteKey(quint32 scanCode, int key, bool down, bool repeat, Qt::KeyboardModifiers modifiers);
    void remotePen(QPointF position, float pressure, float rotation, int xTilt, int yTilt, bool eraser, int buttons);
    void remotePenCancelled();
    void bitrateRequested(int kbps);
    void disconnectRequested();

protected:
    bool event(QEvent* event) override;
    void mouseMoveEvent(QMouseEvent* event) override;
    void mousePressEvent(QMouseEvent* event) override;
    void mouseDoubleClickEvent(QMouseEvent* event) override;
    void mouseReleaseEvent(QMouseEvent* event) override;
    void wheelEvent(QWheelEvent* event) override;
    void keyPressEvent(QKeyEvent* event) override;
    void keyReleaseEvent(QKeyEvent* event) override;
    void focusOutEvent(QFocusEvent* event) override;
    void closeEvent(QCloseEvent* event) override;
    void tabletEvent(QTabletEvent* event) override;

private:
    void scheduleVideoReadouts();
    bool overToolbar(const QPointF& position) const;
    bool localPointer(const QPointF& position) const;
    void observePointer(const QPointF& position, bool mouseActivity = true);
    bool keepToolbarVisible() const;
    Qt::Edge toolbarRevealEdge() const;
    void updateToolbarReveal();
    void setToolbarVisible(bool visible);
    void updateCursor();
    void updateTabletCursor();
    void scheduleHide();
    void releaseRemoteInput();
    void synchronizeSceneSize();
    bool remoteKeyboard() const;
    static quint64 keyIdentity(const QKeyEvent* event);
    QWindow* controlWindow();
    bool mapPointer(QPointF logical, QPointF& stream, bool drag) const;

    QQmlEngine m_Engine;
    QQmlComponent m_Component{&m_Engine};
    QQuickItem* m_Root = nullptr;
    QSize m_ObservedSize;
    QPointer<QWindow> m_ControlWindow;
    const bool m_Redirected;
    QtSessionGeometry m_Geometry;
    bool m_CanSpanDisplays = false;
    bool m_SpanningDisplays = false;
    bool m_ToolbarPopupOpen = false;
    std::function<bool(QPointF, QPointF&)> m_DragMapper;
    std::function<bool()> m_NativeKeyCapture;
    QPointer<QQuickItem> m_Toolbar;
    QPointer<QQuickItem> m_StatisticsPanel;
    QTimer m_RevealTimer;
    QTimer m_HideTimer;
    QTimer m_ReadoutDeadline;
    bool m_TelemetryPending = false;
    bool m_StatisticsPending = false;
    QCursor m_RemoteCursor;
    QPointF m_Pointer;
    QPointF m_LastRemotePosition;
    Qt::MouseButtons m_RemoteButtons;
    Qt::MouseButtons m_LocalButtons;
    struct Key { quint32 scanCode; int key; Qt::KeyboardModifiers modifiers; };
    QMap<quint64, Key> m_RemoteKeys;
    bool m_RemoteInputEnabled = false;
    bool m_PointerPresent = false;
    bool m_SystemEdgeHovered = false;
    int m_FullscreenToolbarInset = 0;
    bool m_ToolbarVisible = false;
    bool m_Fullscreen = false;
    bool m_Pinned = false;
    bool m_Waiting = false;
    qreal m_ToolbarPosition = 0.5;
    Qt::Edge m_ToolbarDock = Qt::TopEdge;
    Qt::Edge m_PendingRevealEdge{};
    int m_BitrateKbps;
    bool m_LiveSession = false;
    QString m_StatusText;
    QVariantMap m_Telemetry;
    QVariantMap m_Statistics;
    bool m_StatisticsVisible = false;
    QtTabletCursorItem* m_TabletCursor = nullptr;
    QImage m_CursorImage;
    QPoint m_CursorHotspot;
    QPointF m_HostCursorPosition;
    bool m_HostPositionValid = false;
    bool m_HostCursorVisible = true;
    bool m_TabletActive = false;
    bool m_EmbeddedCursor = false;
#ifdef Q_OS_MACOS
    bool m_RemotePenDown = false;
#endif
};
