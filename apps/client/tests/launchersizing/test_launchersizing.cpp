#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include "../../app/gui/plankquickstyle.h"
#include <QQuickWindow>
#include <QtTest>
#include "../../app/gui/launcherscreen.h"

class LauncherSizingTest : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase()
    {
        applyPlankQuickStyle();
        qmlRegisterType<LauncherScreen>("LauncherScreen", 1, 0, "LauncherScreen");
    }

    void bookmarkRowStates()
    {
        QQmlEngine engine;
        QSignalSpy warnings(&engine, &QQmlEngine::warnings);
        QQmlComponent component(&engine);
        component.setData(R"(
            import QtQuick
            import QtQuick.Controls
            import "qrc:/gui"
            ApplicationWindow {
                width: 550; height: 140; visible: true
                GridView { id: gridView }
                QtObject {
                    id: host; objectName: "host"
                    property string name: "Demo workstation with a long name that must elide"
                    property string address: "workstation.example.org"
                    property bool macHost: false
                    property bool statusUnknown: true
                    property bool inSession: false
                    property bool online: false
                    property string sessionUser: ""
                    property string plankHostVersion: "1.8.5"
                }
                PlankBookmarkRow {
                    objectName: "row"
                    grid: gridView
                    width: parent.width; height: 84
                    workstation: host
                    wakeEnabled: false
                    wakePending: false
                }
            }
        )", QUrl("qrc:/bookmark-row-test.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto* window = qobject_cast<QQuickWindow*>(root.data());
        QVERIFY(window && QTest::qWaitForWindowExposed(window));
        auto* host = root->findChild<QObject*>("host");
        auto* row = root->findChild<QQuickItem*>("row");
        auto* status = root->findChild<QQuickItem*>("bookmarkStatus");
        auto* wake = root->findChild<QQuickItem*>("wakeBookmark");
        auto* platform = root->findChild<QQuickItem*>("bookmarkPlatform");
        auto* dot = root->findChild<QQuickItem*>("bookmarkStatusDot");
        auto* name = root->findChild<QQuickItem*>("bookmarkName");
        auto* actions = root->findChild<QQuickItem*>("bookmarkActions");
        QVERIFY(host && row && status && wake && platform && dot && name && actions);
        QCOMPARE(platform->property("source").toUrl().fileName(), "linux.svg");
        QCOMPARE(status->property("text").toString(), "Checking");
        row->setProperty("wakeEnabled", true);
        QVERIFY(!wake->isVisible());
        row->setProperty("wakeEnabled", false);
        host->setProperty("statusUnknown", false);
        QVERIFY(!wake->isVisible());
        row->setProperty("wakeEnabled", true);
        QVERIFY(wake->isVisible() && wake->isEnabled());
        QVERIFY(dot->property("hollow").toBool());
        QCOMPARE(status->property("text").toString(), "Offline");
        QTRY_VERIFY(wake->width() > 0 && name->mapToScene({name->width(), 0}).x() < wake->mapToScene({}).x());
        QSignalSpy wakeRequests(row, SIGNAL(wakeRequested()));
        QSignalSpy activated(row, SIGNAL(clicked()));
        const auto center = wake->mapToScene(wake->boundingRect().center()).toPoint();
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, center);
        QCOMPARE(wakeRequests.count(), 1);
        QCOMPARE(activated.count(), 0);
        row->setProperty("wakePending", true);
        QVERIFY(!wake->isEnabled());
        host->setProperty("macHost", true);
        host->setProperty("online", true);
        QCOMPARE(platform->property("source").toUrl().fileName(), "apple.svg");
        QVERIFY(!wake->isVisible());
        QCOMPARE(status->property("text").toString(), "Online");
        const auto onlineTextColor = status->property("color");
        const auto onlineDotColor = dot->property("color");
        host->setProperty("inSession", true);
        QCOMPARE(status->property("text").toString(), "In Session");
        host->setProperty("sessionUser", "demo <artist> with a very long display name");
        QVERIFY(status->property("text").toString().contains("demo <artist>"));
        QCOMPARE(status->property("color"), onlineTextColor);
        QVERIFY(dot->property("color") != onlineDotColor);
        QTRY_VERIFY(status->property("truncated").toBool());
        QVERIFY(status->mapToScene({status->width(), 0}).x() < actions->mapToScene({}).x());
        QCOMPARE(warnings.count(), 0);
    }

    void stableTabsAndManualResize()
    {
        QQmlEngine engine;
        QSignalSpy warnings(&engine, &QQmlEngine::warnings);
        QQmlComponent component(&engine);
        component.setData(R"(
            import QtQuick
            import QtQuick.Controls
            import QtQuick.Layouts
            import "qrc:/gui"
            PlankLauncherWindow {
                width: 660
                property int listHeight: 90
                pageContentHeight: Math.max(listHeight, pages.implicitHeight + editor.header.implicitHeight +
                    editor.footer.implicitHeight + editor.topPadding + editor.bottomPadding +
                    2 * (editor.verticalMargin + editor.spacing))
                Item { id: stackView }
                header: ToolBar { height: 42 }
                NavigableDialog {
                    id: editor; objectName: "editor"; width: 580; title: "Bookmark"; bookmarkEditor: true
                    standardButtons: Dialog.Ok | Dialog.Cancel
                    contentItem: PlankBookmarkPages {
                        id: pages; objectName: "pages"
                        connectionFields: [Item { implicitHeight: 20 }]
                        displayFields: [Item { objectName: "display"; implicitHeight: 85 }]
                        videoFields: [Item { implicitHeight: 150 }]
                    }
                }
                NavigableDialog { objectName: "confirmation"; title: "Confirm"; standardButtons: Dialog.Ok }
            }
        )", QUrl("qrc:/sizing-test.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto* window = qobject_cast<QQuickWindow*>(root.data());
        // An initial system configure must not be mistaken for a hand resize.
        window->resize(window->width(), 500);
        window->show();
        QVERIFY(QTest::qWaitForWindowExposed(window));
        QTRY_VERIFY(window->property("initialSizeConfirmed").toBool());
        auto* editor = root->findChild<QObject*>("editor");
        auto* pages = root->findChild<QObject*>("pages");
        auto* confirmation = root->findChild<QObject*>("confirmation");
        auto* display = root->findChild<QQuickItem*>("display");
        QVERIFY(editor && pages && confirmation && display);
        const auto frame = window->frameMargins();
        const auto cap = window->screen()->availableGeometry().height() * 75 / 100 - frame.top() - frame.bottom();
        QTRY_COMPARE(window->property("heightLimit").toInt(), cap);
        QTRY_COMPARE(window->height(), qMin(cap, qCeil(window->property("pageContentHeight").toReal()) + 42));
        const int listHeight = window->height();
        QVERIFY(listHeight < cap && listHeight > 200);
        QVERIFY(QMetaObject::invokeMethod(editor, "open"));
        QTRY_VERIFY(editor->property("opened").toBool());
        auto* footer = editor->property("footer").value<QQuickItem*>();
        QVERIFY(footer);
        const qreal footerY = footer->mapToScene({}).y();
        for (int tab : {1, 2, 0}) {
            pages->setProperty("currentPage", tab);
            QTest::qWait(30);
            QCOMPARE(window->height(), listHeight);
            QCOMPARE(footer->mapToScene({}).y(), footerY);
        }
        QVERIFY(QMetaObject::invokeMethod(confirmation, "open"));
        QTRY_VERIFY(confirmation->property("opened").toBool());
        QVERIFY(confirmation->property("height").toReal() < editor->property("height").toReal());
        QCOMPARE(window->height(), listHeight);
        QVERIFY(QMetaObject::invokeMethod(confirmation, "close"));
        QVERIFY(QMetaObject::invokeMethod(editor, "reject"));
        QTRY_VERIFY(!editor->property("visible").toBool());
        QCOMPARE(window->height(), listHeight);
        window->setProperty("listHeight", 2000);
        QTRY_COMPARE(window->height(), cap);
        window->resize(window->width(), 310);
        QTRY_COMPARE(window->height(), 310);
        window->setProperty("listHeight", 90);
        QVERIFY(QMetaObject::invokeMethod(editor, "open"));
        QTRY_VERIFY(editor->property("opened").toBool());
        display->setImplicitHeight(1800);
        pages->setProperty("currentPage", 1);
        QTest::qWait(60);
        QCOMPARE(window->height(), 310);
        QVERIFY(footer->mapToScene({0, footer->height()}).y() <= window->height());
        QVERIFY(QMetaObject::invokeMethod(editor, "reject"));
        QTRY_VERIFY(!editor->property("visible").toBool());
        QCOMPARE(window->height(), 310);
        QCOMPARE(warnings.count(), 0);
    }
};

QTEST_MAIN(LauncherSizingTest)
#include "test_launchersizing.moc"
