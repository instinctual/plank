#pragma once

#include "../../../../protocol/plank-transport/include/plank_client_mtu.h"

#include <QString>
#include <QtGlobal>

namespace PlankNetwork
{

// ZeroTier carries an inner IPv4/UDP/QUIC packet inside a physical UDP
// payload capped at 1432 bytes on the qualified path. A 1344-byte QUIC UDP
// payload remains below that boundary for both normal and extended ZeroTier
// frames while yielding a 1280-byte KyProto video RaptorQ symbol. This is an
// automatic ceiling, not permission to exceed a smaller interface MTU.
constexpr quint16 ZeroTierPhysicalUdpPayloadLimit = 1432;
constexpr quint16 ZeroTierExtendedFrameOverhead = 51;
constexpr quint16 InnerIpv4UdpOverhead = PLANK_QUIC_IPV4_UDP_OVERHEAD;
constexpr quint16 MinimumQuicUdpPayloadMtu = PLANK_QUIC_MIN_PAYLOAD;
constexpr quint16 MaximumQuicUdpPayloadMtu = PLANK_QUIC_MAX_PAYLOAD;
constexpr quint16 ZeroTierQuicUdpPayloadMtu = PLANK_QUIC_ZEROTIER_PAYLOAD;
constexpr quint16 ConservativeQuicDatagramOverhead = 38;
constexpr quint16 KyProtoVideoFecHeaderSize = 26;
constexpr quint16 ZeroTierQuicApplicationDatagramSize =
        ZeroTierQuicUdpPayloadMtu - ConservativeQuicDatagramOverhead;
constexpr quint16 ZeroTierRaptorQVideoSymbolSize =
        ZeroTierQuicApplicationDatagramSize - KyProtoVideoFecHeaderSize;

static_assert(ZeroTierQuicUdpPayloadMtu + InnerIpv4UdpOverhead +
                  ZeroTierExtendedFrameOverhead <= ZeroTierPhysicalUdpPayloadLimit,
              "ZeroTier QUIC packets must not require overlay fragmentation");
static_assert(ZeroTierRaptorQVideoSymbolSize == 1280,
              "The qualified ZeroTier path must retain 1280-byte RaptorQ symbols");

inline quint16 quicUdpPayloadMtuForRoute(int configuredMtu,
                                         bool isZeroTier,
                                         quint32 interfaceMtu = 0,
                                         bool isIpv6 = false)
{
    return plank_quic_udp_payload_for_route(configuredMtu, isZeroTier, interfaceMtu, isIpv6);
}

inline bool isZeroTierInterface(const QString& interfaceName,
                                const QString& humanReadableName)
{
    return humanReadableName.startsWith(QStringLiteral("ZeroTier"), Qt::CaseInsensitive) ||
            plank_is_zerotier_interface(interfaceName.toLatin1().constData());
}

}
