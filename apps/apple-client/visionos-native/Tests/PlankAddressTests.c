#include "PlankAddress.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    char address[128];
    PlankVisionRoute route;
    assert(plank_vision_resolve_route("localhost", 28989, address, sizeof(address), &route) == 0);
    assert(strcmp(address, "127.0.0.1") == 0);
    assert(!route.ipv6 && !route.zero_tier && !route.apple_tunnel && route.interface_mtu >= 1500);
    assert(plank_vision_quic_payload(0, route) == 1452);
    assert(plank_vision_resolve_route("::1", 28989, address, sizeof(address), &route) == 0);
    assert(strcmp(address, "::1") == 0);
    assert(route.ipv6 && !route.zero_tier && route.interface_mtu >= 1500);
    assert(plank_vision_resolve_route("localhost", 0, address, sizeof(address), &route) != 0);
    assert(!address[0] && !route.ipv6 && !route.zero_tier && !route.interface_mtu);
    assert(plank_vision_resolve_route("127.0.0.1", 28989, address, 4, &route) != 0);
    assert(!address[0] && !route.interface_mtu);
    assert(plank_is_zerotier_interface("zt0123ABcd"));
    assert(!plank_is_zerotier_interface("utun0"));
    assert(!plank_is_zerotier_interface("ztinvalid-"));
    assert(plank_vision_is_apple_tunnel("utun0"));
    assert(plank_vision_is_apple_tunnel("utun123"));
    assert(!plank_vision_is_apple_tunnel("en0"));
    assert(!plank_vision_is_apple_tunnel("utun"));
    assert(!plank_vision_is_apple_tunnel("utun7a"));
    assert(!plank_vision_is_apple_tunnel("zt0123ABcd"));
    assert(!plank_vision_is_apple_tunnel(NULL));
    route = (PlankVisionRoute){ .interface_mtu = 2800, .apple_tunnel = true };
    assert(plank_vision_quic_payload(0, route) == 1344);
    route.interface_mtu = 1310;
    assert(plank_vision_quic_payload(0, route) == 1262);
    assert(plank_vision_quic_payload(1344, route) == 0);
    route.interface_mtu = 1500;
    assert(plank_vision_quic_payload(0, route) == 1344);
    assert(plank_vision_quic_payload(1400, route) == 1400);
    route.apple_tunnel = false;
    assert(plank_vision_quic_payload(0, route) == 1452);

    assert(plank_vision_numeric_remote_address(
        "127.0.0.1", 28989, address, sizeof(address)) == 0);
    assert(strcmp(address, "127.0.0.1:28989") == 0);

    assert(plank_vision_numeric_remote_address(
        "localhost", 28989, address, sizeof(address)) == 0);
    assert(strcmp(address, "127.0.0.1:28989") == 0);

    assert(plank_vision_numeric_remote_address(
        "::1", 28989, address, sizeof(address)) == 0);
    assert(strcmp(address, "[::1]:28989") == 0);

    assert(plank_vision_numeric_remote_address(
        "", 28989, address, sizeof(address)) != 0);
    assert(plank_vision_numeric_remote_address(
        "localhost", 28989, address, 8) != 0);
    assert(address[0] == '\0');

    puts("Plank address resolution passed");
    return 0;
}
