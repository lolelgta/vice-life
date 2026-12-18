// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - platform.h: the Windows calls the worker thread makes. src/platform_win.cpp has the real ones
// (vl_pointer.asi); tests/fake_platform.cpp has stand-ins for the TEST build (vl_pointer_fakeplatform.asi), which
// installs no hook and looks at no real window.
#pragma once

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <atomic>
#include <cstddef>
#include <cstdint>

namespace plat {

struct GameWindow {
    HWND hwnd = nullptr;
    int32_t w = 0, h = 0;  // client size
    wchar_t cls[64] = {};  // window class (for the log)
};

// The worker thread, before anything else: per-monitor DPI awareness (v2, else v1) for this thread only, so the hook's
// points, GetCursorPos, GetClientRect, ClientToScreen and ClipCursor are all physical pixels (the game process's own DPI
// mode is not touched). 1.0.2: *text says what the thread had and what it got (for the ON line).
void prepare_thread(char* text, size_t n) noexcept;
// 1.0.2, the raw input tap (pointer_core.h says why). The game exe's import slots of GetRawInputData (by name) get
// `ours`; *orig gets what they held BEFORE the first slot changes (never `ours`). false: not put in; *text says where or
// why not. Called on the worker thread.
bool tap_install(void* ours, std::atomic<void*>* orig, char* text, size_t n) noexcept;
// The slots tap_install changed given back to `orig` where they still hold `ours`. *left: slots holding something else
// now (another mod's tap over ours: left alone, and ours must stay loaded). Returns the slots given back.
int tap_remove(void* ours, void* orig, int* left) noexcept;
// The original GetRawInputData, for the pass-through when it knows no original.
UINT raw_input_data(HRAWINPUT h, UINT cmd, LPVOID data, PUINT size, UINT header) noexcept;
// Keeps the module holding `addr` loaded for the life of the process (once a slot held our pass-through, a call may
// still come through another mod's tap chained over it).
bool pin_module(const void* addr) noexcept;
// WH_MOUSE_LL for the whole desktop, called on the worker thread (whose message loop then runs `proc`). nullptr: failed
// (GetLastError says why).
HHOOK set_hook(HOOKPROC proc, HMODULE module) noexcept;
bool unhook(HHOOK h) noexcept;
LRESULT call_next(int code, WPARAM wp, LPARAM lp) noexcept;
bool cursor_pos(POINT* p) noexcept;
// The foreground window belongs to this process.
bool foreground_is_ours() noexcept;
// The game window (pointer_core.h, window_eligible): false when there is none.
bool find_game_window(GameWindow* out) noexcept;
// The client size of a window found before; false when it is gone or has no usable size now (minimized).
bool client_size(const GameWindow& w, int32_t* cw, int32_t* ch) noexcept;
// The cursor clip (GetClipCursor / ClipCursor: nullptr = no clip), the cursor position (SetCursorPos) and a window's
// client rectangle in screen coordinates (GetClientRect + ClientToScreen). 1.0.1: while on and the game is in front the
// plugin owns the clip (pointer_core.h's header says why).
bool get_clip(RECT* r) noexcept;
bool set_clip(const RECT* r) noexcept;
bool set_cursor(int32_t x, int32_t y) noexcept;
bool client_rect_screen(const GameWindow& w, RECT* r) noexcept;
// Every message the worker's loop takes (the test build injects mouse events this way; the real build: nothing).
void on_thread_message(const MSG& m) noexcept;
// How long the worker waits without a plugin tick before it ends itself (the test build makes this short).
uint64_t tick_lost_ms() noexcept;

}  // namespace plat
