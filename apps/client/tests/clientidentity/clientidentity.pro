QT += core network testlib
QT -= gui
CONFIG += console testcase c++17
TEMPLATE = app
TARGET = clientidentity
INCLUDEPATH += ../../app
SOURCES += test_clientidentity.cpp ../../app/path.cpp \
    ../../app/settings/plankclientpolicy.cpp ../../app/backend/hosttruststore.cpp
