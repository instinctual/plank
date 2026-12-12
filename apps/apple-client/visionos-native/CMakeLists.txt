cmake_minimum_required(VERSION 3.30)

project(PlankVision LANGUAGES Swift C)
include(../shared/Dependencies.cmake)

set(CMAKE_Swift_LANGUAGE_VERSION 6)
set(PLANK_VISION_BUILD_NUMBER "1" CACHE STRING "Monotonically increasing TestFlight build number")
set(PLANK_VISION_VERSION "0.1.0" CACHE STRING "TestFlight marketing version")
set(PLANK_VISION_TEAM_ID "" CACHE STRING "Signing team; empty for public unsigned builds")
set(PLANK_VISION_BUNDLE_ID "la.instinctual.PLANK.Client.Vision" CACHE STRING "Team-owned application identifier")
set(PLANK_BUILD_BRANCH "local" CACHE STRING "Source branch shown in the pilot")
if(NOT PLANK_VISION_BUILD_NUMBER MATCHES "^[1-9][0-9]*([.][0-9]+)?([.][0-9]+)?$")
    message(FATAL_ERROR "PLANK_VISION_BUILD_NUMBER must be a numeric Apple build version")
endif()
if(NOT PLANK_VISION_VERSION MATCHES "^[0-9]+[.][0-9]+[.][0-9]+$")
    message(FATAL_ERROR "PLANK_VISION_VERSION must have three numeric components")
endif()

include(../shared/Sources.cmake)

add_executable(PlankVision MACOSX_BUNDLE
    ${PLANK_APPLE_BRIDGE_SOURCES}
    ${PLANK_APPLE_CORE_SOURCES}
    Sources/PlankVisionApp.swift
    Sources/PlankVisionNetwork.swift
    Sources/PlankWindowSize.swift
    ../shared/Input/PlankControlKeyOwnership.swift
    ${PLANK_APPLE_SHARED}/Services/PlankAudioOutput.swift
    ${PLANK_APPLE_SHARED}/Services/PlankMouseCapture.swift
    Sources/Views/AddHostView.swift
    Sources/Views/HostBrowserView.swift
    Sources/Views/HostDetailView.swift
    Sources/Views/PlankDesktopWindow.swift
    Sources/Views/PlankSessionControls.swift
    Sources/Views/PlankMetalVideoView.swift
    Sources/Views/KeyboardCapture.swift
    Sources/Views/RemoteInputSurface.swift
    Sources/Views/RemoteDesktopView.swift
    Sources/Views/SettingsView.swift
    PrivacyInfo.xcprivacy
)
# Keep the bounded pixel conversion optimized in the normal Debug recipe.
# Other application sources retain their existing build configuration.
set_source_files_properties(${PLANK_APPLE_SHARED}/Bridge/PlankPencilImageConversion.c PROPERTIES
    COMPILE_OPTIONS "-O2;-fno-fast-math;-ffp-contract=off")
set_source_files_properties(PrivacyInfo.xcprivacy PROPERTIES MACOSX_PACKAGE_LOCATION "Resources")

# visionOS requires a layered app icon. Render the existing PLANK artwork into
# separate opaque and transparent layers so the archive is self-contained.
set(PLANK_VISION_ASSETS "${CMAKE_CURRENT_BINARY_DIR}/generated/Assets.xcassets")
file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/Assets.xcassets/" DESTINATION "${PLANK_VISION_ASSETS}")
execute_process(COMMAND xcrun --sdk macosx swift
    "${CMAKE_CURRENT_SOURCE_DIR}/Branding/render-vision-icon.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Branding/plank-logo.png"
    "${PLANK_VISION_ASSETS}"
    COMMAND_ERROR_IS_FATAL ANY)
set_source_files_properties("${PLANK_VISION_ASSETS}" PROPERTIES MACOSX_PACKAGE_LOCATION "Resources")
target_sources(PlankVision PRIVATE "${PLANK_VISION_ASSETS}")

if(CMAKE_OSX_SYSROOT MATCHES "xrsimulator")
    set(rust_target "aarch64-apple-visionos-sim")
else()
    set(rust_target "aarch64-apple-visionos")
endif()
plank_link_native_transport(PlankVision "${rust_target}" XROS_DEPLOYMENT_TARGET)
target_link_libraries(PlankVision PRIVATE
    "-framework Security" "-framework SystemConfiguration" "-framework GameController")
target_compile_definitions(PlankVision PRIVATE PLANK_NATIVE_TRANSPORT=1)

set(PLANK_RELAY_SODIUM_PREFIX "" CACHE PATH "Path to the target-built libsodium prefix")
if(PLANK_RELAY_SODIUM_PREFIX)
    if(NOT EXISTS "${PLANK_RELAY_SOURCE_DIR}/src/link.c" OR
       NOT EXISTS "${PLANK_RELAY_SODIUM_PREFIX}/lib/libsodium.a" OR
       NOT EXISTS "${PLANK_RELAY_SODIUM_PREFIX}/include/sodium.h")
        message(FATAL_ERROR "Tablet Relay source and visionOS libsodium are required together")
    endif()
    plank_link_drawing_client(PlankVision)
    target_compile_definitions(PlankVision PRIVATE PLANK_TABLET_RELAY=1)
    target_compile_options(PlankVision PRIVATE
        "$<$<COMPILE_LANGUAGE:Swift>:-DPLANK_TABLET_RELAY>")
    target_compile_definitions(PlankVision PRIVATE PLANK_PENCIL_RELAY=1)
    target_compile_options(PlankVision PRIVATE "$<$<COMPILE_LANGUAGE:Swift>:-DPLANK_PENCIL_RELAY_RECEIVER>")
    target_include_directories(PlankVision PRIVATE ../shared/Input)
    target_sources(PlankVision PRIVATE
        ${PLANK_APPLE_DRAWING_SOURCES}
        ../shared/Input/PlankPencilCrypto.c
        ../shared/Input/PlankPencilImageCrypto.c
        ../shared/Input/PlankPencilImageWire.swift
        ../shared/Input/PlankPencilImagePeer.swift
        ../shared/Input/PlankPencilImageSession.swift
        ../shared/Input/PlankPencilRelayWire.swift
        ../shared/Input/PlankPencilModifiers.swift
        ../shared/Input/PlankPencilRelayKeys.swift
        ../shared/Input/PlankPencilRelayPeer.swift
        Sources/Views/PlankPencilRelaySettings.swift
        Sources/Views/PlankRelayRegistrationSheet.swift)
endif()

# Host audio is decoded with xiph libopus, matching the desktop Client's
# multistream decoder and packet-loss concealment. Build the pinned,
# checksum-verified release with scripts/build-visionos-opus.sh.
set(PLANK_OPUS_DIR "" CACHE PATH "Path to the visionOS libopus installation")
if(PLANK_OPUS_DIR)
    if(NOT EXISTS "${PLANK_OPUS_DIR}/lib/libopus.a" OR
       NOT EXISTS "${PLANK_OPUS_DIR}/include/opus/opus_multistream.h")
        message(FATAL_ERROR "PLANK_OPUS_DIR does not contain libopus")
    endif()
    target_include_directories(PlankVision PRIVATE "${PLANK_OPUS_DIR}/include/opus")
    target_link_libraries(PlankVision PRIVATE "${PLANK_OPUS_DIR}/lib/libopus.a")
    target_compile_definitions(PlankVision PRIVATE PLANK_OPUS_AUDIO=1)
endif()
target_link_libraries(PlankVision PRIVATE "-framework AVFAudio" "-framework CoreBluetooth")
target_link_libraries(PlankVision PRIVATE "-framework CoreGraphics" "-framework ImageIO" "-framework UniformTypeIdentifiers")

set(PLANK_FFMPEG_DIR "" CACHE PATH "Path to the visionOS FFmpeg installation")
if(PLANK_FFMPEG_DIR)
    target_include_directories(PlankVision PRIVATE "${PLANK_FFMPEG_DIR}/include")
    target_link_libraries(PlankVision PRIVATE
        "${PLANK_FFMPEG_DIR}/lib/libavcodec.a"
        "${PLANK_FFMPEG_DIR}/lib/libswscale.a"
        "${PLANK_FFMPEG_DIR}/lib/libswresample.a"
        "${PLANK_FFMPEG_DIR}/lib/libavutil.a"
        "-framework AudioToolbox"
        "-framework VideoToolbox"
        "-framework CoreFoundation"
        "-framework CoreMedia"
        "-framework CoreVideo"
        "-lz"
        "-liconv"
    )
endif()

set_target_properties(PlankVision PROPERTIES
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist"
    XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS "${CMAKE_CURRENT_SOURCE_DIR}/PlankVision.entitlements"
    XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER "${PLANK_APPLE_SHARED}/Bridge/PlankVision-Bridging-Header.h"
    XCODE_ATTRIBUTE_CODE_SIGN_STYLE "Automatic"
    XCODE_ATTRIBUTE_DEVELOPMENT_TEAM "${PLANK_VISION_TEAM_ID}"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${PLANK_VISION_BUNDLE_ID}"
    XCODE_ATTRIBUTE_PLANK_BUILD_BRANCH "${PLANK_BUILD_BRANCH}"
    XCODE_ATTRIBUTE_PRODUCT_NAME "PLANK"
    XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE "NO"
    XCODE_ATTRIBUTE_INFOPLIST_KEY_UIApplicationSceneManifest_Generation "YES"
    XCODE_ATTRIBUTE_MARKETING_VERSION "${PLANK_VISION_VERSION}"
    XCODE_ATTRIBUTE_CURRENT_PROJECT_VERSION "${PLANK_VISION_BUILD_NUMBER}"
    XCODE_ATTRIBUTE_SKIP_INSTALL "NO"
    XCODE_ATTRIBUTE_INSTALL_PATH "/Applications"
    XCODE_ATTRIBUTE_DEBUG_INFORMATION_FORMAT "dwarf-with-dsym"
    XCODE_ATTRIBUTE_GCC_GENERATE_DEBUGGING_SYMBOLS "YES"
    XCODE_ATTRIBUTE_SWIFT_STRICT_CONCURRENCY "complete"
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "7"
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME "AppIcon"
    XCODE_GENERATE_SCHEME TRUE
)
