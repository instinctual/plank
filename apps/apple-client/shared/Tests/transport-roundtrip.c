/* Exercise the native Apple bridge with a shipping Host transport on loopback. */
#include "PlankAddress.h"
#include "PlankTransportBridge.h"
#include "plank_transport.h"
#include "plank_transport_control.h"
#include "plank_transport_setup.h"

#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const uint8_t request[] = "{\"fixture\":\"native-apple\"}";
static const uint8_t response[] = "{\"accepted\":true}";

static void *answer_launch(void *argument) {
    PlankTransportNativeEndpoint *host = argument;
    uint8_t packet[PLANK_TRANSPORT_SETUP_MAX_PACKET_SIZE];
    size_t size = 0;
    PlankTransportSetupPacket decoded;
    assert(plank_transport_native_data_receive(host, packet, sizeof(packet), &size, 5000) == PLANK_TRANSPORT_OK);
    assert(plank_transport_setup_decode(packet, size, &decoded) == 0);
    assert(decoded.type == PLANK_TRANSPORT_SETUP_LAUNCH_REQUEST && decoded.flags == 0);
    assert(decoded.payload_size == sizeof(request) - 1);
    assert(memcmp(decoded.payload, request, decoded.payload_size) == 0);
    assert(plank_transport_setup_encode(PLANK_TRANSPORT_SETUP_LAUNCH_RESPONSE, PLANK_TRANSPORT_SETUP_FLAG_RESPONSE,
        PLANK_TRANSPORT_SETUP_STATUS_OK, decoded.request_id, response, sizeof(response) - 1,
        packet, sizeof(packet), &size) == 0);
    assert(plank_transport_native_data_send(host, packet, size) == PLANK_TRANSPORT_OK);
    return NULL;
}

static int polls;
static int32_t cancel_on_third_poll(void) { return ++polls >= 3; }

int main(int argc, char **argv) {
    assert(argc == 5);
    char address[64];
    snprintf(address, sizeof(address), "127.0.0.1:%s", argv[1]);
    char numeric_host[64];
    const uint16_t port = (uint16_t)strtoul(argv[1], NULL, 10);
    PlankVisionRoute route;
    assert(plank_vision_resolve_route("localhost", port, numeric_host, sizeof(numeric_host), &route) == 0);
    const uint16_t payload = plank_vision_quic_payload(0, route);
    assert(payload == PLANK_QUIC_AUTO_PAYLOAD);
    PlankTransportConfig config = {
        .struct_size = sizeof(config), .abi_version = PLANK_TRANSPORT_ABI_VERSION,
        .mode = PLANK_TRANSPORT_MODE_SERVER, .bind_address = address,
        .certificate_path = argv[2], .private_key_path = argv[3],
        .session_token = "native-apple-loopback", .handshake_timeout_ms = 5000,
        .idle_timeout_ms = 10000, .keep_alive_interval_ms = 1000,
        .max_udp_payload_size = payload,
    };
    // No listener yet. Exercise cancellation from inside the handshake loop.
    char cancelled_error[256] = {0};
    assert(plank_vision_transport_connect(numeric_host, port, argv[4], config.session_token,
        payload, 1, cancel_on_third_poll, cancelled_error, sizeof(cancelled_error)) == NULL);
    assert(polls == 3 && strstr(cancelled_error, "cancelled"));
    PlankTransportNativeEndpoint *host = NULL;
    assert(plank_transport_native_endpoint_create(&config, &host) == PLANK_TRANSPORT_OK);
    assert(plank_transport_native_endpoint_start(host) == PLANK_TRANSPORT_OK);
    char error[256] = {0};
    PlankVisionTransport *client = plank_vision_transport_connect(
        numeric_host, port, argv[4], config.session_token, payload, 1, NULL, error, sizeof(error));
    if (client == NULL) fprintf(stderr, "Apple bridge could not connect: %s\n", error);
    assert(client != NULL);
    assert(plank_transport_native_endpoint_wait_ready(host, 5000) == PLANK_TRANSPORT_OK);

    pthread_t responder;
    assert(pthread_create(&responder, NULL, answer_launch, host) == 0);
    uint8_t received[4096];
    size_t size = 0;
    assert(plank_vision_transport_negotiate(client, request, sizeof(request) - 1,
        received, sizeof(received), &size, NULL, error, sizeof(error)) == PLANK_VISION_TRANSPORT_OK);
    assert(pthread_join(responder, NULL) == 0);
    assert(size == sizeof(response) - 1 && memcmp(received, response, size) == 0);

    // The real Host advisory must reach the client without stopping video.
    uint8_t notice[PLANK_TRANSPORT_CONTROL_HEADER_SIZE];
    assert(plank_transport_control_encode(PLANK_TRANSPORT_CONTROL_HOST_DESKTOP_HANDOFF, NULL, 0,
        notice, sizeof(notice), &size) == 0);
    assert(plank_transport_native_data_send(host, notice, size) == PLANK_TRANSPORT_OK);
    PlankVisionCursorEvent event;
    assert(plank_vision_transport_receive_data_event(client, &event, received, sizeof(received),
        &size, 5000) == PLANK_VISION_TRANSPORT_OK);
    assert(event.type == PLANK_VISION_DESKTOP_HANDOFF && size == 0);
    const uint8_t frame_payload[4096] = {0, 0, 1, 0x26, 0x01, 0x80, [4095] = 0x5a};
    PlankTransportNativeVideoFrameInfo frame = {
        .struct_size = sizeof(frame), .codec = PLANK_TRANSPORT_NATIVE_VIDEO_CODEC_HEVC,
        .flags = PLANK_TRANSPORT_NATIVE_VIDEO_FLAG_KEY, .frame_number = 1, .pts = 1500,
    };
    PlankVisionVideoFrame decoded = {0};
    assert(plank_transport_native_video_send(host, &frame, frame_payload, sizeof(frame_payload)) == PLANK_TRANSPORT_OK);
    assert(plank_vision_transport_receive_video(client, &decoded, received, sizeof(received), &size, 5000) ==
           PLANK_VISION_TRANSPORT_OK);
    assert(size == sizeof(frame_payload) && memcmp(received, frame_payload, size) == 0);
    assert(decoded.frame_number == frame.frame_number && decoded.pts_90khz == frame.pts && decoded.codec == frame.codec);
    polls = 0;
    assert(plank_vision_transport_negotiate(client, request, sizeof(request) - 1,
        received, sizeof(received), &size, cancel_on_third_poll, error, sizeof(error)) ==
        PLANK_VISION_TRANSPORT_ERROR);
    assert(polls == 3 && strstr(error, "cancelled"));
    plank_vision_transport_disconnect(client);
    plank_transport_native_endpoint_stop(host);
    plank_transport_native_endpoint_destroy(host);
    puts("Native Apple bridge negotiated a launch and received Host video on loopback.");
    return 0;
}
