#include "PlankAddress.h"

#include <arpa/inet.h>
#include <net/if.h>
#include <ifaddrs.h>
#include <netdb.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#ifdef __APPLE__
#include <sys/sockio.h>
#include <dns_sd.h>
#include <poll.h>

struct resolved_service {
    char *target;
    size_t capacity;
    uint16_t port;
};

static void resolved(DNSServiceRef ref, DNSServiceFlags flags, uint32_t interface_index,
                     DNSServiceErrorType error, const char *full_name, const char *host,
                     uint16_t port, uint16_t txt_length, const unsigned char *txt, void *context) {
    (void)ref; (void)flags; (void)interface_index; (void)full_name; (void)txt_length; (void)txt;
    struct resolved_service *service = context;
    if (error || !host || !port) return;
    size_t length = strlen(host);
    if (length && host[length - 1] == '.') --length;
    if (!length || length >= service->capacity) return;
    memcpy(service->target, host, length);
    service->target[length] = 0;
    service->port = ntohs(port);
}

int plank_vision_resolve_service(const char *name, const char *type, const char *domain,
                                 uint32_t interface_index, char *target, size_t capacity,
                                 uint16_t *port, int timeout_ms) {
    if (!name || !type || !domain || !target || !capacity || !port || timeout_ms <= 0) return -1;
    struct resolved_service service = {target, capacity, 0};
    DNSServiceRef ref = NULL;
    if (DNSServiceResolve(&ref, 0, interface_index, name, type, domain, resolved, &service)) return -1;
    struct pollfd fd = {.fd = DNSServiceRefSockFD(ref), .events = POLLIN};
    if (fd.fd >= 0 && poll(&fd, 1, timeout_ms) == 1 && (fd.revents & POLLIN)) {
        DNSServiceProcessResult(ref);
    }
    DNSServiceRefDeallocate(ref);
    if (!service.port) return -1;
    *port = service.port;
    return 0;
}

#endif
#include <unistd.h>

static bool same_address(const struct sockaddr *a, const struct sockaddr *b) {
    if (!a || a->sa_family != b->sa_family) return false;
    if (a->sa_family == AF_INET) {
        return ((const struct sockaddr_in *)a)->sin_addr.s_addr ==
               ((const struct sockaddr_in *)b)->sin_addr.s_addr;
    }
    if (a->sa_family != AF_INET6) return false;
    const struct sockaddr_in6 *left = (const struct sockaddr_in6 *)a;
    const struct sockaddr_in6 *right = (const struct sockaddr_in6 *)b;
    return left->sin6_scope_id == right->sin6_scope_id &&
           IN6_ARE_ADDR_EQUAL(&left->sin6_addr, &right->sin6_addr);
}

static void read_interface(int fd, const struct sockaddr *local, PlankVisionRoute *route) {
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) != 0) return;
    const char *name = NULL;
    for (const struct ifaddrs *it = interfaces; it; it = it->ifa_next) {
        if (!(it->ifa_flags & IFF_UP) || !same_address(it->ifa_addr, local)) continue;
        // Do not guess if multiple links own the same source address.
        if (name && strcmp(name, it->ifa_name) != 0) {
            name = NULL;
            break;
        }
        name = it->ifa_name;
    }
    struct ifreq request = {0};
    if (name && strlen(name) < sizeof(request.ifr_name)) {
        route->zero_tier = plank_is_zerotier_interface(name) || strncasecmp(name, "ZeroTier", 8) == 0;
        route->apple_tunnel = plank_vision_is_apple_tunnel(name);
#ifdef __APPLE__
        // Use the link metadata from this same interface snapshot if available.
        for (const struct ifaddrs *it = interfaces; it; it = it->ifa_next) {
            if (it->ifa_addr && it->ifa_addr->sa_family == AF_LINK && it->ifa_data &&
                    strcmp(it->ifa_name, name) == 0) {
                route->interface_mtu = ((const struct if_data *)it->ifa_data)->ifi_mtu;
                break;
            }
        }
#endif
        memcpy(request.ifr_name, name, strlen(name) + 1);
        if (!route->interface_mtu && ioctl(fd, SIOCGIFMTU, &request) == 0 && request.ifr_mtu > 0) {
            route->interface_mtu = (uint32_t)request.ifr_mtu;
        }
    }
    freeifaddrs(interfaces);
}

// Ask the kernel which source address it would use. No datagram is sent.
// A failed inspection leaves the MTU unknown, independent of DNS success.
static void inspect_route(const struct addrinfo *entry, PlankVisionRoute *route) {
    route->ipv6 = entry->ai_family == AF_INET6;
    int fd = socket(entry->ai_family, SOCK_DGRAM, 0);
    if (fd < 0) return;
    struct sockaddr_storage local = {0};
    socklen_t size = sizeof(local);
    if (connect(fd, entry->ai_addr, entry->ai_addrlen) == 0 &&
            getsockname(fd, (struct sockaddr *)&local, &size) == 0) {
        read_interface(fd, (const struct sockaddr *)&local, route);
    }
    close(fd);
}

int plank_vision_resolve_route(
    const char *host, uint16_t port, char *numeric_host, size_t capacity, PlankVisionRoute *route) {
    if (route) *route = (PlankVisionRoute){0};
    if (!numeric_host || !capacity) return -1;
    numeric_host[0] = '\0';
    if (!host || !host[0] || !port) return -1;

    struct addrinfo hints = {0};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    hints.ai_flags = AI_NUMERICSERV;
    char service[6];
    snprintf(service, sizeof(service), "%u", (unsigned)port);
    struct addrinfo *resolved = NULL;
    if (getaddrinfo(host, service, &hints, &resolved) != 0) return -1;

    // Prefer IPv4 for the Linux Host, preserving numeric IPv6 and scope IDs.
    int result = -1;
    for (int pass = 0; pass < 2 && result != 0; ++pass) {
        const int family = pass == 0 ? AF_INET : AF_INET6;
        for (const struct addrinfo *entry = resolved; entry; entry = entry->ai_next) {
            if (entry->ai_family != family) continue;

            char ip[INET6_ADDRSTRLEN];
            unsigned scope = 0;
            if (family == AF_INET) {
                const struct sockaddr_in *addr = (const struct sockaddr_in *)entry->ai_addr;
                if (!inet_ntop(family, &addr->sin_addr, ip, sizeof(ip))) continue;
            } else {
                const struct sockaddr_in6 *addr = (const struct sockaddr_in6 *)entry->ai_addr;
                if (!inet_ntop(family, &addr->sin6_addr, ip, sizeof(ip))) continue;
                scope = addr->sin6_scope_id;
            }
            const int written = scope ? snprintf(numeric_host, capacity, "%s%%%u", ip, scope) :
                                        snprintf(numeric_host, capacity, "%s", ip);
            if (written <= 0 || (size_t)written >= capacity) continue;
            if (route) inspect_route(entry, route);
            result = 0;
            break;
        }
    }
    freeaddrinfo(resolved);
    if (result != 0) numeric_host[0] = '\0';
    return result;
}

int plank_vision_numeric_remote_address(
    const char *host, uint16_t port, char *address, size_t address_capacity) {
    if (!address || !address_capacity) return -1;
    address[0] = '\0';
    char numeric[INET6_ADDRSTRLEN + 11];
    if (plank_vision_resolve_route(host, port, numeric, sizeof(numeric), NULL) != 0) return -1;
    const char *format = strchr(numeric, ':') ? "[%s]:%u" : "%s:%u";
    const int written = snprintf(address, address_capacity, format, numeric, (unsigned)port);
    if (written > 0 && (size_t)written < address_capacity) return 0;
    address[0] = '\0';
    return -1;
}
