cmake_minimum_required(VERSION 3.30)
project(PlankIPad LANGUAGES Swift C)
include(../shared/Dependencies.cmake)
if(NOT CMAKE_SYSTEM_NAME STREQUAL "iOS")
    message(FATAL_ERROR "Use an iOS device or simulator SDK")
endif()
set(CMAKE_Swift_LANGUAGE_VERSION 6)
set(PLANK_IPAD_BUILD_NUMBER "47" CACHE STRING "Separate iPad pilot build")
set(PLANK_IPAD_VERSION "0.1.0" CACHE STRING "iPad pilot marketing version")
set(PLANK_IPAD_BUNDLE_ID "com.instinctual.plank.ipadpilot" CACHE STRING "iPad pilot application identifier")
set(PLANK_BUILD_BRANCH "local" CACHE STRING "Source branch shown in the pilot")
set(VISION "${CMAKE_CURRENT_SOURCE_DIR}/../visionos-native")
foreach(required PLANK_FFMPEG_DIR PLANK_OPUS_DIR PLANK_RELAY_SODIUM_PREFIX)
    if(NOT ${required})
        message(FATAL_ERROR "${required} is required; use scripts/apple-native/build.py")
    endif()
endforeach()
include(../shared/Sources.cmake)
add_executable(PlankIPad MACOSX_BUNDLE
    ${PLANK_APPLE_CORE_SOURCES} ${PLANK_APPLE_DRAWING_SOURCES}
    ${PLANK_APPLE_BRIDGE_SOURCES}
    ${PLANK_APPLE_SHARED}/Services/PlankAudioOutput.swift
    ${VISION}/Sources/Views/PlankMetalVideoView.swift
    Sources/PlankIPadApp.swift Sources/PlankIPadInput.swift
    Sources/PlankIPadInputPolicy.swift Sources/PlankIPadVideo.swift
    Sources/PlankIPadKeys.swift Sources/PlankIPadKeyboardViewport.swift ${VISION}/PrivacyInfo.xcprivacy)
set_source_files_properties(${PLANK_APPLE_SHARED}/Bridge/PlankPencilImageConversion.c PROPERTIES
    COMPILE_OPTIONS "-O2;-fno-fast-math;-ffp-contract=off")
target_sources(PlankIPad PRIVATE Sources/PlankIPadDisplayOptions.swift Sources/PlankIPadPencilPolicy.swift
    Sources/PlankIPadPencilRelay.swift Sources/PlankIPadPencilPadSettings.swift Sources/PlankIPadPencilImage.swift
    Sources/PlankIPadCustomControls.swift Sources/PlankIPadCustomControlModel.swift
    Sources/PlankIPadControlContactPolicy.swift Sources/PlankIPadControlAppearance.swift
    Sources/PlankIPadWorkingSurface.swift Sources/PlankIPadZoom.swift Sources/PlankIPadZoomControls.swift
    Sources/PlankIPadZoomNavigatorPlacement.swift
    ../shared/Input/PlankControlKeyOwnership.swift ../shared/Input/PlankPencilModifiers.swift
    ../shared/Input/PlankPencilRelayWire.swift
    ../shared/Input/PlankPencilRelayKeys.swift
    ../shared/Input/PlankPencilRelayPeer.swift
    ../shared/Input/PlankPencilCrypto.c
    ../shared/Input/PlankPencilImageCrypto.c
    ../shared/Input/PlankPencilImageWire.swift
    ../shared/Input/PlankPencilImagePeer.swift)
target_include_directories(PlankIPad PRIVATE ../shared/Input)
target_compile_definitions(PlankIPad PRIVATE PLANK_PENCIL_RELAY=1)
set_source_files_properties(${VISION}/PrivacyInfo.xcprivacy PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
if(CMAKE_OSX_SYSROOT MATCHES "iphonesimulator")
    set(rust_target "aarch64-apple-ios-sim")
else()
    set(rust_target "aarch64-apple-ios")
endif()
plank_link_native_transport(PlankIPad "${rust_target}" IPHONEOS_DEPLOYMENT_TARGET)
plank_link_drawing_client(PlankIPad)
target_include_directories(PlankIPad PRIVATE
    ${PLANK_FFMPEG_DIR}/include ${PLANK_OPUS_DIR}/include/opus)
target_compile_definitions(PlankIPad PRIVATE PLANK_NATIVE_TRANSPORT=1 PLANK_TABLET_RELAY=1 PLANK_OPUS_AUDIO=1)
target_compile_options(PlankIPad PRIVATE "$<$<COMPILE_LANGUAGE:Swift>:-DPLANK_TABLET_RELAY>")
target_link_libraries(PlankIPad PRIVATE
    ${PLANK_OPUS_DIR}/lib/libopus.a
    ${PLANK_FFMPEG_DIR}/lib/libavcodec.a ${PLANK_FFMPEG_DIR}/lib/libavutil.a
    ${PLANK_FFMPEG_DIR}/lib/libswscale.a ${PLANK_FFMPEG_DIR}/lib/libswresample.a
    "-framework UIKit" "-framework SwiftUI" "-framework Metal" "-framework QuartzCore"
    "-framework Security" "-framework SystemConfiguration" "-framework GameController"
    "-framework AVFAudio" "-framework CoreAudio" "-framework CoreBluetooth"
    "-framework AudioToolbox" "-framework VideoToolbox" "-framework CoreFoundation"
    "-framework CoreMedia" "-framework CoreVideo" "-framework CoreGraphics"
    "-framework ImageIO" "-framework UniformTypeIdentifiers" -lz -liconv)
set_target_properties(PlankIPad PROPERTIES
    MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in
    XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER ${PLANK_APPLE_SHARED}/Bridge/PlankVision-Bridging-Header.h
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER ${PLANK_IPAD_BUNDLE_ID}
    XCODE_ATTRIBUTE_PRODUCT_NAME "PLANK iPad Pilot"
    XCODE_ATTRIBUTE_PRODUCT_MODULE_NAME PlankIPad
    XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE NO
    XCODE_ATTRIBUTE_MARKETING_VERSION ${PLANK_IPAD_VERSION}
    XCODE_ATTRIBUTE_CURRENT_PROJECT_VERSION ${PLANK_IPAD_BUILD_NUMBER}
    XCODE_ATTRIBUTE_PLANK_BUILD_BRANCH ${PLANK_BUILD_BRANCH}
    XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO
    XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED NO
    XCODE_ATTRIBUTE_SKIP_INSTALL NO
    XCODE_ATTRIBUTE_INSTALL_PATH "/Applications"
    XCODE_ATTRIBUTE_DEBUG_INFORMATION_FORMAT "dwarf-with-dsym"
    XCODE_ATTRIBUTE_GCC_GENERATE_DEBUGGING_SYMBOLS YES
    XCODE_ATTRIBUTE_SWIFT_STRICT_CONCURRENCY complete
    XCODE_ATTRIBUTE_SWIFT_VERSION 6.0
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "2")
