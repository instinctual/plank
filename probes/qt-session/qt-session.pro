CONFIG += console c++17
TEMPLATE = app
TARGET = plank-qt-session-probe
include(../../apps/client/app/streaming/qt/qtsession.pri)
include(../../apps/client/app/streaming/qt/qtvideo.pri)
PKGCONFIG += libplacebo vulkan fontconfig libavcodec libswresample libpipewire-0.3
include(../../apps/client/streaming-core/headers.pri)
INCLUDEPATH += ../../apps/client/app
QMAKE_RPATHDIR += $$system(pkg-config --variable=libdir libavutil)
QMAKE_LFLAGS += -Wl,--disable-new-dtags
SOURCES += presentercheck.cpp ../../apps/client/app/streaming/audio/renderers/pipewire.cpp ../../apps/client/app/streaming/avsynccontroller.cpp
HEADERS += presentercheck.h
SOURCES += main.cpp precisioncheck.cpp videoprecisioncheck.cpp gpuinteropcheck.cpp softwareinteropcheck.cpp
HEADERS += precisioncheck.h videoprecisioncheck.h gpuinteropcheck.h softwareinteropcheck.h
