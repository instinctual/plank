#include <QtTest>
#include <QFile>
#include <QSettings>
#include <QTemporaryDir>

#include "plankclientpolicy.h"

class TestPlankClientPolicy : public QObject
{
    Q_OBJECT

private slots:
    void omittedValueIsNotManaged();
    void explicitFalseIsManaged();
    void explicitTrueIsManaged();
    void invalidValueFailsClosed();
    void omittedPortUsesBuiltInDefault();
    void configuredPortIsReturned();
    void invalidPortUsesBuiltInDefault();
    void configuredRelayWakePortIsReturned();
    void invalidRelayWakePortUsesBuiltInDefault();
    void relayWakeDefaultsOff();
    void relayWakeOptIn_data();
    void relayWakeOptIn();
    void rememberUsernameDefaultsOff();
    void rememberUsernameOptIn_data();
    void rememberUsernameOptIn();
    void connectivityDefaultsAndLegacySettings();
    void connectivityChecksAreIndependent();
    void vpnRequiresExplicitTargets();
    void invalidVpnTiming_data();
    void invalidVpnTiming();
    void metricsDefaultsAndValidation();
};

void TestPlankClientPolicy::connectivityDefaultsAndLegacySettings()
{
    using Kind = PlankClientPolicy::ConnectivityCheck::Kind;
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    const PlankClientPolicy policy(path);
    const auto internet = policy.internetCheck();
    QCOMPARE(internet.kind, Kind::Internet);
    QVERIFY(internet.enabled);
    QCOMPARE(internet.hosts, QStringList({"8.8.8.8", "1.1.1.1", "9.9.9.9"}));
    const auto vpn = policy.vpnCheck();
    QCOMPARE(vpn.kind, Kind::Vpn);
    QVERIFY(!vpn.enabled);
    QVERIFY(vpn.hosts.isEmpty());
    QCOMPARE(vpn.intervalMs, 15000);
    QCOMPARE(vpn.timeoutMs, 1000);
    QVERIFY(vpn.error.isEmpty());

    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/internet_check_hosts"), QStringLiteral("192.0.2.1"));
    settings.setValue(QStringLiteral("network/internet_check_interval_seconds"), 30);
    settings.setValue(QStringLiteral("network/internet_check_timeout_ms"), 700);
    settings.sync();
    QCOMPARE(policy.internetCheck().hosts, QStringList({"192.0.2.1"}));
    QCOMPARE(policy.internetCheck().intervalMs, 30000);
    QCOMPARE(policy.internetCheck().timeoutMs, 700);
    QVERIFY(!policy.vpnCheck().enabled);
    QVERIFY(policy.vpnCheck().hosts.isEmpty());
}

void TestPlankClientPolicy::connectivityChecksAreIndependent()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    QFile file(directory.filePath(QStringLiteral("client.conf")));
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("[network]\ninternet_check_hosts = 192.0.2.1, 192.0.2.2\n"
               "internet_check_interval_seconds = 5\ninternet_check_timeout_ms = 100\n"
               "vpn_check_enabled = TRUE\nvpn_check_hosts = \"198.51.100.1, 198.51.100.2\"\n"
               "vpn_check_interval_seconds = 3600\nvpn_check_timeout_ms = 10000\n");
    file.close();
    const PlankClientPolicy policy(file.fileName());
    const auto internet = policy.internetCheck();
    const auto vpn = policy.vpnCheck();
    QVERIFY(internet.enabled && internet.error.isEmpty());
    QCOMPARE(internet.hosts, QStringList({"192.0.2.1", "192.0.2.2"}));
    QCOMPARE(internet.intervalMs, 5000);
    QCOMPARE(internet.timeoutMs, 100);
    QVERIFY(vpn.enabled && vpn.error.isEmpty());
    QCOMPARE(vpn.hosts, QStringList({"198.51.100.1", "198.51.100.2"}));
    QCOMPARE(vpn.intervalMs, 3600000);
    QCOMPARE(vpn.timeoutMs, 10000);

    QSettings settings(file.fileName(), QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/internet_check_enabled"), false);
    settings.sync();
    QVERIFY(!policy.internetCheck().enabled);
    QVERIFY(policy.vpnCheck().enabled);
    QCOMPARE(policy.vpnCheck().hosts, vpn.hosts);
    settings.setValue(QStringLiteral("network/vpn_check_enabled"), QStringLiteral("sometimes"));
    settings.sync();
    QVERIFY(!policy.vpnCheck().enabled);
}

void TestPlankClientPolicy::vpnRequiresExplicitTargets()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    const PlankClientPolicy policy(path);
    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/vpn_check_enabled"), true);
    settings.sync();
    QVERIFY(policy.vpnCheck().enabled);
    QVERIFY(policy.vpnCheck().hosts.isEmpty());
    settings.setValue(QStringLiteral("network/vpn_check_hosts"), QStringLiteral("  "));
    settings.sync();
    QVERIFY(policy.vpnCheck().hosts.isEmpty());
    // The monitor must receive every invalid entry to reject the entire list.
    settings.setValue(QStringLiteral("network/vpn_check_hosts"), QStringLiteral("192.0.2.1, , example.org"));
    settings.sync();
    QCOMPARE(policy.vpnCheck().hosts, QStringList({"192.0.2.1", "", "example.org"}));
}

void TestPlankClientPolicy::invalidVpnTiming_data()
{
    QTest::addColumn<QString>("key");
    QTest::addColumn<QString>("value");
    const QString interval = QStringLiteral("network/vpn_check_interval_seconds");
    const QString timeout = QStringLiteral("network/vpn_check_timeout_ms");
    QTest::newRow("short interval") << interval << QStringLiteral("4");
    QTest::newRow("long interval") << interval << QStringLiteral("3601");
    QTest::newRow("overflow interval") << interval << QStringLiteral("4294967301");
    QTest::newRow("short timeout") << timeout << QStringLiteral("99");
    QTest::newRow("long timeout") << timeout << QStringLiteral("10001");
    QTest::newRow("invalid timeout") << timeout << QStringLiteral("forever");
}

void TestPlankClientPolicy::invalidVpnTiming()
{
    QFETCH(QString, key);
    QFETCH(QString, value);
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    const PlankClientPolicy policy(path);
    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/vpn_check_hosts"), QStringLiteral("192.0.2.1"));
    settings.setValue(key, value);
    settings.sync();
    QVERIFY(!policy.vpnCheck().enabled);
    QVERIFY(policy.vpnCheck().error.isEmpty());
    settings.setValue(QStringLiteral("network/vpn_check_enabled"), true);
    settings.sync();
    QVERIFY(policy.vpnCheck().error.startsWith(QStringLiteral("VPN-check")));
    QVERIFY(policy.internetCheck().error.isEmpty());
}

void TestPlankClientPolicy::metricsDefaultsAndValidation()
{
    QTemporaryDir directory;
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    QVERIFY(!PlankClientPolicy(path).metrics().enabled);
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("metrics/metrics_enabled"), true);
        settings.setValue(QStringLiteral("metrics/metrics_port"), 30002);
        settings.setValue(QStringLiteral("metrics/metrics_interval_seconds"), 5);
    }
    const auto valid = PlankClientPolicy(path).metrics();
    QVERIFY(valid.enabled);
    QCOMPARE(valid.port, quint16(30002));
    QCOMPARE(valid.intervalSeconds, 5U);
    for (const auto& bad : QStringList{"0", "-1", "65536", "1e4", "garbage"}) {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("metrics/metrics_port"), bad);
        settings.sync();
        const auto invalid = PlankClientPolicy(path).metrics();
        QVERIFY(!invalid.enabled);
        QVERIFY(!invalid.error.isEmpty());
    }
    for (int interval : {0, 61}) {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("metrics/metrics_port"), 28991);
        settings.setValue(QStringLiteral("metrics/metrics_interval_seconds"), interval);
        settings.sync();
        QVERIFY(!PlankClientPolicy(path).metrics().enabled);
    }
}

void TestPlankClientPolicy::omittedValueIsNotManaged()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());

    bool value = true;
    const PlankClientPolicy policy(directory.filePath(QStringLiteral("client.conf")));
    QVERIFY(!policy.managedBoolean(QStringLiteral("network/internet_check_enabled"), &value));
    QVERIFY(value);
}

void TestPlankClientPolicy::explicitFalseIsManaged()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/internet_check_enabled"), false);
    }

    bool value = true;
    const PlankClientPolicy policy(path);
    QVERIFY(policy.managedBoolean(QStringLiteral("network/internet_check_enabled"), &value));
    QVERIFY(!value);
}

void TestPlankClientPolicy::explicitTrueIsManaged()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/internet_check_enabled"), true);
    }

    bool value = false;
    const PlankClientPolicy policy(path);
    QVERIFY(policy.managedBoolean(QStringLiteral("network/internet_check_enabled"), &value));
    QVERIFY(value);
}

void TestPlankClientPolicy::invalidValueFailsClosed()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/internet_check_enabled"),
                          QStringLiteral("sometimes"));
    }

    bool value = true;
    const PlankClientPolicy policy(path);
    QVERIFY(policy.managedBoolean(QStringLiteral("network/internet_check_enabled"), &value));
    QVERIFY(!value);
}

void TestPlankClientPolicy::omittedPortUsesBuiltInDefault()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());

    const PlankClientPolicy policy(
                directory.filePath(QStringLiteral("client.conf")));
    QCOMPARE(policy.networkPort(), PlankClientPolicy::BuiltInNetworkPort);
}

void TestPlankClientPolicy::configuredPortIsReturned()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/port"), 31000);
    }

    const PlankClientPolicy policy(path);
    QCOMPARE(policy.networkPort(), quint16(31000));
}

void TestPlankClientPolicy::invalidPortUsesBuiltInDefault()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/port"), 70000);
    }

    const PlankClientPolicy policy(path);
    QCOMPARE(policy.networkPort(), PlankClientPolicy::BuiltInNetworkPort);
}

void TestPlankClientPolicy::configuredRelayWakePortIsReturned()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/relay_wake_port"), 30123);
    }

    const PlankClientPolicy policy(path);
    QCOMPARE(policy.relayWakePort(), quint16(30123));
}

void TestPlankClientPolicy::invalidRelayWakePortUsesBuiltInDefault()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    {
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue(QStringLiteral("network/relay_wake_port"), 22);
    }

    const PlankClientPolicy policy(path);
    QCOMPARE(policy.relayWakePort(), PlankClientPolicy::BuiltInRelayWakePort);
}

void TestPlankClientPolicy::relayWakeDefaultsOff()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    const PlankClientPolicy policy(path);
    QVERIFY(!policy.relayWakeEnabled());
    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/relay_wake_port"), 30123);
    settings.sync();
    QVERIFY(!policy.relayWakeEnabled());
}

void TestPlankClientPolicy::relayWakeOptIn_data()
{
    QTest::addColumn<QString>("configured");
    QTest::addColumn<bool>("enabled");
    QTest::newRow("true") << QStringLiteral("true") << true;
    QTest::newRow("false") << QStringLiteral("false") << false;
    QTest::newRow("empty") << QString() << false;
    QTest::newRow("invalid") << QStringLiteral("sometimes") << false;
    QTest::newRow("numeric") << QStringLiteral("1") << false;
    QTest::newRow("normalized") << QStringLiteral(" TRUE ") << true;
}

void TestPlankClientPolicy::relayWakeOptIn()
{
    QFETCH(QString, configured);
    QFETCH(bool, enabled);
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    const PlankClientPolicy policy(path);
    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/relay_wake_enabled"), configured);
    settings.sync();
    QCOMPARE(policy.relayWakeEnabled(), enabled);
    settings.remove(QStringLiteral("network/relay_wake_enabled"));
    settings.sync();
    QVERIFY(!policy.relayWakeEnabled());
}

void TestPlankClientPolicy::rememberUsernameDefaultsOff()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const PlankClientPolicy policy(directory.filePath(QStringLiteral("missing.conf")));
    QVERIFY(!policy.rememberUsername());
}

void TestPlankClientPolicy::rememberUsernameOptIn_data()
{
    relayWakeOptIn_data();
}

void TestPlankClientPolicy::rememberUsernameOptIn()
{
    QFETCH(QString, configured);
    QFETCH(bool, enabled);
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const QString path = directory.filePath(QStringLiteral("client.conf"));
    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("authentication/remember_username"), configured);
    settings.sync();
    const PlankClientPolicy policy(path);
    QCOMPARE(policy.rememberUsername(), enabled);
    settings.remove(QStringLiteral("authentication/remember_username"));
    settings.sync();
    QVERIFY(!policy.rememberUsername());
}

QTEST_APPLESS_MAIN(TestPlankClientPolicy)
#include "test_plankclientpolicy.moc"
