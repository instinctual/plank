set(PLANK_REGISTRATION_SOURCES
    "${CMAKE_CURRENT_LIST_DIR}/DrawingHandoffContract.swift"
    "${CMAKE_CURRENT_LIST_DIR}/DrawingRegistrationRequest.swift"
    "${CMAKE_CURRENT_LIST_DIR}/DrawingRegistrationReceipt.swift")

option(PLANK_DEVELOPMENT_PAIR "Isolate the two visionOS development apps from TestFlight" OFF)
if(PLANK_DEVELOPMENT_PAIR)
    include("${CMAKE_CURRENT_LIST_DIR}/DevelopmentPair.cmake")
endif()
