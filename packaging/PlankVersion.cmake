# Keep incremental native builds in sync when the PLANK version changes.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_LIST_DIR}/VERSION")
file(READ "${CMAKE_CURRENT_LIST_DIR}/VERSION" PLANK_RELEASE_VERSION)
string(STRIP "${PLANK_RELEASE_VERSION}" PLANK_RELEASE_VERSION)
if(NOT PLANK_RELEASE_VERSION MATCHES "^[0-9]+[.][0-9]+[.][0-9]+$")
    message(FATAL_ERROR "packaging/VERSION must contain a three-part numeric PLANK version")
endif()
