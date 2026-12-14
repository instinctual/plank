#include "client_stream_internal.h"
#include <stdatomic.h>

static int stage = STAGE_NONE;
static ConnListenerConnectionTerminated originalTerminationCallback;
static atomic_bool alreadyTerminated = true;
static bool NativeSessionConfigurationPending;
static PLANK_NATIVE_SESSION_CONFIGURATION NativeSessionConfiguration;
static uint32_t ActiveServiceFlags;

// Common globals
STREAM_CONFIGURATION StreamConfig;
CONNECTION_LISTENER_CALLBACKS ListenerCallbacks;
DECODER_RENDERER_CALLBACKS VideoCallbacks;
AUDIO_RENDERER_CALLBACKS AudioCallbacks;
int NegotiatedVideoFormat;
OPUS_MULTISTREAM_CONFIGURATION SessionOpusConfig;
uint32_t PlankHostFeatures;

// Connection stages
static const char* stageNames[STAGE_MAX] = {
    "none",
    "platform initialization",
    "audio stream initialization",
    "session negotiation",
    "control stream initialization",
    "video stream initialization",
    "input stream initialization",
    "control stream establishment",
    "video stream establishment",
    "audio stream establishment",
    "input stream establishment"
};

// Get the name of the current stage based on its number
const char* LiGetStageName(int stage) {
    return stage >= 0 && stage < STAGE_MAX ? stageNames[stage] : "unknown";
}

int LiSetPlankNativeSessionConfiguration(
    const PLANK_NATIVE_SESSION_CONFIGURATION* configuration) {
    if (stage != STAGE_NONE) {
        return -1;
    }
    // A rejected replacement must not leave an older launch consumable.
    NativeSessionConfigurationPending = false;
    memset(&NativeSessionConfiguration, 0, sizeof(NativeSessionConfiguration));
    if (configuration == NULL ||
            configuration->structSize != sizeof(*configuration) ||
            configuration->sessionPort == 0 ||
            configuration->sessionPort > UINT16_MAX ||
            configuration->negotiatedVideoFormat == 0 ||
            (configuration->serviceFlags & ~PLANK_NATIVE_SERVICE_MASK) != 0 ||
            ((configuration->serviceFlags & PLANK_NATIVE_SERVICE_LOCAL_CURSOR) != 0) !=
                ((configuration->hostFeatureFlags & LI_FF_LOCAL_CURSOR) != 0) ||
            configuration->referenceFrameInvalidationSupported > 1) {
        return -1;
    }
    if (configuration->serviceFlags & PLANK_NATIVE_SERVICE_AUDIO) {
        if (configuration->audioPacketDurationMs == 0 ||
            configuration->audioPacketDurationMs > 120 ||
            configuration->opusConfiguration.sampleRate != 48000 ||
            configuration->opusConfiguration.channelCount <= 0 ||
            configuration->opusConfiguration.channelCount >
                AUDIO_CONFIGURATION_MAX_CHANNEL_COUNT ||
            configuration->opusConfiguration.streams <= 0 ||
            configuration->opusConfiguration.streams >
                configuration->opusConfiguration.channelCount ||
            configuration->opusConfiguration.coupledStreams < 0 ||
            configuration->opusConfiguration.coupledStreams >
                configuration->opusConfiguration.streams ||
            configuration->opusConfiguration.streams +
                configuration->opusConfiguration.coupledStreams !=
                configuration->opusConfiguration.channelCount) {
            return -1;
        }
        for (int i = 0; i < configuration->opusConfiguration.channelCount; i++) {
            if (configuration->opusConfiguration.mapping[i] >=
                    configuration->opusConfiguration.channelCount) {
                return -1;
            }
        }
    }
    else if (configuration->audioPacketDurationMs != 0 ||
             configuration->opusConfiguration.sampleRate != 0 ||
             configuration->opusConfiguration.channelCount != 0 ||
             configuration->opusConfiguration.streams != 0 ||
             configuration->opusConfiguration.coupledStreams != 0) {
        return -1;
    }
    NativeSessionConfiguration = *configuration;
    NativeSessionConfigurationPending = true;
    return 0;
}

// Interrupt a pending connection attempt. This interruption happens asynchronously
// so it is not safe to start another connection before LiStartConnection() returns.
void LiInterruptConnection(void) {
    // Signal anyone waiting on the global interrupted flag
    atomic_store(&alreadyTerminated, true);
}

uint32_t LiGetPlankNativeServiceFlags(void) {
    return ActiveServiceFlags;
}

// Advance only after success. A partial startup therefore releases precisely
// the resources acquired by this session, in reverse order.
static int startStage(int next, void* videoContext, int videoFlags, void* audioContext, int audioFlags) {
    switch (next) {
    case STAGE_PLATFORM_INIT: return initializePlatform();
    case STAGE_AUDIO_STREAM_INIT:
        return (ActiveServiceFlags & PLANK_NATIVE_SERVICE_AUDIO) ? initializeAudioStream() : 0;
    case STAGE_SESSION_NEGOTIATION:
        // QUIC is already connected. No second DNS lookup or socket probe.
        SessionOpusConfig = NativeSessionConfiguration.opusConfiguration;
        SessionOpusConfig.samplesPerFrame = 48 * (int)NativeSessionConfiguration.audioPacketDurationMs;
        return 0;
    case STAGE_CONTROL_STREAM_INIT: return initializeControlStream();
    case STAGE_VIDEO_STREAM_INIT: return initializeVideoStream();
    case STAGE_INPUT_STREAM_INIT:
        return (ActiveServiceFlags & PLANK_NATIVE_SERVICE_INPUT) ? initializeInputStream() : 0;
    case STAGE_CONTROL_STREAM_START: return startControlStream();
    case STAGE_VIDEO_STREAM_START: return startVideoStream(videoContext, videoFlags);
    case STAGE_AUDIO_STREAM_START:
        return (ActiveServiceFlags & PLANK_NATIVE_SERVICE_AUDIO) ? startAudioStream(audioContext, audioFlags) : 0;
    case STAGE_INPUT_STREAM_START:
        return (ActiveServiceFlags & PLANK_NATIVE_SERVICE_INPUT) ? startInputStream() : 0;
    default: return -1;
    }
}

void LiStopConnection(void) {
    LiInterruptConnection();
    while (stage != STAGE_NONE) {
        switch (stage) {
        case STAGE_INPUT_STREAM_START:
            if (ActiveServiceFlags & PLANK_NATIVE_SERVICE_INPUT) stopInputStream();
            break;
        case STAGE_AUDIO_STREAM_START:
            if (ActiveServiceFlags & PLANK_NATIVE_SERVICE_AUDIO) stopAudioStream();
            break;
        case STAGE_VIDEO_STREAM_START: stopVideoStream(); break;
        case STAGE_CONTROL_STREAM_START: stopControlStream(); break;
        case STAGE_INPUT_STREAM_INIT:
            if (ActiveServiceFlags & PLANK_NATIVE_SERVICE_INPUT) destroyInputStream();
            break;
        case STAGE_VIDEO_STREAM_INIT: destroyVideoStream(); break;
        case STAGE_CONTROL_STREAM_INIT: destroyControlStream(); break;
        case STAGE_SESSION_NEGOTIATION: break;
        case STAGE_AUDIO_STREAM_INIT:
            if (ActiveServiceFlags & PLANK_NATIVE_SERVICE_AUDIO) destroyAudioStream();
            break;
        case STAGE_PLATFORM_INIT: cleanupPlatform(); break;
        default: LC_ASSERT(false); break;
        }
        --stage;
    }
    ActiveServiceFlags = 0;
}

// Notify on the producer thread. Owners enqueue recovery/teardown on their
// session worker; they must not join media workers from this callback. All
// producers are joined by LiStopConnection(), so callbacks cannot outlive the
// session or leak into a replacement connection. No detached callback thread.
static void ClInternalConnectionTerminated(int errorCode)
{
    if (!atomic_exchange(&alreadyTerminated, true) && originalTerminationCallback) {
        originalTerminationCallback(errorCode);
    }
}

// Starts the connection to the streaming machine
int LiStartConnection(int serverCodecModeSupport, const STREAM_CONFIGURATION* streamConfig,
    const CONNECTION_LISTENER_CALLBACKS* clCallbacks, const DECODER_RENDERER_CALLBACKS* drCallbacks,
    const AUDIO_RENDERER_CALLBACKS* arCallbacks, void* renderContext, int drFlags,
    void* audioContext, int arFlags) {
    int err;

    if (!NativeSessionConfigurationPending) {
        Limelog("PLANK native session configuration is required\n");
        return -1;
    }
    ActiveServiceFlags = NativeSessionConfiguration.serviceFlags;

    // Never write defaults into callback tables shared by future connections.
    ListenerCallbacks = clCallbacks ? *clCallbacks : (CONNECTION_LISTENER_CALLBACKS){0};
    originalTerminationCallback = ListenerCallbacks.connectionTerminated;
    ListenerCallbacks.connectionTerminated = ClInternalConnectionTerminated;
    VideoCallbacks = drCallbacks ? *drCallbacks : (DECODER_RENDERER_CALLBACKS){0};
    AudioCallbacks = arCallbacks ? *arCallbacks : (AUDIO_RENDERER_CALLBACKS){0};
    if (!serverCodecModeSupport || !streamConfig) {
        Limelog("Missing negotiated Host codec modes or stream settings\n");
        err = -1;
        goto Cleanup;
    }

    NegotiatedVideoFormat = (int)NativeSessionConfiguration.negotiatedVideoFormat;
    PlankHostFeatures = NativeSessionConfiguration.hostFeatureFlags;
    memcpy(&StreamConfig, streamConfig, sizeof(StreamConfig));

    Limelog("Native QUIC session negotiation is complete\n");

    alreadyTerminated = false;

    // Validate the audio configuration
    if ((ActiveServiceFlags & PLANK_NATIVE_SERVICE_AUDIO) &&
            (MAGIC_BYTE_FROM_AUDIO_CONFIG(StreamConfig.audioConfiguration) != 0xCA ||
             CHANNEL_COUNT_FROM_AUDIO_CONFIGURATION(StreamConfig.audioConfiguration) > AUDIO_CONFIGURATION_MAX_CHANNEL_COUNT)) {
        Limelog("Invalid audio configuration specified\n");
        err = -1;
        goto Cleanup;
    }

    // Height must not be odd or NVENC will fail to initialize
    if (StreamConfig.height & 0x1) {
        Limelog("Encoder height must not be odd. Rounding %d to %d\n",
                StreamConfig.height,
                StreamConfig.height & ~0x1);
        StreamConfig.height = StreamConfig.height & ~0x1;
    }

    // Dimensions over 8192 aren't supported at all (even on Turing)
    if (StreamConfig.width > 8192 || StreamConfig.height > 8192) {
        Limelog("WARNING: Streaming at resolutions above 8K will likely fail! Trying anyway!\n");
    }

    for (int next = STAGE_PLATFORM_INIT; next < STAGE_MAX; ++next) {
        if (ListenerCallbacks.stageStarting) ListenerCallbacks.stageStarting(next);
        err = startStage(next, renderContext, drFlags, audioContext, arFlags);
        if (err) {
            Limelog("Failed during %s: %d\n", LiGetStageName(next), err);
            if (ListenerCallbacks.stageFailed) ListenerCallbacks.stageFailed(next, err);
            goto Cleanup;
        }
        stage = next;
        if (ListenerCallbacks.stageComplete) ListenerCallbacks.stageComplete(stage);
    }
    if (ListenerCallbacks.connectionStarted) ListenerCallbacks.connectionStarted();

Cleanup:
    NativeSessionConfigurationPending = false;
    memset(&NativeSessionConfiguration, 0, sizeof(NativeSessionConfiguration));
    if (err != 0) {
        // Undo any work we've done here before failing
        LiStopConnection();
    }
    return err;
}
