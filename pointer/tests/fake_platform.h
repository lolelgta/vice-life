// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - fake_platform.h: the control of the TEST build vl_pointer_fakeplatform.asi (the same plugin code,
// with tests/fake_platform.cpp in place of src/platform_win.cpp). It installs no hook and looks at no real window:
// plugin_smoke sets the foreground, the game window's size and the cursor, and injects mouse events, which the worker
// thread passes to the plugin's own hook callback exactly as Windows would. NEVER install this file.
#pragma once

#include <cstdint>

namespace fakeplat {

// One low-level mouse event: msg (WM_MOUSEMOVE, ...), the hook's point, the cursor position GetCursorPos gives while
// the hook runs, mouseData and the LLMHF_* flags.
struct Inject {
    uint32_t msg = 0;
    int32_t ptx = 0, pty = 0;
    int32_t curx = 0, cury = 0;
    uint32_t mouseData = 0;
    uint32_t flags = 0;
};

enum Op : int {
    kSetForeground = 1,  // a: 1 = a window of this process is in front
    kSetWindow = 2,      // a, b: the game window's client size (0, 0: no game window)
    kSetHookFail = 3,    // a: 1 = SetWindowsHookEx fails (error 5)
    kSetTickLostMs = 4,  // a: the worker's watchdog in ms
    kInject = 5,         // inj: one event, handled by the worker thread; returns 1 once handled (waits up to 2 s)
    kHooked = 6,         // returns 1 while a (fake) hook is installed
    kCallNext = 7,       // returns how many times the hook passed an event on (CallNextHookEx)
    kHookCalls = 8,      // returns how many events were given to the hook callback
    kLastWorkerTid = 9,  // returns the thread id of the last worker that installed the (fake) hook (0: none yet)
    // 1.0.1: the cursor clip. Default: ClipCursor refused (the plugin then reads movement as 1.0.0 did) and events
    // carry their hook point and cursor explicitly (Inject.pt*, cur*), as before.
    kSetClipAllowed = 10,  // a: 1 = ClipCursor works for the plugin
    kSetPhysical = 11,     // a: 1 = an injected move's ptx, pty are the MOUSE's movement: the fake OS cursor moves by it,
                           //    held inside the clip; the hook sees the new point, GetCursorPos the old one (as Windows)
    kSetOrigin = 12,       // a, b: the client area's top left in screen pixels
    kEnginePin = 13,       // the engine's capture: the OS cursor to the client centre and a 1x1 clip there
    kGetClip = 14,         // returns the clip: left | top << 16 | right << 32 | bottom << 48 (-1: no clip)
    kGetCursor = 15,       // returns the OS cursor: x | y << 32
    kSetClipRect = 16,     // a = left | top << 16, b = right | bottom << 16: someone else's clip (not 1x1)
    // 1.0.2: the game exe's import slot of GetRawInputData (it holds the fake original at the start) and the engine
    // reading raw packets through it. Default: not imported by name (the tap is unavailable: source hook only).
    kSetTapAvailable = 17,  // a: 1 = the fake exe imports GetRawInputData by name
    kRawPacket = 18,        // inj: msg = dwType (RIM_TYPEMOUSE 0), ptx / pty = lLastX / lLastY, flags = usFlags; the engine
                            //      calls through the slot with RID_INPUT (a = 1: a size query with no buffer first);
                            //      returns the call's result
    kTapSlot = 19,          // returns what the slot holds: 0 the original, 1 the plugin's pass-through, 2 another mod's tap
    kChainForeign = 20,     // another mod's tap goes over whatever the slot holds (and calls it)
    kUnchainForeign = 21,   // ... and takes itself out again
    kOrigCalls = 22,        // returns how many times the original GetRawInputData was called
    kPinned = 23,           // returns 1 once the plugin asked to pin itself
};

// Exported by the test build as "vl_pointer_fake_ctl".
using CtlFn = int64_t (*)(int op, int64_t a, int64_t b, const Inject* inj);

}  // namespace fakeplat
