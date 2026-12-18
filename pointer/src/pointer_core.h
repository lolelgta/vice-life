// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - pointer_core.h: the parts of vl_pointer.asi that need no game, no window and no hook. Used by the
// plugin (src/plugin.cpp) and by the console test (tests/pointer_test.cpp).
//   - the mailbox Luau reads with vise.memory.read (64 bytes, little-endian, layout below) and its torn-read rule
//   - the virtual cursor: movement, clamping to the game window's client area, wheel notches, buttons
//   - what a low-level mouse hook message means (classify), the movement of one hook call (hook_delta)
//   - the commands a script sends on the VISE event bus ("vl_pointer") and the on/off/owner/heartbeat rules
//   - the game window rule (which top-level window of the process counts)
//   - the tick clock (as the wallet's: the sum of the ticks' dt, each clamped to 0.25 s)
#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>

namespace vlp {

// ---- the mailbox -----------------------------------------------------------------------------------------------------
//
// One 64-byte block in the plugin's own memory. Its address is what scripts\lib\vicelife\pointer_addr.luau returns
// ({ addr = <n>, version = 1 }); it stays put while the plugin is loaded.
//
//  off  type  field     meaning
//  +0   u32   magic     kMagic ("VLP1"); 0 after the plugin was shut down
//  +4   u32   version   kLayoutVersion (1)
//  +8   u32   seq       odd while the block is being written, even when whole; +2 per update
//  +12  u32   flags     bit0 on (a script switched it on), bit1 foreground (a window of the game's process is the
//                       foreground window), bit2 hook (the mouse hook is installed), bit3 window (the game window was
//                       found: w and h are its client size), bit4 raw (1.0.2: the movement comes from the engine's raw
//                       mouse stream; readers that do not know the bit ignore it); bits 8..15 the reason of the last
//                       switch-off (OffReason)
//  +16  f32   x         virtual cursor x in client pixels, 0 .. w-1
//  +20  f32   y         virtual cursor y in client pixels, 0 .. h-1
//  +24  i32   w         client width of the game window (0: never found)
//  +28  i32   h         client height
//  +32  i32   dx        movement since the plugin was switched on (this session), summed, unclamped, wraps at 2^32
//  +36  i32   dy        (the same for y; down is positive, as on screen)
//  +40  i32   wheel     wheel notches since switched on (this session), signed, away from the user is positive
//  +44  u32   buttons   bit0 left, bit1 right, bit2 middle, as the hook saw them (cleared when the game loses focus)
//  +48  u32   owner     the token ("who") of the script that switched it on; 0 while off
//  +52  u32   session   +1 every time it is switched on; dx, dy and wheel restart at 0 with a new session
//  +56  u64   time_ms   GetTickCount64() of this update (the worker refreshes it at least every 50 ms while on)
//
// The torn-read rule. The writer makes seq odd, writes the payload, then makes seq even (one writer at a time: the
// plugin's worker thread while on, the script thread while off). vise.memory.read copies through ReadProcessMemory,
// whose byte order is not specified, so the seq inside one copy says nothing about the rest of that copy. A reader:
//   1. reads the first 16 bytes (h1): seq s1; s1 odd = being written, try again
//   2. reads the whole 64 bytes (b)
//   3. reads the first 16 bytes again (h2): seq s2
//   b is whole when s1 == s2 == b's own seq (and s1 is even): seq did not move between the end of read 1 and the start
//   of read 3, so no write overlapped read 2. Otherwise read again (a write takes well under a microsecond).
constexpr uint32_t kMagic = 0x31504C56u;  // bytes 'V' 'L' 'P' '1' in memory
constexpr uint32_t kLayoutVersion = 1u;
constexpr size_t kHeaderBytes = 16;
constexpr char kEventName[] = "vl_pointer";

enum : uint32_t {
    kFlagOn = 1u << 0,
    kFlagForeground = 1u << 1,
    kFlagHook = 1u << 2,
    kFlagWindow = 1u << 3,
    kFlagRaw = 1u << 4,  // 1.0.2: the movement comes from the engine's raw mouse stream now (else from the hook)
    kReasonShift = 8u,
    kReasonMask = 0xFFu << 8,
};
enum : uint32_t { kButtonLeft = 1u, kButtonRight = 2u, kButtonMiddle = 4u };

// Why the plugin was switched off the last time (flags bits 8..15).
enum class OffReason : uint8_t {
    None = 0,          // never switched off yet
    Command = 1,       // "off" from the owner (or an anonymous "off")
    Heartbeat = 2,     // no heartbeat from the owner for kHeartbeatTimeoutMs of tick time
    HookFailed = 3,    // SetWindowsHookEx failed
    Shutdown = 4,      // VISE shut the plugin down
    TickLost = 5,      // the worker ended by itself: no plugin tick for a while (a long stall, or the plugin quarantined)
    ThreadFailed = 6,  // the worker thread could not be made, or its message loop failed
};
const char* reason_name(OffReason r);
inline uint32_t reason_bits(OffReason r) { return static_cast<uint32_t>(r) << kReasonShift; }

struct Mailbox {
    uint32_t magic;    // +0
    uint32_t version;  // +4
    uint32_t seq;      // +8
    uint32_t flags;    // +12
    float x;           // +16
    float y;           // +20
    int32_t w;         // +24
    int32_t h;         // +28
    int32_t dx;        // +32
    int32_t dy;        // +36
    int32_t wheel;     // +40
    uint32_t buttons;  // +44
    uint32_t owner;    // +48
    uint32_t session;  // +52
    uint64_t time_ms;  // +56
};
static_assert(sizeof(Mailbox) == 64, "the mailbox is 64 bytes");
static_assert(offsetof(Mailbox, magic) == 0 && offsetof(Mailbox, version) == 4 && offsetof(Mailbox, seq) == 8 &&
                  offsetof(Mailbox, flags) == 12 && offsetof(Mailbox, x) == 16 && offsetof(Mailbox, y) == 20 &&
                  offsetof(Mailbox, w) == 24 && offsetof(Mailbox, h) == 28 && offsetof(Mailbox, dx) == 32 &&
                  offsetof(Mailbox, dy) == 36 && offsetof(Mailbox, wheel) == 40 && offsetof(Mailbox, buttons) == 44 &&
                  offsetof(Mailbox, owner) == 48 && offsetof(Mailbox, session) == 52 && offsetof(Mailbox, time_ms) == 56,
              "mailbox layout");
static_assert(sizeof(float) == 4, "f32");

constexpr Mailbox kMailboxInitial = {kMagic, kLayoutVersion, 0u, 0u, 0.0f, 0.0f, 0, 0, 0, 0, 0, 0u, 0u, 0u, 0u};

// Everything an update writes (all but magic, version and seq).
struct Payload {
    uint32_t flags = 0;
    float x = 0.0f, y = 0.0f;
    int32_t w = 0, h = 0;
    int32_t dx = 0, dy = 0, wheel = 0;
    uint32_t buttons = 0, owner = 0, session = 0;
    uint64_t time_ms = 0;
};

// The writer: seq odd, the payload, seq even (seq + 2 in all). One writer at a time.
void publish(volatile Mailbox* m, const Payload& p) noexcept;

// The reader rule above, for a reader that copies bytes of the mailbox: read(offset, size, dst) -> false when the
// memory cannot be read. Ok: *out is one whole update. NoPlugin: magic or version is not ours (or 0: shut down).
// Busy: `tries` attempts each overlapped a write.
enum class ReadResult { Ok, Unreadable, NoPlugin, Busy };
template <class ReadFn>
ReadResult read_bracketed(ReadFn&& read, Mailbox* out, int tries = 4) {
    for (int i = 0; i < tries; ++i) {
        unsigned char h1[kHeaderBytes], h2[kHeaderBytes];
        if (!read(0, kHeaderBytes, h1)) return ReadResult::Unreadable;
        uint32_t magic = 0, version = 0, s1 = 0, s2 = 0;
        std::memcpy(&magic, h1 + 0, 4);
        std::memcpy(&version, h1 + 4, 4);
        std::memcpy(&s1, h1 + 8, 4);
        if (magic != kMagic || version != kLayoutVersion) return ReadResult::NoPlugin;
        if (s1 & 1u) continue;
        Mailbox b{};
        if (!read(0, sizeof(Mailbox), &b)) return ReadResult::Unreadable;
        if (!read(0, kHeaderBytes, h2)) return ReadResult::Unreadable;
        std::memcpy(&s2, h2 + 8, 4);
        if (b.seq == s1 && s2 == s1) {
            *out = b;
            return ReadResult::Ok;
        }
    }
    return ReadResult::Busy;
}

// ---- the virtual cursor ----------------------------------------------------------------------------------------------

constexpr int32_t kWheelDelta = 120;  // WHEEL_DELTA: one notch

// a / b rounded toward minus infinity (b > 0).
int64_t floor_div(int64_t a, int64_t b);

// The cursor and the counters. Lives in the plugin across sessions (the position is kept from one "on" to the next;
// the counters restart). Owned by the worker thread while it runs, by the script thread otherwise.
struct Model {
    float x = 0.0f, y = 0.0f;
    int32_t w = 0, h = 0;      // the client size the cursor is clamped to (0: not known yet)
    bool placed = false;       // the cursor has been put somewhere (the first known size centers it)
    uint32_t acc_dx = 0, acc_dy = 0;  // the movement sums, modulo 2^32 (published as i32)
    int64_t wheel_raw = 0;     // the wheel sum in raw units (120 per notch; fine-grained wheels send less)
    uint32_t buttons = 0;

    // A new session: the counters and buttons to 0 (the position stays).
    void reset_counters();
    // The game window's client size. Not above 0: ignored (minimized, gone): the cursor keeps its place. The first size
    // ever known centers the cursor; later ones clamp it.
    void set_client(int32_t cw, int32_t ch);
    // One move by (dx, dy) pixels: the sums take all of it; the cursor moves and is clamped to 0..w-1, 0..h-1 (when no
    // size is known yet the cursor stays where it is).
    void move(int32_t dx, int32_t dy);
    // 1.0.1: one move while the plugin owns the cursor clip: the sums take (dx, dy); the cursor goes to (cx, cy), the
    // hook's point in client pixels, clamped (absolute: it follows the OS cursor, which moves freely in the client).
    void move_to(int32_t cx, int32_t cy, int32_t dx, int32_t dy);
    // One wheel message: delta in raw units (+120 = one notch away from the user).
    void wheel(int32_t delta);
    // The wheel sum in notches, rounded toward minus infinity (so every 120 raw units cross exactly one boundary).
    int32_t wheel_notches() const;
    void button(uint32_t bit, bool down);
    // The middle of the client area (w/2, h/2). No size known: the next known size centers it.
    void center();
};

// The payload of the model with the given flags and owner, session and time.
Payload make_payload(const Model& m, uint32_t flags, uint32_t owner, uint32_t session, uint64_t time_ms);

// ---- one low-level mouse hook call -----------------------------------------------------------------------------------

enum class Kind { Ignore, Move, Wheel, Button };
struct MouseEvent {
    Kind kind = Kind::Ignore;
    uint32_t button = 0;  // kButton* (Button)
    bool down = false;    // (Button)
    int32_t wheel = 0;    // raw units, signed (Wheel)
};
// What a WH_MOUSE_LL message means (msg = its wParam, mouse_data = MSLLHOOKSTRUCT::mouseData). Horizontal wheel and the
// X buttons are ignored.
MouseEvent classify(uint32_t msg, uint32_t mouse_data);
// The event was injected (SendInput, mouse_event, SetCursorPos on some systems): LLMHF_INJECTED or
// LLMHF_LOWER_IL_INJECTED. Injected MOVES are not counted: a game or helper that re-centres the cursor would otherwise
// cancel the user's own movement.
bool injected(uint32_t ll_flags);
// The movement of one move: where the hook says the cursor goes minus where it is now (GetCursorPos), clamped to the
// i32 range.
int32_t hook_delta(int32_t hook_pt, int32_t current);

// Counters a session keeps (worker thread only; logged when the session ends).
struct Stats {
    uint64_t moves = 0;           // moves counted
    uint64_t injected_moves = 0;  // injected moves not counted
    uint64_t wheels = 0;
    uint64_t buttons = 0;
    uint64_t not_foreground = 0;  // events while no window of the game was in front (not counted)
    uint64_t no_cursor = 0;       // moves dropped because GetCursorPos failed
    uint64_t zero_moves = 0;      // 1.0.1: moves counted with no movement at all (a 1x1 clip makes every move one)
    uint64_t clip_reapplied = 0;  // 1.0.1: times our clip was found changed (the game clipped again) and set again
    uint64_t clip_released = 0;   // 1.0.1: times the clip was let go because the game lost the foreground
    uint64_t updates = 0;         // mailbox updates
    double max_hook_us = 0.0;     // the longest hook call (our part of it)
    // 1.0.2
    uint64_t hook_moves_raw = 0;   // hook moves while the raw stream gave the movement (not counted as movement)
    uint64_t raw_packets = 0;      // relative mouse packets the engine read while on (each with its lLastX / lLastY)
    uint64_t raw_used = 0;         // ... of them moving the cursor (the raw source, the game in front)
    uint64_t raw_absolute = 0;     // absolute packets (MOUSE_MOVE_ABSOLUTE: tablets, remote desktop): ignored
    uint64_t raw_not_foreground = 0;
    int64_t raw_sum_dx = 0, raw_sum_dy = 0;  // every relative packet's movement summed
    uint64_t recentres = 0;        // source "hook": jumps longer than a third of the client width (not movement)
    uint64_t space_mismatch = 0;   // source "hook": moves where point minus GetCursorPos and point minus the last point
                                   // differ by more than 2 pixels (two coordinate spaces?)
    uint64_t to_raw = 0, to_hook = 0;  // source switches
    uint64_t buttons_inside = 0, buttons_outside = 0;  // button presses inside / outside the client area (hook point)
    bool seen = false;             // the virtual cursor's range this session (once it has a size)
    float min_x = 0.0f, max_x = 0.0f, min_y = 0.0f, max_y = 0.0f;
    void see(float x, float y) {
        if (!seen) {
            seen = true;
            min_x = max_x = x;
            min_y = max_y = y;
            return;
        }
        if (x < min_x) min_x = x;
        if (x > max_x) max_x = x;
        if (y < min_y) min_y = y;
        if (y > max_y) max_y = y;
    }
};

// ---- 1.0.2: the engine's raw mouse stream ----------------------------------------------------------------------------
//
// larp-more-better reads the mouse through Raw Input on a thread of its own (WM_INPUT, GetRawInputData with RID_INPUT)
// while it has the mouse captured, and then pins the OS cursor at the client centre (a 1x1 or 2x2 clip): the hook's
// point says nothing then. So while on, the game exe's import slot(s) of GetRawInputData (found by name in its import
// table) hold a pass-through: it calls the original and adds the relative movement of each mouse packet read with
// RID_INPUT (source "raw"). Nothing is registered (the engine owns Raw Input: one target per device and process); the
// hook keeps the wheel and the buttons. The engine reads raw packets only while it has the mouse captured: hook moves
// for kRawWaitMs with no packet switch the movement to the hook (source "hook", 1.0.1's way, the plugin owning the
// clip); kRawBurst packets within kRawBurstMs switch it back.

// What one GetRawInputData call delivered (cmd = its uiCommand, data = its pData, ret = its result).
enum class RawKind : uint8_t { None, Move, Absolute, Other };
struct RawDelta {
    RawKind kind = RawKind::None;  // None: no packet (a size query, a header, a failure); Other: not a mouse
    int32_t dx = 0, dy = 0;        // Move: lLastX, lLastY (0, 0 for a packet with buttons only)
};
RawDelta raw_delta(uint32_t cmd, const void* data, uint32_t ret);

// The import address table slots of a loaded PE32+ image (base, size = SizeOfImage) that import `fn` BY NAME, from any
// DLL. Returns how many were found (at most `max` written); 0 with *why when none.
struct ImportSlot {
    uint32_t iat_rva = 0;
    char dll[64] = {};
};
int find_import_slots(const unsigned char* base, size_t size, const char* fn, ImportSlot* out, int max, std::string* why);

enum class Source : uint8_t { Hook = 0, Raw = 1 };
const char* source_name(Source s);
constexpr uint64_t kRawWaitMs = 2000;  // source raw: hook moves for this long with no raw packet -> source hook
constexpr uint32_t kRawBurst = 4;      // source hook (the tap in): this many raw packets ...
constexpr uint64_t kRawBurstMs = 250;  // ... within this long -> source raw (the engine reads raw input again)

// Which source moves the cursor. Times in ms (any clock that only goes up).
struct SourceChoice {
    bool tap = false;  // the pass-through is in (raw packets can come)
    Source src = Source::Hook;
    bool waiting = false;    // a hook move came since the last raw packet ...
    uint64_t wait_from = 0;  // ... first at this time
    uint64_t burst_from = 0;
    uint32_t burst = 0;
    void start(bool tap_in);
    // Each returns true when the source changed.
    bool hook_move(uint64_t now_ms);
    bool raw_packets(uint64_t now_ms, uint32_t n);
    bool tick(uint64_t now_ms);
};

// Source hook: a move longer than a third of the client width (x or y) with no injected flag is the cursor put back
// (the engine re-centring it, SetCursorPos), not movement. client_w <= 0: no guard.
bool is_recentre(int32_t dx, int32_t dy, int32_t client_w);

// ---- commands from scripts -------------------------------------------------------------------------------------------
//
// A script sends vise.events.emit("vl_pointer", { cmd = "<cmd>", who = <token> }) (the Luau reader does this). VISE
// hands the payload to the plugin as compact JSON. Accepted:
//   {"cmd":"on","who":123}  any key order, other keys ignored; who: a whole number 0..4294967295, missing = 0
//   "on"                    a bare string: the command with who = 0 (anonymous)
// Commands: on, off, center, beat.

enum class Cmd { On, Off, Center, Beat };
const char* cmd_name(Cmd c);
struct Command {
    Cmd cmd = Cmd::Beat;
    uint32_t who = 0;
};
// false: not a command (*why says what is wrong).
bool parse_command(std::string_view json, Command* out, std::string* why);

// ---- on / off, the owner and the heartbeat ---------------------------------------------------------------------------
//
//   on      off: switched on, `who` becomes the owner, a new session. Already on: the owner becomes `who` (the last
//           "on" wins; the take-over is logged) and it counts as a heartbeat.
//   off     from the owner or from who 0 (anonymous): switched off. From anyone else: ignored.
//   center  on: the cursor to the middle now (from the owner or who 0; the owner's also counts as a heartbeat). Off: the
//           cursor is centered at the next "on".
//   beat    from the owner: the heartbeat. Anything else: ignored.
// The heartbeat: no "on", "beat" or "center" from the owner for more than kHeartbeatTimeoutMs of TICK time (the sum of
// the plugin's tick dt, each clamped to 0.25 s, so a loading stall does not count) switches it off.

constexpr uint64_t kHeartbeatTimeoutMs = 2000;

struct Step {
    bool start = false;          // switch the hook on (a new session)
    bool stop = false;           // switch it off (reason)
    bool center = false;         // put the cursor in the middle now
    bool deferred = false;       // center while off: done at the next "on"
    bool owner_changed = false;  // "on" from another script: it is the owner now (previous_owner was)
    bool ignored = false;        // the command did nothing (not the owner, already off, ...)
    OffReason reason = OffReason::None;
    uint32_t previous_owner = 0;
};

class Controller {
public:
    Step command(const Command& c, uint64_t now_ms);
    // Each tick: the heartbeat.
    Step tick(uint64_t now_ms);
    // The hook stopped by itself (could not be installed, the worker's watchdog, the thread failed): off.
    void ended(OffReason r);
    bool on() const { return on_; }
    uint32_t owner() const { return on_ ? owner_ : 0u; }
    uint32_t session() const { return session_; }
    OffReason last_reason() const { return reason_; }
    uint64_t last_beat() const { return last_beat_; }
    bool center_pending() const { return center_pending_; }
    void clear_center_pending() { center_pending_ = false; }

private:
    bool on_ = false;
    uint32_t owner_ = 0;
    uint32_t session_ = 0;
    uint64_t last_beat_ = 0;
    bool center_pending_ = false;
    OffReason reason_ = OffReason::None;
};

// ---- the game window -------------------------------------------------------------------------------------------------
//
// The game window is the visible top-level window of this process with the largest client area, leaving out windows
// that cannot be it: minimized, DWM-cloaked, child windows, tool windows, windows that cannot be activated, and
// click-through layered overlays (WS_EX_LAYERED together with WS_EX_TRANSPARENT), and anything under 64 x 64.
struct WindowFacts {
    bool same_process = false;
    bool visible = false;
    bool iconic = false;
    bool cloaked = false;
    uint32_t style = 0;
    uint32_t ex_style = 0;
    int32_t client_w = 0;
    int32_t client_h = 0;
};
bool window_eligible(const WindowFacts& f);
// Strictly larger wins, so of equal windows the first one met (EnumWindows goes from the top of the Z order) stays.
inline bool window_better(int64_t area, int64_t best_area) { return area > best_area; }

// ---- the tick clock --------------------------------------------------------------------------------------------------

constexpr double kMaxTickDt = 0.25;
struct TickClock {
    uint64_t ms = 0;
    double carry = 0.0;
    // dt in seconds; NaN or below 0 counts 0, above kMaxTickDt counts kMaxTickDt.
    void add(double dt_seconds);
};

}  // namespace vlp
