QT += core gui
CONFIG += console c++17
CONFIG -= app_bundle
TEMPLATE = app
TARGET = macos-preview-launch
isEmpty(PLANK_CLIENT_SOURCE): error(Set PLANK_CLIENT_SOURCE to the exact clean Client worktree)
SOURCES += $$PWD/macos-preview-launch.cpp \
    $$PLANK_CLIENT_SOURCE/app/backend/outputtopology.cpp
INCLUDEPATH += $$PLANK_CLIENT_SOURCE/app $$PLANK_CLIENT_SOURCE/streaming-core/src $$PWD/../../protocol/plank-transport/include
QMAKE_CXXFLAGS += -Wall -Wextra -Werror
