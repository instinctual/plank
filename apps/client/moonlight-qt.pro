TEMPLATE = subdirs
SUBDIRS = \
    streaming-core \
    qmdnsengine \
    app

# Build the dependencies in parallel before the final app
app.depends = qmdnsengine streaming-core

# Support debug and release builds from command line for CI
CONFIG += debug_and_release

# Run our compile tests
load(configure)
qtCompileTest(EGL)
