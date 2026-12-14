#pragma once

#include "Platform.h"
#include "plank_client_stream.h"
#include "PlatformThreads.h"
#include "Video.h"

// Common globals
extern STREAM_CONFIGURATION StreamConfig;
extern CONNECTION_LISTENER_CALLBACKS ListenerCallbacks;
extern DECODER_RENDERER_CALLBACKS VideoCallbacks;
extern AUDIO_RENDERER_CALLBACKS AudioCallbacks;
extern int NegotiatedVideoFormat;
extern OPUS_MULTISTREAM_CONFIGURATION SessionOpusConfig;
extern uint32_t PlankHostFeatures;

// Client feature flags negotiated by PLANK native setup.
#define ML_FF_LOCAL_CURSOR PLANK_CURSOR_CLIENT_FEATURE_FLAG // Client presents host cursor shapes through its local compositor cursor

// Internal macro for checking the magic byte of the audio configuration value
#define MAGIC_BYTE_FROM_AUDIO_CONFIG(x) ((x) & 0xFF)

int initializeControlStream(void);
int startControlStream(void);
int stopControlStream(void);
void destroyControlStream(void);
void connectionReceivedCompleteFrame(void);

int initializeVideoFrameAssembler(void);
void destroyVideoFrameAssembler(void);
void stopVideoFrameAssembler(void);

int initializeVideoStream(void);
void destroyVideoStream(void);
int startVideoStream(void* rendererContext, int drFlags);
void stopVideoStream(void);

int initializeAudioStream(void);
void destroyAudioStream(void);
int startAudioStream(void* audioContext, int arFlags);
void stopAudioStream(void);

int initializeInputStream(void);
void destroyInputStream(void);
int startInputStream(void);
int stopInputStream(void);
