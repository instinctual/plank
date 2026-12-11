QT -= core gui

TARGET = streaming-core
TEMPLATE = lib

# Build a static library
CONFIG += staticlib

# Include global qmake defs
include(../globaldefs.pri)
include(headers.pri)

unix:contains(CONFIG, plank-transport) {
    DEFINES += PLANK_TRANSPORT=1
}

unix: DEFINES += HAVE_CLOCK_GETTIME=1

SOURCES += \
    src/AudioStream.c \
    src/Connection.c \
    src/ControlStream.c \
    src/FakeCallbacks.c \
    src/InputStream.c \
    src/LinkedBlockingQueue.c \
    src/Misc.c \
    src/Platform.c \
    src/VideoFrameAssembler.c \
    src/VideoStream.c
HEADERS += \
    src/plank_client_stream.h

CONFIG(debug, debug|release) {
    # Enable asserts on debug builds
    DEFINES += LC_DEBUG
}

# Older GCC versions defaulted to GNU89
*-g++ {
    QMAKE_CFLAGS += -std=gnu99
}

# Disable unused parameter warnings on GCC and Clang
*-g++|*-clang* {
    QMAKE_CFLAGS_WARN_ON += -Wno-unused-parameter
}
