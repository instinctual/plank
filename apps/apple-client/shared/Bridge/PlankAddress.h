#ifndef PLANK_VISION_ADDRESS_H
#define PLANK_VISION_ADDRESS_H

#include <stddef.h>
#include <stdint.h>
#include "../../../../protocol/plank-transport/include/plank_client_mtu.h"

typedef struct {
    uint32_t interface_mtu; // Zero when the route could not be measured.
    bool ipv6;
    bool zero_tier;
} PlankVisionRoute;

#ifdef __APPLE__
// Resolve a selected Bonjour service, without making a connection to the Host.
int plank_vision_resolve_service(const char *name, const char *type, const char *domain,
                                 uint32_t interface_index, char *target, size_t capacity,
                                 uint16_t *port);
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
