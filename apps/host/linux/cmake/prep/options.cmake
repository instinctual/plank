# Publisher Metadata
set(SUNSHINE_PUBLISHER_NAME "Instinctual"
        CACHE STRING "The name of the publisher (not developer) of the application.")
set(SUNSHINE_PUBLISHER_WEBSITE "https://instinctual.la"
        CACHE STRING "The URL of the publisher's website.")
set(SUNSHINE_PUBLISHER_ISSUE_URL ""
        CACHE STRING "The URL of the publisher's support site or issue tracker.")

option(BUILD_DOCS "Build documentation" ON)
option(BUILD_TESTS "Build tests" ON)
option(BUILD_WERROR "Enable -Werror flag." OFF)
option(PLANK_ENABLE_TRANSPORT
        "Link the PLANK native transport boundary." OFF)
get_filename_component(PLANK_PROTOCOL_DEFAULT "${CMAKE_CURRENT_LIST_DIR}/../../../../../protocol/plank-transport" ABSOLUTE)
set(PLANK_TRANSPORT_DIR "${PLANK_PROTOCOL_DEFAULT}" CACHE PATH "Path to PLANK's protocol sources")
if(NOT EXISTS "${PLANK_TRANSPORT_DIR}/include/plank_protocol_constants.h")
    message(FATAL_ERROR "Set PLANK_TRANSPORT_DIR to the protocol/plank-transport directory of the matching PLANK checkout")
endif()


option(BOOST_USE_STATIC "Use static boost libraries." ON)

option(CUDA_FAIL_ON_MISSING "Fail the build if CUDA is not found." ON)
option(CUDA_INHERIT_COMPILE_OPTIONS
        "When building CUDA code, inherit compile options from the the main project. You may want to disable this if
        your IDE throws errors about unknown flags after running cmake." ON)

if(UNIX)
    # Linux capture methods
    option(SUNSHINE_ENABLE_CUDA
            "Enable cuda specific code." ON)
    option(SUNSHINE_ENABLE_DRM
            "Enable KMS grab if available." ON)
    option(SUNSHINE_ENABLE_X11
            "Enable X11 grab if available." ON)
endif()
