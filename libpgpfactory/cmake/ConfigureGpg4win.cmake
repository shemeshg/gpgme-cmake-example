# Configure the Gpg4win GPGME backend for MSVC builds.

# Use the target compiler architecture (works across Ninja, NMake, and VS generators)
if(DEFINED CMAKE_CXX_COMPILER_ARCHITECTURE_ID AND NOT CMAKE_CXX_COMPILER_ARCHITECTURE_ID STREQUAL "")
    set(_target_arch "${CMAKE_CXX_COMPILER_ARCHITECTURE_ID}")
elseif(DEFINED CMAKE_GENERATOR_PLATFORM AND NOT CMAKE_GENERATOR_PLATFORM STREQUAL "")
    set(_target_arch "${CMAKE_GENERATOR_PLATFORM}")
else()
    set(_target_arch "${CMAKE_SYSTEM_PROCESSOR}")
endif()

string(TOLOWER "${_target_arch}" _target_arch_lower)

if(_target_arch_lower MATCHES "^(win32|x86|i[3-6]86)$")
    set(GPG4WIN_DIR "C:/Program Files/Gpg4win")
    set(GPG4WIN_BIN_DIR "${GPG4WIN_DIR}/bin_32")

    add_library(libgpgmepp6-6 SHARED IMPORTED)
    set_target_properties(libgpgmepp6-6 PROPERTIES
        IMPORTED_LOCATION "${GPG4WIN_BIN_DIR}/libgpgmepp6-6.dll"
        IMPORTED_IMPLIB "${GPG4WIN_DIR}/lib/libgpgme.imp"
        INTERFACE_INCLUDE_DIRECTORIES "${GPG4WIN_DIR}/include"
    )

    add_library(libgpg-error6-0 SHARED IMPORTED)
    set_target_properties(libgpg-error6-0 PROPERTIES
        IMPORTED_LOCATION "${GPG4WIN_BIN_DIR}/libgpg-error6-0.dll"
        IMPORTED_IMPLIB "${GPG4WIN_DIR}/lib/libgpg-error.imp"
        INTERFACE_INCLUDE_DIRECTORIES "${GPG4WIN_DIR}/include"
    )

    list(APPEND target_link_list libgpgmepp6-6 libgpg-error6-0)
    file(GLOB GPG4WIN_RUNTIME_DLLS
        "${GPG4WIN_BIN_DIR}/libgpgme-*.dll"
        "${GPG4WIN_BIN_DIR}/libgpgme6-*.dll"
        "${GPG4WIN_BIN_DIR}/libgpg-error-*.dll"
        "${GPG4WIN_BIN_DIR}/libgpg-error6-*.dll"
        "${GPG4WIN_BIN_DIR}/libassuan-*.dll"
        "${GPG4WIN_BIN_DIR}/libassuan6-*.dll"
        "${GPG4WIN_BIN_DIR}/libwinpthread-*.dll"
    )
    find_program(GPG_EXECUTABLE_FOUND gpg
        PATHS
            "C:/Program Files/GnuPG/bin"
            "${GPG4WIN_BIN_DIR}"
            "C:/Program Files (x86)/GnuPG/bin"
        NO_DEFAULT_PATH
    )
    set(HAS_GPGME_BACKEND ON)

elseif(_target_arch_lower MATCHES "^(x64|amd64|x86_64)$")
    set(GPG4WIN_DIR "C:/Program Files/Gpg4win")
    set(GPG4WIN_BIN_DIR "${GPG4WIN_DIR}/bin")
    set(GPG4WIN_LIB_DIR "${CMAKE_BINARY_DIR}/gpg4win_libs")
    file(MAKE_DIRECTORY "${GPG4WIN_LIB_DIR}")

    file(GLOB GPGME_DLLS "${GPG4WIN_BIN_DIR}/libgpgme-*.dll" "${GPG4WIN_BIN_DIR}/libgpgme6-*.dll")
    file(GLOB GPG_ERROR_DLLS "${GPG4WIN_BIN_DIR}/libgpg-error-*.dll" "${GPG4WIN_BIN_DIR}/libgpg-error6-*.dll")

    if(NOT GPGME_DLLS OR NOT GPG_ERROR_DLLS)
        message(FATAL_ERROR "Could not find libgpgme or libgpg-error DLLs in ${GPG4WIN_BIN_DIR}")
    endif()

    list(GET GPGME_DLLS 0 GPGME_DLL_PATH)
    list(GET GPG_ERROR_DLLS 0 GPG_ERROR_DLL_PATH)
    get_filename_component(GPGME_DLL_NAME "${GPGME_DLL_PATH}" NAME_WE)
    get_filename_component(GPG_ERROR_DLL_NAME "${GPG_ERROR_DLL_PATH}" NAME_WE)

    get_filename_component(MSVC_BIN_DIR "${CMAKE_AR}" DIRECTORY)
    find_program(DUMPBIN_EXECUTABLE dumpbin HINTS "${MSVC_BIN_DIR}" REQUIRED)

    function(create_msvc_implib TARGET_NAME DLL_NAME)
        set(DLL_PATH "${GPG4WIN_BIN_DIR}/${DLL_NAME}.dll")
        set(DEF_PATH "${GPG4WIN_LIB_DIR}/${DLL_NAME}.def")
        set(LIB_PATH "${GPG4WIN_LIB_DIR}/${DLL_NAME}.lib")

        if (NOT EXISTS "${LIB_PATH}")
            execute_process(
                COMMAND "${DUMPBIN_EXECUTABLE}" /NOLOGO /EXPORTS "${DLL_PATH}"
                OUTPUT_VARIABLE DUMPBIN_OUT
                ERROR_VARIABLE DUMPBIN_ERR
                RESULT_VARIABLE DUMPBIN_RES
            )
            if (NOT DUMPBIN_RES EQUAL 0)
                message(FATAL_ERROR "Failed to run dumpbin on ${DLL_PATH}: ${DUMPBIN_ERR}")
            endif()

            set(DEF_CONTENT "LIBRARY ${DLL_NAME}.dll\nEXPORTS\n")
            string(REPLACE "\r\n" "\n" DUMPBIN_LINES "${DUMPBIN_OUT}")
            string(REPLACE "\n" ";" DUMPBIN_LIST "${DUMPBIN_LINES}")
            foreach(LINE IN LISTS DUMPBIN_LIST)
                if (LINE MATCHES "^[ \t]*[0-9]+[ \t]+[0-9A-Fa-f]+[ \t]+[0-9A-Fa-f]+[ \t]+([A-Za-z0-9_@?$]+)")
                    string(APPEND DEF_CONTENT "    ${CMAKE_MATCH_1}\n")
                endif()
            endforeach()
            file(WRITE "${DEF_PATH}" "${DEF_CONTENT}")

            execute_process(
                COMMAND "${CMAKE_AR}" /NOLOGO /MACHINE:X64 /DEF:${DEF_PATH} /OUT:${LIB_PATH}
                RESULT_VARIABLE LIB_RES
            )
            if (NOT LIB_RES EQUAL 0)
                message(FATAL_ERROR "Failed to generate ${LIB_PATH}")
            endif()
        endif()

        add_library(${TARGET_NAME} SHARED IMPORTED GLOBAL)
        set_target_properties(${TARGET_NAME} PROPERTIES
            IMPORTED_LOCATION "${DLL_PATH}"
            IMPORTED_IMPLIB "${LIB_PATH}"
            INTERFACE_INCLUDE_DIRECTORIES "${GPG4WIN_DIR}/include"
        )
    endfunction()

    create_msvc_implib(gpgme "${GPGME_DLL_NAME}")
    create_msvc_implib(gpg-error "${GPG_ERROR_DLL_NAME}")

    list(APPEND target_link_list gpgme gpg-error)

    file(GLOB GPG4WIN_RUNTIME_DLLS
        "${GPG4WIN_BIN_DIR}/libgpgme-*.dll"
        "${GPG4WIN_BIN_DIR}/libgpgme6-*.dll"
        "${GPG4WIN_BIN_DIR}/libgpg-error-*.dll"
        "${GPG4WIN_BIN_DIR}/libgpg-error6-*.dll"
        "${GPG4WIN_BIN_DIR}/libassuan-*.dll"
        "${GPG4WIN_BIN_DIR}/libassuan6-*.dll"
        "${GPG4WIN_BIN_DIR}/libwinpthread-*.dll"
        "${GPG4WIN_BIN_DIR}/gpgme-w32spawn.exe"
    )
    find_program(GPG_EXECUTABLE_FOUND gpg
        PATHS
            "C:/Program Files/GnuPG/bin"
            "${GPG4WIN_BIN_DIR}"
            "C:/Program Files (x86)/GnuPG/bin"
        NO_DEFAULT_PATH
    )
    set(HAS_GPGME_BACKEND ON)

elseif(_target_arch_lower MATCHES "^(arm64|aarch64)$")
    message(WARNING "arm gnupg not supported yet")
else()
    message(STATUS "Unknown MSVC architecture: ${_target_arch}")
endif()

set(GPG4WIN_RUNTIME_DLLS "${GPG4WIN_RUNTIME_DLLS}" CACHE INTERNAL "Gpg4win runtime DLLs and helpers to deploy")

function(copy_gpg4win_dlls TARGET_EXE)
    if(WIN32 AND GPG4WIN_RUNTIME_DLLS)
        add_custom_command(TARGET ${TARGET_EXE} POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:${TARGET_EXE}>"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                ${GPG4WIN_RUNTIME_DLLS}
                "$<TARGET_FILE_DIR:${TARGET_EXE}>"
            COMMENT "Copying Gpg4win runtime DLLs next to ${TARGET_EXE}"
        )
    endif()
endfunction()

function(configure_gpg4win_target TARGET_NAME)
    if(GPG_EXECUTABLE_FOUND)
        file(TO_NATIVE_PATH "${GPG_EXECUTABLE_FOUND}" _gpg_exe_native)
        string(REPLACE "\\" "\\\\" _gpg_exe_escaped "${_gpg_exe_native}")
        message(STATUS "Using Gpg4win gpg executable: ${_gpg_exe_native}")
        target_compile_definitions(${TARGET_NAME} PUBLIC GPG_EXECUTABLE_PATH="${_gpg_exe_escaped}")
    endif()

    if(GPG4WIN_RUNTIME_DLLS)
        set(_default_bin_dir "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
        if(NOT _default_bin_dir)
            set(_default_bin_dir "${CMAKE_BINARY_DIR}/bin")
        endif()

        add_custom_command(TARGET ${TARGET_NAME} POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory "${_default_bin_dir}"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                ${GPG4WIN_RUNTIME_DLLS}
                "${_default_bin_dir}"
            COMMENT "Staging Gpg4win runtime files into ${_default_bin_dir}"
        )
    endif()
endfunction()
