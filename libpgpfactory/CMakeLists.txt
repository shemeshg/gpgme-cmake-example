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
    include(cmake/ConfigureGpg4win.cmake)
endif()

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

target_link_libraries(libpgpfactory ${target_link_list})

target_include_directories(libpgpfactory PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/export
)

if(WIN32 AND MSVC AND USE_GNUPG_ON_WINDOWS)
    configure_gpg4win_target(libpgpfactory)
endif()

set_target_properties(libpgpfactory PROPERTIES LINKER_LANGUAGE CXX)
