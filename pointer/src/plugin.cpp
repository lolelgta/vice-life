// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - plugin.cpp: vl_pointer.asi, a VISE plugin that gives Luau scripts the mouse (position, movement,
// wheel, buttons) for Vice Life's furniture editor. VISE 0.6.0 gives Luau the mouse BUTTONS only, and a plugin cannot
// give Luau new functions, so the mouse is published in a 64-byte mailbox (pointer_core.h) that a script reads with
// vise.memory.read; its address is written at start-up to <bin>\scripts\lib\vicelife\pointer_addr.luau.
//
// The channel, built from what VISE already has:
//   Luau -> plugin  the VISE event bus: vise.events.emit("vl_pointer", { cmd = "on" | "off" | "center" | "beat",
//                   who = <token> }). VISE's Luau host forwards every emit to native listeners (subscribe_event) as
//                   compact JSON; the callback runs on the script tick thread, at once.
//   plugin -> Luau  the mailbox, read with vise.memory.read (luau\vl_pointer.luau does both sides).
//
// Dormant by default: until a script sends "on" the plugin only answers (the mailbox says off). No thread, no hook.
// While on: a worker thread with a message loop installs a low-level mouse hook (WH_MOUSE_LL). Each move adds the hook's
// point minus GetCursorPos (the movement, also when the game clips or re-centres the cursor) to dx, dy and moves a virtual
// cursor clamped to the game window's client area; the wheel adds notches; the buttons are kept as the hook sees them.
// The hook never swallows anything (always CallNextHookEx) and counts nothing while no window of the game's process is
// the foreground window. The hook callback allocates nothing, takes no lock and logs nothing; it writes the mailbox.
// Off again: "off" from the owner; no heartbeat from the owner for 2 s of tick time (a script reload or crash); the
// worker's own watchdog (no plugin tick for 5 s of wall time: VISE stopped calling the plugin, which happens without a
// shutdown call when VISE quarantines a plugin); VISE's shutdown. The worker holds a reference on this module and ends
// with FreeLibraryAndExitThread, so its code stays loaded while it runs.
//
// One writer at a time: the worker thread (the hook runs on it) writes the mailbox while it exists; the script thread
// writes it only when there is no worker (before CreateThread, after the worker has ended).
//
// No network, no process creation, no registry, no game code touched, no keyboard hook. Files: pointer_addr.luau
// (written once at start), vl_pointer.log beside the plugin.
//
// 1.0.1 THE CURSOR CLIP. An engine that takes its own mouse movement from Raw Input may pin the OS cursor while it has
// the mouse captured: larp-more-better clips it to a 1x1 rectangle at the client centre (larp-hle gameinput\mouse.rs).
// Under that clip the hook's point is GetCursorPos on every move, so the movement read as point minus cursor is 0 (a
// play session: 6,426 moves counted, the cursor never moved). So while on AND the game window is the foreground
// window, the worker owns the clip: it remembers the clip it found (GetClipCursor), sets the game window's client
// rectangle (screen coordinates), checks it every 50 ms and sets it again when something changed it (the engine clips
// again on capture, size, move and activate events), and lets it go at once when the game loses the foreground (never
// a clip on another program). While it owns the clip the cursor is the hook's point in client pixels (absolute), and
// dx, dy stay the movement. On every way out of on (off, heartbeat, the watchdog, shutdown) the worker puts the OS cursor
// on the client centre and the clip back as it was (a 1x1 one at the centre again), so the engine finds its captured
// state as it left it. No Raw Input of ours (the engine owns it: one target per device and process).
//
// 1.0.2 THE ENGINE'S RAW MOUSE STREAM. A play session with 1.0.1 (two monitors, a 4K screen): the movement read as
// hook point minus GetCursorPos drifted (about +163 / +120 per move, always positive) and the cursor moved by
// itself. So the MOVEMENT now comes from the engine's own Raw Input reads (source "raw", pointer_core.h): while on, the
// game exe's import slot(s) of GetRawInputData hold tapGetRawInputData, which calls the original and adds the relative
// moves of mouse packets read with RID_INPUT; nothing of the hook's point or of GetCursorPos reaches the cursor then, the
// cursor clip is never touched (the engine's capture stays as it is) and "center" moves the virtual cursor only. The hook
// keeps the wheel and the buttons. The engine reads raw packets only while it has the mouse captured: hook moves for 2 s
// with no packet switch to source "hook" (1.0.1's way: the clip ours, the movement point minus GetCursorPos on a per-monitor
// DPI aware thread; a jump longer than a third of the client width is a re-centre, not movement); 4 packets within 250 ms
// switch back (the clip given back as the engine left it). The slots go back at off where they still hold ours; once a
// slot held ours the module is pinned (another mod's tap chained over ours may call it later). The ON line says which
// source and why, the DPI awareness; the OFF line the raw packets, their sums, the cursor's range and the button presses
// inside / outside the client area.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <vise.hpp>

#include "platform.h"
#include "pointer_core.h"

#include <atomic>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <string>
#include <string_view>

namespace {

constexpr char kVersion[] = "1.0.2";
constexpr UINT kTimerMs = 50;              // the worker's housekeeping: focus, window size, watchdog, a fresh time_ms
constexpr uint64_t kWindowSearchMs = 1000; // the game window is looked for again this often (it may be recreated)
constexpr uint64_t kWindowRetryMs = 250;   // ... and this often while none is found
constexpr DWORD kStartWaitMs = 1000;       // the script thread waits this long for the worker to report the hook
constexpr DWORD kStopWaitMs = 1000;        // ... and this long for it to end
constexpr DWORD kShutdownWaitMs = 2000;
constexpr UINT kWakeMsg = WM_APP + 0x51;   // to the worker: look at the requests (stop, center, owner)
constexpr UINT kRawMsg = WM_APP + 0x53;    // 1.0.2, to the worker from the pass-through: raw movement is waiting
constexpr int kMaxSwitchLogged = 20;       // source switches logged per session
constexpr uint64_t kMaxLogBytes = 256u * 1024u;
constexpr int kMaxBadLogged = 20;          // bad commands logged per plugin session
constexpr int kMaxCenterLogged = 20;       // center commands logged per hook session

// The mailbox Luau reads. Its address is what pointer_addr.luau returns; it stays put while the plugin is loaded.
alignas(64) vlp::Mailbox g_mailbox = vlp::kMailboxInitial;
volatile vlp::Mailbox* mailbox() { return &g_mailbox; }

const vise_host_api_v1* g_api = nullptr;
vise_handle_t g_tick{}, g_event{};
std::filesystem::path g_pluginDir, g_binDir;
std::wstring g_logPath;

// ---- the script thread's state (tick and event callbacks) ------------------------------------------------------------
vlp::Controller g_ctl;
vlp::TickClock g_clock;
bool g_centerNow = false;  // a "center" to pass to the running worker
int g_badLogged = 0;
int g_centerLogged = 0;
uint64_t g_ignoredBeats = 0;

// The cursor: the worker's while it runs, the script thread's otherwise (handed over by CreateThread and the join).
vlp::Model g_model;

// ---- the worker ------------------------------------------------------------------------------------------------------
HANDLE g_thread = nullptr;
DWORD g_threadId = 0;
HANDLE g_ready = nullptr;  // set by the worker once the hook is in (or could not be put in)
bool g_stopping = false;   // the worker was told to stop and has not ended yet
std::atomic<bool> g_reqStop{false};
std::atomic<bool> g_reqCenter{false};
std::atomic<uint32_t> g_owner{0};
std::atomic<uint64_t> g_lastTickWall{0};  // GetTickCount64() at the last plugin tick (the worker's watchdog)
uint32_t g_startSession = 0;              // set before CreateThread
bool g_reqCenterAtStart = false;          // the worker's: a center was asked for with the "on"
uint32_t g_startReasonBits = 0;

// What the worker tells the script thread: the first part before it sets g_ready, the rest before it ends.
struct WorkerReport {
    bool hookOk = false;
    DWORD hookError = 0;
    bool windowFound = false;
    plat::GameWindow window{};
    vlp::OffReason endReason = vlp::OffReason::None;  // why it ended by itself (None: it was told to stop)
    uint64_t tickLostAfterMs = 0;
    DWORD loopError = 0;
    bool unhookOk = true;
    DWORD unhookError = 0;
    uint64_t windowChanges = 0;
    vlp::Stats stats;
    char clipStart[200] = {};  // 1.0.1: the clip found and the clip set when on began (or why none was set)
    char clipEnd[160] = {};    // 1.0.1: what the clip was put back to at the end
    char dpi[160] = {};        // 1.0.2: the worker thread's DPI awareness
    char source[260] = {};     // 1.0.2: the movement source at the start and why
    char tapEnd[160] = {};     // 1.0.2: what became of the import slots at the end
    vlp::Source endSource = vlp::Source::Hook;
};
WorkerReport g_report;

// ---- 1.0.2: the raw input tap (tapGetRawInputData runs on the ENGINE's raw input thread) -------------------------------
using RawFn = UINT(WINAPI*)(HRAWINPUT, UINT, LPVOID, PUINT, UINT);
std::atomic<void*> g_tapOrig{nullptr};        // what the slots held (the original); kept for the life of the process
std::atomic<bool> g_tapLive{false};           // the worker takes raw packets now (on, the tap in)
std::atomic<DWORD> g_tapTid{0};               // the worker thread (kRawMsg goes there)
std::atomic<bool> g_tapPosted{false};         // a kRawMsg is on its way (one at a time)
std::atomic<int64_t> g_tapDx{0}, g_tapDy{0};  // relative movement since the worker last took it
std::atomic<uint32_t> g_tapMoves{0}, g_tapAbs{0};
bool g_pinned = false;                        // this module is pinned (once a slot held ours)

// The pass-through in the game exe's import slot(s) of GetRawInputData. It always calls the original first and returns
// its result untouched; while on it adds the relative movement of mouse packets read with RID_INPUT and tells the worker
// (one message at a time). No allocation, no lock, no log.
UINT WINAPI tapGetRawInputData(HRAWINPUT h, UINT cmd, LPVOID data, PUINT size, UINT header) {
    const auto orig = reinterpret_cast<RawFn>(g_tapOrig.load(std::memory_order_acquire));
    const UINT r = (orig != nullptr && orig != &tapGetRawInputData) ? orig(h, cmd, data, size, header)
                                                                     : plat::raw_input_data(h, cmd, data, size, header);
    if (!g_tapLive.load(std::memory_order_acquire)) return r;
    const vlp::RawDelta d = vlp::raw_delta(cmd, data, r);
    if (d.kind == vlp::RawKind::Move) {
        g_tapDx.fetch_add(d.dx, std::memory_order_relaxed);
        g_tapDy.fetch_add(d.dy, std::memory_order_relaxed);
        g_tapMoves.fetch_add(1, std::memory_order_release);
    } else if (d.kind == vlp::RawKind::Absolute) {
        g_tapAbs.fetch_add(1, std::memory_order_release);
    } else {
        return r;
    }
    if (!g_tapPosted.exchange(true, std::memory_order_acq_rel)) {
        const DWORD tid = g_tapTid.load(std::memory_order_acquire);
        if (tid == 0 || !PostThreadMessageW(tid, kRawMsg, 0, 0)) g_tapPosted.store(false, std::memory_order_release);
    }
    return r;
}

// The worker thread's own state (the hook callback runs on that thread too).
struct WorkerState {
    HHOOK hook = nullptr;
    plat::GameWindow win{};
    bool windowOk = false;
    bool fg = false;
    uint64_t nextSearch = 0;
    uint64_t windowChanges = 0;
    uint32_t session = 0;
    uint32_t reasonBits = 0;
    double qpf = 1.0;
    vlp::Stats stats;
    // 1.0.1: the cursor clip
    bool clipOwned = false;   // our clip (the client rectangle) is set now
    RECT clipOurs{};          // ... and this is it
    bool clipOrigKnown = false;
    RECT clipOrig{};          // the clip found when we took it (put back at the end)
    RECT clipOrigClient{};    // the client rectangle then (a 1x1 clip goes back to the same spot when the window did not move)
    bool clipFailed = false;  // ClipCursor refused: relative movement only (said once)
    bool clipLogged = false;
    // 1.0.2
    vlp::SourceChoice choice;      // which source moves the cursor
    vlp::Source loggedSrc = vlp::Source::Hook;
    int switchLogged = 0;
    bool tapIn = false;            // the pass-through is in the slot(s)
    RECT client{};                 // the client area in screen pixels (buttons inside / outside), every kTimerMs
    bool clientOk = false;
    bool havePt = false;           // source hook: the last hook point (the coordinate check)
    POINT lastPt{};
    char giveBack[160] = {};       // the clip given back when the source went to raw (logged by the housekeeping)
};
WorkerState g_w;

// ---- the log ---------------------------------------------------------------------------------------------------------

void logf(const char* fmt, ...) {
    if (g_logPath.empty()) return;
    char msg[1024];
    va_list ap;
    va_start(ap, fmt);
    const int m = vsnprintf(msg, sizeof(msg), fmt, ap);
    va_end(ap);
    if (m < 0) snprintf(msg, sizeof(msg), "(a log line could not be formatted: %s)", fmt);
    SYSTEMTIME st;
    GetLocalTime(&st);
    char line[1152];
    int n = snprintf(line, sizeof(line), "%04u-%02u-%02u %02u:%02u:%02u.%03u %s\n", st.wYear, st.wMonth, st.wDay, st.wHour,
                     st.wMinute, st.wSecond, st.wMilliseconds, msg);
    if (n < 0) return;
    if (n >= static_cast<int>(sizeof(line))) {
        n = static_cast<int>(sizeof(line)) - 1;
        line[n - 1] = '\n';
    }
    bool fresh = false;
    WIN32_FILE_ATTRIBUTE_DATA fa{};
    if (GetFileAttributesExW(g_logPath.c_str(), GetFileExInfoStandard, &fa))
        fresh = ((static_cast<uint64_t>(fa.nFileSizeHigh) << 32) | fa.nFileSizeLow) >= kMaxLogBytes;
    HANDLE h = CreateFileW(g_logPath.c_str(), fresh ? GENERIC_WRITE : FILE_APPEND_DATA,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, fresh ? CREATE_ALWAYS : OPEN_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD wrote = 0;
    if (fresh) {
        static const char kNote[] = "(the log passed 256 KB and was started afresh)\n";
        WriteFile(h, kNote, static_cast<DWORD>(sizeof(kNote) - 1), &wrote, nullptr);
    }
    WriteFile(h, line, static_cast<DWORD>(n), &wrote, nullptr);
    CloseHandle(h);
}

std::string utf8(const wchar_t* w) {
    if (!w || !*w) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
    if (n <= 1) return "?";
    std::string s(static_cast<size_t>(n - 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w, -1, s.data(), n, nullptr, nullptr);
    return s;
}

// ---- the worker thread -----------------------------------------------------------------------------------------------

bool sameRect(const RECT& a, const RECT& b) noexcept {
    return a.left == b.left && a.top == b.top && a.right == b.right && a.bottom == b.bottom;
}

bool tinyRect(const RECT& r) noexcept { return r.right - r.left <= 1 && r.bottom - r.top <= 1; }

void rectText(char* out, size_t n, const RECT& r) noexcept {
    snprintf(out, n, "%ld,%ld,%ld,%ld (%ldx%ld)", static_cast<long>(r.left), static_cast<long>(r.top), static_cast<long>(r.right),
             static_cast<long>(r.bottom), static_cast<long>(r.right - r.left), static_cast<long>(r.bottom - r.top));
}

// Lets our clip go (no clip at all): the game lost the foreground, or the window is gone. Never a clip on another program.
void clipRelease(bool lostForeground) noexcept {
    if (!g_w.clipOwned) return;
    plat::set_clip(nullptr);
    g_w.clipOwned = false;
    if (lostForeground) ++g_w.stats.clip_released;
}

// The clip in line with the state (worker thread; at the start and every kTimerMs). firstLog: where the once-per-on line
// goes (the report at the start, the log later).
void clipEnsure() noexcept {
    if (!g_w.fg || !g_w.windowOk) {
        clipRelease(!g_w.fg);
        return;
    }
    if (g_w.clipFailed) return;
    RECT want{};
    if (!plat::client_rect_screen(g_w.win, &want)) return;
    RECT now{};
    const bool haveNow = plat::get_clip(&now);
    if (g_w.clipOwned && haveNow && sameRect(now, want)) return;  // ours, in place
    if (g_w.clipOwned) {
        ++g_w.stats.clip_reapplied;  // the game clipped again (or the window moved): set again
        if (haveNow && !sameRect(now, g_w.clipOurs)) {
            g_w.clipOrig = now;  // 1.0.2: the game's newest clip is what goes back (at off, or when the source goes raw)
            g_w.clipOrigKnown = true;
            g_w.clipOrigClient = want;
        }
    } else if (haveNow) {
        g_w.clipOrig = now;  // what was there before we took it: put back at the end
        g_w.clipOrigKnown = true;
        g_w.clipOrigClient = want;
    }
    if (!plat::set_clip(&want)) {
        const DWORD e = GetLastError();
        g_w.clipOwned = false;
        g_w.clipFailed = true;
        char line[200];
        snprintf(line, sizeof(line), "the cursor clip could not be set (ClipCursor error %lu): movement is read as before",
                 static_cast<unsigned long>(e));
        if (!g_w.clipLogged) {
            g_w.clipLogged = true;
            if (g_ready && WaitForSingleObject(g_ready, 0) != WAIT_OBJECT_0) snprintf(g_report.clipStart, sizeof(g_report.clipStart), "%s", line);
            else logf("%s", line);
        }
        return;
    }
    g_w.clipOwned = true;
    g_w.clipOurs = want;
    if (!g_w.clipLogged) {
        g_w.clipLogged = true;
        char found[80], set[80];
        if (g_w.clipOrigKnown) rectText(found, sizeof(found), g_w.clipOrig);
        else snprintf(found, sizeof(found), "unreadable");
        rectText(set, sizeof(set), want);
        char line[200];
        snprintf(line, sizeof(line), "cursor clip found %s%s, set %s (the client area)", found,
                 g_w.clipOrigKnown && tinyRect(g_w.clipOrig) ? " = the game's 1x1 pin" : "", set);
        if (g_ready && WaitForSingleObject(g_ready, 0) != WAIT_OBJECT_0) snprintf(g_report.clipStart, sizeof(g_report.clipStart), "%s", line);
        else logf("%s (taken after on: the game came to the front, or the movement source went to the hook)", line);
    }
}

// Our clip given back (the source went to raw, or on ends): the OS cursor on the client centre and the clip as the game
// left it (its newest). *out says what was done.
void clipGiveBack(char* out, size_t n) noexcept {
    if (!g_w.clipOwned) {
        snprintf(out, n, "%s", g_w.clipLogged ? "the clip was not ours: left alone" : "no clip was taken");
        return;
    }
    RECT current{};
    if (plat::get_clip(&current) && !sameRect(current, g_w.clipOurs)) {
        // the game set its own clip since our last look (it captured the mouse): that one stays
        g_w.clipOwned = false;
        g_w.havePt = false;
        char r[80];
        rectText(r, sizeof(r), current);
        snprintf(out, n, "the game had set its own clip again (%s): left as it is", r);
        return;
    }
    RECT client{};
    if (!g_w.fg || !plat::client_rect_screen(g_w.win, &client)) {
        plat::set_clip(nullptr);
        g_w.clipOwned = false;
        snprintf(out, n, "released (the game was not in front or its window is gone)");
        return;
    }
    const LONG cx = (client.left + client.right) / 2, cy = (client.top + client.bottom) / 2;
    RECT back{};
    bool haveBack = g_w.clipOrigKnown;
    if (haveBack) {
        back = g_w.clipOrig;
        if (tinyRect(back) && !sameRect(client, g_w.clipOrigClient)) back = RECT{cx, cy, cx + 1, cy + 1};  // the window moved
    }
    const LONG px = (haveBack && tinyRect(back)) ? back.left : cx, py = (haveBack && tinyRect(back)) ? back.top : cy;
    plat::set_cursor(px, py);
    if (haveBack) plat::set_clip(&back);
    else plat::set_clip(nullptr);
    g_w.clipOwned = false;
    g_w.havePt = false;  // the OS cursor was moved
    char r[80];
    if (haveBack) rectText(r, sizeof(r), back);
    else snprintf(r, sizeof(r), "none (the old one was unreadable)");
    snprintf(out, n, "cursor put on %ld,%ld, clip put back to %s", static_cast<long>(px), static_cast<long>(py), r);
}

// At the end of on (every way out passes here).
void clipRestore() noexcept { clipGiveBack(g_report.clipEnd, sizeof(g_report.clipEnd)); }

// A center: the virtual cursor to the middle. Source hook with the clip ours: the OS cursor there too (both agree).
// Source raw: the virtual cursor only (the engine's cursor is left alone).
void centerNow() noexcept {
    g_model.center();
    if (g_model.w > 0 && g_model.h > 0) g_w.stats.see(g_model.x, g_model.y);
    if (g_w.choice.src == vlp::Source::Hook && g_w.clipOwned && g_model.w > 0 && g_model.h > 0) {
        plat::set_cursor(g_w.clipOurs.left + g_model.w / 2, g_w.clipOurs.top + g_model.h / 2);
        g_w.havePt = false;
    }
}

void publishWorker() noexcept {
    uint32_t f = vlp::kFlagOn | g_w.reasonBits;
    if (g_w.hook) f |= vlp::kFlagHook;
    if (g_w.windowOk) f |= vlp::kFlagWindow;
    if (g_w.fg) f |= vlp::kFlagForeground;
    if (g_w.choice.src == vlp::Source::Raw) f |= vlp::kFlagRaw;
    vlp::publish(mailbox(), vlp::make_payload(g_model, f, g_owner.load(std::memory_order_relaxed), g_w.session, GetTickCount64()));
    ++g_w.stats.updates;
}

// One hook call (worker thread). No allocation, no lock, no log.
void onMouse(uint32_t msg, const MSLLHOOKSTRUCT& s) noexcept {
    LARGE_INTEGER t0{};
    QueryPerformanceCounter(&t0);
    const vlp::MouseEvent e = vlp::classify(msg, s.mouseData);
    if (e.kind == vlp::Kind::Ignore) return;
    const bool fg = plat::foreground_is_ours();
    bool changed = false;
    if (fg != g_w.fg) {
        g_w.fg = fg;
        changed = true;
        if (!fg) {
            g_model.buttons = 0;  // released somewhere else, never seen: not held
            clipRelease(true);    // at once: never a clip on another program
        }
    }
    if (!fg) {
        ++g_w.stats.not_foreground;
        if (changed) publishWorker();
        return;
    }
    switch (e.kind) {
    case vlp::Kind::Move: {
        if (vlp::injected(s.flags)) {
            ++g_w.stats.injected_moves;
            g_w.havePt = false;  // the cursor was put somewhere: no coordinate check across it
            break;
        }
        if (g_w.choice.src == vlp::Source::Raw) {
            // 1.0.2: the raw stream moves the cursor; nothing of the hook's point reaches it. Hook moves for kRawWaitMs
            // with no raw packet: the engine does not read raw input now, the hook takes over from this move on.
            ++g_w.stats.hook_moves_raw;
            if (!g_w.choice.hook_move(GetTickCount64())) break;
            ++g_w.stats.to_hook;
            g_w.havePt = false;
        }
        POINT cur{};
        if (!plat::cursor_pos(&cur)) {
            ++g_w.stats.no_cursor;
            break;
        }
        const int32_t dx = vlp::hook_delta(s.pt.x, cur.x), dy = vlp::hook_delta(s.pt.y, cur.y);
        if (g_w.havePt) {  // the same movement read from the hook's points alone: two coordinate spaces if they differ
            const int64_t px = static_cast<int64_t>(s.pt.x) - g_w.lastPt.x, py = static_cast<int64_t>(s.pt.y) - g_w.lastPt.y;
            if (px - dx > 2 || dx - px > 2 || py - dy > 2 || dy - py > 2) ++g_w.stats.space_mismatch;
        }
        g_w.lastPt = s.pt;
        g_w.havePt = true;
        if (vlp::is_recentre(dx, dy, g_model.w)) {  // the cursor was put back (a re-centre), not moved by the hand
            ++g_w.stats.recentres;
            break;
        }
        if (dx == 0 && dy == 0) ++g_w.stats.zero_moves;
        g_model.move(dx, dy);  // 1.0.2: relative only (1.0.1 followed the OS cursor while the clip was ours)
        if (g_model.w > 0) g_w.stats.see(g_model.x, g_model.y);
        ++g_w.stats.moves;
        changed = true;
        break;
    }
    case vlp::Kind::Wheel:
        g_model.wheel(e.wheel);
        ++g_w.stats.wheels;
        changed = true;
        break;
    case vlp::Kind::Button:
        g_model.button(e.button, e.down);
        ++g_w.stats.buttons;
        if (e.down) {
            const bool inside = g_w.clientOk && s.pt.x >= g_w.client.left && s.pt.x < g_w.client.right && s.pt.y >= g_w.client.top &&
                                s.pt.y < g_w.client.bottom;
            if (inside) ++g_w.stats.buttons_inside;
            else ++g_w.stats.buttons_outside;
        }
        changed = true;
        break;
    default: break;
    }
    if (changed) publishWorker();
    LARGE_INTEGER t1{};
    QueryPerformanceCounter(&t1);
    const double us = static_cast<double>(t1.QuadPart - t0.QuadPart) * 1e6 / g_w.qpf;
    if (us > g_w.stats.max_hook_us) g_w.stats.max_hook_us = us;
}

LRESULT CALLBACK mouseProc(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION && lp != 0) onMouse(static_cast<uint32_t>(wp), *reinterpret_cast<const MSLLHOOKSTRUCT*>(lp));
    return plat::call_next(code, wp, lp);  // never swallowed
}

void findWindow(uint64_t now) noexcept {
    plat::GameWindow w;
    if (plat::find_game_window(&w)) {
        if (w.hwnd != g_w.win.hwnd) ++g_w.windowChanges;
        g_w.win = w;
        g_w.windowOk = true;
        g_model.set_client(w.w, w.h);
        g_w.nextSearch = now + kWindowSearchMs;
    } else {
        g_w.windowOk = false;
        g_w.nextSearch = now + kWindowRetryMs;
    }
}

// 1.0.2: a source switch, said once it happened (from the housekeeping: never inside the hook callback).
void logSource() noexcept {
    if (g_w.choice.src == g_w.loggedSrc) return;
    g_w.loggedSrc = g_w.choice.src;
    if (++g_w.switchLogged > kMaxSwitchLogged) return;
    if (g_w.choice.src == vlp::Source::Hook)
        logf("movement source now: the hook (the mouse moved for %llu ms with no raw packet: the engine does not read raw "
             "input now, e.g. it let the mouse go); the plugin takes the cursor clip",
             static_cast<unsigned long long>(vlp::kRawWaitMs));
    else
        logf("movement source now: raw input (%u raw packets within %llu ms: the engine reads raw input again, e.g. it "
             "captured the mouse); our clip given back: %s",
             vlp::kRawBurst, static_cast<unsigned long long>(vlp::kRawBurstMs), g_w.giveBack[0] ? g_w.giveBack : "-");
    if (g_w.switchLogged == kMaxSwitchLogged) logf("(further source switches are not logged in this session)");
}

// 1.0.2: the raw movement the pass-through gathered (worker thread, on kRawMsg).
void takeRaw() noexcept {
    g_tapPosted.store(false, std::memory_order_release);  // first: packets from now on post again
    const uint32_t n = g_tapMoves.exchange(0, std::memory_order_acquire);
    const uint32_t na = g_tapAbs.exchange(0, std::memory_order_acquire);
    const int64_t dx = g_tapDx.exchange(0, std::memory_order_relaxed), dy = g_tapDy.exchange(0, std::memory_order_relaxed);
    g_w.stats.raw_absolute += na;
    if (n == 0) return;
    g_w.stats.raw_packets += n;
    g_w.stats.raw_sum_dx += dx;
    g_w.stats.raw_sum_dy += dy;
    if (!g_w.fg) {
        g_w.stats.raw_not_foreground += n;
        return;
    }
    const bool wasRaw = g_w.choice.src == vlp::Source::Raw;
    if (g_w.choice.raw_packets(GetTickCount64(), n)) {
        // the engine reads raw input again (it captured the mouse): the raw stream moves the cursor; our clip goes back
        ++g_w.stats.to_raw;
        clipGiveBack(g_w.giveBack, sizeof(g_w.giveBack));
        publishWorker();
        logSource();  // (the message loop, not the hook callback: the log may be written here)
    }
    if (!wasRaw) return;  // the packets that brought the switch: the hook counted their movement already
    const auto clamp = [](int64_t v) {
        return static_cast<int32_t>(v < INT32_MIN ? INT32_MIN : (v > INT32_MAX ? INT32_MAX : v));
    };
    g_model.move(clamp(dx), clamp(dy));
    if (g_model.w > 0) g_w.stats.see(g_model.x, g_model.y);
    g_w.stats.raw_used += n;
    publishWorker();
}

// Every kTimerMs. true: the worker ends (its watchdog).
bool housekeeping() noexcept {
    const uint64_t now = GetTickCount64();
    const uint64_t last = g_lastTickWall.load(std::memory_order_acquire);
    if (now > last && now - last > plat::tick_lost_ms()) {
        g_report.endReason = vlp::OffReason::TickLost;
        g_report.tickLostAfterMs = now - last;
        return true;
    }
    const bool fg = plat::foreground_is_ours();
    if (fg != g_w.fg) {
        g_w.fg = fg;
        if (!fg) g_model.buttons = 0;
    }
    if (now >= g_w.nextSearch) {
        findWindow(now);
    } else if (g_w.windowOk) {
        int32_t cw = 0, ch = 0;
        if (plat::client_size(g_w.win, &cw, &ch)) {
            g_model.set_client(cw, ch);
        } else {
            g_w.windowOk = false;
            g_w.nextSearch = now + kWindowRetryMs;
        }
    }
    g_w.clientOk = g_w.windowOk && plat::client_rect_screen(g_w.win, &g_w.client);
    if (g_w.choice.tick(now)) {
        ++g_w.stats.to_hook;
        g_w.havePt = false;
    }
    if (g_w.choice.src == vlp::Source::Hook) clipEnsure();                         // 1.0.1's way
    else if (g_w.clipOwned) clipGiveBack(g_w.giveBack, sizeof(g_w.giveBack));  // raw: the clip is never ours
    logSource();
    if (g_reqCenter.exchange(false)) centerNow();
    publishWorker();
    return false;
}

DWORD WINAPI workerMain(LPVOID param) {
    const HMODULE ref = static_cast<HMODULE>(param);
    plat::prepare_thread(g_report.dpi, sizeof(g_report.dpi));  // before any cursor, window or clip call
    // Windows removes a low-level hook without a word when its thread answers too slowly (LowLevelHooksTimeout); this
    // thread sleeps in GetMessage between events, so a high priority costs nothing and keeps it answering under load.
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
    MSG msg{};
    PeekMessageW(&msg, nullptr, WM_USER, WM_USER, PM_NOREMOVE);  // this thread's message queue
    g_w = WorkerState{};
    g_w.session = g_startSession;
    g_w.reasonBits = g_startReasonBits;
    LARGE_INTEGER f{};
    QueryPerformanceFrequency(&f);
    g_w.qpf = f.QuadPart > 0 ? static_cast<double>(f.QuadPart) : 1.0;
    g_w.fg = plat::foreground_is_ours();
    findWindow(GetTickCount64());
    g_w.clientOk = g_w.windowOk && plat::client_rect_screen(g_w.win, &g_w.client);
    g_reqCenterAtStart = g_reqCenter.exchange(false);
    g_model.center();  // 1.0.2: every on starts in the middle
    g_report.windowFound = g_w.windowOk;
    g_report.window = g_w.win;
    g_w.choice.start(false);

    g_w.hook = plat::set_hook(mouseProc, ref);
    if (!g_w.hook) {
        g_report.hookError = GetLastError();
        g_report.endReason = vlp::OffReason::HookFailed;
        SetEvent(g_ready);
        FreeLibraryAndExitThread(ref, 1);
    }
    g_report.hookOk = true;

    // 1.0.2: the raw input tap (only with the hook in: a failed start changes nothing)
    g_tapDx.store(0);
    g_tapDy.store(0);
    g_tapMoves.store(0);
    g_tapAbs.store(0);
    g_tapPosted.store(false);
    g_tapTid.store(GetCurrentThreadId(), std::memory_order_release);
    char tap[200] = {};
    g_w.tapIn = plat::tap_install(reinterpret_cast<void*>(&tapGetRawInputData), &g_tapOrig, tap, sizeof(tap));
    bool pinnedNow = false;
    if (g_w.tapIn && !g_pinned) pinnedNow = g_pinned = plat::pin_module(reinterpret_cast<const void*>(&g_mailbox));
    g_w.choice.start(g_w.tapIn);
    g_w.loggedSrc = g_w.choice.src;
    g_tapLive.store(g_w.tapIn, std::memory_order_release);
    if (g_w.tapIn)
        snprintf(g_report.source, sizeof(g_report.source),
                 "movement source: raw input (%s%s); the hook for the wheel and the buttons; the cursor clip is left to the game",
                 tap, pinnedNow ? "; this module is pinned" : (g_pinned ? "" : "; this module could NOT be pinned"));
    else
        snprintf(g_report.source, sizeof(g_report.source), "movement source: the hook (no raw input: %s)", tap);

    if (g_w.choice.src == vlp::Source::Hook) clipEnsure();  // only with the hook in: a failed start never touches the clip
    if (g_w.clipOwned) centerNow();                         // the OS cursor on the middle too
    if (g_model.w > 0) g_w.stats.see(g_model.x, g_model.y);
    const UINT_PTR timer = SetTimer(nullptr, 0, kTimerMs, nullptr);
    publishWorker();
    SetEvent(g_ready);

    for (;;) {
        const BOOL r = GetMessageW(&msg, nullptr, 0, 0);
        if (r == 0) break;  // WM_QUIT (nobody posts it; the loop ends through g_reqStop)
        if (r == -1) {
            g_report.endReason = vlp::OffReason::ThreadFailed;
            g_report.loopError = GetLastError();
            break;
        }
        plat::on_thread_message(msg);
        if (g_reqStop.load(std::memory_order_acquire)) break;
        if (msg.message == WM_TIMER) {
            if (housekeeping()) break;
        } else if (msg.message == kRawMsg) {
            takeRaw();
        } else if (msg.message == kWakeMsg) {
            if (g_reqCenter.exchange(false)) centerNow();
            publishWorker();  // a center, or a new owner
        }
    }
    if (timer) KillTimer(nullptr, timer);
    // the tap out first (every way out of on passes here): the slots back where they still hold ours
    g_tapLive.store(false, std::memory_order_release);
    if (g_w.tapIn) {
        int left = 0;
        const int back = plat::tap_remove(reinterpret_cast<void*>(&tapGetRawInputData), g_tapOrig.load(), &left);
        if (left == 0)
            snprintf(g_report.tapEnd, sizeof(g_report.tapEnd), "the import slot(s) given back (%d)", back);
        else
            snprintf(g_report.tapEnd, sizeof(g_report.tapEnd),
                     "%d slot(s) given back, %d left alone: another mod's tap holds them now and may call ours (it passes "
                     "everything through; this module stays loaded)",
                     back, left);
    } else {
        snprintf(g_report.tapEnd, sizeof(g_report.tapEnd), "no tap was in");
    }
    g_tapTid.store(0, std::memory_order_release);
    logSource();  // a switch not yet said
    g_report.endSource = g_w.choice.src;
    clipRestore();  // every way out of on passes here
    if (!plat::unhook(g_w.hook)) {
        g_report.unhookOk = false;
        g_report.unhookError = GetLastError();
    }
    g_w.hook = nullptr;
    g_model.buttons = 0;
    g_w.choice.src = vlp::Source::Hook;  // the raw flag off
    publishWorker();  // the hook flag off; the script thread writes the off state after the join
    g_report.stats = g_w.stats;
    g_report.windowChanges = g_w.windowChanges;
    FreeLibraryAndExitThread(ref, 0);
}

// ---- the script thread: on, off, the worker's life -------------------------------------------------------------------

// Only while there is no worker.
void publishControl() {
    uint32_t f = vlp::reason_bits(g_ctl.last_reason());
    if (g_ctl.on()) f |= vlp::kFlagOn;
    vlp::publish(mailbox(), vlp::make_payload(g_model, f, g_ctl.owner(), g_ctl.session(), GetTickCount64()));
}

void wakeWorker() {
    if (g_threadId) PostThreadMessageW(g_threadId, kWakeMsg, 0, 0);
}

// The worker has ended (its handle is signalled): what it reported; the off state in the mailbox.
void collectWorker() {
    CloseHandle(g_thread);
    g_thread = nullptr;
    g_threadId = 0;
    g_stopping = false;
    const WorkerReport& r = g_report;
    if (r.endReason != vlp::OffReason::None && g_ctl.on()) {
        g_ctl.ended(r.endReason);
        switch (r.endReason) {
        case vlp::OffReason::HookFailed:
            logf("OFF: hook_failed: the mouse hook could not be installed (SetWindowsHookEx error %lu); nothing is hooked",
                 static_cast<unsigned long>(r.hookError));
            break;
        case vlp::OffReason::TickLost:
            logf("OFF: tick_lost: the worker ended by itself after %llu ms without a plugin tick (a long stall, or VISE stopped "
                 "calling this plugin); the hook is removed",
                 static_cast<unsigned long long>(r.tickLostAfterMs));
            break;
        default:
            logf("OFF: %s: the worker's message loop failed (error %lu); the hook is removed", vlp::reason_name(r.endReason),
                 static_cast<unsigned long>(r.loopError));
            break;
        }
    }
    if (r.hookOk) {
        const vlp::Stats& s = r.stats;
        logf("hook removed%s; session %u: %llu moves counted, %llu injected moves not counted, %llu wheel, %llu button, %llu "
             "events while the game was not in front, %llu without a cursor position, %llu mailbox updates, %llu game "
             "window(s) seen, longest hook call %.1f us; %llu beats from other scripts ignored; %llu moves with zero movement, "
             "clip set again %llu time(s), released %llu time(s) for lost foreground; at the end: %s",
             r.unhookOk ? "" : " (UnhookWindowsHookEx FAILED; Windows removes it when the worker thread ends)", g_ctl.session(),
             static_cast<unsigned long long>(s.moves), static_cast<unsigned long long>(s.injected_moves),
             static_cast<unsigned long long>(s.wheels), static_cast<unsigned long long>(s.buttons),
             static_cast<unsigned long long>(s.not_foreground), static_cast<unsigned long long>(s.no_cursor),
             static_cast<unsigned long long>(s.updates), static_cast<unsigned long long>(r.windowChanges), s.max_hook_us,
             static_cast<unsigned long long>(g_ignoredBeats), static_cast<unsigned long long>(s.zero_moves),
             static_cast<unsigned long long>(s.clip_reapplied), static_cast<unsigned long long>(s.clip_released),
             r.clipEnd[0] ? r.clipEnd : "-");
        char range[120];
        if (s.seen)
            snprintf(range, sizeof(range), "x %.0f..%.0f, y %.0f..%.0f", static_cast<double>(s.min_x), static_cast<double>(s.max_x),
                     static_cast<double>(s.min_y), static_cast<double>(s.max_y));
        else
            snprintf(range, sizeof(range), "never placed (no client size)");
        logf("session %u, the movement: %llu raw packets (%llu moved the cursor, %llu while the game was not in front, %llu "
             "absolute ignored), raw sum dx %lld dy %lld; %llu hook moves while the raw stream led; source switches: %llu to "
             "raw, %llu to the hook, %s at the end; %llu re-centres not counted as movement; %llu hook moves whose point "
             "minus GetCursorPos and point minus the last point differ (> 2 px); the virtual cursor reached %s; button "
             "presses %llu inside, %llu outside the client area; the tap: %s",
             g_ctl.session(), static_cast<unsigned long long>(s.raw_packets), static_cast<unsigned long long>(s.raw_used),
             static_cast<unsigned long long>(s.raw_not_foreground), static_cast<unsigned long long>(s.raw_absolute),
             static_cast<long long>(s.raw_sum_dx), static_cast<long long>(s.raw_sum_dy),
             static_cast<unsigned long long>(s.hook_moves_raw), static_cast<unsigned long long>(s.to_raw),
             static_cast<unsigned long long>(s.to_hook), vlp::source_name(r.endSource),
             static_cast<unsigned long long>(s.recentres), static_cast<unsigned long long>(s.space_mismatch), range,
             static_cast<unsigned long long>(s.buttons_inside), static_cast<unsigned long long>(s.buttons_outside),
             r.tapEnd[0] ? r.tapEnd : "-");
    }
    publishControl();
}

void stopWorker() {
    g_reqStop.store(true, std::memory_order_release);
    wakeWorker();
    if (WaitForSingleObject(g_thread, kStopWaitMs) == WAIT_OBJECT_0) {
        collectWorker();
    } else {
        g_stopping = true;
        logf("the worker has not ended %lu ms after it was told to stop; looked at again on every tick",
             static_cast<unsigned long>(kStopWaitMs));
    }
}

void startWorker() {
    g_model.reset_counters();
    const bool center = g_ctl.center_pending() || g_centerNow;
    g_ctl.clear_center_pending();
    g_centerNow = false;
    g_centerLogged = 0;
    g_ignoredBeats = 0;
    g_reqCenter.store(center, std::memory_order_relaxed);
    g_reqStop.store(false, std::memory_order_relaxed);
    g_owner.store(g_ctl.owner(), std::memory_order_relaxed);
    g_startSession = g_ctl.session();
    g_startReasonBits = vlp::reason_bits(g_ctl.last_reason());
    g_lastTickWall.store(GetTickCount64(), std::memory_order_release);
    g_report = WorkerReport{};
    publishControl();  // on, no hook yet, the new session with its counters at 0
    ResetEvent(g_ready);
    HMODULE ref = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, reinterpret_cast<LPCWSTR>(&g_mailbox), &ref)) {
        const DWORD e = GetLastError();
        g_ctl.ended(vlp::OffReason::ThreadFailed);
        logf("OFF: thread_failed: no module reference for the worker (error %lu)", static_cast<unsigned long>(e));
        publishControl();
        return;
    }
    DWORD tid = 0;
    const HANDLE t = CreateThread(nullptr, 0, workerMain, ref, 0, &tid);
    if (!t) {
        const DWORD e = GetLastError();
        FreeLibrary(ref);
        g_ctl.ended(vlp::OffReason::ThreadFailed);
        logf("OFF: thread_failed: the worker thread could not be made (error %lu)", static_cast<unsigned long>(e));
        publishControl();
        return;
    }
    g_thread = t;
    g_threadId = tid;
    if (WaitForSingleObject(g_ready, kStartWaitMs) != WAIT_OBJECT_0) {
        logf("ON: owner %u, session %u: the worker has not reported within %lu ms (looked at on every tick)", g_ctl.owner(),
             g_ctl.session(), static_cast<unsigned long>(kStartWaitMs));
        return;
    }
    if (!g_report.hookOk) {
        // It ends at once: collected now (logged there as hook_failed), or on a later tick.
        if (WaitForSingleObject(g_thread, kStopWaitMs) == WAIT_OBJECT_0) collectWorker();
        else g_stopping = true;
        return;
    }
    const plat::GameWindow& w = g_report.window;
    char win[200];
    if (g_report.windowFound)
        snprintf(win, sizeof(win), "game window 0x%llX (class \"%s\"), client %dx%d",
                 static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(w.hwnd)), utf8(w.cls).c_str(), w.w, w.h);
    else
        snprintf(win, sizeof(win), "no game window found yet (looked for again every %llu ms)",
                 static_cast<unsigned long long>(kWindowRetryMs));
    logf("ON: owner %u, session %u: mouse hook installed; %s%s; %s", g_ctl.owner(), g_ctl.session(), win,
         center ? "; cursor centered" : "",
         g_report.clipStart[0] ? g_report.clipStart
                               : (g_report.source[0] && std::strncmp(g_report.source, "movement source: raw", 20) == 0
                                      ? "the cursor clip is not touched"
                                      : "no cursor clip taken yet (the game is not in front, or no window)"));
    logf("ON: session %u: %s; DPI: %s", g_ctl.session(), g_report.source[0] ? g_report.source : "-",
         g_report.dpi[0] ? g_report.dpi : "-");
}

// Brings the worker in line with the controller. Script thread (tick and event callbacks).
void reconcile() {
    if (g_thread && WaitForSingleObject(g_thread, 0) == WAIT_OBJECT_0) collectWorker();
    if (g_thread) {
        if (g_stopping) return;
        if (!g_ctl.on()) {
            stopWorker();
            return;
        }
        const uint32_t owner = g_ctl.owner();
        bool wake = g_owner.exchange(owner, std::memory_order_relaxed) != owner;
        if (g_centerNow) {
            g_centerNow = false;
            g_reqCenter.store(true, std::memory_order_relaxed);
            wake = true;
        }
        if (wake) wakeWorker();
        return;
    }
    if (g_ctl.on()) startWorker();
}

void logStep(const vlp::Command& c, const vlp::Step& s) {
    switch (c.cmd) {
    case vlp::Cmd::On:
        if (s.owner_changed)
            logf("on from script %u while on: it is the owner now (was %u); session %u goes on", c.who, s.previous_owner,
                 g_ctl.session());
        break;  // a start is logged by startWorker
    case vlp::Cmd::Off:
        if (s.stop && c.who) logf("OFF: command: \"off\" from the owner, script %u", c.who);
        else if (s.stop) logf("OFF: command: an anonymous \"off\" (who 0)");
        else if (g_ctl.on()) logf("off from script %u ignored: the owner is script %u", c.who, g_ctl.owner());
        else logf("off from script %u: already off", c.who);
        break;
    case vlp::Cmd::Center:
        if (g_centerLogged >= kMaxCenterLogged) break;
        ++g_centerLogged;
        if (s.center) logf("center (from script %u)", c.who);
        else if (s.deferred) logf("center from script %u while off: done at the next on", c.who);
        else logf("center from script %u ignored: the owner is script %u", c.who, g_ctl.owner());
        if (g_centerLogged == kMaxCenterLogged) logf("(further center commands are not logged until the next on)");
        break;
    case vlp::Cmd::Beat:
        if (s.ignored && g_ctl.on()) ++g_ignoredBeats;
        break;
    }
}

void VISE_CALL onEvent(void*, vise_str_view_t, vise_str_view_t payload) {
    try {
        const std::string_view text = vise::view(payload);
        vlp::Command c;
        std::string why;
        if (!vlp::parse_command(text, &c, &why)) {
            if (g_badLogged < kMaxBadLogged) {
                ++g_badLogged;
                const int shown = text.size() > 160 ? 160 : static_cast<int>(text.size());
                logf("a \"%s\" event that is not a command was ignored (%s): %.*s%s", vlp::kEventName, why.c_str(), shown,
                     text.data() ? text.data() : "", g_badLogged == kMaxBadLogged ? " (no more of these are logged)" : "");
            }
            return;
        }
        const vlp::Step s = g_ctl.command(c, g_clock.ms);
        logStep(c, s);
        if (s.center) g_centerNow = true;
        reconcile();
    } catch (...) {
        logf("FAULT: a C++ exception in the event callback");
    }
}

void VISE_CALL onTick(void*, double dt) {
    g_lastTickWall.store(GetTickCount64(), std::memory_order_release);
    g_clock.add(dt);
    try {
        const vlp::Step s = g_ctl.tick(g_clock.ms);
        if (s.stop)
            logf("OFF: heartbeat: no beat from the owner, script %u, for more than %llu ms of tick time (the script stopped, "
                 "was reloaded or crashed)",
                 g_owner.load(std::memory_order_relaxed), static_cast<unsigned long long>(vlp::kHeartbeatTimeoutMs));
        reconcile();
    } catch (...) {
        logf("FAULT: a C++ exception in the tick");
    }
}

// ---- start-up --------------------------------------------------------------------------------------------------------

bool initPaths() {
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&g_mailbox), &self))
        return false;
    std::wstring path(512, L'\0');
    for (;;) {
        const DWORD n = GetModuleFileNameW(self, path.data(), static_cast<DWORD>(path.size()));
        if (n == 0) return false;
        if (n < path.size()) {
            path.resize(n);
            break;
        }
        if (path.size() >= 32768) return false;
        path.resize(path.size() * 2);
    }
    const std::filesystem::path module(path);
    g_pluginDir = module.parent_path();
    g_binDir = g_pluginDir.parent_path();
    if (g_pluginDir.empty() || g_binDir.empty() || g_binDir == g_pluginDir) return false;
    g_logPath = (g_pluginDir / L"vl_pointer.log").wstring();
    return true;
}

// <bin>\scripts\lib\vicelife\pointer_addr.luau = "return { addr = <mailbox address>, version = <layout> }", written to a
// temporary file and renamed over the old one.
bool writeAddressFile(std::string* error) {
    const std::filesystem::path dir = g_binDir / L"scripts" / L"lib" / L"vicelife";
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);
    if (ec) {
        *error = "the folder could not be made: " + ec.message();
        return false;
    }
    const std::wstring target = (dir / L"pointer_addr.luau").wstring();
    const std::wstring tmp = (dir / (L"pointer_addr.luau.tmp." + std::to_wstring(GetCurrentProcessId()))).wstring();
    char text[96];
    const int n = snprintf(text, sizeof(text), "return { addr = %llu, version = %u }\n",
                           static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(&g_mailbox)), vlp::kLayoutVersion);
    if (n <= 0 || n >= static_cast<int>(sizeof(text))) {
        *error = "the line could not be formatted";
        return false;
    }
    HANDLE h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) {
        *error = "the temporary file could not be made (error " + std::to_string(GetLastError()) + ")";
        return false;
    }
    DWORD wrote = 0;
    const BOOL ok = WriteFile(h, text, static_cast<DWORD>(n), &wrote, nullptr);
    CloseHandle(h);
    if (!ok || wrote != static_cast<DWORD>(n)) {
        *error = "the temporary file could not be written (error " + std::to_string(GetLastError()) + ")";
        DeleteFileW(tmp.c_str());
        return false;
    }
    if (!MoveFileExW(tmp.c_str(), target.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        *error = "the temporary file could not be renamed (error " + std::to_string(GetLastError()) + ")";
        DeleteFileW(tmp.c_str());
        return false;
    }
    return true;
}

}  // namespace

// ---- VISE entry points -----------------------------------------------------------------------------------------------

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    try {
        const vise::Host api(host);
        if (const auto st = api.check(); st != VISE_OK) return st;
        if (g_api) return VISE_ERR_ALREADY_REGISTERED;
        if (!initPaths()) return VISE_ERR_INTERNAL;
        if (!api.has_capability("script_tick") || !api.has_events()) {
            logf("---- vl_pointer %s NOT started: this VISE does not offer script_tick and events", kVersion);
            return VISE_ERR_NOT_SUPPORTED;
        }
        if (const auto st = vise::fill_info(info, "Vice Life Pointer", kVersion, "Vice Life"); st != VISE_OK) return st;

        g_mailbox = vlp::kMailboxInitial;
        g_ctl = vlp::Controller{};
        g_clock = vlp::TickClock{};
        g_model = vlp::Model{};
        g_centerNow = false;
        g_badLogged = g_centerLogged = 0;
        g_ignoredBeats = 0;
        g_thread = nullptr;
        g_threadId = 0;
        g_stopping = false;
        g_reqStop.store(false);
        g_reqCenter.store(false);
        g_owner.store(0);
        if (!g_ready) g_ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
        if (!g_ready) {
            logf("---- vl_pointer %s NOT started: no event object (error %lu)", kVersion, static_cast<unsigned long>(GetLastError()));
            return VISE_ERR_INTERNAL;
        }
        publishControl();  // off, never switched off

        const auto address = static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(&g_mailbox));
        logf("---- vl_pointer %s started; bin %s; mailbox at %llu (0x%llX), layout %u, %u bytes; dormant until a script sends "
             "\"on\" on the \"%s\" event (no thread, no hook until then); heartbeat timeout %llu ms of tick time; the worker "
             "ends itself after %llu ms without a plugin tick",
             kVersion, utf8(g_binDir.wstring().c_str()).c_str(), address, address, vlp::kLayoutVersion,
             static_cast<unsigned>(sizeof(vlp::Mailbox)), vlp::kEventName,
             static_cast<unsigned long long>(vlp::kHeartbeatTimeoutMs), static_cast<unsigned long long>(plat::tick_lost_ms()));
#ifdef POINTER_FAKE_PLATFORM
        logf("TEST BUILD: the hook, the windows and the cursor are stand-ins (tests\\fake_platform.cpp); never install this file");
#endif
        std::string error;
        if (writeAddressFile(&error))
            logf("wrote scripts\\lib\\vicelife\\pointer_addr.luau (return { addr = %llu, version = %u })", address,
                 vlp::kLayoutVersion);
        else
            logf("FAULT: scripts\\lib\\vicelife\\pointer_addr.luau could not be written: %s (Luau cannot find the mailbox)",
                 error.c_str());

        if (const auto st = api.register_tick(onTick, nullptr, &g_tick); st != VISE_OK) {
            logf("FAULT: register_tick failed: %s", vise_status_name(st));
            return st;
        }
        if (const auto st = api.subscribe_event(vlp::kEventName, onEvent, nullptr, &g_event); st != VISE_OK) {
            logf("FAULT: subscribe_event(\"%s\") failed: %s", vlp::kEventName, vise_status_name(st));
            api.unregister_tick(g_tick);
            g_tick = {};
            return st;
        }
        g_api = host;
        api.log(VISE_LOG_INFO, "[vl_pointer] started (dormant until a script sends \"on\")");
        return VISE_OK;
    } catch (...) {
        return VISE_ERR_INTERNAL;
    }
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    if (host != g_api || host == nullptr) return;
    const vise::Host api(host);
    api.unsubscribe_event(g_event);
    api.unregister_tick(g_tick);
    g_event = {};
    g_tick = {};
    try {
        if (g_ctl.on()) {
            g_ctl.ended(vlp::OffReason::Shutdown);
            logf("OFF: shutdown: VISE shuts the plugin down");
        }
        if (g_thread) {
            g_reqStop.store(true, std::memory_order_release);
            wakeWorker();
            if (WaitForSingleObject(g_thread, kShutdownWaitMs) == WAIT_OBJECT_0) {
                collectWorker();  // publishes the off state
            } else {
                // Its module reference keeps this code loaded until it ends (it has been told to). It may still write the
                // mailbox, so the script thread does not (only magic goes to 0 below).
                logf("the worker has not ended %lu ms after shutdown; it ends on its own (it holds this module loaded)",
                     static_cast<unsigned long>(kShutdownWaitMs));
                CloseHandle(g_thread);
                g_thread = nullptr;
                g_threadId = 0;
            }
        } else {
            publishControl();
        }
    } catch (...) {
        logf("FAULT: a C++ exception at shutdown");
    }
    mailbox()->magic = 0;  // whoever still reads this address sees that the mailbox is gone
    logf("stopped (VISE shut the plugin down)");
    g_api = nullptr;
}
