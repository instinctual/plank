#include <QtTest>
#include <QQmlEngine>
#include <QQmlComponent>
#include <QGuiApplication>
#include <QQuickStyle>
#include <QQuickItem>
#include <QQuickWindow>
#include <QQmlProperty>
#include <QQmlContext>
#include <QFile>
#include <QRegularExpression>
#include "streamingpreferences.h"

static QQuickItem* findVisualItem(QQuickItem* item, const QString& name)
{
    if (item->objectName() == name) return item;
    for (auto* child : item->childItems())
        if (auto* found = findVisualItem(child, name)) return found;
    return nullptr;
}

class FakeManager : public QObject {
    Q_OBJECT
public:
    int sequence = 0;
    Q_INVOKABLE int probeHostPlatform(QString address) { emit requested(address); return ++sequence; }
signals:
    void requested(QString address);
    void hostPlatformDetected(int requestId, QString address, int platform, int displayPolicy);
};
class FakePreferences : public QObject {
    Q_OBJECT
public:
    enum Capture {
        PLANK_CAPTURE_NVFBC_8BIT = StreamingPreferences::PLANK_CAPTURE_NVFBC_8BIT,
        PLANK_CAPTURE_X11_NATIVE10 = StreamingPreferences::PLANK_CAPTURE_X11_NATIVE10,
        PLANK_CAPTURE_SCREENCAPTUREKIT = StreamingPreferences::PLANK_CAPTURE_SCREENCAPTUREKIT
    };
    Q_ENUM(Capture)
    enum Profile {
        PLANK_PROFILE_NVENC_HEVC_10BIT_444 = StreamingPreferences::PLANK_PROFILE_NVENC_HEVC_10BIT_444,
        PLANK_PROFILE_NVENC_H264_8BIT_444 = StreamingPreferences::PLANK_PROFILE_NVENC_H264_8BIT_444,
        PLANK_PROFILE_NVENC_HEVC_8BIT_444 = StreamingPreferences::PLANK_PROFILE_NVENC_HEVC_8BIT_444,
        PLANK_PROFILE_APPLE_HEVC_10BIT_420 = StreamingPreferences::PLANK_PROFILE_APPLE_HEVC_10BIT_420,
        PLANK_PROFILE_APPLE_HEVC_10BIT_444 = StreamingPreferences::PLANK_PROFILE_APPLE_HEVC_10BIT_444
    };
    Q_ENUM(Profile)
};
class HostChoicesTest : public QObject {
    Q_OBJECT
private slots:
    void initTestCase() {
        QQuickStyle::setStyle(QStringLiteral("Material"));
        qmlRegisterUncreatableType<FakePreferences>("StreamingPreferences", 1, 0, "StreamingPreferences", "enums only");
    }

    void bookmarkEncodingProfiles() {
        const QString gui = QString::fromUtf8(qgetenv("PLANK_CLIENT_SOURCE")) + "/app/gui/";
        QQmlEngine engine;
        QQmlComponent component(&engine, QUrl::fromLocalFile(gui + "PlankEncodingProfileBox.qml"));
        QScopedPointer<QObject> box(component.create());
        QVERIFY2(box, qPrintable(component.errorString()));
        QCOMPARE(box->property("count").toInt(), 3);
        QCOMPARE(box->property("currentValue").toInt(), 6);
        QVERIFY(QMetaObject::invokeMethod(box.data(), "selectProfile", Q_ARG(QVariant, QVariant(4))));
        QCOMPARE(box->property("currentValue").toInt(), 4);
        QVERIFY(box->setProperty("captureSource", int(StreamingPreferences::PLANK_CAPTURE_X11_NATIVE10)));
        QCOMPARE(box->property("count").toInt(), 1);
        QCOMPARE(box->property("currentValue").toInt(), 6);
        QVERIFY(!box->property("enabled").toBool());
        QVERIFY(box->setProperty("captureSource", int(StreamingPreferences::PLANK_CAPTURE_SCREENCAPTUREKIT)));
        QCOMPARE(box->property("count").toInt(), 2);
        QVERIFY(box->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(box.data(), "selectProfile", Q_ARG(QVariant, QVariant(8))));
        QCOMPARE(box->property("currentValue").toInt(), 8);
        QVERIFY(box->setProperty("captureSource", int(StreamingPreferences::PLANK_CAPTURE_NVFBC_8BIT)));
        QCOMPARE(box->property("currentValue").toInt(), 6);
    }

    void bookmarkLayoutLabels_data() {
        QTest::addColumn<QString>("filename");
        QTest::addColumn<QString>("choiceId");
        QTest::addColumn<QString>("captureId");
        QTest::newRow("create") << "main.qml" << "addHostLayout" << "addCaptureSource";
        QTest::newRow("edit") << "PcView.qml" << "editHostLayout" << "editCaptureSource";
    }

    void bookmarkLayoutLabels() {
        QFETCH(QString, filename);
        QFETCH(QString, choiceId);
        QFETCH(QString, captureId);
        const QString guiPath = QString::fromUtf8(qgetenv("PLANK_CLIENT_SOURCE")) + "/app/gui/";
        QFile source(guiPath + filename);
        QVERIFY(source.open(QIODevice::ReadOnly));
        // Instantiate the actual Add/Edit policy bindings with controlled discovery results.
        const QRegularExpression dropdown(
                    "PlankHostLayoutBox \\{\\s+id: " + choiceId + "\\b.*?\\n\\s*\\}",
                    QRegularExpression::DotMatchesEverythingOption);
        const auto match = dropdown.match(QString::fromUtf8(source.readAll()));
        QVERIFY(match.hasMatch());
        const QString fixture = QStringLiteral(
                    "import QtQuick\nimport QtQuick.Controls\nimport QtQuick.Layouts\n"
                    "import \".\"\nApplicationWindow { id: fixture; width: 720; height: 180; visible: true; property int captureSource: 0; "
                    "property int policy: -1; property int cachedPolicy: -1; "
                    "property string address: 'host.example.test'; "
                    "property alias choice: %1; "
                    "QtObject { id: addPcDialog; property real availableWidth: 700 }\n"
                    "QtObject { id: %2; property int captureSource: fixture.captureSource; "
                    "property int hostDisplayPolicy: fixture.policy }\n"
                    "QtObject { id: editAddressText; property string text: fixture.address }\n"
                    "QtObject { id: editBookmarkDialog; property real availableWidth: 700; property int hostDisplayPolicy: fixture.cachedPolicy; "
                    "property string originalAddress: 'host.example.test' }\n%3\n}")
                .arg(choiceId, captureId, match.captured());
        QQmlEngine engine;
        QQmlComponent component(&engine);
        component.setData(fixture.toUtf8(), QUrl::fromLocalFile(guiPath + "LayoutLabelTest.qml"));
        QScopedPointer<QObject> root(component.create());
        QVERIFY2(root, qPrintable(component.errorString()));
        auto* window = qobject_cast<QQuickWindow*>(root.data());
        QVERIFY(window && QTest::qWaitForWindowExposed(window));
        auto* choice = root->property("choice").value<QQuickItem*>();
        QVERIFY(choice);
        choice->setWidth(700);
        const auto button = [&](int id) {
            return findVisualItem(choice, QStringLiteral("hostLayoutChoice%1").arg(id));
        };
        const auto select = [&](int id) {
            return QMetaObject::invokeMethod(choice, "selectLayout", Q_ARG(QVariant, QVariant(id)));
        };
        const auto click = [&](QQuickItem* item) {
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                              item->mapToScene(item->boundingRect().center()).toPoint());
        };
        for (int captureSource : {0, 1, 2}) {
            root->setProperty("captureSource", captureSource);
            const QStringList expected = captureSource == 2
                    ? QStringList{"Match client display(s)", "One Mac virtual display"}
                    : QStringList{"Match client displays", "Match Host", "One virtual display",
                                  "Two virtual displays (horizontal)"};
            for (int id = 0; id < expected.size(); ++id) {
                QTRY_VERIFY(button(id) && button(id)->width() > 50);
                QCOMPARE(button(id)->property("text").toString(), expected[id]);
                click(button(id));
                QCOMPARE(choice->property("layoutChoice").toInt(), id);
            }
            QVERIFY(!button(expected.size()));
        }

        root->setProperty("captureSource", 0);
        QCOMPARE(choice->property("layoutChoice").toInt(), 0); // Mac fixed is not Linux physical.
        root->setProperty("policy", 1);
        for (int layout : {0, 1, 2, 3}) {
            QVERIFY(select(layout));
            for (int source : {1, 0}) {
                root->setProperty("captureSource", source);
                QCOMPARE(choice->property("layoutChoice").toInt(), layout);
                QTRY_VERIFY(button(layout) && button(layout)->property("checked").toBool());
            }
        }
        root->setProperty("captureSource", 2);
        QCOMPARE(choice->property("layoutChoice").toInt(), 0);

        for (int captureSource : {0, 1}) {
            root->setProperty("captureSource", captureSource);
            root->setProperty("policy", 1);
            QVERIFY(select(3));
            QTRY_VERIFY(button(3) && button(3)->width() > 50);
            auto* physical = button(1);
            QVERIFY(physical && physical->isEnabled());
            const auto lastBounds = button(3)->mapRectToScene(button(3)->boundingRect());
            root->setProperty("policy", 0);
            QCOMPARE(button(1), physical);
            QVERIFY(!physical->isEnabled() && !physical->property("checked").toBool());
            QCOMPARE(button(3)->mapRectToScene(button(3)->boundingRect()), lastBounds);
            click(physical);
            QCOMPARE(choice->property("layoutChoice").toInt(), 3);
            auto* tile = physical->parentItem();
            QTest::mouseMove(window, physical->mapToScene(physical->boundingRect().center()).toPoint());
            QTRY_VERIFY(QQmlProperty(tile, "ToolTip.visible", qmlContext(tile)).read().toBool());
            QCOMPARE(QQmlProperty(tile, "ToolTip.text", qmlContext(tile)).read().toString(),
                     QStringLiteral("This Host is configured for virtual displays."));
            for (int saved : {0, 2, 3}) {
                QVERIFY(select(saved));
                QCOMPARE(choice->property("layoutChoice").toInt(), saved);
                QVERIFY(button(saved)->property("checked").toBool());
            }
            QVERIFY(select(1)); // An old physical bookmark opens on Match Client.
            QCOMPARE(choice->property("layoutChoice").toInt(), 0);
            root->setProperty("policy", 1);
            click(physical);
            QCOMPARE(choice->property("layoutChoice").toInt(), 1);
            root->setProperty("policy", 0); // Host changed while the draft was open.
            QCOMPARE(choice->property("layoutChoice").toInt(), 0);
            root->setProperty("policy", 1);
            QCOMPARE(choice->property("layoutChoice").toInt(), 0);
        }

        root->setProperty("policy", -1);
        root->setProperty("cachedPolicy", 0);
        QCOMPARE(button(1)->isEnabled(), filename != "PcView.qml");
        root->setProperty("address", "other.example.test");
        QVERIFY(button(1)->isEnabled());
        root->setProperty("address", "host.example.test");
        root->setProperty("policy", 1);
        QVERIFY(button(1)->isEnabled());
        root->setProperty("captureSource", 2);
        root->setProperty("policy", 0);
        QVERIFY(select(1)); // Mac fixed display uses the same numeric ID.
        QVERIFY(button(1)->isEnabled());
        QCOMPARE(button(1)->property("text").toString(), QStringLiteral("One Mac virtual display"));
        QCOMPARE(choice->property("layoutChoice").toInt(), 1);
        QVERIFY(!button(2));
    }

    void filtersAndIgnoresStaleReplies() {
        FakeManager manager;
        qmlRegisterSingletonInstance("ComputerManager", 1, 0, "ComputerManager", &manager);
        QQmlEngine engine;
        QQmlComponent component(&engine, QUrl::fromLocalFile(QString::fromUtf8(qgetenv("PLANK_CLIENT_SOURCE")) + "/app/gui/PlankCaptureSourceBox.qml"));
        QScopedPointer<QObject> box(component.create());
        QVERIFY2(box, qPrintable(component.errorString()));
        QCOMPARE(box->property("count").toInt(), 3);
        box->setProperty("hostAddress", "mac.test");
        box->setProperty("probingEnabled", true);
        QTRY_COMPARE(manager.sequence, 1);
        emit manager.hostPlatformDetected(1, "mac.test", 2, -1);
        QCOMPARE(box->property("count").toInt(), 1);
        QCOMPARE(box->property("captureSource").toInt(), 2);
        QCOMPARE(box->property("currentText").toString(), QStringLiteral("ScreenCaptureKit — macOS"));
        box->setProperty("hostAddress", "linux.test");
        QCOMPARE(box->property("count").toInt(), 3);
        emit manager.hostPlatformDetected(1, "mac.test", 2, 0);
        QCOMPARE(box->property("count").toInt(), 3);
        QCOMPARE(box->property("hostDisplayPolicy").toInt(), -1);
        QTRY_COMPARE(manager.sequence, 2);
        emit manager.hostPlatformDetected(2, "linux.test", 1, 0);
        QCOMPARE(box->property("hostDisplayPolicy").toInt(), 0);
        QCOMPARE(box->property("count").toInt(), 2);
        QCOMPARE(box->property("captureSource").toInt(), 0);
        box->setProperty("currentIndex", 1);
        QCOMPARE(box->property("captureSource").toInt(), 1);
        QCOMPARE(box->property("currentText").toString(), QStringLiteral("Native X11 — 10-bit source"));
        box->setProperty("hostAddress", "offline.test");
        QCOMPARE(box->property("hostDisplayPolicy").toInt(), -1);
        QTRY_COMPARE(manager.sequence, 3);
        emit manager.hostPlatformDetected(3, "offline.test", 0, -1);
        QCOMPARE(box->property("count").toInt(), 3);
        QCOMPARE(box->property("captureSource").toInt(), 1);
        box->setProperty("probingEnabled", false);
        emit manager.hostPlatformDetected(3, "offline.test", 2, 0);
        QCOMPARE(box->property("count").toInt(), 3);
        QCOMPARE(box->property("hostDisplayPolicy").toInt(), -1);
    }
};
QTEST_MAIN(HostChoicesTest)
#include "test_hostchoices.moc"
