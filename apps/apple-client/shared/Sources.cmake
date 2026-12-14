# Source membership is explicit so adding a file cannot silently change a pilot.
set(PLANK_APPLE_SHARED "${CMAKE_CURRENT_LIST_DIR}")
include("${CMAKE_CURRENT_LIST_DIR}/../../avp-relay/shared/registration/Sources.cmake")

set(PLANK_APPLE_HEADSET_SOURCES
    "${PLANK_APPLE_SHARED}/Session/PlankSessionFocus.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankDesktopCanvas.swift"
)

set(PLANK_APPLE_PENCIL_SOURCES
    "${PLANK_APPLE_SHARED}/Input/PlankPencilCrypto.c"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilImageCrypto.c"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilImagePeer.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilImageWire.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilModifiers.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilRelayKeys.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilRelayPeer.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilRelayWire.swift"
)

set(PLANK_APPLE_PENCIL_RECEIVER_SOURCES
    "${PLANK_APPLE_SHARED}/Input/PlankPencilImageSession.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilRelayReceiver.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankPencilRelaySettings.swift"
)

set(PLANK_APPLE_CORE_SOURCES
    "${PLANK_APPLE_SHARED}/Input/PlankKeyboardMapping.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankMouseCapture.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankRelayInput.swift"
    "${PLANK_APPLE_SHARED}/Audio/PlankAudioFormat.swift"
    "${PLANK_APPLE_SHARED}/Audio/PlankAudioLevel.swift"
    "${PLANK_APPLE_SHARED}/Audio/PlankAudioOutput.swift"
    "${PLANK_APPLE_SHARED}/Audio/PlankAudioReceiver.swift"
    "${PLANK_APPLE_SHARED}/Authentication/PlankHostTrust.swift"
    "${PLANK_APPLE_SHARED}/Bookmarks/HostBookmark.swift"
    "${PLANK_APPLE_SHARED}/Bookmarks/HostStore.swift"
    "${PLANK_APPLE_SHARED}/Bookmarks/PlankBookmarkDraft.swift"
    "${PLANK_APPLE_SHARED}/Bookmarks/PlankBookmarkStatus.swift"
    "${PLANK_APPLE_SHARED}/Bookmarks/PlankRelayWake.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankControlKeyOwnership.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankInputQueue.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankPencilReferenceImageCodec.swift"
    "${PLANK_APPLE_SHARED}/Networking/PlankHTTPClient.swift"
    "${PLANK_APPLE_SHARED}/Networking/PlankHTTPError.swift"
    "${PLANK_APPLE_SHARED}/Networking/PlankNetwork.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankControlReceiver.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankCoreClient.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankMacHost.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankSessionEngine.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankSessionRecovery.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankSessionStartupDeadline.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankSessionTakeover.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankStreamRequest.swift"
    "${PLANK_APPLE_SHARED}/Session/PlankTopologyDecoder.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankCursor.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankHardwareVideoDecoder.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankLiveBitrate.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankMetalVideoView.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankPresentation.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankTimingCapture.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankVideoDecoderRecovery.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankVideoMetrics.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankVideoProbe.swift"
    "${PLANK_APPLE_SHARED}/Video/PlankVideoSurfaces.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankBookmarkBrowser.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankBookmarkEditor.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankBookmarkFields.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankConnectionProgress.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankCredentialAutoFill.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankHostIdentityPrompt.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankNetworkFields.swift"
    "${PLANK_APPLE_SHARED}/Views/PlankVideoFields.swift"
)

set(PLANK_APPLE_DRAWING_SOURCES
    ${PLANK_REGISTRATION_SOURCES}
    "${PLANK_APPLE_SHARED}/Relay/PlankDrawingHandoff.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayRegistry.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankDrawingIdentityStore.swift"
    "${PLANK_APPLE_SHARED}/../../avp-relay/shared/bluetooth/RelayL2CAPStream.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayApprovalRoutes.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayBluetoothTransport.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayByteTransport.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayConnectionTiming.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayDiscovery.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayEnrollment.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayLiveLink.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayHub.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayPairing.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankRelayWriteQueue.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankTabletAvailability.swift"
    "${PLANK_APPLE_SHARED}/Relay/PlankTabletStatusProbe.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankTabletInputPolicy.swift"
    "${PLANK_APPLE_SHARED}/Input/PlankWacomPreflight.swift"
)

set(PLANK_APPLE_BRIDGE_SOURCES
    "${PLANK_APPLE_SHARED}/Bridge/PlankVideoSamples.cpp"
    "${PLANK_APPLE_SHARED}/Bridge/PlankVisionMeter.cpp"
    "${PLANK_APPLE_SHARED}/Bridge/PlankAddress.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankAudioDecoder.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankAudioRing.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankPencilImageConversion.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankRawHidFrame.c"
    "${PLANK_APPLE_SHARED}/Bridge/PlankTransportBridge.c"
)

# Keep conversion deterministic and optimized even in the Debug recipe.
set_source_files_properties("${PLANK_APPLE_SHARED}/Bridge/PlankPencilImageConversion.c"
    PROPERTIES COMPILE_OPTIONS "-O2;-fno-fast-math;-ffp-contract=off")
