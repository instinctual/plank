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

    void activeTabAndRestoration()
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
                width: 660; visible: true
                pageContentHeight: 90; showingBookmarkList: true
                Item { id: stackView }
                header: ToolBar { height: 42 }
                NavigableDialog {
                    objectName: "editor"; width: 580; title: "Bookmark"
                    standardButtons: Dialog.Ok | Dialog.Cancel
                    contentItem: PlankBookmarkPages {
                        objectName: "pages"
                        connectionFields: [Item { implicitHeight: 20 }]
                        displayFields: [Item { objectName: "display"; implicitHeight: 250 }]
                        videoFields: [Item { implicitHeight: 1800 }]
                    }
                }
                NavigableDialog { objectName: "confirmation"; title: "Confirm"; standardButtons: Dialog.Ok }
            }
        )", QUrl("qrc:/sizing-test.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto* window = qobject_cast<QQuickWindow*>(root.data());
        QVERIFY(QTest::qWaitForWindowExposed(window));
        auto* editor = root->findChild<QObject*>("editor");
        auto* pages = root->findChild<QObject*>("pages");
        auto* confirmation = root->findChild<QObject*>("confirmation");
        auto* display = root->findChild<QQuickItem*>("display");
        QVERIFY(editor && pages && confirmation && display);
        const auto frame = window->frameMargins();
        const auto cap = window->screen()->availableGeometry().height() * 66 / 100 - frame.top() - frame.bottom();
        QTRY_COMPARE(window->height(), 132);
        window->resize(window->width(), 155);
        QTRY_COMPARE(window->height(), 155);
        QVERIFY(QMetaObject::invokeMethod(editor, "open"));
        auto expectEditorHeight = [&] {
            const int natural = qCeil(editor->property("implicitHeight").toReal() +
                                      2 * editor->property("verticalMargin").toReal()) + 42;
            return qMax(155, qMin(natural, cap));
        };
        QTRY_VERIFY(editor->property("opened").toBool());
        QCOMPARE(window->property("manualHeight").toInt(), 155);
        QTRY_COMPARE(window->height(), expectEditorHeight());
        const int shortHeight = window->height();
        QVERIFY(shortHeight < cap); // The taller hidden Video tab must have no effect.
        pages->setProperty("currentPage", 1);
        QTRY_VERIFY(window->height() > shortHeight && window->height() == expectEditorHeight());
        display->setImplicitHeight(2000);
        QTRY_COMPARE(window->height(), cap);
        auto* footer = editor->property("footer").value<QQuickItem*>();
        QVERIFY(footer);
        QVERIFY(footer->mapToScene({0, footer->height()}).y() <= window->height());
        display->setImplicitHeight(100);
        QTRY_VERIFY(window->height() < cap && window->height() == expectEditorHeight());
        const int displayHeight = window->height();
        QVERIFY(QMetaObject::invokeMethod(confirmation, "open"));
        QTRY_VERIFY(confirmation->property("opened").toBool());
        QCOMPARE(window->height(), displayHeight);
        QVERIFY(QMetaObject::invokeMethod(confirmation, "close"));
        QTRY_VERIFY(!confirmation->property("visible").toBool());
        QTRY_COMPARE(window->height(), displayHeight);
        QVERIFY(QMetaObject::invokeMethod(editor, "reject"));
        QTRY_VERIFY(!editor->property("visible").toBool());
        QTRY_COMPARE(window->height(), 155);
        QCOMPARE(warnings.count(), 0);
    }
};

QTEST_MAIN(LauncherSizingTest)
#include "test_launchersizing.moc"
