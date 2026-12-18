// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// luau_run: compiles and runs one Luau file in a plain Luau VM (the Luau source VISE 0.6.0 builds with; standard
// libraries, no sandbox, no VISE). Used for tests\reader_test.luau (plugin_smoke writes reader_test_run.luau).
// Exit 0: the script ran to the end; 1: it raised an error (or did not compile); 2: usage.
#include "lua.h"
#include "luacode.h"
#include "lualib.h"

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>

int main(int argc, char** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "usage: luau_run <file.luau>\n");
        return 2;
    }
    std::ifstream f(argv[1], std::ios::binary);
    if (!f) {
        std::fprintf(stderr, "luau_run: cannot open %s\n", argv[1]);
        return 2;
    }
    std::stringstream ss;
    ss << f.rdbuf();
    const std::string src = ss.str();
    size_t size = 0;
    char* bytecode = luau_compile(src.data(), src.size(), nullptr, &size);
    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    const int loaded = luau_load(L, "=test", bytecode, size, 0);
    std::free(bytecode);
    if (loaded != 0) {
        std::fprintf(stderr, "luau_run: %s\n", lua_tostring(L, -1));
        lua_close(L);
        return 1;
    }
    if (lua_pcall(L, 0, 0, 0) != 0) {
        std::fprintf(stderr, "luau_run: error: %s\n", lua_tostring(L, -1));
        lua_close(L);
        return 1;
    }
    lua_close(L);
    return 0;
}
