#include "sessionwindow.h"
#include "../../app/gui/plankquickstyle.h"
#include "metalsessionshell.h"
#include "remotekeymap.h"
#include "sessionshortcut.h"
#include <QDir>
#include <QGuiApplication>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QTabletEvent>
#include <QtTest>

namespace {
class Control final : public QQuickRenderControl
{
public:
    explicit Control(QWindow* host) : m_Host(host) {}
    QWindow* renderWindow(QPoint* offset) override
    {
        if (offset) *offset = {};
        return m_Host;
    }
private:
    QWindow* m_Host;
};
void pointer(QQuickWindow& window, QEvent::Type type, QPointF point, Qt::MouseButton button)
{
    QMouseEvent event(type, point, point, point, type == QEvent::MouseMove ? Qt::NoButton : button,
        type == QEvent::MouseButtonRelease ? Qt::NoButton : button, Qt::NoModifier);
    QCoreApplication::sendEvent(&window, &event);
}
}

class MacQtSessionTest final : public QObject
{
    Q_OBJECT
private slots:
    void physicalMacKeysAndShortcuts()
    {
        QCOMPARE(qtRemoteKey(0).vk, 0x41); // A has a valid zero Cocoa code.
        QCOMPARE(qtRemoteKey(56).vk, 0xa0);
        QCOMPARE(qtRemoteKey(60).vk, 0xa1);
        QCOMPARE(qtRemoteKey(55).vk, 0x5b);
        QCOMPARE(qtRemoteKey(59).vk, 0xa2);
        QCOMPARE(qtRemoteKey(76).vk, 0x0d);
        QCOMPARE(qtRemoteKey(52).vk, 0x0d); // Portable keyboard's Enter alias.
        QCOMPARE(qtRemoteKey(102).vk, 0x1d); // JIS Eisu and Kana.
        QCOMPARE(qtRemoteKey(104).vk, 0x1c);
        // Retain the existing Mac keyboard protocol, including extended PC
        // keys on external keyboards and the application/context-menu key.
        QCOMPARE(qtRemoteKey(105).vk, 0x2c);
        QCOMPARE(qtRemoteKey(107).vk, 0x91);
        QCOMPARE(qtRemoteKey(113).vk, 0x13);
        QCOMPARE(qtRemoteKey(110).vk, 0x5d);
        QCOMPARE(qtRemoteKey(1000).vk, 0);
        const auto mods = qtPhysicalModifiers(Qt::ControlModifier | Qt::ShiftModifier);
        QCOMPARE(mods, Qt::MetaModifier | Qt::ShiftModifier);
        QCOMPARE(qtSessionShortcut(12, Qt::Key_unknown,
            Qt::ControlModifier | Qt::AltModifier | Qt::ShiftModifier), int(Qt::Key_Q));
        // Ordinary Command-Q belongs to the remote app, not local disconnect.
        QCOMPARE(qtSessionShortcut(12, Qt::Key_Q, Qt::MetaModifier), 0);
    }
    void redirectedSceneUpdatesReadoutsOnLiveDelivery()
    {
        QWindow host;
        Control control(&host);
        QtSessionWindow scene(&host, &control);
        QCOMPARE(scene.status(), QQmlComponent::Ready);
        scene.setLiveSession(true);
        scene.setPinned(true);
        scene.setStatisticsVisible(true);
        scene.setTelemetry({{"fps", 59.0}});
        QSignalSpy toolbar(&scene, &QtSessionWindow::telemetryChanged);
        QSignalSpy statistics(&scene, &QtSessionWindow::statisticsChanged);
        scene.setTelemetry({{"fps", 60.0}});
        scene.setStatistics({{"renderedFps", 60.0}});
        QVERIFY(toolbar.isEmpty() && statistics.isEmpty());
        scene.flushVideoReadouts();
        QCOMPARE(toolbar.count(), 1);
        QCOMPARE(statistics.count(), 1);
        scene.setStatistics({{"renderedFps", 0.0}});
        QTRY_COMPARE_WITH_TIMEOUT(statistics.count(), 2, 1000);
        QCOMPARE(toolbar.count(), 1);
    }

    void redirectedSceneKeepsControlsAndRemoteInputSeparate()
    {
        QWindow host;
        host.resize(1440, 900);
        Control control(&host);
        QtSessionWindow scene(&host, &control);
        scene.resize(host.size());
        scene.setLiveSession(true);
        scene.setPinned(true);
        scene.setRemoteInputEnabled(true);
        QCOMPARE(scene.status(), QQmlComponent::Ready);
        QVERIFY(scene.rootObject());
        QCOMPARE(scene.rootObject()->size(), QSizeF(host.size()));
        QCOMPARE(QQuickRenderControl::renderWindowFor(&scene), &host);
        scene.setPresentation({QSize(2880, 1800), QRectF(0, 0, 2880, 1800),
            QRectF(0, 0, 2880, 1800), QSize(2880, 1800), host.size()});
        QImage image(host.size(), QImage::Format_ARGB32_Premultiplied);
        scene.setRenderTarget(QQuickRenderTarget::fromPaintDevice(&image));
        control.polishItems(); control.sync(); control.render();
        const auto captures = qEnvironmentVariable("PLANK_QT_SESSION_CAPTURE_DIR");
        if (!captures.isEmpty()) {
            QVERIFY(QDir().mkpath(captures));
            QVERIFY(image.save(captures + QStringLiteral("/macos-qt-toolbar.png")));
        }

        QSignalSpy buttons(&scene, &QtSessionWindow::remoteButton);
        pointer(scene, QEvent::MouseButtonPress, {720, 450}, Qt::LeftButton);
        pointer(scene, QEvent::MouseButtonRelease, {720, 450}, Qt::LeftButton);
        QCOMPARE(buttons.count(), 2);
        QCOMPARE(buttons.first().at(2).toPointF(), QPointF(1440, 900));

        auto* fullscreen = scene.rootObject()->findChild<QQuickItem*>("fullscreenButton");
        QVERIFY(fullscreen);
        QSignalSpy toggles(&scene, &QtSessionWindow::fullscreenRequested);
        const auto point = fullscreen->mapToScene(fullscreen->boundingRect().center());
        pointer(scene, QEvent::MouseButtonPress, point, Qt::LeftButton);
        pointer(scene, QEvent::MouseButtonRelease, point, Qt::LeftButton);
        QCOMPARE(toggles.count(), 1);
        QCOMPARE(buttons.count(), 2);

        auto click = [&](QQuickItem* item) {
            const auto center = item->mapToScene(item->boundingRect().center());
            pointer(scene, QEvent::MouseButtonPress, center, Qt::LeftButton);
            pointer(scene, QEvent::MouseButtonRelease, center, Qt::LeftButton);
            control.polishItems();
        };
        auto* fps = scene.rootObject()->findChild<QQuickItem*>("fpsStatisticsButton");
        auto* stats = scene.rootObject()->findChild<QQuickItem*>("performanceStatistics");
        auto* grip = scene.rootObject()->findChild<QQuickItem*>("statisticsDragHandle");
        auto* expand = scene.rootObject()->findChild<QQuickItem*>("expandPerformanceStatistics");
        QVERIFY(fps && stats && grip && expand);
        click(fps);
        QVERIFY(scene.statisticsVisible() && stats->isVisible() && !scene.toolbarPopupOpen());
        const auto initial = stats->position();
        const auto from = grip->mapToScene(grip->boundingRect().center());
        const QPointF delta(90, 40);
        pointer(scene, QEvent::MouseButtonPress, from, Qt::LeftButton);
        pointer(scene, QEvent::MouseMove, from + delta, Qt::LeftButton);
        pointer(scene, QEvent::MouseButtonRelease, from + delta, Qt::LeftButton);
        QCOMPARE(stats->position(), initial + delta);
        const auto compact = stats->height();
        click(expand);
        QTRY_VERIFY(stats->height() > compact);
        auto* drops = stats->findChild<QQuickItem*>("lastStatisticsRow");
        QVERIFY(drops);
        const auto expandedSize = stats->size();
        for (int count : {2, 100, 7}) {
            scene.setStatistics({{"renderDrops", count}, {"overflowDrops", 0}, {"renderedFps", count}});
            scene.flushVideoReadouts();
            control.polishItems();
            QCOMPARE(drops->property("value").toString(), QString::number(count) + QStringLiteral(" / 0"));
            QCOMPARE(stats->size(), expandedSize);
        }
        click(fps);
        QVERIFY(!scene.statisticsVisible());
        QCOMPARE(buttons.count(), 2);
        scene.setToolbarDock(Qt::RightEdge);
        control.polishItems(); control.sync(); control.render();
        auto* toolbar = scene.rootObject()->findChild<QQuickItem*>("sessionToolbar");
        QVERIFY(toolbar && toolbar->height() > toolbar->width());
        QCOMPARE(toolbar->x() + toolbar->width(), qreal(scene.width()));
        if (!captures.isEmpty()) QVERIFY(image.save(captures + QStringLiteral("/macos-qt-toolbar-right.png")));
        scene.setToolbarDock(Qt::TopEdge);
        control.polishItems();

        const QPointingDevice pen(QStringLiteral("test pen"), 1, QInputDevice::DeviceType::Stylus,
            QPointingDevice::PointerType::Pen, QInputDevice::Capability::Position | QInputDevice::Capability::Pressure, 1, 3);
        const auto tablet = [&](QEvent::Type type, QPointF position, bool down) {
            QTabletEvent event(type, &pen, position, position, down ? .7 : 0, 10, 20, 0, 0, 0,
                Qt::NoModifier, Qt::LeftButton, down ? Qt::LeftButton : Qt::NoButton);
            QCoreApplication::sendEvent(&scene, &event);
        };
        QSignalSpy strokes(&scene, &QtSessionWindow::remotePen);
        QSignalSpy cancels(&scene, &QtSessionWindow::remotePenCancelled);
        tablet(QEvent::TabletPress, {720,450}, true);
        tablet(QEvent::TabletRelease, {1600,1000}, false);
        QCOMPARE(strokes.count(), 2);
        QCOMPARE(strokes.last().at(6).toInt(), int(Qt::NoButton));
        tablet(QEvent::TabletPress, {720,450}, true);
        tablet(QEvent::TabletRelease, point, false); // release over the toolbar
        QCOMPARE(strokes.count(), 4);
        QCOMPARE(strokes.last().at(6).toInt(), int(Qt::NoButton));
        tablet(QEvent::TabletPress, {720,450}, true);

        scene.resize(1100, 700);
        QVERIFY(!cancels.isEmpty());
        QCOMPARE(scene.rootObject()->size(), QSizeF(1100, 700));
        QVERIFY(!scene.presentation().valid()); // Input awaits matching new geometry.
        scene.setWaiting(true);
        QCOMPARE(host.cursor().shape(), Qt::ArrowCursor);
        control.invalidate();
    }
    void fullscreenToolbarRemainsReachableWhenAppKitTakesTheEdge_data()
    {
        QTest::addColumn<int>("dock");
        QTest::addColumn<int>("inset");
        QTest::newRow("top-flush") << int(Qt::TopEdge) << 0;
        QTest::newRow("top-covered") << int(Qt::TopEdge) << 58;
        QTest::newRow("side-flush") << int(Qt::RightEdge) << 0;
        QTest::newRow("side-covered") << int(Qt::RightEdge) << 58;
    }
    void fullscreenToolbarRemainsReachableWhenAppKitTakesTheEdge()
    {
        QFETCH(int, dock);
        QFETCH(int, inset);
        const auto edge = static_cast<Qt::Edge>(dock);
        QWindow host;
        host.resize(1440, 900);
        host.setWindowState(Qt::WindowFullScreen);
        Control control(&host);
        QtSessionWindow scene(&host, &control);
        scene.resize(host.size());
        scene.setLiveSession(true);
        scene.setFullscreenToolbarInset(inset);
        scene.setToolbarDock(edge, 0.75);
        scene.setPresentation({host.size(), QRectF(0, 0, 1440, 900), QRectF(0, 0, 1440, 900), host.size(), host.size()});
        scene.setRemoteInputEnabled(true);
        QSignalSpy buttons(&scene, &QtSessionWindow::remoteButton);
        auto* toolbar = scene.rootObject()->findChild<QQuickItem*>("sessionToolbar");
        QVERIFY(toolbar);
        if (edge == Qt::TopEdge) QCOMPARE(toolbar->y(), qreal(inset));
        else {
            QVERIFY(scene.inTopRevealStrip({host.width() / 2.0 + 220, 15}, host.width()));
            QVERIFY(!scene.inTopRevealStrip({host.width() / 2.0 + 220, 16}, host.width()));
        }
        pointer(scene, QEvent::MouseButtonPress, {720, 450}, Qt::LeftButton);
        scene.setSystemEdgeHovered(true);
        QTest::qWait(1150);
        QVERIFY(!scene.toolbarVisible());
        scene.setSystemEdgeHovered(false);
        pointer(scene, QEvent::MouseButtonRelease, {720, 450}, Qt::LeftButton);
        QCOMPARE(buttons.count(), 2);

        // At the physical edge Cocoa delivers Leave, then owns subsequent movement.
        QEvent leave(QEvent::Leave);
        QCoreApplication::sendEvent(&scene, &leave);
        scene.setSystemEdgeHovered(true);
        QTRY_VERIFY(scene.toolbarVisible());
        QCOMPARE(scene.toolbarDock(), edge);
        if (edge == Qt::RightEdge) {
            QCOMPARE(toolbar->width(), 39.0);
            QCOMPARE(toolbar->x() + toolbar->width(), qreal(scene.width()));
            QCOMPARE(toolbar->y(), qreal(inset + qRound((scene.height() - toolbar->height() - inset) * 0.75)));
        }
        QCOMPARE(buttons.count(), 2);
        scene.setSystemEdgeHovered(false);
        host.setWindowState(Qt::WindowNoState);
        QTRY_COMPARE(scene.toolbarTop(), 0);
        QCOMPARE(toolbar->y(), edge == Qt::TopEdge ? 0.0 : qreal(qRound((scene.height() - toolbar->height()) * 0.75)));
    }
    void windowedSizeUsesLogicalAvailableArea()
    {
        QCOMPARE(QtMetalSessionShell::defaultWindowedSize({1440, 900}, {5120, 2160}), QSize(1152, 486));
        QCOMPARE(QtMetalSessionShell::defaultWindowedSize({1440, 900}, {}), QSize(1152, 720));
        QVERIFY(QtMetalSessionShell::defaultWindowedSize({}, {3840, 2160}).isEmpty());
    }
};

int main(int argc, char** argv)
{
    applyPlankQuickStyle();
    QGuiApplication app(argc, argv);
    MacQtSessionTest test;
    return QTest::qExec(&test, argc, argv);
}

#include "test_macqtsession.moc"
