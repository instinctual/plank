isEmpty(PLANK_VERSION): PLANK_VERSION = development
VERSION = "$$section(PLANK_VERSION, -, 0, 0)"

# Keep the full package label out of compiler flags. qmake's write_file leaves
# the timestamp alone when the contents match, even on a recursive rerun.
plank_version_source = '$${LITERAL_HASH}include "clientidentity.h"' \
    'const char PlankClientIdentity::version[] = "$$PLANK_VERSION";'
!write_file($$OUT_PWD/clientversion.cpp, plank_version_source): error("Cannot write Client version")
SOURCES += $$OUT_PWD/clientversion.cpp
