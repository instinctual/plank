// SPDX-License-Identifier: GPL-3.0-or-later
// Real native QUIC + synthetic account/desktop + non-posting Quartz event sink.
#import "native-input.h"
#include "plank_transport_input.h"
#include <unistd.h>
#include <sys/resource.h>

static unsigned checks;
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "failed line %d: %s\n", __LINE__, #x); exit(1); } ++checks; } while (0)
PLANKMacAuthenticationResult PLANKMacVerifyAccountIsolated(
        NSString *name, NSMutableData *password, PLANKMacAccountIdentity *identity) {
    BOOL valid = [name isEqual:@"synthetic"] && password.length == 4 && !memcmp(password.bytes, "test", 4);
    [password resetBytesInRange:NSMakeRange(0, password.length)];
    *identity = (PLANKMacAccountIdentity){123, {1}};
    return valid ? PLANKMacAuthenticationVerified : PLANKMacAuthenticationDenied;
}
static PlankTransportConfig config(uint32_t mode, NSString *token) {
    PlankTransportConfig value = {0};
    value.struct_size = sizeof(value); value.abi_version = PLANK_TRANSPORT_ABI_VERSION;
    value.mode = mode; value.session_token = token.UTF8String;
    value.handshake_timeout_ms = 5000; value.idle_timeout_ms = 10000;
    value.keep_alive_interval_ms = 1000; value.max_udp_payload_size = 1200;
    value.initial_video_bitrate_kbps = 10000;
    return value;
}
// Force a real peer disconnect at a chosen point in the receive/delivery path.
static void dropPeer(PlankTransportNativeEndpoint *client, PlankTransportNativeEndpoint *server) {
    CHECK(plank_transport_native_endpoint_stop(client) == PLANK_TRANSPORT_OK);
    for (unsigned i = 0; i < 300 && plank_transport_native_endpoint_state(server) == PLANK_TRANSPORT_STATE_READY; ++i)
        usleep(10000);
    CHECK(plank_transport_native_endpoint_state(server) == PLANK_TRANSPORT_STATE_FAILED);
}
int main(int argc, const char **argv) {
    if (argc != 4) return 2; // fixture cert/key/fingerprint, no real account
    alarm(60);
    struct rlimit noCore = {0, 0}; CHECK(!setrlimit(RLIMIT_CORE, &noCore));
    @autoreleasepool {
        CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate); CHECK(source != NULL);
        for (unsigned scenario = 0; scenario < 12; ++scenario) {
            __block PLANKMacGraphicalIdentity desktop = {true, 1, {123, {1}}, PLANKMacScopeDesktop};
            PLANKMacAuthenticationSession *sessions = [[PLANKMacAuthenticationSession alloc]
                initWithGraphicalSnapshot:^{ return desktop; }];
            NSData *peer = [NSData dataWithBytes:"test" length:4];
            NSDictionary *challenge = [sessions startForPeer:peer username:@"synthetic"];
            NSString *token = [sessions respondForPeer:peer conversation:challenge[@"conversation_id"]
                password:[NSMutableData dataWithBytes:"test" length:4]][@"session_token"];
            PLANKMacStreamLease *lease = [sessions claimToken:token peer:peer]; CHECK(lease != nil);
            PlankTransportConfig serverConfig = config(PLANK_TRANSPORT_MODE_SERVER, lease.transportToken);
            serverConfig.bind_address = "127.0.0.1:47494";
            serverConfig.certificate_path = argv[1]; serverConfig.private_key_path = argv[2];
            PlankTransportConfig clientConfig = config(PLANK_TRANSPORT_MODE_CLIENT, lease.transportToken);
            clientConfig.remote_address = "127.0.0.1:47494"; clientConfig.server_name = "localhost";
            clientConfig.certificate_sha256 = argv[3];
            PlankTransportNativeEndpoint *server = NULL, *client = NULL;
            CHECK(plank_transport_native_endpoint_create(&serverConfig, &server) == PLANK_TRANSPORT_OK);
            CHECK(plank_transport_native_endpoint_create(&clientConfig, &client) == PLANK_TRANSPORT_OK);
            CHECK(plank_transport_native_endpoint_start(server) == PLANK_TRANSPORT_OK);
            CHECK(plank_transport_native_endpoint_start(client) == PLANK_TRANSPORT_OK);
            CHECK(plank_transport_native_endpoint_wait_ready(client, 5000) == PLANK_TRANSPORT_OK);
            CHECK(plank_transport_native_endpoint_wait_ready(server, 5000) == PLANK_TRANSPORT_OK);
            if (scenario != 1) CHECK([sessions activateStreamLease:lease]);
            PLANKMacInputEvents *events = [[PLANKMacInputEvents alloc] initWithSource:source
                bounds:CGRectMake(-1920, 0, 1920, 1080) pixels:CGSizeMake(3840, 2160)
                initialPosition:CGPointMake(-1920, 0) doubleClickInterval:0.5]; CHECK(events != nil);
            events.keyRepeatTiming = ^PLANKMacKeyRepeatTiming { return (PLANKMacKeyRepeatTiming){0.25, 0.05}; };
            __block unsigned delivered = 0, activity = 0, validityCalls = 0;
            __block BOOL topology = YES, permission = YES;
            PLANKMacNativeInput *input = [[PLANKMacNativeInput alloc] initWithEndpoint:server
                sessions:sessions lease:lease events:events validity:^BOOL {
                    ++validityCalls;
                    // Simulate ownership loss between event construction and
                    // the last bounded delivery check, without a racing thread.
                    if (scenario == 6 && validityCalls == 2) { [sessions revokeAll]; return NO; }
                    if (scenario == 7 && validityCalls == 4) { [sessions revokeAll]; return NO; }
                    if ((scenario == 9 && validityCalls == 2) || (scenario == 10 && validityCalls == 4))
                        dropPeer(client, server);
                    return topology && permission;
                } deliver:^(CGEventRef event, BOOL userActivity) {
                    if (userActivity) ++activity;
                    CHECK(event != NULL); ++delivered; // NEVER CGEventPost
                }]; CHECK(input != nil);
            if (scenario == 0) {
                CHECK([input consumeType:5 payload:[NSData dataWithBytes:"x" length:1]
                    time:1] == PLANKMacInputMalformed);
                uint8_t unsupported[] = {0x80, 0xff, 1, 0, 0};
                CHECK([input consumeType:5 payload:[NSData dataWithBytes:unsupported length:sizeof(unsupported)]
                    time:2] == PLANKMacInputUnsupported);
                CHECK(activity == 0 && delivered == 0);
            }
            uint8_t p[] = {0x80, 0x41, 1, 0, 0}; // normalized A down
            CHECK(plank_transport_native_input_send(client, 5, p, sizeof(p)) == PLANK_TRANSPORT_OK);
            uint8_t type = 0, payload[8192]; size_t size = 0;
            CHECK(plank_transport_native_input_receive(server, &type, payload, sizeof(payload), &size, 3000) == PLANK_TRANSPORT_OK);
            CHECK(type == 5 && size == sizeof(p) && !memcmp(p, payload, size));
            if (scenario == 8 || scenario == 11) dropPeer(client, server);
            if (scenario == 11) permission = NO; // denial still wins over a failed endpoint
            PLANKMacInputResult result = [input consumeType:type payload:[NSData dataWithBytes:payload length:size] time:1000000000];
            if (scenario == 8 || scenario == 9) {
                CHECK(result == PLANKMacInputTransportFailed && delivered == 0);
                CHECK([input repeatAtTime:1250000000] == PLANKMacInputStopped);
                CHECK([input stop] == 0 && activity == 0);
            } else if (scenario == 10) {
                CHECK(result == PLANKMacInputEvent && delivered == 1);
                CHECK([input repeatAtTime:1250000000] == PLANKMacInputTransportFailed);
                CHECK(delivered == 1 && input.nextRepeatTime == 0);
                CHECK([input stop] == 1 && delivered == 2 && activity == 1);
            } else if (scenario == 1 || scenario == 6 || scenario == 11) {
                CHECK(result == PLANKMacInputDenied && delivered == 0);
                if (scenario == 1) CHECK([sessions activateStreamLease:lease]);
                CHECK([input consumeType:type payload:[NSData dataWithBytes:p length:sizeof(p)] time:1000000001] == PLANKMacInputStopped);
                CHECK([input stop] == 0 && [input stop] == 0 && delivered == 0);
                CHECK(activity == 0);
            } else if (scenario == 7) {
                CHECK(result == PLANKMacInputEvent && delivered == 1);
                CHECK([input repeatAtTime:1250000000] == PLANKMacInputDenied);
                CHECK(delivered == 1 && input.nextRepeatTime == 0);
                CHECK([input stop] == 0);
                CHECK(activity == 1);
            } else {
                CHECK(result == PLANKMacInputEvent && delivered == 1);
                CHECK(input.nextRepeatTime == 1250000000);
                CHECK([input repeatAtTime:1250000000] == PLANKMacInputEvent && delivered == 2);
                CHECK(activity == 1); // synthetic repeat is not fresh user activity
                uint8_t pen[32];
                plank_transport_input_encode_pen(pen, 1, 1, 0, 255, 65535, .5, .5, .75, 0, 0);
                CHECK(plank_transport_native_input_send(client, 7, pen, sizeof(pen)) == PLANK_TRANSPORT_OK);
                CHECK(plank_transport_native_input_receive(server, &type, payload, sizeof(payload), &size, 3000) == PLANK_TRANSPORT_OK);
                CHECK(type == 7 && size == sizeof(pen) && !memcmp(payload, pen, size));
                CHECK([input consumeType:type payload:[NSData dataWithBytes:payload length:size] time:1260000000] == PLANKMacInputEvent);
                CHECK(delivered == 4); // pen proximity + tip, through real QUIC
                if (scenario == 0) {
                    // Transport loss does not prevent safe release in the same
                    // authorized desktop. No further input may be delivered.
                    CHECK(plank_transport_native_endpoint_stop(server) == PLANK_TRANSPORT_OK);
                    CHECK([input repeatAtTime:1300000000] == PLANKMacInputDenied);
                    CHECK([input stop] == 3 && delivered == 7); // tip up, proximity exit, key up
                } else {
                    if (scenario == 2) desktop.active = false;
                    if (scenario == 3) desktop.generation++;
                    if (scenario == 4) topology = NO;
                    if (scenario == 5) permission = NO;
                    CHECK([input repeatAtTime:1300000000] == PLANKMacInputDenied);
                    CHECK([input stop] == 0 && delivered == 4);
                    desktop.active = true; topology = YES; permission = YES;
                    CHECK([input consumeType:type payload:[NSData dataWithBytes:p length:sizeof(p)] time:1000000002] == PLANKMacInputStopped);
                }
                CHECK([input stop] == 0);
                CHECK(activity == 3); // key down + pen proximity/tip; no teardown wake
            }
            [sessions revokeAll]; input = nil; events = nil;
            plank_transport_native_endpoint_stop(client); plank_transport_native_endpoint_stop(server);
            plank_transport_native_endpoint_destroy(client); plank_transport_native_endpoint_destroy(server);
        }
        CFRelease(source);
        printf("macos_native_input checks=%u scenarios=12 transport_race=1 posted_events=0\n", checks);
    }
    return 0;
}
