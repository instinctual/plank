cmake_minimum_required(VERSION 3.30)
set(CMAKE_Swift_LANGUAGE_VERSION 6)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OSX_DEPLOYMENT_TARGET "26.7" CACHE STRING "Minimum macOS version")
project(PlankMac LANGUAGES Swift C CXX)
include(../shared/Dependencies.cmake)
set(PLANK_APPLE_BUILD_NUMBER "31" CACHE STRING "Native Apple pilot build")
set(PLANK_BUILD_BRANCH "local" CACHE STRING "Source branch shown in the pilot")
set(PLANK_FFMPEG_DIR "" CACHE PATH "Target-built FFmpeg prefix")
set(PLANK_OPUS_DIR "" CACHE PATH "Pinned libopus 1.6.1 prefix")
set(PLANK_RELAY_SODIUM_PREFIX "" CACHE PATH "Target-built libsodium prefix")
set(VISION "${CMAKE_CURRENT_SOURCE_DIR}/../visionos-native")
foreach(required PLANK_FFMPEG_DIR PLANK_OPUS_DIR PLANK_RELAY_SODIUM_PREFIX)
    if(NOT ${required})
        message(FATAL_ERROR "${required} is required; use the pinned native-client build inputs")
    endif()
endforeach()
include(../shared/Sources.cmake)
add_executable(PlankMac MACOSX_BUNDLE
    ${PLANK_APPLE_CORE_SOURCES} ${PLANK_APPLE_DRAWING_SOURCES}
    ${PLANK_APPLE_BRIDGE_SOURCES}
    ${PLANK_APPLE_SHARED}/Services/PlankMouseCapture.swift
    Sources/PlankMacApp.swift
    Sources/PlankMacBrowser.swift
    Sources/PlankMacDesktop.swift
    Sources/PlankMacVideoView.swift
    Sources/PlankMacInput.swift
    Sources/PlankMacCursorOverlay.swift
    Sources/PlankMacWindowPresentation.swift
    Sources/PlankMacLocalControls.swift
    Sources/PlankMacDisplayGeometry.swift
    Sources/PlankMacSessionWindows.swift
    Sources/PlankMacInputPolicy.swift
    Sources/PlankMacTabletSource.swift
    Sources/PlankMacWacomSession.swift
    Bridge/PlankMacWacom.cpp
    Bridge/PlankMacRelayPermissions.c
    Bridge/PlankMacRelay.cpp
    Sources/PlankMacRelayHost.swift
    Sources/PlankMacRelayUSBInventory.swift
    ../app/streaming/input/macrawwacom.cpp
    Sources/PlankMacAudioOutput.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilCrypto.c
    ${PLANK_APPLE_SHARED}/Input/PlankPencilImageCrypto.c
    ${PLANK_APPLE_SHARED}/Input/PlankPencilImageWire.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilImagePeer.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilImageSession.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilRelayWire.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilModifiers.swift
    ${PLANK_APPLE_SHARED}/Input/PlankControlKeyOwnership.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilRelayKeys.swift
    ${PLANK_APPLE_SHARED}/Input/PlankPencilRelayPeer.swift
    ${VISION}/Sources/Views/PlankPencilRelaySettings.swift
    ${VISION}/PrivacyInfo.xcprivacy)
set_source_files_properties(${PLANK_APPLE_SHARED}/Bridge/PlankPencilImageConversion.c PROPERTIES
    COMPILE_OPTIONS "-O2;-fno-fast-math;-ffp-contract=off")
set_source_files_properties(${VISION}/PrivacyInfo.xcprivacy PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
set(mac_icon "${CMAKE_CURRENT_BINARY_DIR}/branding/PlankMac.icns")
execute_process(COMMAND xcrun --sdk macosx swift
    "${CMAKE_CURRENT_SOURCE_DIR}/Branding/render-mac-icon.swift"
    "${VISION}/Branding/plank-logo.png" "${mac_icon}" COMMAND_ERROR_IS_FATAL ANY)
set_source_files_properties(${mac_icon} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
target_sources(PlankMac PRIVATE ${mac_icon})
set(rust_target "aarch64-apple-darwin")
plank_link_native_transport(PlankMac "${rust_target}" MACOSX_DEPLOYMENT_TARGET)
plank_link_drawing_client(PlankMac)
# Setup has its own wire protocol and symbol namespace.
add_library(PlankMacSetupCrypto STATIC Bridge/PlankMacSetup.c
    "${PLANK_RELAY_PAIRING_DIR}/cpace.c" "${PLANK_RELAY_PAIRING_DIR}/confirm.c"
    "${PLANK_RELAY_PAIRING_DIR}/pair_budget.c")
foreach(part ble_lab protocol session link noise identity pairing pair_wire)
    target_sources(PlankMacSetupCrypto PRIVATE ${PLANK_MANAGED_RELAY_SOURCE_DIR}/src/${part}.c)
endforeach()
target_compile_definitions(PlankMacSetupCrypto PRIVATE _DARWIN_C_SOURCE=1 PLTR_SOFTWARE_VERSION="mac-relay-0.1.0")
target_compile_options(PlankMacSetupCrypto PRIVATE -include ${CMAKE_CURRENT_SOURCE_DIR}/Bridge/PlankMacSetupNamespace.h)
target_include_directories(PlankMacSetupCrypto PRIVATE ${PLANK_MANAGED_RELAY_SOURCE_DIR}/src
    ${PLANK_RELAY_PAIRING_DIR} ${CMAKE_CURRENT_SOURCE_DIR}/Bridge ${PLANK_RELAY_SODIUM_PREFIX}/include)
target_link_libraries(PlankMacSetupCrypto PUBLIC ${PLANK_RELAY_SODIUM_PREFIX}/lib/libsodium.a)
target_include_directories(PlankMac PRIVATE
    ${PLANK_APPLE_SHARED}/Input
    ${PLANK_APPLE_SHARED}/Bridge ${CMAKE_CURRENT_SOURCE_DIR}/Bridge
    ${CMAKE_CURRENT_SOURCE_DIR}/../app/streaming/input
    ${CMAKE_CURRENT_SOURCE_DIR}/../../../protocol/plank-transport/include
    ${CMAKE_CURRENT_SOURCE_DIR}/../../client/app/streaming/input
    ${PLANK_FFMPEG_DIR}/include ${PLANK_OPUS_DIR}/include/opus)
target_compile_definitions(PlankMac PRIVATE PLANK_NATIVE_TRANSPORT=1 PLANK_TABLET_RELAY=1 PLANK_OPUS_AUDIO=1 PLANK_NATIVE_MAC_WACOM=1 PLANK_PENCIL_RELAY=1)
target_compile_options(PlankMac PRIVATE "$<$<COMPILE_LANGUAGE:Swift>:-DPLANK_TABLET_RELAY;-DPLANK_NATIVE_MAC_WACOM;-DPLANK_PENCIL_RELAY_RECEIVER>")
target_link_libraries(PlankMac PRIVATE PlankMacSetupCrypto
    ${PLANK_OPUS_DIR}/lib/libopus.a
    ${PLANK_FFMPEG_DIR}/lib/libavcodec.dylib ${PLANK_FFMPEG_DIR}/lib/libavutil.dylib
    ${PLANK_FFMPEG_DIR}/lib/libswscale.dylib ${PLANK_FFMPEG_DIR}/lib/libswresample.dylib
    "-framework AppKit" "-framework Metal" "-framework QuartzCore"
    "-framework Security" "-framework SystemConfiguration" "-framework GameController"
    "-framework AVFAudio" "-framework CoreAudio" "-framework CoreBluetooth"
    "-framework AudioToolbox" "-framework VideoToolbox" "-framework CoreFoundation"
    "-framework IOKit" "-framework CoreMedia" "-framework CoreVideo"
    "-framework CoreGraphics" "-framework ImageIO" "-framework UniformTypeIdentifiers" -lz -liconv)
set_target_properties(PlankMac PROPERTIES
    MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_SOURCE_DIR}/Info.plist
    XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER ${CMAKE_CURRENT_SOURCE_DIR}/Bridge/PlankMac-Bridging-Header.h
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER la.instinctual.PLANK.NativeMac
    XCODE_ATTRIBUTE_PRODUCT_NAME "PLANK Native Pilot"
    XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE NO
    XCODE_ATTRIBUTE_MARKETING_VERSION 0.1.0
    XCODE_ATTRIBUTE_CURRENT_PROJECT_VERSION ${PLANK_APPLE_BUILD_NUMBER}
    XCODE_ATTRIBUTE_PLANK_BUILD_BRANCH ${PLANK_BUILD_BRANCH}
    XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO
    XCODE_ATTRIBUTE_SWIFT_STRICT_CONCURRENCY complete
    XCODE_ATTRIBUTE_SWIFT_VERSION 6.0)
