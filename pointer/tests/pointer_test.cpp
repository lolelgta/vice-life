// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// pointer_test: the parts of vl_pointer.asi that need no game, no window and no hook (src/pointer_core.h): the mailbox
// layout and its torn-read rule (also against a real concurrent writer and a reader that copies bytes in the worst
// order), the virtual cursor and its clamping, wheel notches, buttons, the hook message rules, command parsing (also
// against the JSON VISE's own serializer writes, when its storage.cpp is compiled in), the on/off/owner/heartbeat rules,
// the game window rule and the tick clock.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "pointer_core.h"

#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <immintrin.h>
#include <cstddef>
#include <string>
#include <thread>
#include <vector>

#ifdef POINTER_WITH_VISE_STORAGE
#include "storage.hpp"
#endif

namespace {

int g_pass = 0, g_fail = 0;
void check(bool ok, int line, const char* what) {
    if (ok) {
        ++g_pass;
    } else {
        ++g_fail;
        std::printf("  FAIL: pointer_test.cpp line %d: %s\n", line, what);
    }
}
#define CHECK(cond) check((cond), __LINE__, #cond)

// ---- the mailbox -----------------------------------------------------------------------------------------------------

void testLayout() {
    std::printf("mailbox layout\n");
    const vlp::Mailbox m = vlp::kMailboxInitial;
    unsigned char b[64];
    std::memcpy(b, &m, 64);
    CHECK(b[0] == 'V' && b[1] == 'L' && b[2] == 'P' && b[3] == '1');
    CHECK(m.version == 1 && m.seq == 0 && m.flags == 0);
    CHECK(vlp::reason_bits(vlp::OffReason::Heartbeat) == 0x200u);
    CHECK((vlp::reason_bits(vlp::OffReason::TickLost) & vlp::kReasonMask) == vlp::reason_bits(vlp::OffReason::TickLost));
    CHECK(std::string(vlp::reason_name(vlp::OffReason::HookFailed)) == "hook_failed");
}

void testPublish() {
    std::printf("publish\n");
    vlp::Mailbox m = vlp::kMailboxInitial;
    vlp::Payload p;
    p.flags = vlp::kFlagOn | vlp::kFlagHook;
    p.x = 12.0f;
    p.y = 34.0f;
    p.w = 1920;
    p.h = 1080;
    p.dx = -5;
    p.dy = 7;
    p.wheel = -2;
    p.buttons = vlp::kButtonLeft | vlp::kButtonMiddle;
    p.owner = 77;
    p.session = 3;
    p.time_ms = 0x123456789ull;
    vlp::publish(&m, p);
    CHECK(m.magic == vlp::kMagic && m.version == vlp::kLayoutVersion);
    CHECK(m.seq == 2);
    CHECK(m.flags == (vlp::kFlagOn | vlp::kFlagHook) && m.x == 12.0f && m.y == 34.0f && m.w == 1920 && m.h == 1080);
    CHECK(m.dx == -5 && m.dy == 7 && m.wheel == -2 && m.buttons == 5u && m.owner == 77u && m.session == 3u);
    CHECK(m.time_ms == 0x123456789ull);
    vlp::publish(&m, p);
    CHECK(m.seq == 4);
    m.seq = 7;  // left odd by nothing: the next publish still ends even
    vlp::publish(&m, p);
    CHECK(m.seq == 8);
}

// A reader over a scripted series of mailbox states: each read() call takes the next state (the last one repeats).
struct Scripted {
    const vlp::Mailbox* states;
    int n;
    int at = 0;
    int calls = 0;
    bool fail = false;
    bool operator()(size_t off, size_t size, void* dst) {
        ++calls;
        if (fail) return false;
        const vlp::Mailbox& s = states[at < n ? at : n - 1];
        ++at;
        std::memcpy(dst, reinterpret_cast<const unsigned char*>(&s) + off, size);
        return true;
    }
};

void testReadRule() {
    std::printf("the torn-read rule (scripted)\n");
    vlp::Mailbox good = vlp::kMailboxInitial;
    good.seq = 10;
    good.x = 5.0f;
    vlp::Mailbox odd = good;
    odd.seq = 11;
    vlp::Mailbox next = good;
    next.seq = 12;
    next.x = 6.0f;
    vlp::Mailbox out{};

    {  // whole at once
        Scripted r{&good, 1};
        CHECK(vlp::read_bracketed(r, &out) == vlp::ReadResult::Ok && out.x == 5.0f && r.calls == 3);
    }
    {  // being written all the time
        Scripted r{&odd, 1};
        CHECK(vlp::read_bracketed(r, &out, 4) == vlp::ReadResult::Busy && r.calls == 4);
    }
    {  // a write between h1 and h2: retried, then whole
        const vlp::Mailbox s[] = {good, good, next, next, next, next};
        Scripted r{s, 6};
        CHECK(vlp::read_bracketed(r, &out) == vlp::ReadResult::Ok && out.seq == 12 && out.x == 6.0f && r.calls == 6);
    }
    {  // the block's own seq is not the header's: retried
        const vlp::Mailbox s[] = {good, next, next, next, next, next};
        Scripted r{s, 6};
        CHECK(vlp::read_bracketed(r, &out) == vlp::ReadResult::Ok && out.seq == 12 && r.calls == 6);
    }
    {  // odd first, then whole
        const vlp::Mailbox s[] = {odd, next, next, next};
        Scripted r{s, 4};
        CHECK(vlp::read_bracketed(r, &out) == vlp::ReadResult::Ok && out.seq == 12 && r.calls == 4);
    }
    {  // not ours / shut down
        vlp::Mailbox gone = good;
        gone.magic = 0;
        Scripted r{&gone, 1};
        CHECK(vlp::read_bracketed(r, &out) == vlp::ReadResult::NoPlugin);
        vlp::Mailbox other = good;
        other.version = 2;
        Scripted r2{&other, 1};
        CHECK(vlp::read_bracketed(r2, &out) == vlp::ReadResult::NoPlugin);
    }
    {  // unreadable
        Scripted r{&good, 1};
        r.fail = true;
        CHECK(vlp::read_bracketed(r, &out) == vlp::ReadResult::Unreadable);
    }
}

// A real writer on another thread and readers that copy byte by byte, highest byte first (the worst order for a reader
// that trusts the seq inside one copy). Every field of update n is derived from n, so a torn block is easy to see.
vlp::Payload payloadOf(uint32_t n) {
    vlp::Payload p;
    p.flags = vlp::kFlagOn | ((n & 1u) ? vlp::kFlagForeground : 0u);
    p.x = static_cast<float>(n % 4096u);
    p.y = static_cast<float>((n * 3u) % 4096u);
    p.w = static_cast<int32_t>(n);
    p.h = static_cast<int32_t>(n ^ 0x5555u);
    p.dx = static_cast<int32_t>(n * 7u);
    p.dy = -static_cast<int32_t>(n);
    p.wheel = static_cast<int32_t>(n / 3u);
    p.buttons = n & 7u;
    p.owner = n + 1u;
    p.session = n + 2u;
    p.time_ms = static_cast<uint64_t>(n) * 1000003ull;
    return p;
}
bool consistent(const vlp::Mailbox& m) {
    const uint32_t n = static_cast<uint32_t>(m.w);
    const vlp::Payload p = payloadOf(n);
    return m.flags == p.flags && m.x == p.x && m.y == p.y && m.h == p.h && m.dx == p.dx && m.dy == p.dy &&
           m.wheel == p.wheel && m.buttons == p.buttons && m.owner == p.owner && m.session == p.session &&
           m.time_ms == p.time_ms;
}

alignas(64) vlp::Mailbox g_shared = vlp::kMailboxInitial;

void copyReversed(void* dst, size_t off, size_t size) {
    const volatile unsigned char* src = reinterpret_cast<const volatile unsigned char*>(&g_shared) + off;
    auto* d = static_cast<unsigned char*>(dst);
    for (size_t i = size; i-- > 0;) {
        d[i] = src[i];
        if ((i & 7u) == 0) _mm_pause();
    }
}

void testConcurrent() {
    std::printf("the torn-read rule (a real writer thread, readers copying bytes in reverse)\n");
    g_shared = vlp::kMailboxInitial;
    vlp::publish(&g_shared, payloadOf(0));
    std::atomic<bool> stop{false};
    std::atomic<uint32_t> written{0};
    std::thread writer([&] {
        uint32_t n = 1;
        while (!stop.load(std::memory_order_relaxed)) {
            vlp::publish(&g_shared, payloadOf(n++));
            if ((n & 63u) == 0) _mm_pause();
        }
        written.store(n);
    });
    uint64_t ok = 0, busy = 0, torn = 0, singleTorn = 0, singleTaken = 0;
    const ULONGLONG until = GetTickCount64() + 400;
    while (GetTickCount64() < until) {
        vlp::Mailbox out{};
        const vlp::ReadResult r = vlp::read_bracketed(
            [](size_t off, size_t size, void* dst) {
                copyReversed(dst, off, size);
                return true;
            },
            &out);
        if (r == vlp::ReadResult::Ok) {
            ++ok;
            if (!consistent(out)) ++torn;
        } else if (r == vlp::ReadResult::Busy) {
            ++busy;
        }
        // For comparison: one copy, trusted when its own seq is even (NOT the rule).
        vlp::Mailbox one{};
        copyReversed(&one, 0, sizeof(one));
        if ((one.seq & 1u) == 0) {
            ++singleTaken;
            if (!consistent(one)) ++singleTorn;
        }
    }
    stop.store(true);
    writer.join();
    std::printf("  %u updates written; bracketed reads: %llu whole, %llu busy (4 tries each overlapped a write), %llu torn\n",
                written.load(), static_cast<unsigned long long>(ok), static_cast<unsigned long long>(busy),
                static_cast<unsigned long long>(torn));
    std::printf("  for comparison, single copies trusted on their own even seq: %llu taken, %llu of them torn\n",
                static_cast<unsigned long long>(singleTaken), static_cast<unsigned long long>(singleTorn));
    CHECK(written.load() > 1000);
    CHECK(ok > 100);
    CHECK(torn == 0);
}

// ---- the virtual cursor ----------------------------------------------------------------------------------------------

void testModel() {
    std::printf("the virtual cursor\n");
    vlp::Model m;
    m.move(10, 10);  // no size yet: the sums count, the cursor stays
    CHECK(m.acc_dx == 10 && m.acc_dy == 10 && m.x == 0.0f && m.y == 0.0f && !m.placed);
    m.set_client(0, 1080);  // not usable: ignored
    CHECK(m.w == 0 && !m.placed);
    m.set_client(1920, 1080);  // the first size centers
    CHECK(m.placed && m.x == 960.0f && m.y == 540.0f);
    m.move(15, -20);
    CHECK(m.x == 975.0f && m.y == 520.0f);
    m.move(-5000, -5000);  // clamped to 0
    CHECK(m.x == 0.0f && m.y == 0.0f);
    m.move(100000, 100000);  // clamped to w-1, h-1
    CHECK(m.x == 1919.0f && m.y == 1079.0f);
    CHECK(m.acc_dx == static_cast<uint32_t>(10 + 15 - 5000 + 100000) && static_cast<int32_t>(m.acc_dy) == 10 - 20 - 5000 + 100000);
    m.set_client(1280, 720);  // smaller: clamped, not centered
    CHECK(m.x == 1279.0f && m.y == 719.0f);
    m.set_client(2560, 1440);  // larger: stays
    CHECK(m.x == 1279.0f && m.y == 719.0f);
    m.center();
    CHECK(m.x == 1280.0f && m.y == 720.0f);
    // 1.0.1: an absolute move (the clip is the plugin's): the cursor at the hook's client point, the sums by the movement
    {
        const uint32_t ax = m.acc_dx, ay = m.acc_dy;
        m.move_to(100, 200, 7, -3);
        CHECK(m.x == 100.0f && m.y == 200.0f && m.acc_dx == ax + 7 && m.acc_dy == ay - 3u);
        m.move_to(-50, 99999, 0, 0);  // clamped into the client
        CHECK(m.x == 0.0f && m.y == 1439.0f);
        m.center();
    }
    m.set_client(1281, 721);  // odd sizes: w/2 rounds down
    m.center();
    CHECK(m.x == 640.0f && m.y == 360.0f);
    const vlp::Payload p0 = vlp::make_payload(m, vlp::kFlagOn, 9, 4, 1234);
    CHECK(p0.x == 640.0f && p0.w == 1281 && p0.h == 721 && p0.owner == 9 && p0.session == 4 && p0.time_ms == 1234);
    CHECK(p0.dx == static_cast<int32_t>(m.acc_dx) && p0.flags == vlp::kFlagOn);

    // a new session: counters to 0, the position stays
    m.button(vlp::kButtonLeft, true);
    m.wheel(240);
    m.reset_counters();
    CHECK(m.acc_dx == 0 && m.acc_dy == 0 && m.wheel_raw == 0 && m.buttons == 0 && m.x == 640.0f && m.y == 360.0f);

    // the sums wrap modulo 2^32 (published as i32; the reader takes differences modulo 2^32)
    m.move(2000000000, 0);
    m.move(2000000000, 0);
    const vlp::Payload p1 = vlp::make_payload(m, 0, 0, 0, 0);
    CHECK(p1.dx == static_cast<int32_t>(4000000000u));
    CHECK(static_cast<uint32_t>(p1.dx) - 2000000000u == 2000000000u);

    // center with no size known: the next size centers
    vlp::Model c;
    c.center();
    CHECK(!c.placed);
    c.set_client(800, 600);
    CHECK(c.x == 400.0f && c.y == 300.0f);
}

void testWheelButtons() {
    std::printf("wheel notches and buttons\n");
    CHECK(vlp::floor_div(-1, 120) == -1 && vlp::floor_div(-120, 120) == -1 && vlp::floor_div(-121, 120) == -2);
    CHECK(vlp::floor_div(119, 120) == 0 && vlp::floor_div(120, 120) == 1 && vlp::floor_div(0, 120) == 0);
    vlp::Model m;
    m.wheel(120);
    CHECK(m.wheel_notches() == 1);
    m.wheel(60);
    CHECK(m.wheel_notches() == 1);
    m.wheel(60);
    CHECK(m.wheel_notches() == 2);
    m.wheel(-240);
    CHECK(m.wheel_notches() == 0);
    m.wheel(-30);  // a fine-grained wheel: a quarter notch back crosses the boundary below 0
    CHECK(m.wheel_notches() == -1);
    m.wheel(-90);
    CHECK(m.wheel_notches() == -1);
    m.wheel(-1);
    CHECK(m.wheel_notches() == -2);
    m.button(vlp::kButtonLeft, true);
    m.button(vlp::kButtonRight, true);
    CHECK(m.buttons == 3u);
    m.button(vlp::kButtonLeft, false);
    m.button(vlp::kButtonMiddle, true);
    CHECK(m.buttons == 6u);
    m.button(vlp::kButtonMiddle, false);
    m.button(vlp::kButtonMiddle, false);
    CHECK(m.buttons == 2u);
}

void testHookRules() {
    std::printf("hook message rules\n");
    CHECK(vlp::classify(WM_MOUSEMOVE, 0).kind == vlp::Kind::Move);
    const vlp::MouseEvent up = vlp::classify(WM_MOUSEWHEEL, static_cast<uint32_t>(120) << 16);
    CHECK(up.kind == vlp::Kind::Wheel && up.wheel == 120);
    const vlp::MouseEvent down = vlp::classify(WM_MOUSEWHEEL, 0xFF880000u);  // -120 in the high word
    CHECK(down.kind == vlp::Kind::Wheel && down.wheel == -120);
    const vlp::MouseEvent fine = vlp::classify(WM_MOUSEWHEEL, 0x001E1234u);  // +30, low word ignored
    CHECK(fine.wheel == 30);
    const vlp::MouseEvent ld = vlp::classify(WM_LBUTTONDOWN, 0);
    CHECK(ld.kind == vlp::Kind::Button && ld.button == vlp::kButtonLeft && ld.down);
    const vlp::MouseEvent lu = vlp::classify(WM_LBUTTONUP, 0);
    CHECK(lu.kind == vlp::Kind::Button && lu.button == vlp::kButtonLeft && !lu.down);
    CHECK(vlp::classify(WM_RBUTTONDOWN, 0).button == vlp::kButtonRight && vlp::classify(WM_RBUTTONUP, 0).button == vlp::kButtonRight);
    CHECK(vlp::classify(WM_MBUTTONDOWN, 0).button == vlp::kButtonMiddle && !vlp::classify(WM_MBUTTONUP, 0).down);
    CHECK(vlp::classify(WM_MOUSEHWHEEL, 0x00780000u).kind == vlp::Kind::Ignore);
    CHECK(vlp::classify(WM_XBUTTONDOWN, 0x00010000u).kind == vlp::Kind::Ignore);
    CHECK(vlp::classify(WM_KEYDOWN, 0).kind == vlp::Kind::Ignore);
    CHECK(!vlp::injected(0) && vlp::injected(LLMHF_INJECTED) && vlp::injected(LLMHF_LOWER_IL_INJECTED) &&
          vlp::injected(LLMHF_INJECTED | LLMHF_LOWER_IL_INJECTED));
    CHECK(vlp::hook_delta(1010, 1000) == 10 && vlp::hook_delta(-5, 0) == -5 && vlp::hook_delta(0, 0) == 0);
    CHECK(vlp::hook_delta(INT32_MAX, INT32_MIN) == INT32_MAX && vlp::hook_delta(INT32_MIN, INT32_MAX) == INT32_MIN);
}

// ---- commands --------------------------------------------------------------------------------------------------------

bool parsesTo(const char* json, vlp::Cmd cmd, uint32_t who) {
    vlp::Command c;
    std::string why;
    return vlp::parse_command(json, &c, &why) && c.cmd == cmd && c.who == who;
}
bool refused(const char* json) {
    vlp::Command c;
    std::string why;
    const bool ok = vlp::parse_command(json, &c, &why);
    return !ok && !why.empty();
}

void testCommands() {
    std::printf("command parsing\n");
    CHECK(parsesTo(R"({"cmd":"on","who":123})", vlp::Cmd::On, 123));
    CHECK(parsesTo(R"({"who":123,"cmd":"off"})", vlp::Cmd::Off, 123));
    CHECK(parsesTo(R"({"cmd":"center"})", vlp::Cmd::Center, 0));
    CHECK(parsesTo(R"({"cmd":"beat","who":4294967295})", vlp::Cmd::Beat, 4294967295u));
    CHECK(parsesTo(R"({"cmd":"beat","who":0})", vlp::Cmd::Beat, 0));
    CHECK(parsesTo(R"(  { "cmd" : "on" , "who" : 7 }  )", vlp::Cmd::On, 7));
    CHECK(parsesTo(R"({"x":{"a":[1,2,{"b":null}],"c":"}"},"cmd":"on","y":true,"who":5,"z":-1.5e3})", vlp::Cmd::On, 5));
    CHECK(parsesTo(R"({"cmd":"on","who":1})", vlp::Cmd::On, 1));  // escaped
    CHECK(parsesTo(R"({"cmd":"off","cmd":"on","who":2,"who":3})", vlp::Cmd::On, 3));  // the last of a key counts
    CHECK(parsesTo(R"("on")", vlp::Cmd::On, 0));
    CHECK(parsesTo(R"( "beat" )", vlp::Cmd::Beat, 0));
    CHECK(refused(""));
    CHECK(refused("   "));
    CHECK(refused("null"));
    CHECK(refused("42"));
    CHECK(refused("[\"on\"]"));
    CHECK(refused("{}"));
    CHECK(refused(R"({"who":1})"));
    CHECK(refused(R"({"cmd":"jump","who":1})"));
    CHECK(refused(R"({"cmd":"ON","who":1})"));
    CHECK(refused(R"({"cmd":1,"who":1})"));
    CHECK(refused(R"({"cmd":"on","who":-1})"));
    CHECK(refused(R"({"cmd":"on","who":1.5})"));
    CHECK(refused(R"({"cmd":"on","who":1e3})"));
    CHECK(refused(R"({"cmd":"on","who":4294967296})"));
    CHECK(refused(R"({"cmd":"on","who":007})"));
    CHECK(refused(R"({"cmd":"on","who":"7"})"));
    CHECK(refused(R"({"cmd":"on","who":7)"));
    CHECK(refused(R"({"cmd":"on","who":7}x)"));
    CHECK(refused(R"({"cmd":"on",})"));
    CHECK(refused(R"({"cmd":"on" "who":7})"));
    CHECK(refused(R"("on" "off")"));
    CHECK(refused(R"("jump")"));
    CHECK(refused("{\"cmd\":\"o\nn\"}"));  // a raw control character in a string
    {
        vlp::Command c;
        std::string why;
        CHECK(!vlp::parse_command(R"({"cmd":"jump"})", &c, &why) && why.find("jump") != std::string::npos);
    }
#ifdef POINTER_WITH_VISE_STORAGE
    std::printf("command parsing against VISE's own JSON serializer (plugins/luau/src/storage.cpp)\n");
    using vise::luau::DataObject;
    using vise::luau::DataValue;
    auto ser = [](const DataValue& v) {
        std::string s;
        const bool ok = vise::luau::serialize_json(v, s);
        return ok ? s : std::string("<serialize failed>");
    };
    {
        DataObject o;
        o["cmd"] = DataValue(std::string("on"));
        o["who"] = DataValue(123456789.0);
        const std::string j = ser(DataValue(o));
        std::printf("  { cmd = \"on\", who = 123456789 } -> %s\n", j.c_str());
        CHECK(parsesTo(j.c_str(), vlp::Cmd::On, 123456789u));
    }
    {
        DataObject o;
        o["cmd"] = DataValue(std::string("beat"));
        o["who"] = DataValue(2147483646.0);
        CHECK(parsesTo(ser(DataValue(o)).c_str(), vlp::Cmd::Beat, 2147483646u));
    }
    {
        DataObject o;
        o["cmd"] = DataValue(std::string("center"));
        o["who"] = DataValue(4294967295.0);
        CHECK(parsesTo(ser(DataValue(o)).c_str(), vlp::Cmd::Center, 4294967295u));
    }
    {
        const std::string j = ser(DataValue(std::string("off")));
        std::printf("  \"off\" -> %s\n", j.c_str());
        CHECK(parsesTo(j.c_str(), vlp::Cmd::Off, 0));
    }
    {
        DataObject o;  // a fraction is refused
        o["cmd"] = DataValue(std::string("on"));
        o["who"] = DataValue(1.5);
        CHECK(refused(ser(DataValue(o)).c_str()));
    }
    {
        DataObject o;  // other keys and nesting around it
        DataObject inner;
        inner["k"] = DataValue(vise::luau::DataArray{DataValue(1.0), DataValue(std::string("a\"b")), DataValue(nullptr)});
        o["extra"] = DataValue(inner);
        o["cmd"] = DataValue(std::string("off"));
        o["who"] = DataValue(42.0);
        CHECK(parsesTo(ser(DataValue(o)).c_str(), vlp::Cmd::Off, 42u));
    }
#else
    std::printf("(VISE's storage.cpp not compiled in: the serializer round trip is left out)\n");
#endif
}

// ---- the controller --------------------------------------------------------------------------------------------------

vlp::Command cmd(vlp::Cmd c, uint32_t who) {
    vlp::Command x;
    x.cmd = c;
    x.who = who;
    return x;
}

void testController() {
    std::printf("on / off / owner / heartbeat\n");
    vlp::Controller k;
    CHECK(!k.on() && k.owner() == 0 && k.session() == 0 && k.last_reason() == vlp::OffReason::None);
    // off, beat while off: nothing
    CHECK(k.command(cmd(vlp::Cmd::Off, 7), 0).ignored && !k.on());
    CHECK(k.command(cmd(vlp::Cmd::Beat, 7), 0).ignored && !k.on());
    // center while off: deferred
    vlp::Step s = k.command(cmd(vlp::Cmd::Center, 7), 0);
    CHECK(s.deferred && !s.center && k.center_pending());
    // on
    s = k.command(cmd(vlp::Cmd::On, 7), 1000);
    CHECK(s.start && k.on() && k.owner() == 7 && k.session() == 1 && k.last_beat() == 1000);
    k.clear_center_pending();
    // on again from the owner: a heartbeat, no new session
    s = k.command(cmd(vlp::Cmd::On, 7), 1500);
    CHECK(!s.start && !s.owner_changed && k.session() == 1 && k.last_beat() == 1500);
    // beats from someone else do not count
    CHECK(k.command(cmd(vlp::Cmd::Beat, 8), 2000).ignored && k.last_beat() == 1500);
    // the owner's beat
    CHECK(!k.command(cmd(vlp::Cmd::Beat, 7), 2500).ignored && k.last_beat() == 2500);
    // the heartbeat: exactly 2000 ms is still on, more is off
    CHECK(!k.tick(4500).stop && k.on());
    s = k.tick(4501);
    CHECK(s.stop && s.reason == vlp::OffReason::Heartbeat && !k.on() && k.owner() == 0 &&
          k.last_reason() == vlp::OffReason::Heartbeat);
    CHECK(!k.tick(9999).stop);
    // on again: a new session
    s = k.command(cmd(vlp::Cmd::On, 7), 10000);
    CHECK(s.start && k.session() == 2);
    // center from the owner (a heartbeat too), from anonymous, from someone else
    s = k.command(cmd(vlp::Cmd::Center, 7), 10500);
    CHECK(s.center && k.last_beat() == 10500);
    s = k.command(cmd(vlp::Cmd::Center, 0), 10700);
    CHECK(s.center && k.last_beat() == 10500);
    s = k.command(cmd(vlp::Cmd::Center, 9), 10800);
    CHECK(s.ignored && !s.center);
    // off from someone else: ignored
    s = k.command(cmd(vlp::Cmd::Off, 9), 11000);
    CHECK(s.ignored && k.on());
    // a take-over: the last "on" wins
    s = k.command(cmd(vlp::Cmd::On, 9), 11000);
    CHECK(!s.start && s.owner_changed && s.previous_owner == 7 && k.owner() == 9 && k.session() == 2);
    CHECK(k.command(cmd(vlp::Cmd::Beat, 7), 11100).ignored);
    // the old owner can no longer switch it off; the new one can
    CHECK(k.command(cmd(vlp::Cmd::Off, 7), 11200).ignored && k.on());
    s = k.command(cmd(vlp::Cmd::Off, 9), 11300);
    CHECK(s.stop && s.reason == vlp::OffReason::Command && !k.on() && k.last_reason() == vlp::OffReason::Command);
    // an anonymous off works
    k.command(cmd(vlp::Cmd::On, 5), 12000);
    CHECK(k.on() && k.session() == 3);
    s = k.command(cmd(vlp::Cmd::Off, 0), 12100);
    CHECK(s.stop && !k.on());
    // the hook stopping by itself
    k.command(cmd(vlp::Cmd::On, 5), 13000);
    k.ended(vlp::OffReason::HookFailed);
    CHECK(!k.on() && k.last_reason() == vlp::OffReason::HookFailed);
    k.ended(vlp::OffReason::TickLost);  // already off: kept
    CHECK(k.last_reason() == vlp::OffReason::HookFailed);
    // an anonymous owner keeps it alive with anonymous beats
    k.command(cmd(vlp::Cmd::On, 0), 20000);
    CHECK(k.on() && k.owner() == 0);
    k.command(cmd(vlp::Cmd::Beat, 0), 21900);
    CHECK(!k.tick(23900).stop && k.tick(23901).stop);
    // a clock that did not move (or a beat "ahead"): never off by underflow
    vlp::Controller z;
    z.command(cmd(vlp::Cmd::On, 1), 5000);
    CHECK(!z.tick(4000).stop && z.on());
}

// ---- the game window -------------------------------------------------------------------------------------------------

void testWindowRule() {
    std::printf("the game window rule\n");
    vlp::WindowFacts f;
    f.same_process = true;
    f.visible = true;
    f.style = WS_OVERLAPPEDWINDOW | WS_VISIBLE;
    f.client_w = 1920;
    f.client_h = 1080;
    CHECK(vlp::window_eligible(f));
    vlp::WindowFacts g = f;
    g.same_process = false;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.visible = false;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.iconic = true;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.cloaked = true;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.style |= WS_CHILD;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.ex_style = WS_EX_TOOLWINDOW;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.ex_style = WS_EX_NOACTIVATE;
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.ex_style = WS_EX_LAYERED | WS_EX_TRANSPARENT;  // a click-through overlay
    CHECK(!vlp::window_eligible(g));
    g = f;
    g.ex_style = WS_EX_LAYERED;  // layered alone is allowed
    CHECK(vlp::window_eligible(g));
    g = f;
    g.ex_style = WS_EX_NOREDIRECTIONBITMAP | WS_EX_APPWINDOW;  // a flip-model game window may have these
    CHECK(vlp::window_eligible(g));
    g = f;
    g.client_w = 63;
    CHECK(!vlp::window_eligible(g));
    CHECK(vlp::window_better(2, 1) && !vlp::window_better(1, 1) && !vlp::window_better(0, 1));
}

void testTickClock() {
    std::printf("the tick clock\n");
    vlp::TickClock c;
    for (int i = 0; i < 10; ++i) c.add(0.016);
    CHECK(c.ms == 160 || c.ms == 159);
    c = vlp::TickClock{};
    c.add(5.0);  // a stall counts 0.25 s
    CHECK(c.ms == 250);
    c.add(-1.0);
    c.add(std::nan(""));
    CHECK(c.ms == 250);
    c = vlp::TickClock{};
    for (int i = 0; i < 1000; ++i) c.add(0.0001);  // fractions are carried
    CHECK(c.ms == 100 || c.ms == 99);
}

// ---- 1.0.2: the engine's raw mouse stream ----------------------------------------------------------------------------

void testRawDelta() {
    std::printf("raw packets (what the pass-through reads)\n");
    const UINT full = sizeof(RAWINPUTHEADER) + sizeof(RAWMOUSE);
    RAWINPUT r{};
    r.header.dwType = RIM_TYPEMOUSE;
    r.header.dwSize = full;
    r.data.mouse.lLastX = 7;
    r.data.mouse.lLastY = -3;
    vlp::RawDelta d = vlp::raw_delta(RID_INPUT, &r, full);
    CHECK(d.kind == vlp::RawKind::Move && d.dx == 7 && d.dy == -3);
    // the same bytes one byte off alignment (the reader copies)
    alignas(8) unsigned char buf[sizeof(RAWINPUT) + 8] = {};
    std::memcpy(buf + 1, &r, sizeof(r));
    d = vlp::raw_delta(RID_INPUT, buf + 1, full);
    CHECK(d.kind == vlp::RawKind::Move && d.dx == 7 && d.dy == -3);
    // a packet with buttons only: a packet, no movement
    RAWINPUT b = r;
    b.data.mouse.lLastX = b.data.mouse.lLastY = 0;
    b.data.mouse.usButtonFlags = RI_MOUSE_LEFT_BUTTON_DOWN;
    d = vlp::raw_delta(RID_INPUT, &b, full);
    CHECK(d.kind == vlp::RawKind::Move && d.dx == 0 && d.dy == 0);
    // not packets: a header read, no buffer (a size query), a failure, too short
    CHECK(vlp::raw_delta(RID_HEADER, &r, sizeof(RAWINPUTHEADER)).kind == vlp::RawKind::None);
    CHECK(vlp::raw_delta(RID_INPUT, nullptr, full).kind == vlp::RawKind::None);
    CHECK(vlp::raw_delta(RID_INPUT, &r, static_cast<UINT>(-1)).kind == vlp::RawKind::None);
    CHECK(vlp::raw_delta(RID_INPUT, &r, 10).kind == vlp::RawKind::None);
    CHECK(vlp::raw_delta(RID_INPUT, &r, sizeof(RAWINPUTHEADER) + 4).kind == vlp::RawKind::None);  // a mouse packet cut short
    // absolute positions (tablets, remote desktop, virtual machines): not movement
    RAWINPUT a = r;
    a.data.mouse.usFlags = MOUSE_MOVE_ABSOLUTE | MOUSE_VIRTUAL_DESKTOP;
    a.data.mouse.lLastX = 30000;
    CHECK(vlp::raw_delta(RID_INPUT, &a, full).kind == vlp::RawKind::Absolute);
    // a keyboard packet
    RAWINPUT k{};
    k.header.dwType = RIM_TYPEKEYBOARD;
    CHECK(vlp::raw_delta(RID_INPUT, &k, sizeof(RAWINPUTHEADER) + sizeof(RAWKEYBOARD)).kind == vlp::RawKind::Other);
}

// A synthetic loaded PE32+ image: KERNEL32 (Sleep), USER32 (an ordinal, GetCursorPos, GetRawInputData), an import with
// no name table, a second user32 descriptor importing GetRawInputData again (as raw-dylib linking makes them).
struct Image {
    std::vector<unsigned char> b = std::vector<unsigned char>(0x3000, 0);
    template <class T>
    void put(size_t off, const T& v) {
        std::memcpy(b.data() + off, &v, sizeof(T));
    }
    void str(size_t off, const char* s) { std::memcpy(b.data() + off, s, std::strlen(s) + 1); }
    void name(size_t off, const char* s) { str(off + 2, s); }  // hint (0) + name
};

Image makeImage() {
    Image im;
    IMAGE_DOS_HEADER dos{};
    dos.e_magic = IMAGE_DOS_SIGNATURE;
    dos.e_lfanew = 0x80;
    im.put(0, dos);
    IMAGE_NT_HEADERS64 nt{};
    nt.Signature = IMAGE_NT_SIGNATURE;
    nt.FileHeader.Machine = IMAGE_FILE_MACHINE_AMD64;
    nt.FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64);
    nt.OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt.OptionalHeader.SizeOfImage = 0x3000;
    nt.OptionalHeader.NumberOfRvaAndSizes = IMAGE_NUMBEROF_DIRECTORY_ENTRIES;
    nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress = 0x1000;
    nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].Size = 5 * sizeof(IMAGE_IMPORT_DESCRIPTOR);
    im.put(0x80, nt);
    auto desc = [&](int i, uint32_t oft, uint32_t name, uint32_t ft) {
        IMAGE_IMPORT_DESCRIPTOR d{};
        d.OriginalFirstThunk = oft;
        d.Name = name;
        d.FirstThunk = ft;
        im.put(0x1000 + static_cast<size_t>(i) * sizeof(d), d);
    };
    desc(0, 0x1100, 0x1200, 0x1300);
    desc(1, 0x1400, 0x1500, 0x1600);
    desc(2, 0, 0x1700, 0x1800);  // no name table
    desc(3, 0x1900, 0x1980, 0x1A00);
    // descriptor 4 stays zero: the end
    im.str(0x1200, "KERNEL32.dll");
    im.str(0x1500, "USER32.dll");
    im.str(0x1700, "OTHER.dll");
    im.str(0x1980, "user32.dll");
    im.name(0x2000, "Sleep");
    im.name(0x2010, "GetCursorPos");
    im.name(0x2030, "GetRawInputData");
    im.put<uint64_t>(0x1100, 0x2000);
    im.put<uint64_t>(0x1400, IMAGE_ORDINAL_FLAG64 | 5u);
    im.put<uint64_t>(0x1408, 0x2010);
    im.put<uint64_t>(0x1410, 0x2030);
    im.put<uint64_t>(0x1900, 0x2030);
    return im;
}

constexpr size_t kDirImport = 0x80 + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) +
                              offsetof(IMAGE_OPTIONAL_HEADER64, DataDirectory) + IMAGE_DIRECTORY_ENTRY_IMPORT * sizeof(IMAGE_DATA_DIRECTORY);

void testImports() {
    std::printf("import slots (the tap's search)\n");
    Image im = makeImage();
    vlp::ImportSlot s[4];
    std::string why;
    int n = vlp::find_import_slots(im.b.data(), im.b.size(), "GetRawInputData", s, 4, &why);
    CHECK(n == 2 && s[0].iat_rva == 0x1610 && std::string(s[0].dll) == "USER32.dll" && s[1].iat_rva == 0x1A00 &&
          std::string(s[1].dll) == "user32.dll");
    n = vlp::find_import_slots(im.b.data(), im.b.size(), "GetRawInputData", s, 1, &why);
    CHECK(n == 1 && s[0].iat_rva == 0x1610);  // at most `max`
    n = vlp::find_import_slots(im.b.data(), im.b.size(), "Sleep", s, 4, &why);
    CHECK(n == 1 && s[0].iat_rva == 0x1300 && std::string(s[0].dll) == "KERNEL32.dll");
    why.clear();
    n = vlp::find_import_slots(im.b.data(), im.b.size(), "GetRawInputBuffer", s, 4, &why);
    CHECK(n == 0 && why == "GetRawInputBuffer is not imported by name (some imports have no name table)");
    CHECK(vlp::find_import_slots(im.b.data(), im.b.size(), "GetRawInput", s, 4, &why) == 0);  // whole names only
    // a name running off the end of the image: skipped, nothing read past it
    Image cut = makeImage();
    cut.put<uint64_t>(0x1408, 0x2FFA);
    for (size_t i = 0x2FFA; i < 0x3000; ++i) cut.b[i] = 'A';
    CHECK(vlp::find_import_slots(cut.b.data(), cut.b.size(), "GetRawInputData", s, 4, &why) == 2);
    // not an image, a 32-bit image, no import table
    why.clear();
    CHECK(vlp::find_import_slots(im.b.data(), 0x20, "GetRawInputData", s, 4, &why) == 0 && why == "not a PE image");
    CHECK(vlp::find_import_slots(im.b.data(), 0x40, "GetRawInputData", s, 4, &why) == 0 && why == "not a PE32+ (64-bit) image");
    Image pe32 = makeImage();
    pe32.put<uint16_t>(0x80 + offsetof(IMAGE_NT_HEADERS64, OptionalHeader), IMAGE_NT_OPTIONAL_HDR32_MAGIC);
    CHECK(vlp::find_import_slots(pe32.b.data(), pe32.b.size(), "GetRawInputData", s, 4, &why) == 0 &&
          why == "not a PE32+ (64-bit) image");
    Image none = makeImage();
    none.put<uint32_t>(kDirImport, 0);
    CHECK(vlp::find_import_slots(none.b.data(), none.b.size(), "GetRawInputData", s, 4, &why) == 0 &&
          why == "the image has no import table");
    // a descriptor table running off the end of the image: it stops there
    Image endless = makeImage();
    endless.put<uint32_t>(kDirImport, 0x2FF0);
    for (size_t i = 0x2FF0; i < 0x3000; ++i) endless.b[i] = 0x11;
    CHECK(vlp::find_import_slots(endless.b.data(), endless.b.size(), "GetRawInputData", s, 4, &why) == 0);
    // this test program's own loaded image (read as the plugin reads the game's)
    const auto* self = reinterpret_cast<const unsigned char*>(GetModuleHandleW(nullptr));
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(self + reinterpret_cast<const IMAGE_DOS_HEADER*>(self)->e_lfanew);
    CHECK(vlp::find_import_slots(self, nt->OptionalHeader.SizeOfImage, "GetRawInputData", s, 4, &why) == 0);
    CHECK(vlp::find_import_slots(self, nt->OptionalHeader.SizeOfImage, "GetModuleHandleW", s, 4, &why) >= 1);
}

void testSourceChoice() {
    std::printf("the movement source (raw packets or the hook)\n");
    vlp::SourceChoice c;
    c.start(false);  // no tap: the hook, always
    CHECK(c.src == vlp::Source::Hook && !c.hook_move(1000) && !c.raw_packets(1000, 10) && !c.tick(99999));
    CHECK(c.src == vlp::Source::Hook);
    c.start(true);
    CHECK(c.src == vlp::Source::Raw);
    CHECK(!c.tick(5000));  // no hook move yet: nothing to wait for
    CHECK(!c.hook_move(1000) && !c.hook_move(2999) && !c.tick(2999));
    CHECK(c.tick(3000) && c.src == vlp::Source::Hook);  // 2 s of hook moves with no raw packet
    // packets keep it raw: each packet starts the wait afresh
    c.start(true);
    CHECK(!c.hook_move(1000) && !c.raw_packets(2900, 1) && !c.tick(3000) && c.src == vlp::Source::Raw);
    CHECK(!c.hook_move(3100) && !c.tick(5099) && c.tick(5100) && c.src == vlp::Source::Hook);
    // back to raw: kRawBurst packets within kRawBurstMs
    CHECK(!c.raw_packets(6000, 1) && !c.raw_packets(6100, 2) && c.src == vlp::Source::Hook);
    CHECK(c.raw_packets(6200, 1) && c.src == vlp::Source::Raw);
    // too slow a trickle: no switch (a burst restarts when its window has passed)
    CHECK(!c.hook_move(7000) && c.tick(9000) && c.src == vlp::Source::Hook);
    CHECK(!c.raw_packets(9100, 1) && !c.raw_packets(9400, 1) && !c.raw_packets(9450, 1) && !c.raw_packets(9500, 1) &&
          c.src == vlp::Source::Hook);
    CHECK(c.raw_packets(9550, 1) && c.src == vlp::Source::Raw);  // 9400..9550: 4 within 250 ms
    CHECK(!c.raw_packets(9600, 0));
    // one batch of many
    c.start(true);
    CHECK(!c.hook_move(100) && c.tick(2100) && c.raw_packets(2200, 40) && c.src == vlp::Source::Raw);
    CHECK(std::string(vlp::source_name(vlp::Source::Raw)) == "raw" && std::string(vlp::source_name(vlp::Source::Hook)) == "hook");
}

void testRecentre() {
    std::printf("re-centres (source hook) and the cursor's range\n");
    CHECK(!vlp::is_recentre(640, 0, 1920) && vlp::is_recentre(641, 0, 1920));
    CHECK(!vlp::is_recentre(-640, 640, 1920) && vlp::is_recentre(0, -641, 1920));
    CHECK(!vlp::is_recentre(1280, 0, 3840) && vlp::is_recentre(1281, 0, 3840));
    CHECK(!vlp::is_recentre(5000, 5000, 0));  // no client size: no guard
    CHECK(vlp::is_recentre(INT32_MIN, 0, 1920));
    vlp::Stats st;
    CHECK(!st.seen);
    st.see(5.0f, 7.0f);
    st.see(-1.0f, 9.0f);
    st.see(3.0f, 2.0f);
    CHECK(st.seen && st.min_x == -1.0f && st.max_x == 5.0f && st.min_y == 2.0f && st.max_y == 9.0f);
}

}  // namespace

int main() {
    std::printf("pointer_test (vl_pointer's game-free parts)\n");
    testLayout();
    testPublish();
    testReadRule();
    testConcurrent();
    testModel();
    testWheelButtons();
    testHookRules();
    testCommands();
    testController();
    testWindowRule();
    testTickClock();
    testRawDelta();
    testImports();
    testSourceChoice();
    testRecentre();
    std::printf("pointer_test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
