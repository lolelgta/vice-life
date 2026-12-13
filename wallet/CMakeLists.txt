# SPDX-License-Identifier: MIT
# Copyright (c) 2026 the Vice Life authors. See LICENSE.
#
# Vice Life wallet:
#   vicelife_wallet.asi  the VISE plugin (src/plugin.cpp, src/money.cpp, src/game_base.cpp + walletlink)
#   walletlink_test.exe  console test of the parts that need no game (tests/walletlink_test.cpp + walletlink)
#   plugin_smoke.exe     loads the built .asi with a stand-in VISE host and drives it (no game; tests/plugin_smoke.cpp)
#   vicelife_wallet_fakegame.asi  (1.1.3) the TEST build: the same plugin code, its game routines answered by
#                        tests/fake_game.cpp (WALLET_FAKE_GAME). plugin_smoke drives it through whole operations. NEVER
#                        install it: it is not the plugin.
# x64, MSVC, static runtime. Plugin dependencies: Windows SDK, the C++ standard library, VISE's SDK headers.
# The test additionally compiles VISE's own plugins/luau/src/storage.cpp (read from the VISE tree) when it is there,
# to check the finder against files written by vise.storage's real code.
cmake_minimum_required(VERSION 3.20)
project(vicelife_wallet VERSION 1.1.5 LANGUAGES CXX)

if(NOT MSVC OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "vicelife_wallet is built with MSVC for x64 only (-G \"Visual Studio 17 2022\" -A x64)")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")

# VISE_SRC: the root of a VISE source checkout (https://github.com/letilav0/VISE; this plugin was built against v0.3.2),
# read only. Give it at configure time (cmake -DVISE_SRC=C:/path/to/VISE ...) or as the environment variable VISE_SRC
# (the first configure reads it). Only VISE's SDK headers (sdk/include) are needed for the plugin.
set(VISE_SRC "$ENV{VISE_SRC}" CACHE PATH "VISE source tree (read only): the root of a VISE checkout")
set(VISE_SDK_INCLUDE "${VISE_SRC}/sdk/include")
if(NOT EXISTS "${VISE_SDK_INCLUDE}/vise.hpp")
    message(FATAL_ERROR "VISE SDK headers not found in ${VISE_SDK_INCLUDE}: set VISE_SRC to the root of a VISE source checkout "
                        "(cmake -DVISE_SRC=<path> or the environment variable VISE_SRC)")
endif()

# Our own code: warning level 4, warnings are errors. /Brepro: the same sources give the same binary.
set(WALLET_CXX_OPTIONS /W4 /WX /permissive- /utf-8 /EHsc /Zc:__cplusplus /Zi /Brepro)
set(WALLET_CXX_DEFINES NOMINMAX WIN32_LEAN_AND_MEAN)
set(WALLET_LINK_OPTIONS /DEBUG /OPT:REF /OPT:ICF /Brepro /WX)

# The game-free part, shared by the plugin and the test.
add_library(walletlink STATIC src/walletlink.cpp src/journal.cpp)  # (1.1.4) + the outcome journal
target_include_directories(walletlink PUBLIC src)
target_compile_options(walletlink PRIVATE ${WALLET_CXX_OPTIONS})
target_compile_definitions(walletlink PRIVATE ${WALLET_CXX_DEFINES})

# The plugin.
add_library(vicelife_wallet SHARED src/plugin.cpp src/money.cpp src/game_base.cpp)
set_target_properties(vicelife_wallet PROPERTIES PREFIX "" SUFFIX ".asi")
target_include_directories(vicelife_wallet PRIVATE src "${VISE_SDK_INCLUDE}")
target_compile_options(vicelife_wallet PRIVATE ${WALLET_CXX_OPTIONS})
target_compile_definitions(vicelife_wallet PRIVATE ${WALLET_CXX_DEFINES})
target_link_options(vicelife_wallet PRIVATE ${WALLET_LINK_OPTIONS})
target_link_libraries(vicelife_wallet PRIVATE walletlink)

# (1.1.3) The TEST build: plugin.cpp, money.cpp and game_base.cpp as in the plugin, with WALLET_FAKE_GAME, so money.cpp's
# gameFn() answers with tests/fake_game.cpp's stand-in routines and image. Built for plugin_smoke only; never installed.
add_library(vicelife_wallet_fakegame SHARED src/plugin.cpp src/money.cpp src/game_base.cpp tests/fake_game.cpp)
set_target_properties(vicelife_wallet_fakegame PROPERTIES PREFIX "" SUFFIX ".asi")
target_include_directories(vicelife_wallet_fakegame PRIVATE src tests "${VISE_SDK_INCLUDE}")
target_compile_options(vicelife_wallet_fakegame PRIVATE ${WALLET_CXX_OPTIONS})
target_compile_definitions(vicelife_wallet_fakegame PRIVATE ${WALLET_CXX_DEFINES} WALLET_FAKE_GAME=1)
target_link_options(vicelife_wallet_fakegame PRIVATE ${WALLET_LINK_OPTIONS})
target_link_libraries(vicelife_wallet_fakegame PRIVATE walletlink)

# The test.
add_executable(walletlink_test tests/walletlink_test.cpp)
target_compile_options(walletlink_test PRIVATE ${WALLET_CXX_OPTIONS})
target_compile_definitions(walletlink_test PRIVATE ${WALLET_CXX_DEFINES})
target_link_options(walletlink_test PRIVATE ${WALLET_LINK_OPTIONS})
target_link_libraries(walletlink_test PRIVATE walletlink)

# A smoke run of the built plugin with a stand-in VISE host (no game): init, ticks, request files, mailbox, shutdown.
add_executable(plugin_smoke tests/plugin_smoke.cpp)
target_include_directories(plugin_smoke PRIVATE "${VISE_SDK_INCLUDE}")
target_compile_options(plugin_smoke PRIVATE ${WALLET_CXX_OPTIONS})
target_compile_definitions(plugin_smoke PRIVATE ${WALLET_CXX_DEFINES} "WALLET_ASI_PATH=L\"$<TARGET_FILE:vicelife_wallet>\""
                           "WALLET_FAKE_ASI_PATH=L\"$<TARGET_FILE:vicelife_wallet_fakegame>\"")
target_include_directories(plugin_smoke PRIVATE tests)
target_link_options(plugin_smoke PRIVATE ${WALLET_LINK_OPTIONS})
target_link_libraries(plugin_smoke PRIVATE walletlink)
add_dependencies(plugin_smoke vicelife_wallet vicelife_wallet_fakegame)

set(VISE_STORAGE_SRC "${VISE_SRC}/plugins/luau/src/storage.cpp")
if(EXISTS "${VISE_STORAGE_SRC}")
    # VISE's code, compiled as VISE compiles it (not under our /W4 /WX).
    add_library(vise_storage_for_test STATIC "${VISE_STORAGE_SRC}")
    target_include_directories(vise_storage_for_test PUBLIC "${VISE_SRC}/plugins/luau/src")
    target_compile_options(vise_storage_for_test PRIVATE /W3 /permissive- /utf-8 /EHsc /Brepro)
    target_link_libraries(walletlink_test PRIVATE vise_storage_for_test)
    target_compile_definitions(walletlink_test PRIVATE WALLETLINK_WITH_VISE_STORAGE=1)
    message(STATUS "walletlink_test: with VISE's storage.cpp (${VISE_STORAGE_SRC})")
else()
    message(STATUS "walletlink_test: VISE's storage.cpp not found; the vise.storage round trip is left out")
endif()
