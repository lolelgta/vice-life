// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// plugin_smoke: loads the built plugin into this process with a stand-in VISE host (no game anywhere) and drives it the
// way VISE and Luau would: init, ticks, "vl_pointer" events delivered to its subscription, the mailbox read through the
// address it wrote to pointer_addr.luau (by the torn-read rule), shutdown.
//   Session 1: the REAL vl_pointer.asi in <exe dir>\plugin_smoke\bin\plugins. It is NEVER switched on here (that would
//              install a real mouse hook): only what a dormant plugin does (answer, ignore beats and offs, defer a
//              center, refuse bad commands, make no thread).
//   Session 2: the TEST build vl_pointer_fakeplatform.asi (the same plugin code; tests\fake_platform.cpp instead of the
//              Windows calls: no hook, no real window) in <exe dir>\plugin_smoke_fake\bin\plugins: on, moves, injected
//              moves, focus, buttons, wheel, clamping, resize, center, the heartbeat, a take-over, off, a deferred center,
//              the worker's watchdog, a failed hook, shutdown while on. Mailbox blocks are dumped for the Luau reader
//              test (reader_test_run.luau, run by luau_run.exe).
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <tlhelp32.h>

#include <vise.h>

#include "fake_platform.h"
#include "pointer_core.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <set>
#include <sstream>
#include <string>
#include <vector>

#ifndef POINTER_ASI_PATH
#error "POINTER_ASI_PATH (the built vl_pointer.asi) must be defined"
#endif
#ifndef POINTER_FAKE_ASI_PATH
#error "POINTER_FAKE_ASI_PATH (the built vl_pointer_fakeplatform.asi) must be defined"
#endif
#ifndef POINTER_SOURCE_DIR
#error "POINTER_SOURCE_DIR (the project folder) must be defined"
#endif

namespace {

int g_pass = 0, g_fail = 0;
void check(bool ok, int line, const char* what) {
    if (ok) {
        ++g_pass;
    } else {
        ++g_fail;
        std::printf("  FAIL: plugin_smoke.cpp line %d: %s\n", line, what);
    }
}
#define CHECK(cond) check((cond), __LINE__, #cond)

// ---- the stand-in host -----------------------------------------------------------------------------------------------

vise_tick_fn g_tickFn = nullptr;
void* g_tickUser = nullptr;
vise_event_fn g_eventFn = nullptr;
void* g_eventUser = nullptr;
std::string g_eventName;

void VISE_CALL hostLog(void*, vise_log_level_t, vise_str_view_t msg) {
    std::printf("  [host log] %.*s\n", static_cast<int>(msg.len), msg.data);
}
vise_status_t VISE_CALL hostRegisterTick(void*, vise_tick_fn fn, void* user, vise_handle_t* out) {
    g_tickFn = fn;
    g_tickUser = user;
    if (out) *out = vise_handle_t{1u, 1u};
    return VISE_OK;
}
vise_status_t VISE_CALL hostUnregisterTick(void*, vise_handle_t) {
    g_tickFn = nullptr;
    return VISE_OK;
}
vise_status_t VISE_CALL hostQuery(void*, vise_str_view_t name, int32_t* present) {
    const std::string n(name.data, name.len);
    *present = (n == "script_tick" || n == "events") ? 1 : 0;
    return VISE_OK;
}
vise_status_t VISE_CALL hostSubscribe(void*, vise_str_view_t name, vise_event_fn fn, void* user, vise_handle_t* out) {
    g_eventName.assign(name.data, name.len);
    g_eventFn = fn;
    g_eventUser = user;
    if (out) *out = vise_handle_t{2u, 1u};
    return VISE_OK;
}
vise_status_t VISE_CALL hostUnsubscribe(void*, vise_handle_t) {
    g_eventFn = nullptr;
    return VISE_OK;
}

vise_host_api_v1 makeHost() {
    vise_host_api_v1 host{};
    host.size = sizeof(host);
    host.abi_major = VISE_ABI_MAJOR;
    host.abi_minor = VISE_ABI_MINOR;
    host.log = hostLog;
    host.register_tick = hostRegisterTick;
    host.unregister_tick = hostUnregisterTick;
    host.query_capability = hostQuery;
    host.subscribe_event = hostSubscribe;
    host.unsubscribe_event = hostUnsubscribe;
    return host;
}

void tick(int times, double dt = 0.016) {
    for (int i = 0; i < times; ++i)
        if (g_tickFn) g_tickFn(g_tickUser, dt);
}

// A "vl_pointer" event as VISE delivers one (the payload is what VISE's serializer writes for a Luau table).
void emit(const std::string& json) {
    if (g_eventFn) g_eventFn(g_eventUser, vise_str_view_t{g_eventName.data(), g_eventName.size()}, vise_str_view_t{json.data(), json.size()});
}
void send(const char* cmd, uint32_t who) {
    char j[96];
    snprintf(j, sizeof(j), R"({"cmd":"%s","who":%u})", cmd, who);
    emit(j);
}

// ---- reading the plugin ----------------------------------------------------------------------------------------------

std::string readText(const std::filesystem::path& p) {
    std::ifstream f(p, std::ios::binary);
    std::stringstream s;
    s << f.rdbuf();
    return s.str();
}

const vlp::Mailbox* g_mb = nullptr;

// The mailbox now, read by the torn-read rule (the worker may be writing it).
vlp::Mailbox snap(vlp::ReadResult* rr = nullptr) {
    vlp::Mailbox out{};
    const vlp::ReadResult r = vlp::read_bracketed(
        [](size_t off, size_t size, void* dst) {
            std::memcpy(dst, reinterpret_cast<const unsigned char*>(g_mb) + off, size);
            return true;
        },
        &out, 64);
    if (rr) *rr = r;
    return out;
}

vlp::OffReason reasonOf(const vlp::Mailbox& m) { return static_cast<vlp::OffReason>((m.flags & vlp::kReasonMask) >> vlp::kReasonShift); }

bool waitFor(const std::function<bool()>& pred, int ms = 1500) {
    const ULONGLONG until = GetTickCount64() + static_cast<ULONGLONG>(ms);
    while (GetTickCount64() < until) {
        if (pred()) return true;
        Sleep(10);
    }
    return pred();
}

void show(const char* what) {
    const vlp::Mailbox m = snap();
    std::printf("  %-44s seq %u flags %03X (on %d fg %d hook %d win %d, reason %s) x %.0f y %.0f w %d h %d dx %d dy %d wheel %d "
                "buttons %u owner %u session %u\n",
                what, m.seq, m.flags, (m.flags & vlp::kFlagOn) ? 1 : 0, (m.flags & vlp::kFlagForeground) ? 1 : 0,
                (m.flags & vlp::kFlagHook) ? 1 : 0, (m.flags & vlp::kFlagWindow) ? 1 : 0, vlp::reason_name(reasonOf(m)),
                static_cast<double>(m.x), static_cast<double>(m.y), m.w, m.h, m.dx, m.dy, m.wheel, m.buttons, m.owner, m.session);
}

// The address hand-off as Luau's require() gets it: "return { addr = <n>, version = 1 }".
uint64_t readAddress(const std::filesystem::path& addrFile, HMODULE mod) {
    const std::string t = readText(addrFile);
    std::printf("  pointer_addr.luau: %s", t.c_str());
    unsigned long long a = 0;
    unsigned v = 0;
    const bool parsed = sscanf_s(t.c_str(), "return { addr = %llu, version = %u }", &a, &v) == 2;
    CHECK(parsed && v == vlp::kLayoutVersion && !t.empty() && t.back() == '\n');
    const auto base = reinterpret_cast<uintptr_t>(mod);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + reinterpret_cast<const IMAGE_DOS_HEADER*>(base)->e_lfanew);
    CHECK(a > base && a + 64 <= base + nt->OptionalHeader.SizeOfImage);  // inside the plugin's own image
    CHECK(a % 64 == 0);
    CHECK(a < (1ull << 53));  // exact as a Luau number
    return a;
}

std::set<DWORD> threadIds() {
    std::set<DWORD> ids;
    const HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (s == INVALID_HANDLE_VALUE) return ids;
    THREADENTRY32 te{};
    te.dwSize = sizeof(te);
    if (Thread32First(s, &te)) {
        do {
            if (te.th32OwnerProcessID == GetCurrentProcessId()) ids.insert(te.th32ThreadID);
            te.dwSize = sizeof(te);
        } while (Thread32Next(s, &te));
    }
    CloseHandle(s);
    return ids;
}

// The thread has ended (or is gone).
bool threadEnded(DWORD tid) {
    if (tid == 0) return false;
    const HANDLE h = OpenThread(SYNCHRONIZE, FALSE, tid);
    if (!h) return true;
    const bool ended = WaitForSingleObject(h, 0) == WAIT_OBJECT_0;
    CloseHandle(h);
    return ended;
}

struct Loaded {
    HMODULE mod = nullptr;
    vise_plugin_entry_fn init = nullptr;
    vise_plugin_shutdown_fn shut = nullptr;
};
Loaded load(const std::filesystem::path& asi) {
    Loaded l;
    l.mod = LoadLibraryW(asi.c_str());
    CHECK(l.mod != nullptr);
    if (!l.mod) return l;
    l.init = reinterpret_cast<vise_plugin_entry_fn>(reinterpret_cast<void*>(GetProcAddress(l.mod, "vise_plugin_init")));
    l.shut = reinterpret_cast<vise_plugin_shutdown_fn>(reinterpret_cast<void*>(GetProcAddress(l.mod, "vise_plugin_shutdown")));
    CHECK(l.init != nullptr && l.shut != nullptr);
    return l;
}

std::filesystem::path makeBin(const std::filesystem::path& root, const wchar_t* sourceAsi) {
    std::error_code ec;
    std::filesystem::remove_all(root, ec);
    const std::filesystem::path bin = root / L"bin";
    std::filesystem::create_directories(bin / L"plugins", ec);
    std::filesystem::create_directories(bin / L"scripts", ec);
    CHECK(CopyFileW(sourceAsi, (bin / L"plugins" / L"vl_pointer.asi").c_str(), FALSE) != 0);
    return bin;
}

// ---- dumps for the Luau reader test ----------------------------------------------------------------------------------

struct Dump {
    std::string name;
    std::string hex;
    vlp::Mailbox m{};
    bool noPlugin = false;
};
std::vector<Dump> g_dumps;

std::string hexOf(const void* p, size_t n) {
    static const char* d = "0123456789abcdef";
    std::string s;
    const auto* b = static_cast<const unsigned char*>(p);
    for (size_t i = 0; i < n; ++i) {
        s.push_back(d[b[i] >> 4]);
        s.push_back(d[b[i] & 15]);
    }
    return s;
}

void dump(const char* name) {
    Dump d;
    d.name = name;
    vlp::ReadResult r = vlp::ReadResult::Busy;
    d.m = snap(&r);
    if (r == vlp::ReadResult::NoPlugin) {
        d.noPlugin = true;
        vlp::Mailbox raw{};
        std::memcpy(&raw, g_mb, sizeof(raw));
        d.hex = hexOf(&raw, sizeof(raw));
    } else {
        CHECK(r == vlp::ReadResult::Ok);
        d.hex = hexOf(&d.m, sizeof(d.m));
    }
    g_dumps.push_back(d);
}

std::string reasonText(const vlp::Mailbox& m) { return vlp::reason_name(reasonOf(m)); }

// reader_test_run.luau = DUMPS + reader_prelude.luau + LOAD_MODULE (luau\vl_pointer.luau) + reader_test.luau.
bool writeLuauTest(const std::filesystem::path& out) {
    const std::filesystem::path src(POINTER_SOURCE_DIR);
    const std::string prelude = readText(src / L"tests" / L"reader_prelude.luau");
    const std::string module = readText(src / L"luau" / L"vl_pointer.luau");
    const std::string tests = readText(src / L"tests" / L"reader_test.luau");
    if (prelude.empty() || module.empty() || tests.empty()) return false;
    std::ostringstream s;
    s << "-- generated by plugin_smoke: blocks the plugin (test build) wrote, and what they must decode to\n";
    s << "DUMPS = {\n";
    for (const Dump& d : g_dumps) {
        const vlp::Mailbox& m = d.m;
        s << "    { name = \"" << d.name << "\", hex = \"" << d.hex << "\", expect = { ";
        if (d.noPlugin) {
            s << "why = \"no_plugin\"";
        } else {
            char line[640];
            snprintf(line, sizeof(line),
                     "on = %s, x = %.9g, y = %.9g, w = %d, h = %d, dx = %d, dy = %d, wheel = %d, left = %s, right = %s, "
                     "middle = %s, fg = %s, live = %s, reason = \"%s\"",
                     (m.flags & vlp::kFlagOn) ? "true" : "false", static_cast<double>(m.x), static_cast<double>(m.y), m.w, m.h,
                     m.dx, m.dy, m.wheel, (m.buttons & vlp::kButtonLeft) ? "true" : "false",
                     (m.buttons & vlp::kButtonRight) ? "true" : "false", (m.buttons & vlp::kButtonMiddle) ? "true" : "false",
                     (m.flags & vlp::kFlagForeground) ? "true" : "false", (m.flags & vlp::kFlagHook) ? "true" : "false",
                     reasonText(m).c_str());
            s << line;
        }
        s << " } },\n";
    }
    s << "}\n\n" << prelude << "\n\nfunction LOAD_MODULE()\n" << module << "\nend\n\n" << tests;
    std::ofstream f(out, std::ios::binary);
    f << s.str();
    return static_cast<bool>(f);
}

// ---- session 1: the real plugin, dormant ------------------------------------------------------------------------------

void sessionReal(const std::filesystem::path& exeDir) {
    std::printf("session 1: the real vl_pointer.asi, never switched on (dormant)\n");
    const std::filesystem::path root = exeDir / L"plugin_smoke";
    const std::filesystem::path bin = makeBin(root, std::filesystem::path(POINTER_ASI_PATH).c_str());
    const std::filesystem::path logFile = bin / L"plugins" / L"vl_pointer.log";
    const Loaded l = load(bin / L"plugins" / L"vl_pointer.asi");
    if (!l.init) return;
    const vise_host_api_v1 host = makeHost();
    vise_plugin_info_v1 info{};
    const vise_status_t st = l.init(&host, &info);
    std::printf("  init -> %s; plugin \"%.*s\" %.*s\n", vise_status_name(st), static_cast<int>(info.name.len), info.name.data,
                static_cast<int>(info.version.len), info.version.data);
    CHECK(st == VISE_OK && g_tickFn != nullptr && g_eventFn != nullptr && g_eventName == vlp::kEventName);
    const uint64_t a = readAddress(bin / L"scripts" / L"lib" / L"vicelife" / L"pointer_addr.luau", l.mod);
    g_mb = reinterpret_cast<const vlp::Mailbox*>(static_cast<uintptr_t>(a));
    const std::set<DWORD> before = threadIds();

    vlp::ReadResult rr = vlp::ReadResult::Busy;
    vlp::Mailbox m = snap(&rr);
    CHECK(rr == vlp::ReadResult::Ok && m.magic == vlp::kMagic && m.version == 1 && m.seq % 2 == 0 && m.seq >= 2);
    CHECK(m.flags == 0 && m.owner == 0 && m.session == 0 && m.w == 0 && m.dx == 0);
    show("after init:");
    const uint32_t seq0 = m.seq;
    tick(20);
    CHECK(snap().seq == seq0);  // dormant: nothing is written per tick

    send("beat", 7);
    send("off", 7);
    send("off", 0);
    send("center", 7);
    emit("");
    emit("not json");
    emit(R"({"cmd":"jump","who":7})");
    emit(R"({"cmd":"on","who":-3})");  // a bad "on" must not switch anything on
    tick(20);
    m = snap();
    CHECK(m.flags == 0 && m.owner == 0 && m.session == 0 && m.seq == seq0);
    show("after beat, off, center and bad commands:");
    const std::set<DWORD> after = threadIds();
    bool newThread = false;
    for (const DWORD t : after)
        if (!before.count(t)) newThread = true;
    CHECK(!newThread);  // no thread was made

    l.shut(&host);
    CHECK(g_mb->magic == 0);  // shut down: the mailbox says so
    const std::string log = readText(logFile);
    std::printf("  ---- vl_pointer.log ----\n%s  ------------------------\n", log.c_str());
    CHECK(log.find("started") != std::string::npos && log.find("dormant") != std::string::npos);
    CHECK(log.find("wrote scripts\\lib\\vicelife\\pointer_addr.luau") != std::string::npos);
    CHECK(log.find("ON:") == std::string::npos);
    CHECK(log.find("off from script 7: already off") != std::string::npos);
    CHECK(log.find("center from script 7 while off") != std::string::npos);
    CHECK(log.find("not a command was ignored (unknown command \"jump\")") != std::string::npos);
    CHECK(log.find("\"who\" is not a whole number") != std::string::npos);
    CHECK(log.find("stopped (VISE shut the plugin down)") != std::string::npos);
    g_tickFn = nullptr;
    g_eventFn = nullptr;
    FreeLibrary(l.mod);
}

// ---- session 2: the test build ----------------------------------------------------------------------------------------

fakeplat::CtlFn g_ctl = nullptr;

bool inject(uint32_t msg, int32_t ptx, int32_t pty, int32_t curx, int32_t cury, uint32_t data = 0, uint32_t flags = 0) {
    fakeplat::Inject e;
    e.msg = msg;
    e.ptx = ptx;
    e.pty = pty;
    e.curx = curx;
    e.cury = cury;
    e.mouseData = data;
    e.flags = flags;
    return g_ctl(fakeplat::kInject, 0, 0, &e) == 1;
}
bool hooked() { return g_ctl(fakeplat::kHooked, 0, 0, nullptr) == 1; }
uint32_t wheelData(int32_t delta) { return static_cast<uint32_t>(static_cast<uint16_t>(static_cast<int16_t>(delta))) << 16; }
int64_t rectPacked(int64_t l, int64_t t, int64_t r, int64_t b) { return l | (t << 16) | (r << 32) | (b << 48); }
int64_t clipNow() { return g_ctl(fakeplat::kGetClip, 0, 0, nullptr); }
// 1.0.2: the engine reads one raw packet through the exe's import slot (returns GetRawInputData's result)
int64_t rawPacket(int32_t dx, int32_t dy, uint32_t usFlags = 0, uint32_t type = RIM_TYPEMOUSE, bool sizeQuery = false) {
    fakeplat::Inject e;
    e.msg = type;
    e.ptx = dx;
    e.pty = dy;
    e.flags = usFlags;
    return g_ctl(fakeplat::kRawPacket, sizeQuery ? 1 : 0, 0, &e);
}
int64_t cursorNow() { return g_ctl(fakeplat::kGetCursor, 0, 0, nullptr); }

void sessionFake(const std::filesystem::path& exeDir) {
    std::printf("session 2: the TEST build (fake hook, fake window), every path\n");
    const std::filesystem::path root = exeDir / L"plugin_smoke_fake";
    const std::filesystem::path bin = makeBin(root, std::filesystem::path(POINTER_FAKE_ASI_PATH).c_str());
    const std::filesystem::path logFile = bin / L"plugins" / L"vl_pointer.log";
    const Loaded l = load(bin / L"plugins" / L"vl_pointer.asi");
    if (!l.init) return;
    g_ctl = reinterpret_cast<fakeplat::CtlFn>(reinterpret_cast<void*>(GetProcAddress(l.mod, "vl_pointer_fake_ctl")));
    CHECK(g_ctl != nullptr);
    if (!g_ctl) return;
    g_ctl(fakeplat::kSetWindow, 1920, 1080, nullptr);
    g_ctl(fakeplat::kSetForeground, 1, 0, nullptr);
    const vise_host_api_v1 host = makeHost();
    vise_plugin_info_v1 info{};
    CHECK(l.init(&host, &info) == VISE_OK && g_eventFn != nullptr);
    const uint64_t a = readAddress(bin / L"scripts" / L"lib" / L"vicelife" / L"pointer_addr.luau", l.mod);
    g_mb = reinterpret_cast<const vlp::Mailbox*>(static_cast<uintptr_t>(a));
    tick(3);
    CHECK(!hooked() && g_ctl(fakeplat::kLastWorkerTid, 0, 0, nullptr) == 0);
    CHECK(snap().flags == 0);

    // on
    send("on", 7);
    vlp::Mailbox m = snap();
    show("on from script 7:");
    CHECK(hooked());
    const DWORD tid1 = static_cast<DWORD>(g_ctl(fakeplat::kLastWorkerTid, 0, 0, nullptr));
    CHECK(tid1 != 0 && tid1 != GetCurrentThreadId() && !threadEnded(tid1));
    CHECK((m.flags & 0xFFu) == (vlp::kFlagOn | vlp::kFlagForeground | vlp::kFlagHook | vlp::kFlagWindow));
    CHECK(reasonOf(m) == vlp::OffReason::None && m.owner == 7 && m.session == 1);
    CHECK(m.x == 960.0f && m.y == 540.0f && m.w == 1920 && m.h == 1080 && m.dx == 0 && m.dy == 0 && m.wheel == 0 && m.buttons == 0);

    // a move: the hook's point minus the cursor position
    CHECK(inject(WM_MOUSEMOVE, 1010, 505, 1000, 500));
    m = snap();
    CHECK(m.dx == 10 && m.dy == 5 && m.x == 970.0f && m.y == 545.0f);
    show("a move of (10, 5):");
    dump("after a move");
    // an injected move (SetCursorPos-like re-centring): not counted
    CHECK(inject(WM_MOUSEMOVE, 3000, 3000, 1000, 500, 0, LLMHF_INJECTED));
    m = snap();
    CHECK(m.dx == 10 && m.dy == 5 && m.x == 970.0f);
    // the game not in front: nothing counted, the flag goes off
    g_ctl(fakeplat::kSetForeground, 0, 0, nullptr);
    CHECK(inject(WM_MOUSEMOVE, 1100, 600, 1000, 500));
    m = snap();
    CHECK(m.dx == 10 && m.dy == 5 && (m.flags & vlp::kFlagForeground) == 0);
    g_ctl(fakeplat::kSetForeground, 1, 0, nullptr);
    // buttons
    CHECK(inject(WM_LBUTTONDOWN, 0, 0, 0, 0));
    CHECK(inject(WM_RBUTTONDOWN, 0, 0, 0, 0));
    m = snap();
    CHECK(m.buttons == (vlp::kButtonLeft | vlp::kButtonRight) && (m.flags & vlp::kFlagForeground) != 0);
    dump("two buttons held");
    CHECK(inject(WM_MBUTTONDOWN, 0, 0, 0, 0));
    CHECK(inject(WM_RBUTTONUP, 0, 0, 0, 0));
    CHECK(snap().buttons == (vlp::kButtonLeft | vlp::kButtonMiddle));
    // focus lost: buttons cleared (they are released somewhere else)
    g_ctl(fakeplat::kSetForeground, 0, 0, nullptr);
    CHECK(inject(WM_MOUSEMOVE, 1001, 500, 1000, 500));
    m = snap();
    CHECK(m.buttons == 0 && (m.flags & vlp::kFlagForeground) == 0 && m.dx == 10);
    dump("the game not in front");
    g_ctl(fakeplat::kSetForeground, 1, 0, nullptr);
    // the wheel
    CHECK(inject(WM_MOUSEWHEEL, 0, 0, 0, 0, wheelData(120)));
    CHECK(snap().wheel == 1);
    CHECK(inject(WM_MOUSEWHEEL, 0, 0, 0, 0, wheelData(60)));
    CHECK(snap().wheel == 1);
    CHECK(inject(WM_MOUSEWHEEL, 0, 0, 0, 0, wheelData(60)));
    CHECK(snap().wheel == 2);
    CHECK(inject(WM_MOUSEWHEEL, 0, 0, 0, 0, wheelData(-360)));
    CHECK(snap().wheel == -1);
    CHECK(inject(WM_MOUSEHWHEEL, 0, 0, 0, 0, wheelData(120)));  // horizontal: ignored
    CHECK(snap().wheel == -1);
    show("wheel +120 +60 +60 -360:");
    dump("wheel");
    // clamping (moves under a third of the client width: 1.0.2 takes a longer one for a re-centre)
    CHECK(inject(WM_MOUSEMOVE, 400, -100, 1000, 500));  // (-600, -600)
    CHECK(inject(WM_MOUSEMOVE, 400, -100, 1000, 500));
    m = snap();
    CHECK(m.x == 0.0f && m.y == 0.0f && m.dx == 10 - 1200 && m.dy == 5 - 1200);
    for (int i = 0; i < 4; ++i) CHECK(inject(WM_MOUSEMOVE, 600, 600, 0, 0));
    m = snap();
    CHECK(m.x == 1919.0f && m.y == 1079.0f && m.dx == 10 - 1200 + 2400 && m.dy == 5 - 1200 + 2400);
    show("clamped at both ends:");
    // 1.0.2: a jump longer than a third of the client width (640 of 1920) with no injected flag: a re-centre, not movement
    CHECK(inject(WM_MOUSEMOVE, 3000, 500, 1000, 500));
    m = snap();
    CHECK(m.x == 1919.0f && m.dx == 10 - 1200 + 2400);
    // the window gets smaller: the cursor is clamped into it (the worker looks every 50 ms)
    g_ctl(fakeplat::kSetWindow, 1280, 720, nullptr);
    CHECK(waitFor([] { return snap().w == 1280; }));
    m = snap();
    CHECK(m.w == 1280 && m.h == 720 && m.x == 1279.0f && m.y == 719.0f);
    // center
    send("center", 7);
    CHECK(waitFor([] { return snap().x == 640.0f; }));
    m = snap();
    CHECK(m.x == 640.0f && m.y == 360.0f);
    show("resized to 1280x720, centered:");
    // the hook never swallowed anything: every event it saw was passed on
    const int64_t calls = g_ctl(fakeplat::kHookCalls, 0, 0, nullptr);
    CHECK(calls == 20 && g_ctl(fakeplat::kCallNext, 0, 0, nullptr) == calls);
    // the time stamp is kept fresh by the worker
    const uint64_t t0 = snap().time_ms;
    CHECK(waitFor([t0] { return snap().time_ms > t0; }));

    // the heartbeat: beats from the owner keep it on, beats from anyone else do not
    for (int i = 1; i <= 15; ++i) {
        tick(1, 0.1);
        if (i % 5 == 0) send("beat", 7);
    }
    CHECK(hooked() && (snap().flags & vlp::kFlagOn));
    for (int i = 1; i <= 20; ++i) {
        tick(1, 0.1);
        send("beat", 8);
    }
    CHECK(hooked() && (snap().flags & vlp::kFlagOn));  // exactly 2.0 s: still on
    tick(1, 0.1);
    m = snap();
    show("no beat from the owner for 2.1 s:");
    CHECK(!hooked() && (m.flags & vlp::kFlagOn) == 0 && (m.flags & vlp::kFlagHook) == 0 && reasonOf(m) == vlp::OffReason::Heartbeat);
    CHECK(m.owner == 0 && m.session == 1 && m.x == 640.0f && m.dx == 10 - 1200 + 2400);
    CHECK(threadEnded(tid1));
    dump("off by heartbeat");

    // on again (what the reader does after "heartbeat"): a new session, sums from 0, the cursor where it was
    send("on", 7);
    m = snap();
    CHECK(hooked() && (m.flags & vlp::kFlagOn) && m.session == 2 && m.dx == 0 && m.dy == 0 && m.wheel == 0);
    CHECK(m.x == 640.0f && m.y == 360.0f && reasonOf(m) == vlp::OffReason::Heartbeat);
    // a take-over: the last "on" wins
    send("on", 9);
    CHECK(waitFor([] { return snap().owner == 9; }));
    CHECK(snap().session == 2);
    CHECK(inject(WM_MOUSEMOVE, 100, 50, 0, 0));
    m = snap();
    CHECK(m.x == 740.0f && m.y == 410.0f && m.dx == 100);
    send("off", 7);  // the old owner: ignored
    CHECK(hooked() && (snap().flags & vlp::kFlagOn));
    send("off", 9);
    m = snap();
    CHECK(!hooked() && (m.flags & vlp::kFlagOn) == 0 && reasonOf(m) == vlp::OffReason::Command);
    show("off from the new owner:");
    // a center while off is done at the next on
    send("center", 9);
    send("on", 9);
    m = snap();
    CHECK(hooked() && m.session == 3 && m.owner == 9);
    CHECK(waitFor([] { return snap().x == 640.0f; }));
    m = snap();
    CHECK(m.x == 640.0f && m.y == 360.0f);
    show("center while off, then on:");
    const DWORD tid3 = static_cast<DWORD>(g_ctl(fakeplat::kLastWorkerTid, 0, 0, nullptr));

    // the worker's watchdog: no plugin tick for a while (VISE stopped calling the plugin): it ends itself
    g_ctl(fakeplat::kSetTickLostMs, 300, 0, nullptr);
    CHECK(waitFor([] { return !hooked(); }, 3000));
    CHECK(waitFor([tid3] { return threadEnded(tid3); }, 2000));
    tick(1);
    m = snap();
    CHECK((m.flags & vlp::kFlagOn) == 0 && reasonOf(m) == vlp::OffReason::TickLost);
    show("no plugin tick for 300 ms (test watchdog):");
    dump("off by the watchdog");
    g_ctl(fakeplat::kSetTickLostMs, 5000, 0, nullptr);

    // a hook that cannot be installed
    g_ctl(fakeplat::kSetHookFail, 1, 0, nullptr);
    send("on", 7);
    m = snap();
    CHECK(!hooked() && (m.flags & vlp::kFlagOn) == 0 && reasonOf(m) == vlp::OffReason::HookFailed && m.session == 4);
    show("the hook could not be installed:");
    g_ctl(fakeplat::kSetHookFail, 0, 0, nullptr);

    // ---- 1.0.1: the engine's 1x1 cursor pin (larp-more-better: ClipCursor to 1x1 at the client centre while it has the
    // mouse captured; a play session: 6,426 moves counted, the cursor never moved)
    g_ctl(fakeplat::kSetWindow, 1920, 1080, nullptr);
    g_ctl(fakeplat::kSetOrigin, 100, 50, nullptr);
    g_ctl(fakeplat::kSetPhysical, 1, 0, nullptr);
    g_ctl(fakeplat::kEnginePin, 0, 0, nullptr);
    const int64_t pin = rectPacked(1060, 590, 1061, 591);
    const int64_t client = rectPacked(100, 50, 2020, 1130);
    CHECK(clipNow() == pin);
    // 1.0.0's case: the clip cannot be taken (refused here): every move reads zero
    send("on", 7);
    CHECK(waitFor([] { return snap().w == 1920; }));
    const float x5 = snap().x, y5 = snap().y;
    CHECK(inject(WM_MOUSEMOVE, 40, 25, 0, 0));
    CHECK(inject(WM_MOUSEMOVE, 15, -5, 0, 0));
    m = snap();
    CHECK(m.session == 5 && m.dx == 0 && m.dy == 0 && m.x == x5 && m.y == y5);
    show("the engine's 1x1 pin, the clip refused (1.0.0's case): no movement at all:");
    send("off", 7);
    CHECK(clipNow() == pin);  // left as the engine set it
    // 1.0.1: the plugin owns the clip while on and in front
    g_ctl(fakeplat::kSetClipAllowed, 1, 0, nullptr);
    send("center", 7);  // while off: done at the next on, the OS cursor too
    send("on", 7);
    CHECK(waitFor([&] { return clipNow() == client; }));
    m = snap();
    CHECK(m.session == 6 && m.x == 960.0f && m.y == 540.0f && cursorNow() == (1060 | (int64_t(590) << 32)));
    CHECK(inject(WM_MOUSEMOVE, 40, 25, 0, 0));
    m = snap();
    CHECK(m.dx == 40 && m.dy == 25 && m.x == 1000.0f && m.y == 565.0f);
    show("1.0.1, the clip ours: a move of (40, 25):");
    dump("1.0.1: the cursor follows the OS cursor");
    // the OS cursor jumps 919 px in one event (more than a third of 1920): 1.0.2 takes it for a re-centre
    CHECK(inject(WM_MOUSEMOVE, 5000, 0, 0, 0));
    m = snap();
    CHECK(m.x == 1000.0f && m.y == 565.0f && m.dx == 40);
    CHECK(inject(WM_MOUSEMOVE, -300, 10, 0, 0));
    m = snap();
    CHECK(m.x == 700.0f && m.y == 575.0f && m.dx == 40 - 300 && m.dy == 25 + 10);
    // the engine pins again (a capture, size or activate event): the clip is set again within the housekeeping
    g_ctl(fakeplat::kEnginePin, 0, 0, nullptr);
    CHECK(clipNow() == pin);
    CHECK(waitFor([&] { return clipNow() == client; }));
    // the game loses the foreground: the clip is let go at once (the hook sees it), never left on another program
    g_ctl(fakeplat::kSetForeground, 0, 0, nullptr);
    CHECK(inject(WM_MOUSEMOVE, 1, 0, 0, 0));
    CHECK(clipNow() == -1);
    tick(3);
    CHECK(clipNow() == -1);
    // back in front: the engine pins on activate; the plugin takes the clip again
    g_ctl(fakeplat::kSetForeground, 1, 0, nullptr);
    g_ctl(fakeplat::kEnginePin, 0, 0, nullptr);
    CHECK(waitFor([&] { return clipNow() == client; }));
    // a center: the OS cursor goes to the middle too
    send("center", 7);
    CHECK(waitFor([] { return cursorNow() == (1060 | (int64_t(590) << 32)) && snap().x == 960.0f; }));
    // off: the OS cursor on the client centre and the engine's pin back, as it left them
    send("off", 7);
    CHECK(clipNow() == pin && cursorNow() == (1060 | (int64_t(590) << 32)));
    show("off: the engine's 1x1 pin put back:");
    // someone else's clip (not 1x1): put back exactly
    g_ctl(fakeplat::kSetClipRect, 200 | (100 << 16), 1000 | (700 << 16), nullptr);
    const int64_t other = rectPacked(200, 100, 1000, 700);
    send("on", 7);
    CHECK(waitFor([&] { return clipNow() == client; }));
    send("off", 7);
    CHECK(clipNow() == other);

    // ---- 1.0.2: the engine's raw mouse stream (the exe imports GetRawInputData by name). A play session with 1.0.1:
    // the hook's movement drifted; the engine reads the mouse through Raw Input while it has it captured (its pin).
    g_ctl(fakeplat::kSetTapAvailable, 1, 0, nullptr);
    g_ctl(fakeplat::kEnginePin, 0, 0, nullptr);
    CHECK(clipNow() == pin && g_ctl(fakeplat::kTapSlot, 0, 0, nullptr) == 0);
    send("on", 7);
    m = snap();
    CHECK(m.session == 8 && (m.flags & vlp::kFlagRaw) != 0 && (m.flags & vlp::kFlagHook) != 0);
    CHECK(g_ctl(fakeplat::kTapSlot, 0, 0, nullptr) == 1 && g_ctl(fakeplat::kPinned, 0, 0, nullptr) == 1);
    CHECK(m.x == 960.0f && m.y == 540.0f);
    CHECK(clipNow() == pin);  // the clip is left to the game
    const int64_t os0 = cursorNow();
    // a raw packet moves the cursor; the original's result passes through untouched
    int64_t calls0 = g_ctl(fakeplat::kOrigCalls, 0, 0, nullptr);
    CHECK(rawPacket(12, -7) == 48 && g_ctl(fakeplat::kOrigCalls, 0, 0, nullptr) == calls0 + 1);
    CHECK(waitFor([] { return snap().dx == 12; }));
    m = snap();
    CHECK(m.dx == 12 && m.dy == -7 && m.x == 972.0f && m.y == 533.0f);
    show("1.0.2, raw: a packet of (12, -7):");
    dump("1.0.2: the raw source");
    // a size query (no buffer) before the packet: one packet counted
    CHECK(rawPacket(3, 4, 0, RIM_TYPEMOUSE, true) == 48);
    CHECK(waitFor([] { return snap().dx == 15; }));
    CHECK(snap().dy == -3);
    // hook moves move nothing while the raw stream leads (nothing of the hook's point or of GetCursorPos)
    CHECK(inject(WM_MOUSEMOVE, 300, 200, 0, 0));
    m = snap();
    CHECK(m.dx == 15 && m.x == 975.0f && m.y == 537.0f);
    // absolute packets (tablets, remote desktop) and keyboard packets: ignored
    CHECK(rawPacket(500, 500, MOUSE_MOVE_ABSOLUTE) == 48);
    CHECK(rawPacket(9, 9, 0, RIM_TYPEKEYBOARD) == 40);
    Sleep(150);
    CHECK(snap().dx == 15 && snap().x == 975.0f);
    // the buttons and the wheel still come from the hook
    CHECK(inject(WM_LBUTTONDOWN, 1060, 590, 0, 0));
    CHECK(snap().buttons == vlp::kButtonLeft);
    CHECK(inject(WM_LBUTTONUP, 1060, 590, 0, 0));
    CHECK(inject(WM_MOUSEWHEEL, 0, 0, 0, 0, wheelData(120)));
    CHECK(snap().wheel == 1 && snap().buttons == 0);
    // center: the virtual cursor only; the OS cursor and the engine's pin stay as they are
    send("center", 7);
    CHECK(waitFor([] { return snap().x == 960.0f && snap().y == 540.0f; }));
    CHECK(cursorNow() == os0 && clipNow() == pin);
    tick(3);
    Sleep(150);
    CHECK(clipNow() == pin);  // the housekeeping never takes the clip while the raw stream leads
    // the engine lets the mouse go (the map, F10): no pin, no packets. Hook moves for 2 s with no packet: the hook leads
    g_ctl(fakeplat::kSetClipRect, 0, 8000 | (5000 << 16), nullptr);  // a clip as large as the screen: none
    CHECK(rawPacket(0, 0) == 48);  // a packet with buttons only: the engine reads raw input until now
    Sleep(100);
    CHECK(inject(WM_MOUSEMOVE, 10, 0, 0, 0));
    CHECK((snap().flags & vlp::kFlagRaw) != 0 && snap().dx == 15);
    Sleep(2100);
    tick(1);
    CHECK(waitFor([] { return (snap().flags & vlp::kFlagRaw) == 0; }, 1000));
    CHECK(waitFor([&] { return clipNow() == client; }));  // the hook's way: the plugin takes the clip
    CHECK(inject(WM_MOUSEMOVE, 30, 20, 0, 0));
    m = snap();
    CHECK(m.dx == 45 && m.dy == 17 && m.x == 990.0f && m.y == 560.0f);
    show("1.0.2: no packets for 2 s, the hook leads:");
    // the engine captures again (a click): its pin and raw packets; 4 within 250 ms: the raw stream leads, our clip back
    g_ctl(fakeplat::kEnginePin, 0, 0, nullptr);
    for (int i = 0; i < 4; ++i) CHECK(rawPacket(1, 1) == 48);
    CHECK(waitFor([] { return (snap().flags & vlp::kFlagRaw) != 0; }));
    CHECK(waitFor([&] { return clipNow() == pin; }));
    CHECK(snap().dx == 45);  // the packets that brought the switch: not counted twice
    CHECK(rawPacket(5, 5) == 48);
    CHECK(waitFor([] { return snap().dx == 50; }));
    show("1.0.2: packets again, the raw stream leads:");
    // a button press outside the client area (the hook's point on the monitor left of the game)
    CHECK(inject(WM_RBUTTONDOWN, -500, 300, 0, 0));
    CHECK(inject(WM_RBUTTONUP, -500, 300, 0, 0));
    // another mod's tap chained over ours: off leaves the slot to it (ours passes everything through, counts nothing)
    g_ctl(fakeplat::kChainForeign, 0, 0, nullptr);
    send("off", 7);
    CHECK(g_ctl(fakeplat::kTapSlot, 0, 0, nullptr) == 2);
    calls0 = g_ctl(fakeplat::kOrigCalls, 0, 0, nullptr);
    CHECK(rawPacket(7, 7) == 48 && g_ctl(fakeplat::kOrigCalls, 0, 0, nullptr) == calls0 + 1);
    Sleep(100);
    CHECK(snap().dx == 50 && (snap().flags & vlp::kFlagOn) == 0 && (snap().flags & vlp::kFlagRaw) == 0);
    CHECK(clipNow() == pin);  // the raw source ended: the clip was the engine's all along
    g_ctl(fakeplat::kUnchainForeign, 0, 0, nullptr);  // the other mod takes itself out: the slot holds ours again
    CHECK(g_ctl(fakeplat::kTapSlot, 0, 0, nullptr) == 1);
    // on again: the slot holding ours is kept, the original still known; off gives it back
    send("on", 7);
    CHECK(snap().session == 9 && (snap().flags & vlp::kFlagRaw) != 0);
    CHECK(rawPacket(2, 0) == 48);
    CHECK(waitFor([] { return snap().dx == 2; }));
    send("off", 7);
    CHECK(g_ctl(fakeplat::kTapSlot, 0, 0, nullptr) == 0);
    calls0 = g_ctl(fakeplat::kOrigCalls, 0, 0, nullptr);
    CHECK(rawPacket(1, 1) == 48 && g_ctl(fakeplat::kOrigCalls, 0, 0, nullptr) == calls0 + 1);
    g_ctl(fakeplat::kSetTapAvailable, 0, 0, nullptr);

    // shut down while on (with the clip ours: the engine's pin is put back at shutdown too)
    g_ctl(fakeplat::kEnginePin, 0, 0, nullptr);
    send("on", 7);
    tick(2);
    CHECK(hooked() && (snap().flags & vlp::kFlagOn) && snap().session == 10);
    CHECK(waitFor([&] { return clipNow() == client; }));
    const DWORD tid5 = static_cast<DWORD>(g_ctl(fakeplat::kLastWorkerTid, 0, 0, nullptr));
    l.shut(&host);
    CHECK(!hooked());
    CHECK(threadEnded(tid5));
    CHECK(g_mb->magic == 0);
    {
        vlp::Mailbox raw{};
        std::memcpy(&raw, g_mb, sizeof(raw));
        CHECK((raw.flags & vlp::kFlagOn) == 0 && static_cast<vlp::OffReason>((raw.flags & vlp::kReasonMask) >> 8) == vlp::OffReason::Shutdown);
    }
    dump("after shutdown");
    CHECK(clipNow() == pin);  // shutdown: the pin back

    const std::string log = readText(logFile);
    std::printf("  ---- vl_pointer.log (test build) ----\n%s  -------------------------------------\n", log.c_str());
    CHECK(log.find("TEST BUILD") != std::string::npos);
    CHECK(log.find("ON: owner 7, session 1: mouse hook installed; game window") != std::string::npos);
    CHECK(log.find("OFF: heartbeat") != std::string::npos);
    CHECK(log.find("on from script 9 while on: it is the owner now (was 7)") != std::string::npos);
    CHECK(log.find("off from script 7 ignored: the owner is script 9") != std::string::npos);
    CHECK(log.find("OFF: command: \"off\" from the owner, script 9") != std::string::npos);
    CHECK(log.find("center from script 9 while off: done at the next on") != std::string::npos);
    CHECK(log.find("OFF: tick_lost") != std::string::npos);
    CHECK(log.find("OFF: hook_failed: the mouse hook could not be installed (SetWindowsHookEx error 5)") != std::string::npos);
    CHECK(log.find("OFF: shutdown") != std::string::npos);
    CHECK(log.find("hook removed; session 1: 7 moves counted, 1 injected moves not counted, 4 wheel, 4 button, 2 events "
                   "while the game was not in front") != std::string::npos);
    CHECK(log.find("session 1, the movement: 0 raw packets") != std::string::npos);
    CHECK(log.find("1 re-centres not counted as movement") != std::string::npos);
    CHECK(log.find("button presses 3 inside, 0 outside the client area; the tap: no tap was in") != std::string::npos);
    CHECK(log.find("ON: session 1: movement source: the hook (no raw input: fake.exe: GetRawInputData is not imported by "
                   "name); DPI: fake platform: not changed") != std::string::npos);
    CHECK(log.find("20 beats from other scripts ignored") != std::string::npos);
    // 1.0.1: the clip in the log
    CHECK(log.find("the cursor clip could not be set (ClipCursor error 5): movement is read as before") != std::string::npos);
    CHECK(log.find("2 moves with zero movement") != std::string::npos);
    CHECK(log.find("cursor clip found 1060,590,1061,591 (1x1) = the game's 1x1 pin, set 100,50,2020,1130 (1920x1080)")
          != std::string::npos);
    CHECK(log.find("clip set again 1 time(s), released 1 time(s) for lost foreground; at the end: cursor put on 1060,590, clip "
                   "put back to 1060,590,1061,591 (1x1)") != std::string::npos);
    CHECK(log.find("clip put back to 200,100,1000,700 (800x600)") != std::string::npos);
    // 1.0.2: the raw stream in the log
    CHECK(log.find("ON: session 8: movement source: raw input (fake.exe imports GetRawInputData from USER32.dll: 1 of 1 "
                   "slot(s) now ours; this module is pinned); the hook for the wheel and the buttons; the cursor clip is left "
                   "to the game; DPI: fake platform: not changed") != std::string::npos);
    CHECK(log.find("the cursor clip is not touched") != std::string::npos);
    CHECK(log.find("movement source now: the hook (the mouse moved for 2000 ms with no raw packet") != std::string::npos);
    CHECK(log.find("movement source now: raw input (4 raw packets within 250 ms") != std::string::npos);
    CHECK(log.find("session 8, the movement: 8 raw packets (4 moved the cursor, 0 while the game was not in front, 1 absolute "
                   "ignored), raw sum dx 24 dy 6; 2 hook moves while the raw stream led; source switches: 1 to raw, 1 to the "
                   "hook, raw at the end;") != std::string::npos);
    CHECK(log.find("button presses 1 inside, 1 outside the client area; the tap: 0 slot(s) given back, 1 left alone")
          != std::string::npos);
    CHECK(log.find("session 9, the movement: 1 raw packets (1 moved the cursor") != std::string::npos);
    CHECK(log.find("the tap: the import slot(s) given back (1)") != std::string::npos);
    CHECK(log.find("vl_pointer 1.0.2 started") != std::string::npos);

    const std::filesystem::path luauTest = root / L"reader_test_run.luau";
    const bool wrote = writeLuauTest(luauTest);
    CHECK(wrote);
    if (wrote) std::printf("  wrote %s (%zu blocks) for luau_run.exe\n", luauTest.string().c_str(), g_dumps.size());
    g_tickFn = nullptr;
    g_eventFn = nullptr;
    FreeLibrary(l.mod);
}

}  // namespace

int main() {
    std::printf("plugin_smoke (vl_pointer.asi with a stand-in VISE host, no game, no real hook)\n");
    wchar_t exe[MAX_PATH * 4] = {};
    GetModuleFileNameW(nullptr, exe, static_cast<DWORD>(std::size(exe)));
    const std::filesystem::path exeDir = std::filesystem::path(exe).parent_path();
    sessionReal(exeDir);
    sessionFake(exeDir);
    std::printf("plugin_smoke: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
