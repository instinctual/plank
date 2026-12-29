#include <QtTest>

#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include "../../app/gui/plankquickstyle.h"
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTimer>

#include "relaywakeclient.h"

class TestRelayWakeClient : public QObject
{
    Q_OBJECT

private slots:
    void successfulEmptyRequest();
    void relayErrorIsReported();
    void wakeNotice();
};

void TestRelayWakeClient::successfulEmptyRequest()
{
    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));

    bool receivedPayload = false;
    connect(&server, &QTcpServer::newConnection, this, [&]() {
        QTcpSocket* socket = server.nextPendingConnection();
        QVERIFY(socket != nullptr);
        QTimer::singleShot(20, socket, [socket, &receivedPayload]() {
            receivedPayload = socket->bytesAvailable() != 0;
            socket->write("OK wake request accepted\n");
            socket->disconnectFromHost();
        });
    });

    auto* request = new RelayWakeClient(
                QStringLiteral("127.0.0.1"), server.serverPort(), this);
    QSignalSpy completion(request, &RelayWakeClient::completed);
    request->start();

    QVERIFY(completion.wait(1000));
    QCOMPARE(completion.count(), 1);
    QVERIFY(!completion.at(0).at(0).isValid());
    QVERIFY(!receivedPayload);
}

void TestRelayWakeClient::relayErrorIsReported()
{
    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    connect(&server, &QTcpServer::newConnection, this, [&]() {
        QTcpSocket* socket = server.nextPendingConnection();
        QVERIFY(socket != nullptr);
        socket->write("ERROR wake MAC is not configured for this forwarding row\n");
        socket->disconnectFromHost();
    });

    auto* request = new RelayWakeClient(
                QStringLiteral("127.0.0.1"), server.serverPort(), this);
    QSignalSpy completion(request, &RelayWakeClient::completed);
    request->start();

    QVERIFY(completion.wait(1000));
    QCOMPARE(completion.count(), 1);
    QCOMPARE(
        completion.at(0).at(0).toString(),
        QStringLiteral("wake MAC is not configured for this forwarding row"));
}

void TestRelayWakeClient::wakeNotice()
{
    applyPlankQuickStyle();
    QQmlEngine engine;
    QSignalSpy warnings(&engine, &QQmlEngine::warnings);
    QQmlComponent component(&engine);
    component.setData(R"(
        import QtQuick
        import QtQuick.Controls
        import "qrc:/gui"
        ApplicationWindow {
            width: 550; height: 440; visible: true
            property int rowClicks: 0
            property int dismissals: 0
            MouseArea { anchors.fill: parent; onClicked: rowClicks++ }
            PlankWakeNotice {
                objectName: "notice"
                width: parent.width - 48
                anchors.centerIn: parent
                feedback: ({})
                onDismissed: { feedback = ({}); dismissals++ }
            }
        }
    )", QUrl("qrc:/wake-test.qml"));
    QScopedPointer<QObject> root(component.create());
    QVERIFY2(root, qPrintable(component.errorString()));
    auto* window = qobject_cast<QQuickWindow*>(root.data());
    QVERIFY(window && QTest::qWaitForWindowExposed(window));
    auto* notice = window->findChild<QQuickItem*>("notice");
    auto* status = window->findChild<QQuickItem*>("wakeStatus");
    auto* close = window->findChild<QQuickItem*>("dismissWake");
    auto* hold = window->findChild<QObject*>("wakeHold");
    QVERIFY(notice && status && close && hold);
    QVERIFY(!notice->isVisible());
    QCOMPARE(hold->property("duration").toInt(), 5000);
    // Shorten only the test's wait. Exercise the real fade and dismiss button.
    QVERIFY(hold->setProperty("duration", 100));
    QVariantMap wake{{"name", "Studio"}, {"pending", true}, {"online", false}};
    const auto update = [&] { return notice->setProperty("feedback", wake); };
    QVERIFY(update());
    QVERIFY(notice->isVisible() && !close->isVisible());
    QCOMPARE(status->property("text").toString(), "Studio");
    wake["pending"] = false;
    QVERIFY(update());
    QTRY_VERIFY(close->isVisible() && close->width() > 0);
    QVERIFY(status->property("text").toString().contains("Waiting for Studio"));
    QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, QPoint(275, 220));
    QCOMPARE(window->property("rowClicks").toInt(), 0);
    wake["online"] = true;
    QVERIFY(update());
    QCOMPARE(status->property("text").toString(), "Studio is online.");
    wake["inSession"] = true;
    QVERIFY(update());
    QCOMPARE(status->property("text").toString(), "Studio is online and in a session.");
    QTRY_VERIFY(!notice->isVisible());
    QCOMPARE(window->property("dismissals").toInt(), 1);

    // A replacement request must survive the previous confirmation's timeout.
    QVERIFY(update());
    wake = {{"name", "Review"}, {"pending", true}};
    QVERIFY(update());
    QTest::qWait(450);
    QVERIFY(notice->isVisible() && !close->isVisible());
    QCOMPARE(notice->opacity(), 1.0);
    wake["pending"] = false;
    QVERIFY(update());
    QTRY_VERIFY(close->isVisible() && close->width() > 0);
    QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                      close->mapToScene(close->boundingRect().center()).toPoint());
    QTRY_VERIFY(!notice->isVisible());
    QCOMPARE(window->property("dismissals").toInt(), 2);
    QCOMPARE(window->property("rowClicks").toInt(), 0);
    QCOMPARE(warnings.count(), 0);
}

QTEST_MAIN(TestRelayWakeClient)
#include "test_relaywakeclient.moc"
