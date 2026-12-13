// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
// The scan below follows letilav0/VISE plugins/vise-menu/src/scarlett_runtime.cpp (MIT): game_image_base() and
// check_pe_matches_scarlett().
//
// Vice Life wallet - game_base.cpp: mk::getGameBase(), the game image's base address. It replaces ViceHook's
// getGameBase() that an earlier, unpublished mod of ours used. Two ways, in this order:
//   1. VISE's own answer: vise_core_get_status().matched_image_base, asked through GetProcAddress on the already
//      loaded vise_core.dll (nothing is loaded; the core fills that field once it has matched the game image);
//   2. VISE's menu's way: walk the address space with VirtualQuery and take the first allocation that starts with a
//      PE64 header of this build's timestamp and image size.
// money.cpp's check() then checks the build stamp, the image size and the first bytes of every routine itself.
#include "money.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstring>

namespace mk {
namespace {

// vise_core_status_info_t's first 24 bytes (VISE_CORE_STATUS_INFO_V1_SIZE), from core/include/vise/core_runtime.h.
// Copied rather than included: that header is VISE's core, not its plugin SDK.
struct CoreStatusV1 {
    uint32_t size;
    int32_t state;
    uint32_t loaded_plugins;
    uint32_t failed_plugins;
    uint64_t matched_image_base;
};
static_assert(sizeof(CoreStatusV1) == 24, "VISE_CORE_STATUS_INFO_V1_SIZE");
static_assert(offsetof(CoreStatusV1, matched_image_base) == 16, "vise_core_status_info_t layout");
using GetStatusFn = int(__cdecl*)(CoreStatusV1*);

uint64_t g_found = 0;
bool g_looked = false;

bool readableRange(uint64_t p, size_t n) {
    if (p < 0x10000 || p + n < p || p + n > 0x00007FFFFFFF0000ull) return false;
    MEMORY_BASIC_INFORMATION mi;
    for (uint64_t q = p & ~0xFFFull; q < p + n; q += 0x1000)
        if (!VirtualQuery(reinterpret_cast<void*>(q), &mi, sizeof(mi)) || mi.State != MEM_COMMIT ||
            (mi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || !(mi.Protect & 0xEE))
            return false;
    return true;
}

__declspec(noinline) bool guardedCopy(uint64_t p, void* out, size_t n) {
    __try {
        memcpy(out, reinterpret_cast<const void*>(p), n);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

bool safeRead(uint64_t p, void* out, size_t n) { return readableRange(p, n) && guardedCopy(p, out, n); }

// VISE menu's check_pe_matches_scarlett(): a PE64 image of this build (timestamp and size).
bool peMatches(uint64_t base) {
    IMAGE_DOS_HEADER dos{};
    if (!safeRead(base, &dos, sizeof(dos)) || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew < 0 || dos.e_lfanew > 0x1000)
        return false;
    IMAGE_NT_HEADERS64 nt{};
    if (!safeRead(base + static_cast<uint64_t>(dos.e_lfanew), &nt, sizeof(nt))) return false;
    return nt.Signature == IMAGE_NT_SIGNATURE && nt.OptionalHeader.Magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC &&
           nt.OptionalHeader.SizeOfImage == kGameImageSize && nt.FileHeader.TimeDateStamp == kGameBuild;
}

__declspec(noinline) int guardedStatus(GetStatusFn fn, CoreStatusV1* st) {
    __try {
        return fn(st);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -1;
    }
}

uint64_t fromViseCore() {
    HMODULE core = GetModuleHandleW(L"vise_core.dll");  // only if it is already loaded; nothing is loaded here
    if (!core) {
        mk::logf("image base: vise_core.dll is not loaded in this process; scanning instead");
        return 0;
    }
    const auto fn = reinterpret_cast<GetStatusFn>(reinterpret_cast<void*>(GetProcAddress(core, "vise_core_get_status")));
    if (!fn) {
        mk::logf("image base: vise_core.dll has no vise_core_get_status; scanning instead");
        return 0;
    }
    CoreStatusV1 st{};
    st.size = sizeof(st);
    const int ok = guardedStatus(fn, &st);
    if (ok != 1) {
        mk::logf("image base: vise_core_get_status answered %d%s; scanning instead", ok, ok == -1 ? " (it faulted)" : "");
        return 0;
    }
    if (!st.matched_image_base)
        mk::logf("image base: VISE core (state %d) has no matched image yet; scanning instead", st.state);
    return st.matched_image_base;
}

// VISE menu's game_image_base(): the first allocation base that is a PE64 image of this build.
uint64_t scan() {
    uint64_t cursor = 0x10000u;
    MEMORY_BASIC_INFORMATION mbi{};
    while (VirtualQuery(reinterpret_cast<const void*>(cursor), &mbi, sizeof(mbi)) != 0u) {
        const uint64_t base = reinterpret_cast<uint64_t>(mbi.BaseAddress);
        const uint64_t next = base + mbi.RegionSize;
        if (mbi.State == MEM_COMMIT && mbi.AllocationBase == mbi.BaseAddress &&
            (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) == 0u && mbi.RegionSize >= sizeof(IMAGE_DOS_HEADER)) {
            if (peMatches(base)) return base;
        }
        if (next <= cursor) break;
        cursor = next;
    }
    return 0;
}

}  // namespace

void* getGameBase() {
    if (g_looked) return reinterpret_cast<void*>(g_found);
    g_looked = true;
    uint64_t base = fromViseCore();
    const char* how = "VISE core status";
    if (!base) {
        base = scan();
        how = "address-space scan";
    }
    g_found = base;
    if (base) mk::logf("image base: %llX (from the %s)", static_cast<unsigned long long>(base), how);
    else mk::logf("image base: not found (no PE64 image of build %08X, size %08X in this process)", kGameBuild, kGameImageSize);
    return reinterpret_cast<void*>(g_found);
}

}  // namespace mk
