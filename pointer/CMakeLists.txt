# SPDX-License-Identifier: MIT
# Copyright (c) 2026 the Vice Life authors.
#
# Vice Life pointer:
#   vl_pointer.asi            the VISE plugin (src/plugin.cpp, src/platform_win.cpp + pointer_core)
#   vl_pointer_fakeplatform.asi  the TEST build: the same plugin code with tests/fake_platform.cpp instead of the Windows
#                             calls (no hook, no real window). plugin_smoke drives it. NEVER install it.
#   pointer_test.exe          console test of the game-free parts (tests/pointer_test.cpp + pointer_core)
#   plugin_smoke.exe          loads both .asi files with a stand-in VISE host (no game; the real one is never switched on)
#   luau_run.exe              a plain Luau VM (VISE's own Luau source) for tests/reader_test.luau
# x64, MSVC, static runtime. Plugin dependencies: Windows SDK (user32, dwmapi), the C++ standard library, VISE's SDK
# headers. The tests additionally compile VISE's plugins/luau/src/storage.cpp (its JSON serializer) and VISE's Luau
# source when they are there (read only).
cmake_minimum_required(VERSION 3.20)
project(vl_pointer VERSION 1.0.0 LANGUAGES CXX)

if(NOT MSVC OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "vl_pointer is built with MSVC for x64 only (-G \"Visual Studio 17 2022\" -A x64)")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")

# VISE_SRC: the root of a VISE source checkout (https://github.com/letilav0/VISE; the plugin was written for VISE 0.6.0),
# read only. Give it at configure time (cmake -DVISE_SRC=C:/path/to/VISE ...) or as the environment variable VISE_SRC
# (the first configure reads it). Only VISE's SDK headers (sdk/include) are needed for the plugin.
set(VISE_SRC "$ENV{VISE_SRC}" CACHE PATH "VISE source tree (read only): the root of a VISE checkout")
set(VISE_SDK_INCLUDE "${VISE_SRC}/sdk/include")
if(NOT EXISTS "${VISE_SDK_INCLUDE}/vise.hpp")
    message(FATAL_ERROR "VISE SDK headers not found in ${VISE_SDK_INCLUDE}: set VISE_SRC to the root of a VISE source checkout "
                        "(cmake -DVISE_SRC=<path> or the environment variable VISE_SRC)")
endif()

# Our own code: warning level 4, warnings are errors. /Brepro: the same sources give the same binary.
set(POINTER_CXX_OPTIONS /W4 /WX /permissive- /utf-8 /EHsc /Zc:__cplusplus /Zi /Brepro)
set(POINTER_CXX_DEFINES NOMINMAX WIN32_LEAN_AND_MEAN)
set(POINTER_LINK_OPTIONS /DEBUG /OPT:REF /OPT:ICF /Brepro /WX)

# The game-free part, shared by the plugin and the tests.
add_library(pointer_core STATIC src/pointer_core.cpp)
target_include_directories(pointer_core PUBLIC src)
target_compile_options(pointer_core PRIVATE ${POINTER_CXX_OPTIONS})
target_compile_definitions(pointer_core PRIVATE ${POINTER_CXX_DEFINES})

# The plugin.
add_library(vl_pointer SHARED src/plugin.cpp src/platform_win.cpp)
set_target_properties(vl_pointer PROPERTIES PREFIX "" SUFFIX ".asi")
target_include_directories(vl_pointer PRIVATE src "${VISE_SDK_INCLUDE}")
target_compile_options(vl_pointer PRIVATE ${POINTER_CXX_OPTIONS})
target_compile_definitions(vl_pointer PRIVATE ${POINTER_CXX_DEFINES})
target_link_options(vl_pointer PRIVATE ${POINTER_LINK_OPTIONS})
target_link_libraries(vl_pointer PRIVATE pointer_core user32 dwmapi)

# The TEST build: plugin.cpp as in the plugin, the platform calls answered by tests/fake_platform.cpp. Never installed.
add_library(vl_pointer_fakeplatform SHARED src/plugin.cpp tests/fake_platform.cpp)
set_target_properties(vl_pointer_fakeplatform PROPERTIES PREFIX "" SUFFIX ".asi")
target_include_directories(vl_pointer_fakeplatform PRIVATE src tests "${VISE_SDK_INCLUDE}")
target_compile_options(vl_pointer_fakeplatform PRIVATE ${POINTER_CXX_OPTIONS})
target_compile_definitions(vl_pointer_fakeplatform PRIVATE ${POINTER_CXX_DEFINES} POINTER_FAKE_PLATFORM=1)
target_link_options(vl_pointer_fakeplatform PRIVATE ${POINTER_LINK_OPTIONS})
target_link_libraries(vl_pointer_fakeplatform PRIVATE pointer_core user32)

# The unit test.
add_executable(pointer_test tests/pointer_test.cpp)
target_compile_options(pointer_test PRIVATE ${POINTER_CXX_OPTIONS})
target_compile_definitions(pointer_test PRIVATE ${POINTER_CXX_DEFINES})
target_link_options(pointer_test PRIVATE ${POINTER_LINK_OPTIONS})
target_link_libraries(pointer_test PRIVATE pointer_core)

set(VISE_STORAGE_SRC "${VISE_SRC}/plugins/luau/src/storage.cpp")
if(EXISTS "${VISE_STORAGE_SRC}")
    # VISE's code, compiled as VISE compiles it (not under our /W4 /WX).
    add_library(vise_storage_for_test STATIC "${VISE_STORAGE_SRC}")
    target_include_directories(vise_storage_for_test PUBLIC "${VISE_SRC}/plugins/luau/src")
    target_compile_options(vise_storage_for_test PRIVATE /W3 /permissive- /utf-8 /EHsc /Brepro)
    target_link_libraries(pointer_test PRIVATE vise_storage_for_test)
    target_compile_definitions(pointer_test PRIVATE POINTER_WITH_VISE_STORAGE=1)
    message(STATUS "pointer_test: with VISE's storage.cpp (${VISE_STORAGE_SRC})")
else()
    message(STATUS "pointer_test: VISE's storage.cpp not found; the serializer round trip is left out")
endif()

# The smoke test of both .asi files with a stand-in VISE host.
add_executable(plugin_smoke tests/plugin_smoke.cpp)
target_include_directories(plugin_smoke PRIVATE "${VISE_SDK_INCLUDE}" tests)
target_compile_options(plugin_smoke PRIVATE ${POINTER_CXX_OPTIONS})
target_compile_definitions(plugin_smoke PRIVATE ${POINTER_CXX_DEFINES} "POINTER_ASI_PATH=L\"$<TARGET_FILE:vl_pointer>\""
                           "POINTER_FAKE_ASI_PATH=L\"$<TARGET_FILE:vl_pointer_fakeplatform>\""
                           "POINTER_SOURCE_DIR=L\"${CMAKE_CURRENT_SOURCE_DIR}\"")
target_link_options(plugin_smoke PRIVATE ${POINTER_LINK_OPTIONS})
target_link_libraries(plugin_smoke PRIVATE pointer_core)
add_dependencies(plugin_smoke vl_pointer vl_pointer_fakeplatform)

# A plain Luau VM for the reader test, from the Luau source VISE 0.6.0 builds with (read only; built in our build folder).
# LUAU_SRC (optional): a Luau source tree (https://github.com/luau-lang/luau; a VISE build folder holds the one it uses
# under _deps/vise_luau-src). Give it as -DLUAU_SRC=<path> or the environment variable LUAU_SRC; without it the Luau
# reader test is left out.
set(LUAU_SRC "$ENV{LUAU_SRC}" CACHE PATH "Luau source tree (read only)")
if(LUAU_SRC AND EXISTS "${LUAU_SRC}/CMakeLists.txt")
    set(LUAU_BUILD_CLI OFF CACHE BOOL "" FORCE)
    set(LUAU_BUILD_TESTS OFF CACHE BOOL "" FORCE)
    set(LUAU_STATIC_CRT ON CACHE BOOL "" FORCE)
    add_subdirectory("${LUAU_SRC}" "${CMAKE_CURRENT_BINARY_DIR}/luau" EXCLUDE_FROM_ALL)
    add_executable(luau_run tests/luau_run.cpp)
    target_link_libraries(luau_run PRIVATE Luau.Compiler Luau.VM)
    target_compile_options(luau_run PRIVATE /W3 /utf-8 /EHsc /Brepro)
    message(STATUS "luau_run: with the Luau source in ${LUAU_SRC}")
else()
    message(STATUS "luau_run: no Luau source at ${LUAU_SRC}; the Luau reader test is left out")
endif()
