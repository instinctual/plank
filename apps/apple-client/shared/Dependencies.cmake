# The three native projects build the same checked-out sources and Cargo.lock.
get_filename_component(PLANK_MANAGED_RELAY_SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}/../../avp-relay" ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../packaging/PlankVersion.cmake")

get_filename_component(PLANK_TRANSPORT_DIR "${CMAKE_CURRENT_LIST_DIR}/../../../protocol/plank-transport" ABSOLUTE)
set(PLANK_RELAY_SOURCE_DIR "${PLANK_MANAGED_RELAY_SOURCE_DIR}/drawing")
set(PLANK_RELAY_PAIRING_DIR "${PLANK_MANAGED_RELAY_SOURCE_DIR}/shared/pairing")

function(plank_link_native_transport consumer triple deployment_variable)
    # Xcode opened from Finder has a different PATH from the setup shell.
    # Keep the configured host tool and its sibling rustc on the build path.
    find_program(PLANK_APPLE_CARGO NAMES cargo REQUIRED NO_CMAKE_FIND_ROOT_PATH)
    get_filename_component(cargo_bin "${PLANK_APPLE_CARGO}" DIRECTORY)
    set(target_dir "${CMAKE_CURRENT_BINARY_DIR}/transport/${CMAKE_OSX_DEPLOYMENT_TARGET}")
    set(archive "${target_dir}/${triple}/release/libplank_transport.a")
    # Cargo tracks Rust sources, local path dependencies and build scripts.
    # Invoke it also when only a source file changes during an incremental build.
    add_custom_target(${consumer}Transport
        COMMAND "${CMAKE_COMMAND}" -E env "CARGO_TARGET_DIR=${target_dir}"
            "${deployment_variable}=${CMAKE_OSX_DEPLOYMENT_TARGET}"
            --modify "PATH=path_list_prepend:${cargo_bin}"
            "${PLANK_APPLE_CARGO}" build --locked --offline --release --target "${triple}"
            --manifest-path "${PLANK_TRANSPORT_DIR}/Cargo.toml"
        WORKING_DIRECTORY "${PLANK_TRANSPORT_DIR}"
        BYPRODUCTS "${archive}" VERBATIM)
    add_dependencies(${consumer} ${consumer}Transport)
    target_include_directories(${consumer} PRIVATE "${PLANK_TRANSPORT_DIR}/include"
        "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../../client/app/streaming/video")
    target_link_libraries(${consumer} PRIVATE "${archive}")
endfunction()

include("${PLANK_MANAGED_RELAY_SOURCE_DIR}/shared/archives/CheckSodium.cmake")

function(plank_link_drawing_client consumer)
    plank_check_sodium("${PLANK_RELAY_SODIUM_PREFIX}")
    add_library(PlankAppleDrawing STATIC)
    foreach(part protocol session noise link client_link client_enrollment)
        target_sources(PlankAppleDrawing PRIVATE "${PLANK_RELAY_SOURCE_DIR}/src/${part}.c")
    endforeach()
    if(CMAKE_SYSTEM_NAME STREQUAL "Darwin")
        target_sources(PlankAppleDrawing PRIVATE "${PLANK_RELAY_SOURCE_DIR}/src/identity.c")
        target_compile_definitions(PlankAppleDrawing PRIVATE _DARWIN_C_SOURCE=1)
    endif()
    target_compile_definitions(PlankAppleDrawing PRIVATE PLTR_SOFTWARE_VERSION="${PLANK_RELEASE_VERSION}")
    target_include_directories(PlankAppleDrawing PUBLIC
        "${PLANK_RELAY_SOURCE_DIR}/src" "${PLANK_RELAY_SODIUM_PREFIX}/include")
    target_link_libraries(PlankAppleDrawing PUBLIC "${PLANK_RELAY_SODIUM_PREFIX}/lib/libsodium.a")
    target_link_libraries(${consumer} PRIVATE PlankAppleDrawing)
endfunction()
