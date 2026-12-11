include(../../streaming-core/headers.pri)
QT += core testlib
CONFIG += testcase console c++17
CONFIG -= app_bundle
TEMPLATE = app
TARGET = macrawwacom
INCLUDEPATH += ../../app/streaming/input
SOURCES += test_macrawwacom.cpp
HEADERS += ../../app/streaming/input/macrawwacomlogic.h ../../app/streaming/input/macrawwacomasync.h
