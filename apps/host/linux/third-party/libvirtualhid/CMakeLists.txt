# SPDX-License-Identifier: MIT
cmake_minimum_required(VERSION 3.24)
project(libvirtualhid LANGUAGES CXX)

add_library(libvirtualhid STATIC
    src/core/backend.cpp
    src/core/gamepad_adapter.cpp
    src/core/profiles.cpp
    src/core/report.cpp
    src/core/runtime.cpp
    src/core/types.cpp
    src/platform/license_unavailable.cpp
    src/platform/linux/uhid_backend.cpp)
add_library(libvirtualhid::libvirtualhid ALIAS libvirtualhid)
target_compile_features(libvirtualhid PUBLIC cxx_std_23)
set_target_properties(libvirtualhid PROPERTIES CXX_EXTENSIONS OFF OUTPUT_NAME virtualhid)
target_compile_options(libvirtualhid PRIVATE -Wall -Wextra -Wpedantic)
target_include_directories(libvirtualhid PUBLIC src/include PRIVATE src)

find_package(Threads REQUIRED)
target_link_libraries(libvirtualhid PUBLIC Threads::Threads)
if(LIBEVDEV_CUSTOM_INCLUDE_DIR AND LIBEVDEV_CUSTOM_LIBRARY)
    target_include_directories(libvirtualhid PRIVATE "${LIBEVDEV_CUSTOM_INCLUDE_DIR}")
    target_link_libraries(libvirtualhid PRIVATE "${LIBEVDEV_CUSTOM_LIBRARY}")
else()
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(LIBEVDEV REQUIRED IMPORTED_TARGET libevdev)
    target_link_libraries(libvirtualhid PRIVATE PkgConfig::LIBEVDEV)
endif()

option(LIBVIRTUALHID_ENABLE_XTEST "Enable the X11 XTest input backend" ON)
if(LIBVIRTUALHID_ENABLE_XTEST)
    find_package(X11 QUIET COMPONENTS Xtst)
    if(X11_FOUND AND X11_XTest_FOUND)
        target_compile_definitions(libvirtualhid PRIVATE LIBVIRTUALHID_HAVE_XTEST=1)
        target_link_libraries(libvirtualhid PRIVATE X11::X11 X11::Xtst)
    endif()
endif()
