// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - fake_platform.cpp: platform.h for the TEST build (fake_platform.h). No hook is installed, no real
// window or cursor is looked at. Injected events reach the plugin's hook callback on the worker thread, through the
// worker's own message loop, as Windows would deliver them.
#include "platform.h"

#include "fake_platform.h"

#include <atomic>
#include <cstdio>
#include <cstring>

namespace {

constexpr UINT kInjectMsg = WM_APP + 0x52;

std::atomic<bool> g_fg{true};
std::atomic<int32_t> g_winW{0}, g_winH{0};
std::atomic<bool> g_hookFail{false};
std::atomic<uint64_t> g_tickLostMs{5000};
std::atomic<bool> g_hooked{false};
std::atomic<int64_t> g_callNext{0}, g_hookCalls{0};
std::atomic<HOOKPROC> g_proc{nullptr};
std::atomic<DWORD> g_workerTid{0};
std::atomic<DWORD> g_lastWorkerTid{0};

POINT g_cursor{};            // the worker thread's, while it hands an injected event to the hook
fakeplat::Inject g_slot{};   // the event being injected (one at a time)
HANDLE g_done = nullptr;     // set by the worker when the injected event was handled

const HWND kFakeHwnd = reinterpret_cast<HWND>(static_cast<uintptr_t>(0x5A5A0));

// 1.0.1: the clip and the OS cursor (the injecting thread and the worker take turns: the injector waits for g_done)
std::atomic<bool> g_clipAllowed{false};
std::atomic<bool> g_physical{false};
std::atomic<bool> g_clipOn{false};
RECT g_clip{};
POINT g_os{960, 540};
std::atomic<int32_t> g_originX{0}, g_originY{0};
const RECT kScreen{0, 0, 8000, 5000};

LONG clampl(LONG v, LONG lo, LONG hi) { return v < lo ? lo : (v > hi ? hi : v); }

// 1.0.2: the game exe's import slot of GetRawInputData and the engine that reads its raw packets through it
using RawFn = UINT(WINAPI*)(HRAWINPUT, UINT, LPVOID, PUINT, UINT);
std::atomic<bool> g_tapAvail{false};  // false: "the exe does not import GetRawInputData by name"
std::atomic<int64_t> g_origCalls{0};
std::atomic<bool> g_pinned{false};
RAWINPUT g_next{};                    // the packet the engine reads next
UINT g_nextRet = 0;

UINT WINAPI fakeOrig(HRAWINPUT, UINT cmd, LPVOID data, PUINT size, UINT) {
    g_origCalls.fetch_add(1);
    if (cmd != RID_INPUT) return static_cast<UINT>(-1);
    if (!data) {
        if (size) *size = sizeof(RAWINPUT);
        return 0;
    }
    std::memcpy(data, &g_next, sizeof(RAWINPUT));
    return g_nextRet;
}

std::atomic<void*> g_iatSlot{reinterpret_cast<void*>(&fakeOrig)};  // the exe's import slot
std::atomic<void*> g_foreignNext{nullptr};

// Another mod's tap chained over ours (VISF does the same on this engine family): it calls what the slot held.
UINT WINAPI foreignTap(HRAWINPUT h, UINT cmd, LPVOID data, PUINT size, UINT header) {
    return reinterpret_cast<RawFn>(g_foreignNext.load())(h, cmd, data, size, header);
}
bool g_tapOurs = false;  // tap_install changed the slot (the worker thread)

// The OS cursor held inside the clip (or the screen), as Windows does.
void holdCursor() {
    const RECT& r = g_clipOn.load() ? g_clip : kScreen;
    g_os.x = clampl(g_os.x, r.left, r.right - 1);
    g_os.y = clampl(g_os.y, r.top, r.bottom - 1);
}

}  // namespace

namespace plat {

void prepare_thread(char* text, size_t n) noexcept { snprintf(text, n, "fake platform: not changed"); }

bool tap_install(void* ours, std::atomic<void*>* orig, char* text, size_t n) noexcept {
    g_tapOurs = false;
    if (!g_tapAvail.load()) {
        snprintf(text, n, "fake.exe: GetRawInputData is not imported by name");
        return false;
    }
    void* v = g_iatSlot.load();
    if (v != ours) {
        orig->store(v);
        if (!g_iatSlot.compare_exchange_strong(v, ours)) {
            snprintf(text, n, "fake.exe: the slot changed while it was written");
            return false;
        }
    }
    g_tapOurs = true;
    snprintf(text, n, "fake.exe imports GetRawInputData from USER32.dll: 1 of 1 slot(s) now ours");
    return true;
}

int tap_remove(void* ours, void* orig, int* left) noexcept {
    *left = 0;
    if (!g_tapOurs) return 0;
    g_tapOurs = false;
    void* v = ours;
    if (orig && g_iatSlot.compare_exchange_strong(v, orig)) return 1;
    *left = 1;
    return 0;
}

UINT raw_input_data(HRAWINPUT h, UINT cmd, LPVOID data, PUINT size, UINT header) noexcept {
    return fakeOrig(h, cmd, data, size, header);
}

bool pin_module(const void*) noexcept {
    g_pinned.store(true);  // the test build is not really pinned (plugin_smoke frees it at the end)
    return true;
}

HHOOK set_hook(HOOKPROC proc, HMODULE) noexcept {
    if (g_hookFail.load()) {
        SetLastError(ERROR_ACCESS_DENIED);
        return nullptr;
    }
    g_proc.store(proc);
    g_workerTid.store(GetCurrentThreadId());
    g_lastWorkerTid.store(GetCurrentThreadId());
    g_hooked.store(true);
    return reinterpret_cast<HHOOK>(static_cast<uintptr_t>(0x1234));
}

bool unhook(HHOOK) noexcept {
    g_hooked.store(false);
    g_proc.store(nullptr);
    g_workerTid.store(0);
    return true;
}

LRESULT call_next(int, WPARAM, LPARAM) noexcept {
    g_callNext.fetch_add(1);
    return 0;
}

bool cursor_pos(POINT* p) noexcept {
    *p = g_cursor;
    return true;
}

bool foreground_is_ours() noexcept { return g_fg.load(); }

bool find_game_window(GameWindow* out) noexcept {
    const int32_t w = g_winW.load(), h = g_winH.load();
    if (w <= 0 || h <= 0) return false;
    *out = GameWindow{};
    out->hwnd = kFakeHwnd;
    out->w = w;
    out->h = h;
    wcscpy_s(out->cls, L"FakeGameWindow");
    return true;
}

bool client_size(const GameWindow& win, int32_t* cw, int32_t* ch) noexcept {
    const int32_t w = g_winW.load(), h = g_winH.load();
    if (win.hwnd != kFakeHwnd || w <= 0 || h <= 0) return false;
    *cw = w;
    *ch = h;
    return true;
}

bool get_clip(RECT* r) noexcept {
    *r = g_clipOn.load() ? g_clip : kScreen;
    return true;
}

bool set_clip(const RECT* r) noexcept {
    if (r == nullptr) {
        g_clipOn.store(false);
        return true;
    }
    if (!g_clipAllowed.load()) {
        SetLastError(ERROR_ACCESS_DENIED);
        return false;
    }
    g_clip = *r;
    g_clipOn.store(true);
    holdCursor();
    return true;
}

bool set_cursor(int32_t x, int32_t y) noexcept {
    g_os.x = x;
    g_os.y = y;
    holdCursor();
    return true;
}

bool client_rect_screen(const GameWindow& win, RECT* r) noexcept {
    const int32_t w = g_winW.load(), h = g_winH.load();
    if (win.hwnd != kFakeHwnd || w <= 0 || h <= 0) return false;
    r->left = g_originX.load();
    r->top = g_originY.load();
    r->right = r->left + w;
    r->bottom = r->top + h;
    return true;
}

void on_thread_message(const MSG& m) noexcept {
    if (m.message != kInjectMsg) return;
    const HOOKPROC proc = g_proc.load();
    MSLLHOOKSTRUCT s{};
    s.mouseData = g_slot.mouseData;
    s.flags = g_slot.flags;
    s.time = GetTickCount();
    POINT after{};
    const bool physical = g_physical.load() && g_slot.msg == WM_MOUSEMOVE;
    if (physical) {
        // the mouse moved by (ptx, pty): the cursor goes there, held in the clip; the hook sees the new point while
        // GetCursorPos still gives the old one (under a 1x1 clip both are the pin: no movement at all)
        const POINT before = g_os;
        g_os.x += g_slot.ptx;
        g_os.y += g_slot.pty;
        holdCursor();
        after = g_os;
        g_os = before;
        s.pt = after;
        g_cursor = before;
    } else {
        s.pt.x = g_slot.ptx;
        s.pt.y = g_slot.pty;
        g_cursor.x = g_slot.curx;
        g_cursor.y = g_slot.cury;
    }
    if (proc) {
        g_hookCalls.fetch_add(1);
        proc(HC_ACTION, g_slot.msg, reinterpret_cast<LPARAM>(&s));
    }
    if (physical) g_os = after;
    if (g_done) SetEvent(g_done);
}

uint64_t tick_lost_ms() noexcept { return g_tickLostMs.load(); }

}  // namespace plat

extern "C" __declspec(dllexport) int64_t vl_pointer_fake_ctl(int op, int64_t a, int64_t b, const fakeplat::Inject* inj) {
    switch (op) {
    case fakeplat::kSetForeground: g_fg.store(a != 0); return 1;
    case fakeplat::kSetWindow:
        g_winW.store(static_cast<int32_t>(a));
        g_winH.store(static_cast<int32_t>(b));
        return 1;
    case fakeplat::kSetHookFail: g_hookFail.store(a != 0); return 1;
    case fakeplat::kSetTickLostMs: g_tickLostMs.store(static_cast<uint64_t>(a)); return 1;
    case fakeplat::kInject: {
        const DWORD tid = g_workerTid.load();
        if (!inj || !tid) return 0;
        if (!g_done) g_done = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        ResetEvent(g_done);
        g_slot = *inj;
        if (!PostThreadMessageW(tid, kInjectMsg, 0, 0)) return 0;
        return WaitForSingleObject(g_done, 2000) == WAIT_OBJECT_0 ? 1 : 0;
    }
    case fakeplat::kHooked: return g_hooked.load() ? 1 : 0;
    case fakeplat::kCallNext: return g_callNext.load();
    case fakeplat::kHookCalls: return g_hookCalls.load();
    case fakeplat::kLastWorkerTid: return static_cast<int64_t>(g_lastWorkerTid.load());
    case fakeplat::kSetClipAllowed: g_clipAllowed.store(a != 0); return 1;
    case fakeplat::kSetPhysical: g_physical.store(a != 0); return 1;
    case fakeplat::kSetOrigin:
        g_originX.store(static_cast<int32_t>(a));
        g_originY.store(static_cast<int32_t>(b));
        return 1;
    case fakeplat::kEnginePin: {
        const LONG cx = g_originX.load() + g_winW.load() / 2, cy = g_originY.load() + g_winH.load() / 2;
        g_os = POINT{cx, cy};
        g_clip = RECT{cx, cy, cx + 1, cy + 1};
        g_clipOn.store(true);
        return 1;
    }
    case fakeplat::kGetClip: {
        if (!g_clipOn.load()) return -1;
        const RECT r = g_clip;
        return static_cast<int64_t>(r.left & 0xFFFF) | (static_cast<int64_t>(r.top & 0xFFFF) << 16)
            | (static_cast<int64_t>(r.right & 0xFFFF) << 32) | (static_cast<int64_t>(r.bottom & 0xFFFF) << 48);
    }
    case fakeplat::kGetCursor: return static_cast<int64_t>(static_cast<uint32_t>(g_os.x)) | (static_cast<int64_t>(g_os.y) << 32);
    case fakeplat::kSetClipRect:
        g_clip = RECT{static_cast<LONG>(a & 0xFFFF), static_cast<LONG>((a >> 16) & 0xFFFF), static_cast<LONG>(b & 0xFFFF),
                      static_cast<LONG>((b >> 16) & 0xFFFF)};
        g_clipOn.store(true);
        holdCursor();
        return 1;
    case fakeplat::kSetTapAvailable: g_tapAvail.store(a != 0); return 1;
    case fakeplat::kRawPacket: {
        // the engine reads one packet through the exe's slot: inj->msg = dwType, ptx / pty = lLastX / lLastY,
        // flags = usFlags; a = 1: a size query first (pData null), as some readers do
        if (!inj) return -1;
        g_next = RAWINPUT{};
        g_next.header.dwType = inj->msg;
        g_next.header.dwSize = sizeof(RAWINPUTHEADER) + (inj->msg == RIM_TYPEMOUSE ? sizeof(RAWMOUSE) : sizeof(RAWKEYBOARD));
        if (inj->msg == RIM_TYPEMOUSE) {
            g_next.data.mouse.usFlags = static_cast<USHORT>(inj->flags);
            g_next.data.mouse.lLastX = inj->ptx;
            g_next.data.mouse.lLastY = inj->pty;
        }
        g_nextRet = g_next.header.dwSize;
        const auto fn = reinterpret_cast<RawFn>(g_iatSlot.load());
        UINT size = sizeof(RAWINPUT);
        if (a == 1) (void)fn(reinterpret_cast<HRAWINPUT>(static_cast<uintptr_t>(0x77)), RID_INPUT, nullptr, &size, sizeof(RAWINPUTHEADER));
        RAWINPUT buf{};
        size = sizeof(buf);
        return static_cast<int64_t>(fn(reinterpret_cast<HRAWINPUT>(static_cast<uintptr_t>(0x77)), RID_INPUT, &buf, &size, sizeof(RAWINPUTHEADER)));
    }
    case fakeplat::kTapSlot: {
        void* v = g_iatSlot.load();
        if (v == reinterpret_cast<void*>(&fakeOrig)) return 0;
        if (v == reinterpret_cast<void*>(&foreignTap)) return 2;
        return 1;  // ours
    }
    case fakeplat::kChainForeign:
        g_foreignNext.store(g_iatSlot.load());
        g_iatSlot.store(reinterpret_cast<void*>(&foreignTap));
        return 1;
    case fakeplat::kUnchainForeign:
        g_iatSlot.store(g_foreignNext.load());
        return 1;
    case fakeplat::kOrigCalls: return g_origCalls.load();
    case fakeplat::kPinned: return g_pinned.load() ? 1 : 0;
    default: return -1;
    }
}
