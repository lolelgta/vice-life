// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - platform_win.cpp: the real Windows calls (platform.h). None of them sends a message to another
// thread's window (no GetWindowText, no SendMessage), so none can wait on the game's window thread.
#include "platform.h"

#include <dwmapi.h>

#include "pointer_core.h"

#include <cstdio>
#include <string>

namespace plat {

namespace {

const char* awarenessName(int a) {
    switch (a) {
    case 0: return "unaware";
    case 1: return "system aware";
    case 2: return "per-monitor aware";
    default: return "unknown";
    }
}

}  // namespace

void prepare_thread(char* text, size_t n) noexcept {
    snprintf(text, n, "not set (this Windows has no SetThreadDpiAwarenessContext)");
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    if (!user32) return;
    using SetCtxFn = DPI_AWARENESS_CONTEXT(WINAPI*)(DPI_AWARENESS_CONTEXT);
    using GetCtxFn = DPI_AWARENESS_CONTEXT(WINAPI*)();
    using AwFn = DPI_AWARENESS(WINAPI*)(DPI_AWARENESS_CONTEXT);
    using EqFn = BOOL(WINAPI*)(DPI_AWARENESS_CONTEXT, DPI_AWARENESS_CONTEXT);
    const auto set_ctx = reinterpret_cast<SetCtxFn>(reinterpret_cast<void*>(GetProcAddress(user32, "SetThreadDpiAwarenessContext")));
    const auto get_ctx = reinterpret_cast<GetCtxFn>(reinterpret_cast<void*>(GetProcAddress(user32, "GetThreadDpiAwarenessContext")));
    const auto aw = reinterpret_cast<AwFn>(reinterpret_cast<void*>(GetProcAddress(user32, "GetAwarenessFromDpiAwarenessContext")));
    const auto eq = reinterpret_cast<EqFn>(reinterpret_cast<void*>(GetProcAddress(user32, "AreDpiAwarenessContextsEqual")));
    if (!set_ctx) return;
    const int before = (get_ctx && aw) ? static_cast<int>(aw(get_ctx())) : -1;
    bool v2 = set_ctx(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) != nullptr;
    bool v1 = false;
    if (!v2) v1 = set_ctx(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE) != nullptr;
    const DPI_AWARENESS_CONTEXT now = get_ctx ? get_ctx() : nullptr;
    const bool isV2 = now && eq && eq(now, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    const int after = (now && aw) ? static_cast<int>(aw(now)) : -1;
    snprintf(text, n, "the worker thread is %s%s (it was %s%s)", awarenessName(after), isV2 ? " v2" : "", awarenessName(before),
             (v2 || v1) ? "" : "; SetThreadDpiAwarenessContext refused both per-monitor modes");
}

// ---- 1.0.2: the raw input tap ----------------------------------------------------------------------------------------

namespace {

constexpr int kMaxSlots = 4;
void** g_slots[kMaxSlots] = {};  // the slots tap_install changed (worker thread)
int g_nslots = 0;

void* readSlot(void** a) { return *reinterpret_cast<void* volatile*>(a); }

// One slot from `from` to `to` (an aligned 8-byte exchange: a caller reading the slot meanwhile gets either value).
bool swapSlot(void** a, void* from, void* to) {
    DWORD old = 0;
    if (!VirtualProtect(a, sizeof(void*), PAGE_READWRITE, &old)) return false;
    const bool ok = InterlockedCompareExchangePointer(a, to, from) == from;
    DWORD ignored = 0;
    VirtualProtect(a, sizeof(void*), old, &ignored);
    return ok;
}

std::string exeName() {
    wchar_t w[MAX_PATH * 2] = {};
    const DWORD n = GetModuleFileNameW(nullptr, w, static_cast<DWORD>(sizeof(w) / sizeof(w[0])));
    if (n == 0) return "the game exe";
    const wchar_t* base = w;
    for (const wchar_t* p = w; *p; ++p)
        if (*p == L'\\' || *p == L'/') base = p + 1;
    char out[160] = {};
    WideCharToMultiByte(CP_UTF8, 0, base, -1, out, static_cast<int>(sizeof(out)), nullptr, nullptr);
    return out[0] ? out : "the game exe";
}

}  // namespace

bool tap_install(void* ours, std::atomic<void*>* orig, char* text, size_t n) noexcept {
    g_nslots = 0;
    const std::string exe = exeName();
    const auto* base = reinterpret_cast<const unsigned char*>(GetModuleHandleW(nullptr));
    if (!base) {
        snprintf(text, n, "no main module");
        return false;
    }
    // the image's size from its own headers (mapped: the first page holds them)
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 0x1000) {
        snprintf(text, n, "%s: not a PE image", exe.c_str());
        return false;
    }
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
        snprintf(text, n, "%s: not a 64-bit PE image", exe.c_str());
        return false;
    }
    vlp::ImportSlot found[kMaxSlots];
    std::string why;
    const int k = vlp::find_import_slots(base, nt->OptionalHeader.SizeOfImage, "GetRawInputData", found, kMaxSlots, &why);
    if (k == 0) {
        snprintf(text, n, "%s: %s", exe.c_str(), why.c_str());
        return false;
    }
    void* first = nullptr;
    int already = 0, differ = 0, failed = 0;
    for (int i = 0; i < k; ++i) {
        void* v = readSlot(reinterpret_cast<void**>(const_cast<unsigned char*>(base) + found[i].iat_rva));
        if (v == ours) ++already;
        else if (v != nullptr && !first) first = v;
    }
    if (first) orig->store(first, std::memory_order_release);  // before any slot holds ours
    for (int i = 0; i < k; ++i) {
        void** a = reinterpret_cast<void**>(const_cast<unsigned char*>(base) + found[i].iat_rva);
        void* v = readSlot(a);
        if (v == ours) {
            g_slots[g_nslots++] = a;
        } else if (v == nullptr || v != first) {
            ++differ;  // another value than the first slot's: left alone (the pass-through knows one original)
        } else if (swapSlot(a, first, ours)) {
            g_slots[g_nslots++] = a;
        } else {
            ++failed;
        }
    }
    snprintf(text, n, "%s imports GetRawInputData from %s: %d of %d slot(s) now ours%s%s%s", exe.c_str(), found[0].dll, g_nslots, k,
             already ? " (some held ours already)" : "", differ ? "; slots with another value left alone" : "",
             failed ? "; a slot could not be written (VirtualProtect)" : "");
    return g_nslots > 0;
}

int tap_remove(void* ours, void* orig, int* left) noexcept {
    *left = 0;
    int back = 0;
    if (!orig) {
        HMODULE user32 = GetModuleHandleW(L"user32.dll");
        orig = user32 ? reinterpret_cast<void*>(GetProcAddress(user32, "GetRawInputData")) : nullptr;
    }
    for (int i = 0; i < g_nslots; ++i) {
        void** a = g_slots[i];
        if (orig && readSlot(a) == ours && swapSlot(a, ours, orig)) ++back;
        else ++*left;
    }
    g_nslots = 0;
    return back;
}

UINT raw_input_data(HRAWINPUT h, UINT cmd, LPVOID data, PUINT size, UINT header) noexcept {
    return GetRawInputData(h, cmd, data, size, header);
}

bool pin_module(const void* addr) noexcept {
    HMODULE m = nullptr;
    return GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                              reinterpret_cast<LPCWSTR>(addr), &m) != FALSE;
}

HHOOK set_hook(HOOKPROC proc, HMODULE module) noexcept { return SetWindowsHookExW(WH_MOUSE_LL, proc, module, 0); }

bool unhook(HHOOK h) noexcept { return h == nullptr || UnhookWindowsHookEx(h) != FALSE; }

LRESULT call_next(int code, WPARAM wp, LPARAM lp) noexcept { return CallNextHookEx(nullptr, code, wp, lp); }

bool cursor_pos(POINT* p) noexcept { return GetCursorPos(p) != FALSE; }

bool foreground_is_ours() noexcept {
    const HWND fg = GetForegroundWindow();
    if (!fg) return false;
    DWORD pid = 0;
    GetWindowThreadProcessId(fg, &pid);
    return pid != 0 && pid == GetCurrentProcessId();
}

namespace {

struct Search {
    DWORD pid = 0;
    GameWindow best{};
    int64_t best_area = 0;
};

BOOL CALLBACK onWindow(HWND hwnd, LPARAM lp) {
    auto& s = *reinterpret_cast<Search*>(lp);
    vlp::WindowFacts f;
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    f.same_process = pid != 0 && pid == s.pid;
    if (!f.same_process) return TRUE;
    f.visible = IsWindowVisible(hwnd) != FALSE;
    f.iconic = IsIconic(hwnd) != FALSE;
    DWORD cloaked = 0;
    f.cloaked = SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked))) && cloaked != 0;
    f.style = static_cast<uint32_t>(GetWindowLongPtrW(hwnd, GWL_STYLE));
    f.ex_style = static_cast<uint32_t>(GetWindowLongPtrW(hwnd, GWL_EXSTYLE));
    RECT rc{};
    if (GetClientRect(hwnd, &rc)) {
        f.client_w = rc.right - rc.left;
        f.client_h = rc.bottom - rc.top;
    }
    if (!vlp::window_eligible(f)) return TRUE;
    const int64_t area = static_cast<int64_t>(f.client_w) * f.client_h;
    if (vlp::window_better(area, s.best_area)) {
        s.best_area = area;
        s.best.hwnd = hwnd;
        s.best.w = f.client_w;
        s.best.h = f.client_h;
        s.best.cls[0] = L'\0';
        GetClassNameW(hwnd, s.best.cls, static_cast<int>(sizeof(s.best.cls) / sizeof(s.best.cls[0])));
    }
    return TRUE;
}

}  // namespace

bool find_game_window(GameWindow* out) noexcept {
    Search s;
    s.pid = GetCurrentProcessId();
    EnumWindows(onWindow, reinterpret_cast<LPARAM>(&s));
    if (!s.best.hwnd) return false;
    *out = s.best;
    return true;
}

bool client_size(const GameWindow& w, int32_t* cw, int32_t* ch) noexcept {
    if (!w.hwnd || !IsWindow(w.hwnd) || IsIconic(w.hwnd)) return false;
    RECT rc{};
    if (!GetClientRect(w.hwnd, &rc)) return false;
    const int32_t x = rc.right - rc.left, y = rc.bottom - rc.top;
    if (x <= 0 || y <= 0) return false;
    *cw = x;
    *ch = y;
    return true;
}

bool get_clip(RECT* r) noexcept { return GetClipCursor(r) != FALSE; }

bool set_clip(const RECT* r) noexcept { return ClipCursor(r) != FALSE; }

bool set_cursor(int32_t x, int32_t y) noexcept { return SetCursorPos(x, y) != FALSE; }

bool client_rect_screen(const GameWindow& w, RECT* r) noexcept {
    if (!w.hwnd || !IsWindow(w.hwnd) || IsIconic(w.hwnd)) return false;
    RECT rc{};
    if (!GetClientRect(w.hwnd, &rc) || rc.right <= rc.left || rc.bottom <= rc.top) return false;
    POINT tl{rc.left, rc.top}, br{rc.right, rc.bottom};
    if (!ClientToScreen(w.hwnd, &tl) || !ClientToScreen(w.hwnd, &br)) return false;
    r->left = tl.x;
    r->top = tl.y;
    r->right = br.x;
    r->bottom = br.y;
    return true;
}

void on_thread_message(const MSG&) noexcept {}

uint64_t tick_lost_ms() noexcept { return 5000; }

}  // namespace plat
