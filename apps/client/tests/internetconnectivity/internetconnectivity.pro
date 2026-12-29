QT += core network gui qml quick quickcontrols2 testlib
CONFIG += console testcase c++17
TEMPLATE = app
SOURCES += test_internetconnectivity.cpp \
    ../../app/backend/connectivitymonitor.cpp \
    ../../app/settings/plankclientpolicy.cpp
HEADERS += test_internetconnectivity.h \
    ../../app/backend/connectivitymonitor.h
RESOURCES += ../../app/qml.qrc
