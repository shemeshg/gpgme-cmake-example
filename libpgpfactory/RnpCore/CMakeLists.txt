cmake_minimum_required(VERSION 3.19)

project(RnpCore VERSION 0.1.0 LANGUAGES C CXX)

include(CTest)
enable_testing()
include(FetchContent)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# ============================================================
# Unix RNP dependency
# ============================================================
if(UNIX AND NOT WIN32)
    set(CMAKE_POSITION_INDEPENDENT_CODE ON)
    string(JOIN "/" RNP_GIT_URL "https://github.com" "rnpgp" "rnp.git")
    FetchContent_Declare(
        rnp
        GIT_REPOSITORY "${RNP_GIT_URL}"
        GIT_TAG        v0.19.0-rc.2  # v0.18.1
        GIT_SUBMODULES_RECURSE TRUE
    )
    FetchContent_MakeAvailable(rnp)
endif()

# ============================================================
# RnpCore shared library
# ============================================================
add_library(RnpCore SHARED
    RnpCoreDefinitions.h
    rnpcpp.hpp
    RnpCoreParams.h
    RnpCoreParams.cpp
    RnpCoreBal.h
    RnpCoreBal.cpp
    FfiRaII.h
    FfiRaII.cpp
    export/RnpCoreInterface.h
    export/RnpKeys.h
    export/RnpLoginRequestException.h
    RnpCoreInterface.cpp
)

set_target_properties(RnpCore PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
target_compile_definitions(RnpCore PRIVATE RNPCORE_EXPORTS)

target_include_directories(RnpCore PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/export
)

# ============================================================
# Windows MSVC prebuilt RNP
# ============================================================
if(WIN32 AND MSVC)
    set(RNP_VERSION "v0.19.0-rc.2" CACHE STRING "RNP prebuilt version")
    set(RNP_BACKEND "openssl" CACHE STRING "RNP crypto backend")
    string(JOIN "/" RNP_BASE_URL "https://github.com" "rnpgp" "rnp" "releases" "download" "${RNP_VERSION}")

    if(CMAKE_GENERATOR_PLATFORM MATCHES "^[Aa][Rr][Mm]64$"
       OR CMAKE_VS_PLATFORM_NAME MATCHES "^[Aa][Rr][Mm]64$"
       OR CMAKE_CXX_COMPILER_ARCHITECTURE_ID MATCHES "^[Aa][Rr][Mm]64$")
        set(RNP_TARGET "aarch64-pc-windows-msvc")
    else()
        set(RNP_TARGET "x86_64-pc-windows-msvc")
    endif()

    set(RNP_MERGED_PREFIX "${CMAKE_CURRENT_BINARY_DIR}/rnp-prebuilt-merged")
    set(RNP_DOWNLOAD_DIR "${CMAKE_CURRENT_BINARY_DIR}/rnp-prebuilt-downloads")
    file(MAKE_DIRECTORY "${RNP_MERGED_PREFIX}" "${RNP_DOWNLOAD_DIR}")

    set(RNP_HAS_DEBUG FALSE)

    foreach(config IN ITEMS release debug)
        if(config STREQUAL "debug")
            set(archive_name "rnp-${RNP_VERSION}-${RNP_TARGET}-${RNP_BACKEND}-debug")
        else()
            set(archive_name "rnp-${RNP_VERSION}-${RNP_TARGET}-${RNP_BACKEND}")
        endif()

        set(archive_file "${RNP_DOWNLOAD_DIR}/${archive_name}.tar.gz")
        set(extract_dir "${RNP_DOWNLOAD_DIR}/extracted-${config}")
        set(archive_url "${RNP_BASE_URL}/${archive_name}.tar.gz")

        set(need_download TRUE)
        if(EXISTS "${archive_file}")
            file(SIZE "${archive_file}" archive_size)
            if(archive_size GREATER 0)
                set(need_download FALSE)
            endif()
        endif()

        if(need_download)
            message(STATUS "Checking/downloading ${archive_url}...")
            file(DOWNLOAD "${archive_url}" "${archive_file}" STATUS dl_status)
            list(GET dl_status 0 status_code)
            if(NOT status_code EQUAL 0)
                file(REMOVE "${archive_file}")
                if(config STREQUAL "release")
                    list(GET dl_status 1 status_msg)
                    message(FATAL_ERROR "Failed to download required RNP release archive: ${status_msg}")
                else()
                    message(STATUS "RNP debug archive not available yet (status ${status_code}); falling back to release archive for Debug.")
                    continue()
                endif()
            endif()
        endif()

        if(config STREQUAL "debug")
            set(RNP_HAS_DEBUG TRUE)
        endif()

        if(NOT EXISTS "${extract_dir}")
            file(MAKE_DIRECTORY "${extract_dir}")
            file(ARCHIVE_EXTRACT INPUT "${archive_file}" DESTINATION "${extract_dir}")

            if(EXISTS "${extract_dir}/${archive_name}/include")
                set(bundle_dir "${extract_dir}/${archive_name}")
            else()
                set(bundle_dir "${extract_dir}")
            endif()

            file(COPY "${bundle_dir}/" DESTINATION "${RNP_MERGED_PREFIX}")
        endif()
    endforeach()

    list(PREPEND CMAKE_PREFIX_PATH "${RNP_MERGED_PREFIX}")

    # Help CMake's FindZLIB locate the bundled static zlib library inside the archive
    set(ZLIB_INCLUDE_DIR "${RNP_MERGED_PREFIX}/include")
    find_library(ZLIB_LIBRARY
        NAMES zlibstatic zs zlib z zlibd zlibstaticd zsd
        PATHS "${RNP_MERGED_PREFIX}/lib"
        NO_DEFAULT_PATH
    )

    find_package(rnp CONFIG REQUIRED)

    if(RNP_HAS_DEBUG)
        set_property(TARGET RnpCore PROPERTY
            MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>"
        )
        set_target_properties(rnp::librnp PROPERTIES
            MAP_IMPORTED_CONFIG_RELWITHDEBINFO Release
            MAP_IMPORTED_CONFIG_MINSIZEREL Release
        )
    else()
        # Isolate /MT inside RnpCore.dll; consumers (pass-cpp / Qt) can freely use /MD or /MDd
        set_property(TARGET RnpCore PROPERTY
            MSVC_RUNTIME_LIBRARY "MultiThreaded"
        )
        set_target_properties(rnp::librnp PROPERTIES
            MAP_IMPORTED_CONFIG_DEBUG Release
            MAP_IMPORTED_CONFIG_RELWITHDEBINFO Release
            MAP_IMPORTED_CONFIG_MINSIZEREL Release
        )
    endif()

    target_link_libraries(RnpCore PRIVATE
        rnp::librnp
        crypt32
        ws2_32
        bcrypt
        gdi32
        advapi32
        user32
    )

elseif(UNIX)
    target_link_libraries(RnpCore PRIVATE librnp)
else()
    message(FATAL_ERROR "Unsupported platform for RnpCore")
endif()

# ============================================================
# Installation
# ============================================================
include(GNUInstallDirs)
install(TARGETS RnpCore
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
    LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
    ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
    COMPONENT cli
)

# ============================================================
# Packaging
# ============================================================
set(CPACK_PROJECT_NAME ${PROJECT_NAME})
set(CPACK_PROJECT_VERSION ${PROJECT_VERSION})
include(CPack)
