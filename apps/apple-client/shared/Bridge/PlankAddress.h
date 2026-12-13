#ifndef PLANK_VISION_ADDRESS_H
#define PLANK_VISION_ADDRESS_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "../../../../protocol/plank-transport/include/plank_client_mtu.h"

typedef struct {
    uint32_t interface_mtu; // Zero when the route could not be measured.
    bool ipv6;
    bool zero_tier;
    bool apple_tunnel;
} PlankVisionRoute;

// A utun interface identifies a tunnel, not its provider. Only classify the
// interface selected by the socket for the actual stream destination.
static inline bool plank_vision_is_apple_tunnel(const char *name) {
    if (!name || strncmp(name, "utun", 4) != 0 || !name[4]) return false;
    for (const char *p = name + 4; *p; ++p) {
        if (*p < '0' || *p > '9') return false;
    }
    return true;
}

static inline uint16_t plank_vision_quic_payload(int32_t configured, PlankVisionRoute route) {
    // Reuse the overlay ceiling for measured Apple tunnels. An unmeasured,
    // unidentified provider retains the conservative unknown-route default.
    const bool overlay = route.zero_tier || (route.apple_tunnel && route.interface_mtu != 0);
    return plank_quic_udp_payload_for_route(configured, overlay, route.interface_mtu, route.ipv6);
}

#ifdef __APPLE__
// Resolve a selected Bonjour service, without making a connection to the Host.
int plank_vision_resolve_service(const char *name, const char *type, const char *domain,
                                 uint32_t interface_index, char *target, size_t capacity,
                                 uint16_t *port, int timeout_ms);
#endif

// Return the numeric host without brackets or port. The transport port is
// assigned later by the authenticated launch response.
int plank_vision_resolve_route(
    const char *host,
    uint16_t port,
    char *numeric_host,
    size_t capacity,
    PlankVisionRoute *route);

// The native transport ABI requires a numeric SocketAddr, while bookmarks may
// contain DNS names. Resolve before constructing the transport endpoint.
int plank_vision_numeric_remote_address(
    const char *host,
    uint16_t port,
    char *address,
    size_t address_capacity);

#endif
