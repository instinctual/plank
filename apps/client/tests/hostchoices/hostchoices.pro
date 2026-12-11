QT += core gui qml quick quickcontrols2 testlib
CONFIG += console testcase c++17
TEMPLATE = app
SOURCES += test_hostchoices.cpp
INCLUDEPATH += ../../app/settings
RESOURCES += ../../app/qml.qrc
