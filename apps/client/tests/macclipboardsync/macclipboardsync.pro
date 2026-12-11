include(../../streaming-core/headers.pri)
QT += core gui testlib
DEFINES += PLANK_CLIPBOARD_TEST_PASTEBOARD
CONFIG += console testcase c++17 link_pkgconfig
TEMPLATE = app

LIBS += -framework AppKit

INCLUDEPATH += \
    ../../app/streaming

SOURCES += \
    test_macclipboardsync.mm \
    ../../app/streaming/macclipboardsync.mm

HEADERS += \
    ../../app/streaming/macclipboardsync.h \
    ../../app/streaming/plankclipboard.h
