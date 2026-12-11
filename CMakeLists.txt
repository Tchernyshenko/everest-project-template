cmake_minimum_required(VERSION 3.16)

project(everest-project-template
    VERSION 0.1.0
    DESCRIPTION "EVerest project scaffold for ARM64 Linux"
    LANGUAGES CXX C
)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Каталог на плате задаёт board.env, не этот файл.
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
    set(CMAKE_INSTALL_PREFIX "${CMAKE_BINARY_DIR}/dist" CACHE PATH
        "Local prefix. The board path comes from board.env." FORCE)
endif()

option(BUILD_TESTING "Run EVerest/EDM unit tests" OFF)
option(DISABLE_EDM "Use find_package instead of EDM" OFF)
option(CMAKE_RUN_CLANG_TIDY "Run clang-tidy" OFF)

# everest-cmake лежит в $EVEREST_WORKSPACE (по умолчанию $HOME/Everest).
if(NOT EVEREST_WORKSPACE)
    if(DEFINED ENV{EVEREST_WORKSPACE} AND NOT "$ENV{EVEREST_WORKSPACE}" STREQUAL "")
        set(EVEREST_WORKSPACE "$ENV{EVEREST_WORKSPACE}")
    elseif(DEFINED ENV{HOME} AND NOT "$ENV{HOME}" STREQUAL "")
        set(EVEREST_WORKSPACE "$ENV{HOME}/Everest")
    endif()
endif()

set(_everest_cmake_hints "${EVEREST_WORKSPACE}/everest-cmake")
if(DEFINED ENV{EVEREST_CMAKE} AND NOT "$ENV{EVEREST_CMAKE}" STREQUAL "")
    list(PREPEND _everest_cmake_hints "$ENV{EVEREST_CMAKE}")
endif()

find_package(everest-cmake 0.1 REQUIRED
    COMPONENTS bundling
    PATHS ${_everest_cmake_hints}
)

if(NOT DISABLE_EDM)
    evc_setup_edm()
else()
    find_package(everest-core REQUIRED)
    find_package(PalSigslot REQUIRED)
endif()

ev_add_project()

add_subdirectory(config)
