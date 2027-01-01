include(FeatureSummary)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

cmake_policy(SET CMP0003 NEW)

if (${CMAKE_SYSTEM_NAME} MATCHES "Darwin")
    set(MACOSX TRUE)
endif()
if(UNIX AND NOT APPLE)
    set(LINUX TRUE)
endif()
if(WIN32 OR MSVC OR MSYS OR MINGW)
    set(WINDOWS TRUE)
endif()

add_subdirectory(RnpCore)

set(HAS_GPGME_BACKEND OFF)
set(target_link_list RnpCore)
set(GPG4WIN_RUNTIME_DLLS "")
unset(GPG_EXECUTABLE_FOUND CACHE)

# 1. Detect and configure GPGME backend per platform
if(UNIX)
    # LibGpgError bug must include_directories on root, but can be linked in subdirectory
    set(CMAKE_MODULE_PATH ${CMAKE_MODULE_PATH} ${CMAKE_CURRENT_SOURCE_DIR}/cmake)
    find_package(LibGpgError REQUIRED)
    include_directories(${LibGpgError_INCLUDE_DIRS})
    # End LibGpgError

    find_package(Gpgmepp CONFIG REQUIRED)
    include_directories(${GPGMEAPP_INCLUDES})

    list(APPEND target_link_list Gpgmepp ${LibGpgError_LIBRARIES})
    set(HAS_GPGME_BACKEND ON)
endif()

option(USE_GNUPG_ON_WINDOWS "Enable Gpg4win/GPGME backend on Windows" ON)
if(WIN32 AND MSVC AND USE_GNUPG_ON_WINDOWS)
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

        # Create an IMPORTED target for the libgpgmepp6-6 DLL
        add_library(libgpgmepp6-6 SHARED IMPORTED)
        set_target_properties(libgpgmepp6-6 PROPERTIES
            IMPORTED_LOCATION "${GPG4WIN_BIN_DIR}/libgpgmepp6-6.dll"
            IMPORTED_IMPLIB "${GPG4WIN_DIR}/lib/libgpgme.imp"
            INTERFACE_INCLUDE_DIRECTORIES "${GPG4WIN_DIR}/include"
        )

        # Create an IMPORTED target for the libgpg-error6-0 DLL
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

    elseif(_target_arch_lower MATCHES "^(x64|amd64|x86_64)$")
        set(GPG4WIN_DIR "C:/Program Files/Gpg4win")
        set(GPG4WIN_BIN_DIR "${GPG4WIN_DIR}/bin")
        set(GPG4WIN_LIB_DIR "${CMAKE_BINARY_DIR}/gpg4win_libs")
        file(MAKE_DIRECTORY "${GPG4WIN_LIB_DIR}")

        # Auto-detect the exact versioned DLL filenames (e.g., libgpgme-45.dll or libgpgme6-11.dll)
        file(GLOB GPGME_DLLS "${GPG4WIN_BIN_DIR}/libgpgme-*.dll" "${GPG4WIN_BIN_DIR}/libgpgme6-*.dll")
        file(GLOB GPG_ERROR_DLLS "${GPG4WIN_BIN_DIR}/libgpg-error-*.dll" "${GPG4WIN_BIN_DIR}/libgpg-error6-*.dll")

        if(NOT GPGME_DLLS OR NOT GPG_ERROR_DLLS)
            message(FATAL_ERROR "Could not find libgpgme or libgpg-error DLLs in ${GPG4WIN_BIN_DIR}")
        endif()

        list(GET GPGME_DLLS 0 GPGME_DLL_PATH)
        list(GET GPG_ERROR_DLLS 0 GPG_ERROR_DLL_PATH)
        get_filename_component(GPGME_DLL_NAME "${GPGME_DLL_PATH}" NAME_WE)
        get_filename_component(GPG_ERROR_DLL_NAME "${GPG_ERROR_DLL_PATH}" NAME_WE)

        # Find dumpbin.exe right next to lib.exe (CMAKE_AR)
        get_filename_component(MSVC_BIN_DIR "${CMAKE_AR}" DIRECTORY)
        find_program(DUMPBIN_EXECUTABLE dumpbin HINTS "${MSVC_BIN_DIR}" REQUIRED)

        # Helper function to generate an MSVC .lib from a MinGW DLL
        function(create_msvc_implib TARGET_NAME DLL_NAME)
            set(DLL_PATH "${GPG4WIN_BIN_DIR}/${DLL_NAME}.dll")
            set(DEF_PATH "${GPG4WIN_LIB_DIR}/${DLL_NAME}.def")
            set(LIB_PATH "${GPG4WIN_LIB_DIR}/${DLL_NAME}.lib")

            if (NOT EXISTS "${LIB_PATH}")
                # 1. Extract exports using MSVC dumpbin
                execute_process(
                    COMMAND "${DUMPBIN_EXECUTABLE}" /NOLOGO /EXPORTS "${DLL_PATH}"
                    OUTPUT_VARIABLE DUMPBIN_OUT
                    ERROR_VARIABLE DUMPBIN_ERR
                    RESULT_VARIABLE DUMPBIN_RES
                )
                if (NOT DUMPBIN_RES EQUAL 0)
                    message(FATAL_ERROR "Failed to run dumpbin on ${DLL_PATH}: ${DUMPBIN_ERR}")
                endif()

                # 2. Parse exported function names into a .def file
                set(DEF_CONTENT "LIBRARY ${DLL_NAME}.dll\nEXPORTS\n")
                string(REPLACE "\r\n" "\n" DUMPBIN_LINES "${DUMPBIN_OUT}")
                string(REPLACE "\n" ";" DUMPBIN_LIST "${DUMPBIN_LINES}")
                foreach(LINE IN LISTS DUMPBIN_LIST)
                    if (LINE MATCHES "^[ \t]*[0-9]+[ \t]+[0-9A-Fa-f]+[ \t]+[0-9A-Fa-f]+[ \t]+([A-Za-z0-9_@?$]+)")
                        string(APPEND DEF_CONTENT "    ${CMAKE_MATCH_1}\n")
                    endif()
                endforeach()
                file(WRITE "${DEF_PATH}" "${DEF_CONTENT}")

                # 3. Generate .lib using MSVC lib.exe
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

        # Collect Gpg4win runtime DLLs and spawn helper (version-agnostic)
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
endif()

# Expose detected DLLs and spawn helper to parent/root scopes so executables can copy or install them
set(GPG4WIN_RUNTIME_DLLS "${GPG4WIN_RUNTIME_DLLS}" CACHE INTERNAL "Gpg4win runtime DLLs and helpers to deploy")

# Helper function any executable target can call: copy_gpg4win_dlls(pass-cpp)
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

# 2. Assemble source files (after HAS_GPGME_BACKEND is resolved)
set(libpgpfactory_SRCS
    export/InterfacePassHelper.h
    InterfacePassHelper.cpp
    export/InterfacePassFile.h
    InterfacePassFile.cpp
    export/GpgKeys.h
    export/InterfaceWatchWaitAndNoneWaitRunCmd.h
    InterfaceWatchWaitAndNoneWaitRunCmd.cpp
    export/InterfaceWatchWaitAndNoneWaitRunCmdItem.h
    InterfaceWatchWaitAndNoneWaitRunCmdItem.cpp
    FileSearch.cpp
    export/FileSearch.h
    GpgIdManage.cpp
    export/GpgIdManage.h
    RunShellCmd.cpp
    export/RunShellCmd.h
    uuid.cpp
    export/uuid.h
    WatchWaitAndNoneWaitRunCmdItem.h
    WatchWaitAndNoneWaitRunCmdItem.cpp
    WatchWaitAndNoneWaitRunCmd.h
    WatchWaitAndNoneWaitRunCmd.cpp
    TmpFileWacher.h
    TmpFileWacher.cpp
    RnpHelper.h
    RnpHelper.cpp
    PassFileRnp.h
    PassFileRnp.cpp
    # hygen srcs
)

if(HAS_GPGME_BACKEND)
    list(APPEND libpgpfactory_SRCS
        libpgpfactory.h
        libpgpfactory.cpp
        libpasshelper.h
        libpasshelper.cpp
        PassFile.h
        PassFile.cpp
    )
endif()

# 3. Declare and configure the library target
add_library(libpgpfactory STATIC
    ${libpgpfactory_SRCS}
)

if(HAS_GPGME_BACKEND)
    target_compile_definitions(libpgpfactory PUBLIC HAS_GPGME_BACKEND)
endif()

if(GPG_EXECUTABLE_FOUND)
    file(TO_NATIVE_PATH "${GPG_EXECUTABLE_FOUND}" _gpg_exe_native)
    string(REPLACE "\\" "\\\\" _gpg_exe_escaped "${_gpg_exe_native}")
    message(STATUS "Using Gpg4win gpg executable: ${_gpg_exe_native}")
    target_compile_definitions(libpgpfactory PUBLIC GPG_EXECUTABLE_PATH="${_gpg_exe_escaped}")
endif()

target_link_libraries(libpgpfactory ${target_link_list})

target_include_directories(libpgpfactory PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/export
)

# Automatically stage runtime DLLs and gpgme-w32spawn.exe into build/bin when libpgpfactory builds
if(WIN32 AND GPG4WIN_RUNTIME_DLLS)
    set(_default_bin_dir "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
    if(NOT _default_bin_dir)
        set(_default_bin_dir "${CMAKE_BINARY_DIR}/bin")
    endif()

    add_custom_command(TARGET libpgpfactory POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory "${_default_bin_dir}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            ${GPG4WIN_RUNTIME_DLLS}
            "${_default_bin_dir}"
        COMMENT "Staging Gpg4win runtime files into ${_default_bin_dir}"
    )
endif()

set_target_properties(libpgpfactory PROPERTIES LINKER_LANGUAGE CXX)
