TEMPLATE = subdirs
SUBDIRS = streaming-core app
app.depends = streaming-core

# Support debug and release builds from command line for CI
CONFIG += debug_and_release
