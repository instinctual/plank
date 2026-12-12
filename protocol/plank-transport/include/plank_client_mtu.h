#ifndef PLANK_CLIENT_MTU_H
#define PLANK_CLIENT_MTU_H

#include <stdbool.h>
#include <stdint.h>
#include <string.h>

// Client launch policy. All payload sizes include QUIC and exclude IP and UDP.
#define PLANK_QUIC_MIN_PAYLOAD 1200
#define PLANK_QUIC_MAX_PAYLOAD 65527
#define PLANK_QUIC_AUTO_PAYLOAD 1452
#define PLANK_QUIC_ZEROTIER_PAYLOAD 1344
#define PLANK_QUIC_IPV4_UDP_OVERHEAD 28
#define PLANK_QUIC_IPV6_UDP_OVERHEAD 48
#define PLANK_QUIC_PATH_MARGIN 20

static inline uint32_t plank_quic_route_overhead(bool ipv6)
{
    return PLANK_QUIC_PATH_MARGIN +
           (ipv6 ? PLANK_QUIC_IPV6_UDP_OVERHEAD : PLANK_QUIC_IPV4_UDP_OVERHEAD);
}

// Zero as input requests automatic selection. Zero as output rejects launch.
// An unknown interface MTU is different from a known unusably small one.
static inline uint16_t plank_quic_udp_payload_for_route(int32_t configured,
                                                       bool zero_tier,
                                                       uint32_t interface_mtu,
                                                       bool ipv6)
{
    if (configured != 0 &&
            (configured < PLANK_QUIC_MIN_PAYLOAD || configured > PLANK_QUIC_MAX_PAYLOAD)) {
        return 0;
    }

    uint32_t limit = PLANK_QUIC_MAX_PAYLOAD;
    if (interface_mtu != 0) {
        const uint32_t overhead = plank_quic_route_overhead(ipv6);
        if (interface_mtu < PLANK_QUIC_MIN_PAYLOAD + overhead) return 0;
        limit = interface_mtu - overhead;
    }
    // Manual overrides may exceed automatic ceilings, never a known link limit.
    if (configured != 0) return (uint32_t)configured <= limit ? (uint16_t)configured : 0;

    const uint16_t ceiling = zero_tier ? PLANK_QUIC_ZEROTIER_PAYLOAD :
            (interface_mtu ? PLANK_QUIC_AUTO_PAYLOAD : PLANK_QUIC_MIN_PAYLOAD);
    return limit < ceiling ? (uint16_t)limit : ceiling;
}

// ZeroTier's ztXXXXXXXX names. A generic VPN interface is not evidence of ZeroTier.
static inline bool plank_is_zerotier_interface(const char *name)
{
    if (!name || strlen(name) != 10 || (name[0] != 'z' && name[0] != 'Z') ||
            (name[1] != 't' && name[1] != 'T')) return false;
    for (int i = 2; i < 10; ++i) {
        const char c = name[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9'))) return false;
    }
    return true;
}

#endif
