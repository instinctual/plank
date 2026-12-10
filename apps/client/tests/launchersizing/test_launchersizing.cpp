#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QtTest>
#include "../../app/gui/launcherscreen.h"

class LauncherSizingTest : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase()
    {
        QQuickStyle::setStyle("Material");
        qmlRegisterType<LauncherScreen>("LauncherScreen", 1, 0, "LauncherScreen");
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
                    id: editor; objectName: "editor"; width: 580; title: "Bookmark"; fillEditorHeight: true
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
