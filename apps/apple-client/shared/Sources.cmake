# Source membership is explicit so adding a file cannot silently change a pilot.
set(PLANK_APPLE_SHARED "${CMAKE_CURRENT_LIST_DIR}")
include("${CMAKE_CURRENT_LIST_DIR}/../../avp-relay/shared/registration/Sources.cmake")

set(PLANK_APPLE_CORE_SOURCES
    "${PLANK_APPLE_SHARED}/Models/HostBookmark.swift"
    "${PLANK_APPLE_SHARED}/Models/PlankAudioFormat.swift"
    "${PLANK_APPLE_SHARED}/Models/PlankAudioLevel.swift"
    "${PLANK_APPLE_SHARED}/Models/PlankDesktopCanvas.swift"
    "${PLANK_APPLE_SHARED}/Models/PlankStreamRequest.swift"
    "${PLANK_APPLE_SHARED}/Models/PlankTopologyDecoder.swift"
    "${PLANK_APPLE_SHARED}/Services/HostDiscovery.swift"
    "${PLANK_APPLE_SHARED}/Services/HostStore.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankAudioReceiver.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankControlReceiver.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankCoreClient.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankHTTPClient.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankHostTrust.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankHardwareVideoDecoder.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankInputQueue.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankLiveBitrate.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankPencilReferenceImageCodec.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankSessionEngine.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankSessionFocus.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankSessionStartupDeadline.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankTimingCapture.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankVideoDecoderRecovery.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankVideoSurfaces.swift"
)

set(PLANK_APPLE_DRAWING_SOURCES
    ${PLANK_REGISTRATION_SOURCES}
    "${PLANK_APPLE_SHARED}/Models/PlankDrawingHandoff.swift"
    "${PLANK_APPLE_SHARED}/Models/PlankRelayRegistry.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankDrawingIdentityStore.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankDrawingL2CAPStream.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankPencilRelayReceiver.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayApprovalRoutes.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayBluetoothTransport.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayByteTransport.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayConnectionTiming.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayEnrollment.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayLiveLink.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayPairing.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankRelayWriteQueue.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankTabletInputPolicy.swift"
    "${PLANK_APPLE_SHARED}/Services/PlankWacomPreflight.swift"
)

set(PLANK_APPLE_BRIDGE_SOURCES
    "${PLANK_APPLE_SHARED}/Bridge/PlankAddress.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankAudioDecoder.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankAudioRing.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankPencilImageConversion.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankRawHidFrame.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankTransportBridge.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankVideoDecoder.c"
)
