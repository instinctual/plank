cmake_minimum_required(VERSION 3.24)
project(plank_linux_input_recovery LANGUAGES CXX)

# Component tests only: no media encoder, GPU, service or installed package.
# Dependency sources must already exist at the Host's pinned revisions.
get_filename_component(PLANK_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
set(HOST "${PLANK_ROOT}/apps/host/linux")
set(PLANK_PROTOCOL_INCLUDE "${PLANK_ROOT}/protocol/plank-transport/include")
set(PLANK_LIBVIRTUALHID_SOURCE "${HOST}/third-party/libvirtualhid")
set(PLANK_GTEST_SOURCE "${HOST}/third-party/googletest" CACHE PATH "Pinned GoogleTest source")
set(PLANK_FFMPEG_INCLUDE "" CACHE PATH "Prepared FFmpeg include directory")
set(PLANK_BOOST_SOURCE_DIR "" CACHE PATH "Retained qualified Boost 1.92.0 source")
find_package(Git REQUIRED)
execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${HOST}" diff --quiet HEAD -- third-party/libvirtualhid
  COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${PLANK_ROOT}" rev-parse HEAD:apps/host/linux/third-party/googletest
  OUTPUT_VARIABLE expected OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${PLANK_GTEST_SOURCE}" rev-parse HEAD
  OUTPUT_VARIABLE actual OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
if(NOT actual STREQUAL expected)
  message(FATAL_ERROR "GoogleTest source does not match the Host gitlink")
endif()
execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${PLANK_GTEST_SOURCE}" diff --quiet HEAD
  COMMAND_ERROR_IS_FATAL ANY)
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(BUILD_DOCS OFF CACHE BOOL "" FORCE)
set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
add_subdirectory("${PLANK_LIBVIRTUALHID_SOURCE}" virtualhid EXCLUDE_FROM_ALL)
add_subdirectory("${PLANK_GTEST_SOURCE}" googletest EXCLUDE_FROM_ALL)
if(NOT EXISTS "${PLANK_BOOST_SOURCE_DIR}/libs/log/CMakeLists.txt")
  message(FATAL_ERROR "Set PLANK_BOOST_SOURCE_DIR to the builder's retained Boost 1.92.0 source")
endif()
set(BOOST_INCLUDE_LIBRARIES log thread filesystem asio endian format)
add_subdirectory("${PLANK_BOOST_SOURCE_DIR}" boost EXCLUDE_FROM_ALL)
find_package(Threads REQUIRED)
enable_testing()
add_executable(virtualhid-linux-tests
  "${PLANK_LIBVIRTUALHID_SOURCE}/tests/fixtures/linux_backend_test_hooks.cpp"
  "${PLANK_LIBVIRTUALHID_SOURCE}/tests/unit/test_linux_backend.cpp")
target_include_directories(virtualhid-linux-tests PRIVATE
  "${PLANK_LIBVIRTUALHID_SOURCE}/src" "${PLANK_LIBVIRTUALHID_SOURCE}/tests/fixtures/include")
find_package(PkgConfig REQUIRED)
pkg_check_modules(TEST_EVDEV REQUIRED IMPORTED_TARGET libevdev)
target_link_libraries(virtualhid-linux-tests PRIVATE libvirtualhid::libvirtualhid gtest_main PkgConfig::TEST_EVDEV)
if(LIBVIRTUALHID_ENABLE_XTEST)
  find_package(X11 QUIET COMPONENTS Xtst)
  if(X11_FOUND AND X11_XTest_FOUND)
    target_compile_definitions(virtualhid-linux-tests PRIVATE LIBVIRTUALHID_HAVE_XTEST=1)
    target_link_libraries(virtualhid-linux-tests PRIVATE X11::X11 X11::Xtst)
  endif()
endif()
add_test(NAME virtualhid-linux-tests COMMAND virtualhid-linux-tests)
set_tests_properties(virtualhid-linux-tests PROPERTIES TIMEOUT 60)
add_executable(audio-recovery pulse-recovery.cpp logging.cpp
  "${HOST}/src/platform/linux/audio.cpp")
target_include_directories(audio-recovery PRIVATE
  "${HOST}" "${PLANK_FFMPEG_INCLUDE}" "${HOST}/third-party" "${PLANK_PROTOCOL_INCLUDE}")
target_link_libraries(audio-recovery PRIVATE gtest_main Boost::log Boost::thread Boost::filesystem
  Boost::asio Boost::endian Boost::format Threads::Threads pulse)
add_test(NAME audio-recovery COMMAND audio-recovery)
set_tests_properties(audio-recovery PROPERTIES TIMEOUT 20)
add_executable(input-recovery
  logging.cpp
  input-config.cpp
  uhid-fixture.cpp
  "${HOST}/src/input.cpp"
  "${HOST}/src/process.cpp"
  "${HOST}/src/globals.cpp"
  "${HOST}/src/platform/virtualhid_input.cpp"
  "${HOST}/src/raw_hid_tablet.cpp"
  "${HOST}/src/raw_hid_contact.cpp"
  "${HOST}/tests/unit/test_raw_hid_tablet.cpp"
  "${HOST}/tests/unit/test_raw_hid_contact.cpp"
  "${HOST}/tests/unit/test_virtualhid_pen.cpp"
  "${HOST}/tests/unit/test_input.cpp"
  "${HOST}/tests/unit/test_reliable_queue.cpp")
target_include_directories(input-recovery PRIVATE
  "${HOST}" "${HOST}/third-party" "${PLANK_FFMPEG_INCLUDE}" "${PLANK_PROTOCOL_INCLUDE}")
target_compile_definitions(input-recovery PRIVATE SUNSHINE_TESTS PLANK_TRANSPORT)
target_link_options(input-recovery PRIVATE -Wl,--wrap=open -Wl,--wrap=write -Wl,--wrap=close)
# Header-only libraries still need target links to propagate their pinned include
# directories. BOOST_INCLUDE_LIBRARIES selects subprojects, not consumer headers.
target_link_libraries(input-recovery PRIVATE libvirtualhid::libvirtualhid gtest_main
  Boost::log Boost::thread Boost::filesystem Boost::asio Boost::endian Boost::format
  Threads::Threads)
add_test(NAME input-recovery COMMAND input-recovery)
set_tests_properties(input-recovery PROPERTIES TIMEOUT 30)

# Crypto and UTF-8 logging use production implementations without media/CUDA.
find_package(OpenSSL REQUIRED)
get_filename_component(PLANK_FFMPEG_PREFIX "${PLANK_FFMPEG_INCLUDE}" DIRECTORY)
find_library(PLANK_AVUTIL avutil PATHS "${PLANK_FFMPEG_PREFIX}/lib" NO_DEFAULT_PATH REQUIRED)
add_executable(host-core-tests
  test-logging-utf8.cpp
  "${HOST}/src/logging.cpp"
  "${HOST}/src/crypto.cpp"
  "${HOST}/tests/unit/test_crypto.cpp")
target_compile_definitions(host-core-tests PRIVATE SUNSHINE_TESTS)
target_include_directories(host-core-tests PRIVATE "${HOST}" "${PLANK_FFMPEG_INCLUDE}")
target_link_libraries(host-core-tests PRIVATE gtest_main Boost::log Boost::thread
  Boost::filesystem Boost::format OpenSSL::Crypto OpenSSL::SSL
  "${PLANK_AVUTIL}" Threads::Threads ${CMAKE_DL_LIBS} m)
add_test(NAME host-core-tests COMMAND host-core-tests)
set_tests_properties(host-core-tests PROPERTIES TIMEOUT 30)
