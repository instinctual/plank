#include "../../app/backend/authenticationtakeover.h"
#include <QtTest>
#include <QKeyEvent>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include "../../app/gui/plankquickstyle.h"
#include <QQuickWindow>
#include <QFile>
#include <future>

class AuthenticationTakeoverTest : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase()
    {
        // Match main.cpp; the product never uses native macOS controls.
        applyPlankQuickStyle();
    }

    void strictConflict()
    {
        const QString id = QStringLiteral("11111111-2222-4333-8444-555555555555");
        QJsonObject reply{{"state", "conflict"}, {"error", "session_active"}, {"session_id", id}};
        QCOMPARE(macActiveSessionId(409, reply), id);
        QVERIFY(macActiveSessionId(403, reply).isEmpty());
        for (const QJsonValue& invalid : {QJsonValue(), QJsonValue(true), QJsonValue(42),
                QJsonValue("invalid"), QJsonValue("00000000-0000-0000-0000-000000000000"),
                QJsonValue("{" + id + "}")}) {
            reply["session_id"] = invalid;
            QVERIFY(macActiveSessionId(409, reply).isEmpty());
        }
        reply["session_id"] = id;
        reply["error"] = "session_changed";
        QVERIFY(macActiveSessionId(409, reply).isEmpty());
        reply["error"] = "session_active";
        reply["state"] = "denied";
        QVERIFY(macActiveSessionId(409, reply).isEmpty());
    }

    void decisionLifetime()
    {
        const auto accepted = AuthenticationTakeover::create();
        accepted->respond(true);
        accepted->respond(false);
        QVERIFY(accepted->wait(0));
        const auto cancelled = AuthenticationTakeover::create();
        cancelled->respond(false);
        cancelled->respond(true);
        QVERIFY(!cancelled->wait(0));
        const auto expired = AuthenticationTakeover::create();
        QVERIFY(!expired->wait(1));
        expired->respond(true);
        QVERIFY(!expired->wait(0));
    }

    void responsiveConsent_data()
    {
        QTest::addColumn<QString>("componentName");
        QTest::addColumn<QString>("buttonText");
        QTest::addColumn<QList<int>>("keys");
        QTest::addColumn<bool>("accepted");
        const QString takeover = QStringLiteral("SessionTakeoverDialog");
        const QString trust = QStringLiteral("HostTrustDialog");
        const QString confirm = QStringLiteral("Take Over");
        const QString cancel = QStringLiteral("Cancel");
        const QList<int> click;
        QTest::newRow("take-over") << takeover << confirm << click << true;
        QTest::newRow("cancel") << takeover << cancel << click << false;
        QTest::newRow("escape") << takeover << QString() << QList<int>{Qt::Key_Escape} << false;
        QTest::newRow("takeover-default-return") << takeover << confirm << QList<int>{Qt::Key_Return} << true;
        QTest::newRow("takeover-default-enter") << takeover << confirm << QList<int>{Qt::Key_Enter} << true;
        QTest::newRow("takeover-tab-return") << takeover << cancel
            << QList<int>{Qt::Key_Tab, Qt::Key_Return} << false;
        QTest::newRow("takeover-backtab-enter") << takeover << cancel
            << QList<int>{Qt::Key_Backtab, Qt::Key_Enter} << false;
        QTest::newRow("takeover-tab-back") << takeover << confirm
            << QList<int>{Qt::Key_Tab, Qt::Key_Backtab, Qt::Key_Return} << true;
        QTest::newRow("trust-replacement") << trust << QString("Trust Replacement Host") << click << true;
        QTest::newRow("trust-cancel") << trust << cancel << click << false;
        QTest::newRow("trust-escape") << trust << QString() << QList<int>{Qt::Key_Escape} << false;
        QTest::newRow("display-wait-cancel") << QString("MacDisplayWaitDialog") << cancel << click << false;
        QTest::newRow("display-wait-escape") << QString("MacDisplayWaitDialog") << QString() << QList<int>{Qt::Key_Escape} << false;
        QTest::newRow("trust-default-return") << trust << cancel << QList<int>{Qt::Key_Return} << false;
        QTest::newRow("trust-default-enter") << trust << cancel << QList<int>{Qt::Key_Enter} << false;
    }

    void responsiveConsent()
    {
        QFETCH(QString, buttonText);
        QFETCH(QString, componentName);
        QFETCH(QList<int>, keys);
        QFETCH(bool, accepted);
        QQmlEngine engine;
        QSignalSpy warnings(&engine, &QQmlEngine::warnings);
        QQmlComponent component(&engine);
        QByteArray qml = R"(
            import QtQuick 2.15
            import QtQuick.Controls 2.15
            import "qrc:/gui"
            ApplicationWindow {
                width: 900; height: 600; visible: true
                property int ticks: 0
                property int choice: -1
                Item { id: stackView }
                Timer { interval: 10; running: true; repeat: true; onTriggered: ticks++ }
                SessionTakeoverDialog {
                    objectName: "takeover"
                    workstationName: "Review"
                    workstationAddress: "review.example.org"
                    macHost: true
                    onAccepted: choice = 1
                    onRejected: choice = 0
                }
            }
        )";
        qml.replace("SessionTakeoverDialog", componentName.toUtf8());
        component.setData(qml, QUrl("qrc:/takeover-test.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto *window = qobject_cast<QQuickWindow*>(root.data());
        QVERIFY(window && QTest::qWaitForWindowExposed(window));
        auto *dialog = root->findChild<QObject*>("takeover");
        QVERIFY(dialog);
        QVERIFY(dialog->property("modal").toBool());
        QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
        QTRY_VERIFY(dialog->property("opened").toBool());
        auto* platform = dialog->findChild<QQuickItem*>("workstationPlatform");
        auto* status = dialog->findChild<QQuickItem*>("workstationStatus");
        QVERIFY(platform && status);
        QCOMPARE(platform->property("source").toUrl(), QUrl("qrc:/res/interface/apple.svg"));
        if (componentName == "SessionTakeoverDialog") {
            QVERIFY(status->isVisible());
            QCOMPARE(status->property("text").toString(), QStringLiteral("In Session"));
            QVERIFY(dialog->setProperty("sessionUser", QStringLiteral("example-user")));
            QCOMPARE(status->property("text").toString(), QStringLiteral("In Session · example-user"));
            // Command-line sessions do not supply bookmark identity.
            dialog->setProperty("workstationName", QString());
            dialog->setProperty("workstationAddress", QString());
            QTRY_VERIFY(!platform->isVisible() && status->isVisible());
        } else if (componentName == "HostTrustDialog") {
            QVERIFY(!status->isVisible());
        } else if (componentName == "MacDisplayWaitDialog") {
            // The workstation header is the only heading in this dialog.
            QVERIFY(platform->isVisible() && status->isVisible());
            QVERIFY(QMetaObject::invokeMethod(dialog, "close"));
            QTRY_VERIFY(!dialog->property("visible").toBool());
            QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
            QTRY_VERIFY(dialog->property("opened").toBool());
            QVERIFY(platform->isVisible() && status->isVisible());
        }
        const auto decision = AuthenticationTakeover::create();
        auto waiting = std::async(std::launch::async, [decision] { return decision->wait(5000); });
        const int ticks = root->property("ticks").toInt();
        QTRY_VERIFY(root->property("ticks").toInt() >= ticks + 3);
        QVERIFY(waiting.wait_for(std::chrono::milliseconds(0)) == std::future_status::timeout);
        auto *footer = qvariant_cast<QObject*>(dialog->property("footer"));
        QVERIFY(footer);
        const auto buttons = footer->findChildren<QQuickItem*>();
        QQuickItem *button = nullptr;
        for (auto *item : buttons) {
            if (item->property("text").toString() == buttonText &&
                    item->metaObject()->indexOfSignal("clicked()") >= 0) { button = item; break; }
        }
        if (keys.isEmpty()) {
            QVERIFY(button);
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                button->mapToScene(QPointF(button->width()/2, button->height()/2)).toPoint());
        }
        for (int key : keys) {
            const auto modifiers = key == Qt::Key_Backtab ? Qt::ShiftModifier :
                                   key == Qt::Key_Enter ? Qt::KeypadModifier : Qt::NoModifier;
            if (key == Qt::Key_Return || key == Qt::Key_Enter) {
                QVERIFY(button);
                QCOMPARE(window->activeFocusItem(), button);
                if (componentName != "MacDisplayWaitDialog") {
                    for (auto *item : buttons)
                        QCOMPARE(item->property("primary").toBool(), item == button);
                }
                if (componentName == "SessionTakeoverDialog") {
                    QKeyEvent repeat(QEvent::KeyPress, key, modifiers, QString(), true);
                    QCoreApplication::sendEvent(window, &repeat);
                    QCOMPARE(root->property("choice").toInt(), -1);
                    QVERIFY(dialog->property("opened").toBool());
                }
            }
            QTest::keyClick(window, static_cast<Qt::Key>(key), modifiers);
        }
        QTRY_COMPARE(root->property("choice").toInt(), accepted ? 1 : 0);
        QTRY_VERIFY(!dialog->property("visible").toBool());
        decision->respond(root->property("choice").toInt() == 1);
        QVERIFY(waiting.wait_for(std::chrono::seconds(1)) == std::future_status::ready);
        QCOMPARE(waiting.get(), accepted);
        QCOMPARE(warnings.count(), 0);
    }

    void confirmationDefaultsToCancel()
    {
        QQmlEngine engine;
        QSignalSpy warnings(&engine, &QQmlEngine::warnings);
        QQmlComponent component(&engine);
        component.setData(R"(
            import QtQuick
            import QtQuick.Controls
            import "qrc:/gui"
            ApplicationWindow {
                width: 550; height: 440; visible: true
                property int choice: -1
                Item { id: stackView }
                NavigableMessageDialog {
                    objectName: "confirm"
                    title: "Remove bookmark?"
                    text: "Remove this workstation?"
                    standardButtons: Dialog.Yes | Dialog.No
                    acceptButtonText: "Remove"
                    rejectButtonText: "Cancel"
                    onAccepted: choice = 1
                    onRejected: choice = 0
                }
            }
        )", QUrl("qrc:/confirmation-test.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto* window = qobject_cast<QQuickWindow*>(root.data());
        QVERIFY(window && QTest::qWaitForWindowExposed(window));
        auto* dialog = root->findChild<QObject*>("confirm");
        QVERIFY(dialog);
        QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
        QTRY_VERIFY(dialog->property("opened").toBool());
        auto* focused = window->activeFocusItem();
        QVERIFY(focused && focused->property("primary").toBool());
        QCOMPARE(focused->property("text").toString(), QStringLiteral("Cancel"));
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(root->property("choice").toInt(), 0);
        QCOMPARE(warnings.count(), 0);
    }

    void rememberedUsernameDialog()
    {
        // Exercise the actual inline login dialog without loading the bookmark
        // page's network/streaming model. Only the model's two methods are fake.
        QFile source(QStringLiteral(":/gui/PcView.qml"));
        QVERIFY(source.open(QIODevice::ReadOnly));
        const QByteArray page = source.readAll();
        const int start = page.indexOf("    NavigableDialog {\n        id: loginDialog");
        const int end = page.indexOf("    NavigableDialog {\n        id: editBookmarkDialog", start);
        QVERIFY(start >= 0 && end > start);
        QByteArray qml = R"(
            import QtQuick 2.15
            import QtQuick.Controls 2.15
            import QtQuick.Layouts 1.15
            import "qrc:/gui"
            ApplicationWindow {
                width: 900; height: 600; visible: true
                property alias dialog: loginDialog
                property alias username: usernameField
                property alias password: passwordField
                property string savedUsername: ""
                property string submittedUsername: ""
                property int attempts: 0
                Item { id: stackView }
                PlankTheme { id: theme }
                QtObject {
                    id: computerModel
                    function rememberedUsername(index) { return savedUsername }
                    function authenticateComputer(index, username, password) {
                        submittedUsername = username
                        attempts++
                    }
                }
        )" + page.mid(start, end - start) + "\n}";
        QQmlEngine engine;
        QSignalSpy warnings(&engine, &QQmlEngine::warnings);
        QQmlComponent component(&engine);
        component.setData(qml, QUrl("qrc:/username-test.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto* window = qobject_cast<QQuickWindow*>(root.data());
        QVERIFY(window && QTest::qWaitForWindowExposed(window));
        auto* dialog = root->property("dialog").value<QObject*>();
        auto* username = root->property("username").value<QObject*>();
        auto* password = root->property("password").value<QObject*>();
        QVERIFY(dialog && username && password);
        QVERIFY(dialog->setProperty("workstationName", QStringLiteral("Review")));
        QVERIFY(dialog->setProperty("workstationAddress", QStringLiteral("review.example.org")));
        QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
        QTRY_VERIFY(username->property("activeFocus").toBool());
        QVERIFY(username->property("text").toString().isEmpty());
        auto* status = dialog->findChild<QQuickItem*>("workstationStatus");
        auto* platform = dialog->findChild<QQuickItem*>("workstationPlatform");
        QVERIFY(status && platform && status->isVisible());
        QCOMPARE(platform->property("source").toUrl(), QUrl("qrc:/res/interface/linux.svg"));
        QCOMPARE(status->property("text").toString(), QStringLiteral("Online"));
        const auto neutral = status->property("color");
        QVERIFY(dialog->setProperty("inSession", true));
        QCOMPARE(status->property("text").toString(), QStringLiteral("In Session"));
        QVERIFY(dialog->setProperty("publishedSessionUser", QStringLiteral("other-user")));
        QCOMPARE(status->property("text").toString(), QStringLiteral("In Session · other-user"));
        QCOMPARE(status->property("color"), neutral);
        QVERIFY(username->property("text").toString().isEmpty());
        auto* actions = dialog->property("footer").value<QQuickItem*>();
        QVERIFY(actions);
        int actionCount = 0;
        for (auto* button : actions->findChildren<QQuickItem*>()) {
            if (button->metaObject()->indexOfSignal("clicked()") < 0) continue;
            const QRectF area = button->mapRectToItem(actions, button->boundingRect());
            QVERIFY(area.top() >= 13 && actions->height() - area.bottom() >= 13);
            ++actionCount;
        }
        QCOMPARE(actionCount, 2);
        QVERIFY(QMetaObject::invokeMethod(dialog, "reject"));
        QTRY_VERIFY(!dialog->property("visible").toBool());
        root->setProperty("savedUsername", "example-user");
        QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
        QTRY_VERIFY(password->property("activeFocus").toBool());
        QCOMPARE(username->property("text").toString(), QStringLiteral("example-user"));
        QCOMPARE(root->property("attempts").toInt(), 0); // no automatic login
        password->setProperty("text", "synthetic-only");
        QVERIFY(QMetaObject::invokeMethod(dialog, "reject"));
        QTRY_VERIFY(!dialog->property("visible").toBool());
        QVERIFY(password->property("text").toString().isEmpty());
        QVERIFY(username->property("text").toString().isEmpty());
        QCOMPARE(root->property("attempts").toInt(), 0);
        QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
        QTRY_VERIFY(password->property("activeFocus").toBool());
        username->setProperty("text", "different-user"); // prefill remains editable
        password->setProperty("text", "synthetic-only");
        QVERIFY(QMetaObject::invokeMethod(dialog, "accept"));
        QTRY_VERIFY(!dialog->property("visible").toBool());
        QCOMPARE(root->property("attempts").toInt(), 1);
        QCOMPARE(root->property("submittedUsername").toString(), QStringLiteral("different-user"));
        dialog->setProperty("signInError", QStringLiteral("Sign-in failed"));
        QVERIFY(QMetaObject::invokeMethod(dialog, "open"));
        QTRY_VERIFY(password->property("activeFocus").toBool());
        QCOMPARE(username->property("text").toString(), QStringLiteral("different-user"));
        QVERIFY(password->property("text").toString().isEmpty());
        QCOMPARE(root->property("attempts").toInt(), 1);
        QVERIFY(QMetaObject::invokeMethod(dialog, "reject"));
        QVERIFY(password->property("text").toString().isEmpty());
        QCOMPARE(warnings.count(), 0);
    }
};

QTEST_MAIN(AuthenticationTakeoverTest)
#include "test_authenticationtakeover.moc"
