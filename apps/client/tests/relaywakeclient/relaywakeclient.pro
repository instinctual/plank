QT += core network gui qml quick quickcontrols2 testlib
CONFIG += console testcase c++17
TEMPLATE = app

SOURCES += \
    test_relaywakeclient.cpp \
    ../../app/backend/relaywakeclient.cpp

HEADERS += ../../app/backend/relaywakeclient.h
RESOURCES += ../../app/qml.qrc

INCLUDEPATH += ../../app/backend
