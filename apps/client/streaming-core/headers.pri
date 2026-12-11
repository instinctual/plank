# The same public headers are used by the desktop application and its fixtures.
isEmpty(PLANK_TRANSPORT_DIR): PLANK_TRANSPORT_DIR = $$(PLANK_TRANSPORT_DIR)
isEmpty(PLANK_TRANSPORT_DIR): PLANK_TRANSPORT_DIR = $$clean_path($$PWD/../../../protocol/plank-transport)
!exists($$PLANK_TRANSPORT_DIR/include/plank_protocol_constants.h): error("Missing PLANK protocol headers in $$PLANK_TRANSPORT_DIR")
INCLUDEPATH += $$PWD/src $$PLANK_TRANSPORT_DIR/include
