# The three native projects build the same checked-out sources and Cargo.lock.
get_filename_component(PLANK_MANAGED_RELAY_SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}/../../avp-relay" ABSOLUTE)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${PLANK_MANAGED_RELAY_SOURCE_DIR}/VERSION")
file(STRINGS "${PLANK_MANAGED_RELAY_SOURCE_DIR}/VERSION" PLANK_NATIVE_DEFAULT_VERSION)
if(NOT PLANK_NATIVE_DEFAULT_VERSION MATCHES "^[0-9]+[.][0-9]+[.][0-9]+$")
    message(FATAL_ERROR "The native Client version must have three numeric components")
endif()

get_filename_component(PLANK_TRANSPORT_DIR "${CMAKE_CURRENT_LIST_DIR}/../../../protocol/plank-transport" ABSOLUTE)
set(PLANK_RELAY_SOURCE_DIR "${PLANK_MANAGED_RELAY_SOURCE_DIR}/drawing")
set(PLANK_RELAY_PAIRING_DIR "${PLANK_MANAGED_RELAY_SOURCE_DIR}/shared/pairing")

function(plank_link_native_transport consumer triple deployment_variable)
    set(target_dir "${CMAKE_CURRENT_BINARY_DIR}/transport/${CMAKE_OSX_DEPLOYMENT_TARGET}")
    set(archive "${target_dir}/${triple}/release/libplank_transport.a")
    # Cargo tracks Rust sources, local path dependencies and build scripts.
    # Invoke it also when only a source file changes during an incremental build.
    add_custom_target(${consumer}Transport
        COMMAND "${CMAKE_COMMAND}" -E env "CARGO_TARGET_DIR=${target_dir}"
            "${deployment_variable}=${CMAKE_OSX_DEPLOYMENT_TARGET}"
            cargo build --locked --offline --release --target "${triple}"
            --manifest-path "${PLANK_TRANSPORT_DIR}/Cargo.toml"
        WORKING_DIRECTORY "${PLANK_TRANSPORT_DIR}"
        BYPRODUCTS "${archive}" VERBATIM)
    add_dependencies(${consumer} ${consumer}Transport)
    target_include_directories(${consumer} PRIVATE "${PLANK_TRANSPORT_DIR}/include")
    target_link_libraries(${consumer} PRIVATE "${archive}")
endfunction()

function(plank_link_drawing_client consumer)
    add_library(PlankAppleDrawing STATIC "${PLANK_RELAY_PAIRING_DIR}/cpace.c" "${PLANK_RELAY_PAIRING_DIR}/confirm.c")
    foreach(part protocol session noise link client_link client_pair client_enrollment)
        target_sources(PlankAppleDrawing PRIVATE "${PLANK_RELAY_SOURCE_DIR}/src/${part}.c")
    endforeach()
    if(CMAKE_SYSTEM_NAME STREQUAL "Darwin")
        target_sources(PlankAppleDrawing PRIVATE "${PLANK_RELAY_SOURCE_DIR}/src/identity.c")
        target_compile_definitions(PlankAppleDrawing PRIVATE _DARWIN_C_SOURCE=1)
    endif()
    target_compile_definitions(PlankAppleDrawing PRIVATE PLTR_SOFTWARE_VERSION="${PLANK_NATIVE_DEFAULT_VERSION}")
    target_include_directories(PlankAppleDrawing PUBLIC
        "${PLANK_RELAY_SOURCE_DIR}/src" "${PLANK_RELAY_PAIRING_DIR}" "${PLANK_RELAY_SODIUM_PREFIX}/include")
    target_link_libraries(PlankAppleDrawing PUBLIC "${PLANK_RELAY_SODIUM_PREFIX}/lib/libsodium.a")
    target_link_libraries(${consumer} PRIVATE PlankAppleDrawing)
endfunction()
