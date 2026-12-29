QT += core gui testlib qml quick quickcontrols2
QT -= widgets
TEMPLATE = app
CONFIG += console testcase c++17 link_pkgconfig
PKGCONFIG += fontconfig
INCLUDEPATH += ../../app
include(../../app/clientversion.pri)
SOURCES += test_qtsystemproperties.cpp ../../app/backend/systemproperties.cpp ../../app/backend/outputtopology.cpp
SOURCES += ../../app/backend/bookmarkdisplaypreview.cpp ../../app/streaming/plankpresentation.cpp ../../app/streaming/plankdisplaymode.cpp
HEADERS += ../../app/backend/systemproperties.h
RESOURCES += selection.qrc
