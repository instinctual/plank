# Developer installs only. Keep the normal app metadata and permissions except
# for the app identity, link and receipt namespace. Never claim a release link.
function(plank_development_app target module bundle name scheme)
    if(NOT CMAKE_SYSTEM_NAME STREQUAL "visionOS" OR NOT CMAKE_GENERATOR STREQUAL "Xcode"
       OR NOT CMAKE_CONFIGURATION_TYPES STREQUAL "Debug")
        message(FATAL_ERROR "PLANK_DEVELOPMENT_PAIR requires a Debug-only visionOS Xcode project")
    endif()
    get_target_property(template ${target} MACOSX_BUNDLE_INFO_PLIST)
    get_target_property(permissions ${target} XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS)
    set(info "${CMAKE_CURRENT_BINARY_DIR}/DevInfo.plist.in")
    set(entitlements "${CMAKE_CURRENT_BINARY_DIR}/Dev.entitlements")
    set(group "$(AppIdentifierPrefix)la.instinctual.PLANK.Dev.DrawingRegistration")
    configure_file("${template}" "${info}.tmp" COPYONLY)
    set(fields CFBundleIdentifier CFBundleDisplayName PLANKRegistrationAccessGroup
               CFBundleURLTypes.0.CFBundleURLName CFBundleURLTypes.0.CFBundleURLSchemes.0)
    set(values "${bundle}" "${name}" "${group}" "${bundle}.launch" "${scheme}")
    foreach(field value IN ZIP_LISTS fields values)
        execute_process(COMMAND /usr/bin/plutil -replace "${field}" -string "${value}" "${info}.tmp"
                        COMMAND_ERROR_IS_FATAL ANY)
    endforeach()
    file(COPY_FILE "${info}.tmp" "${info}" ONLY_IF_DIFFERENT)
    file(REMOVE "${info}.tmp")

    configure_file("${permissions}" "${entitlements}.tmp" COPYONLY)
    execute_process(COMMAND /usr/bin/plutil -replace keychain-access-groups.0
                    -string "$(AppIdentifierPrefix)${bundle}" "${entitlements}.tmp"
                    COMMAND_ERROR_IS_FATAL ANY)
    execute_process(COMMAND /usr/bin/plutil -replace keychain-access-groups.1
                    -string "${group}" "${entitlements}.tmp" COMMAND_ERROR_IS_FATAL ANY)
    file(COPY_FILE "${entitlements}.tmp" "${entitlements}" ONLY_IF_DIFFERENT)
    file(REMOVE "${entitlements}.tmp")

    target_compile_options(${module} PRIVATE "$<$<COMPILE_LANGUAGE:Swift>:-DPLANK_DEVELOPMENT_PAIR>")
    set_target_properties(${target} PROPERTIES
        XCODE_GENERATE_SCHEME TRUE
        XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${bundle}"
        XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS "${entitlements}"
        MACOSX_BUNDLE_INFO_PLIST "${info}")
endfunction()
