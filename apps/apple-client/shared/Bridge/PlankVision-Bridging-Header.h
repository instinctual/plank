#ifndef PLANK_VISION_BRIDGING_HEADER_H
#define PLANK_VISION_BRIDGING_HEADER_H

#if defined(PLANK_PENCIL_RELAY)
#include "PlankPencilCrypto.h"
#include "PlankPencilImageCrypto.h"
#endif
#include "PlankAddress.h"
#include "PlankTransportBridge.h"
#include "PlankAudioDecoder.h"
#include "PlankAudioRing.h"
#include "PlankRawHidFrame.h"
#include "PlankPencilImageConversion.h"
#if defined(PLANK_VISION_VIDEO_SAMPLES)
#include "PlankVideoSamples.h"
#include "PlankVisionMeter.h"
#endif

#if defined(PLANK_TABLET_RELAY)
#include "client_link.h"
#include "client_pair.h"
#include "client_enrollment.h"
#include "noise.h"
#include "protocol.h"
#endif

#endif
