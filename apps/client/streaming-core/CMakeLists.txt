
cmake_minimum_required(VERSION 3.1...4.0)
project(streaming-core LANGUAGES C)

string(TOUPPER "x${CMAKE_BUILD_TYPE}" BUILD_TYPE)

option(CODE_ANALYSIS "Run code analysis during compilation" OFF)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

aux_source_directory(src SRC_LIST)

# Build shared library by default, but allows user override
if (NOT DEFINED BUILD_SHARED_LIBS)
  set(BUILD_SHARED_LIBS ON)
  set(BUILD_SHARED_LIBS_OVERRIDE ON)
endif()

add_library(streaming-core ${SRC_LIST})

if (BUILD_SHARED_LIBS_OVERRIDE)
  unset(BUILD_SHARED_LIBS)
  unset(BUILD_SHARED_LIBS_OVERRIDE)
endif()

set(PLANK_TRANSPORT_DIR "" CACHE PATH
    "Path to the PLANK transport source")
if (NOT PLANK_TRANSPORT_DIR)
  get_filename_component(PLANK_TRANSPORT_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../protocol/plank-transport"
    ABSOLUTE)
endif()
if (NOT EXISTS
    "${PLANK_TRANSPORT_DIR}/include/plank_transport_input.h")
  message(FATAL_ERROR
    "PLANK transport input header not found under "
    "${PLANK_TRANSPORT_DIR}")
endif()
target_include_directories(streaming-core PUBLIC
  "${PLANK_TRANSPORT_DIR}/include")

find_package(Threads REQUIRED)
target_link_libraries(streaming-core PRIVATE Threads::Threads)
target_compile_options(streaming-core PRIVATE -Wall -Wextra -Wno-unused-parameter -Werror)
if (CODE_ANALYSIS AND CMAKE_C_COMPILER_ID STREQUAL "GNU")
  target_compile_options(streaming-core PRIVATE -fanalyzer)
endif()

if("${BUILD_TYPE}" STREQUAL "XDEBUG")
  target_compile_definitions(streaming-core PRIVATE LC_DEBUG)
else()
  target_compile_definitions(streaming-core PRIVATE NDEBUG)
endif()

target_include_directories(streaming-core SYSTEM PUBLIC src)


option(PLANK_BUILD_TESTS "Build standalone PLANK protocol/input/queue regression tests" OFF)
if (PLANK_BUILD_TESTS)
  enable_language(CXX)
  enable_testing()
  add_subdirectory(tests)
endif()
