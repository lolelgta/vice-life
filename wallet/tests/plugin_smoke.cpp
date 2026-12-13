// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// plugin_smoke: loads the built vicelife_wallet.asi into this process with a stand-in VISE host (no game anywhere), and
// drives it the way VISE and Luau would: init, ticks, request files replaced the way vise.storage replaces them
// (temporary file + MoveFileEx), the mailbox read through the address the plugin wrote to wallet_addr.luau, shutdown.
// Without the game the money feature must answer "unavailable" (2) and never touch anything.
// Works only inside <folder of this exe>\plugin_smoke\ (a fake <bin> with plugins\ and scripts\).
// (1.1.3) A third session loads the TEST build vicelife_wallet_fakegame.asi (the same plugin code; its game is
// tests\fake_game.cpp) in <folder of this exe>\plugin_smoke_fake\ and runs whole operations: charge, refund, the bank
// full, an unknown outcome left to a core without "at" and then applied (changes back on), and one hidden by another
// change in the same frame (partly; changes stay off: 7 with "at", 2 without).
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <vise.h>

#include "fake_game.h"
#include "journal.h"
#include "walletlink.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>
#include <thread>

#ifndef WALLET_ASI_PATH
#error "WALLET_ASI_PATH (the built vicelife_wallet.asi) must be defined"
#endif
#ifndef WALLET_FAKE_ASI_PATH
#error "WALLET_FAKE_ASI_PATH (the built vicelife_wallet_fakegame.asi, the test build) must be defined"
#endif

namespace {

int g_pass = 0, g_fail = 0;
void check(bool ok, int line) {
    if (ok) {
        ++g_pass;
    } else {
        ++g_fail;
        std::printf("  FAIL: the check at plugin_smoke.cpp line %d\n", line);
    }
}
#define CHECK(cond) check((cond), __LINE__)

vise_tick_fn g_tickFn = nullptr;
void* g_tickUser = nullptr;
int g_ticks = 0;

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
    *present = (n == "script_tick" || n == "natives") ? 1 : 0;
    return VISE_OK;
}
vise_status_t VISE_CALL hostRegisterUi(void*, vise_str_view_t, vise_ui_fn, void*, vise_handle_t*) { return VISE_ERR_NOT_SUPPORTED; }
vise_status_t VISE_CALL hostUnregisterUi(void*, vise_handle_t) { return VISE_ERR_NOT_SUPPORTED; }
vise_status_t VISE_CALL hostNative(void*, uint64_t, vise_native_ctx_v1*) { return VISE_ERR_NOT_SUPPORTED; }
vise_status_t VISE_CALL hostInterface(void*, uint32_t, uint32_t, vise_native_ctx_v1*) { return VISE_ERR_NOT_SUPPORTED; }
vise_status_t VISE_CALL hostResolve(void*, vise_str_view_t, uint64_t*) { return VISE_ERR_NOT_FOUND; }

// (1.1.3) The test build's stand-in game: a frame before every tick (queued transactions applied unless held).
fakectl::CtlFn g_fakeCtl = nullptr;

void tick(int times, double dt = 0.016) {
    for (int i = 0; i < times; ++i) {
        if (g_fakeCtl) g_fakeCtl(fakectl::kFrame, 0, 0);
        if (g_tickFn) g_tickFn(g_tickUser, dt);
        ++g_ticks;
    }
}

// The way vise.storage writes: a temporary file in the same folder, renamed over the target.
void storageWrite(const std::filesystem::path& target, const std::string& json) {
    const std::filesystem::path tmp = target.parent_path() / (target.filename().wstring() + L".tmp.0");
    HANDLE h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD w = 0;
    WriteFile(h, json.data(), static_cast<DWORD>(json.size()), &w, nullptr);
    CloseHandle(h);
    MoveFileExW(tmp.c_str(), target.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
}

// (1.1.1) Sets the file's last-write time `ms` milliseconds into the past: a request the plugin reads that late.
void backdate(const std::filesystem::path& target, int64_t ms) {
    HANDLE h = CreateFileW(target.c_str(), FILE_WRITE_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    FILETIME now{};
    GetSystemTimeAsFileTime(&now);
    ULARGE_INTEGER u;
    u.LowPart = now.dwLowDateTime;
    u.HighPart = now.dwHighDateTime;
    u.QuadPart -= static_cast<ULONGLONG>(ms) * 10000ull;
    FILETIME then{u.LowPart, u.HighPart};
    SetFileTime(h, nullptr, nullptr, &then);
    CloseHandle(h);
}

// Ticks for a while (the plugin looks at the file at most every 100 ms and reads it once more 250 ms after a write).
void settle() {
    for (int i = 0; i < 6; ++i) {
        Sleep(110);
        tick(3);
    }
}

std::string readText(const std::filesystem::path& p) {
    std::string s;
    vlw::read_file_bounded(p.c_str(), 1u << 20, &s);
    return s;
}

const vlw::Mailbox* g_mb = nullptr;

// (1.1.4) The mailbox's extension and its records.
const vlw::Shared* shared() { return reinterpret_cast<const vlw::Shared*>(g_mb); }
const vlw::ExtOutcome* outcome(uint64_t sid, uint32_t id) {
    const vlw::MailboxExt& e = shared()->ext;
    for (uint32_t i = 0; i < e.n_outcomes && i < static_cast<uint32_t>(vlw::kExtOutcomes); ++i)
        if (e.outcomes[i].sid == sid && e.outcomes[i].id == id) return &e.outcomes[i];
    return nullptr;
}
const vlw::ExtSession* sessionOf(uint64_t sid) {
    const vlw::MailboxExt& e = shared()->ext;
    for (uint32_t i = 0; i < e.n_sessions && i < static_cast<uint32_t>(vlw::kExtSessions); ++i)
        if (e.sessions[i].sid == sid) return &e.sessions[i];
    return nullptr;
}
bool extOk() {
    const vlw::MailboxExt& e = shared()->ext;
    return e.magic == vlw::kExtMagic && e.version == vlw::kExtVersion &&
           e.self == static_cast<uint64_t>(reinterpret_cast<uintptr_t>(g_mb)) && e.session > 0 && (e.seq % 2) == 0;
}
// A wallet_req with an optional "at" (at < 0: none) and "sid" (0: none).
std::string request(uint32_t id, const char* op, int64_t amount, int64_t at, uint64_t sid) {
    char buf[256];
    int n = snprintf(buf, sizeof(buf), R"({"wallet_req":{"amount":%lld,"id":%u,"op":"%s")", static_cast<long long>(amount), id, op);
    if (at >= 0) n += snprintf(buf + n, sizeof(buf) - n, R"(,"at":%lld)", static_cast<long long>(at));
    if (sid) n += snprintf(buf + n, sizeof(buf) - n, R"(,"sid":%llu)", static_cast<unsigned long long>(sid));
    snprintf(buf + n, sizeof(buf) - n, "}}");
    return buf;
}

void show(const char* what) {
    std::printf("  %-52s magic %08X state %u last_id %u last_result %d (%s) cash %lld bank %lld total %lld heartbeat %llu\n",
                what, g_mb->magic, g_mb->state, g_mb->last_id, g_mb->last_result, vlw::result_name(g_mb->last_result),
                static_cast<long long>(g_mb->cash), static_cast<long long>(g_mb->bank), static_cast<long long>(g_mb->total),
                static_cast<unsigned long long>(g_mb->heartbeat));
}

}  // namespace

int main() {
    std::printf("plugin_smoke (vicelife_wallet.asi with a stand-in VISE host, no game)\n");
    wchar_t exe[MAX_PATH * 4] = {};
    GetModuleFileNameW(nullptr, exe, static_cast<DWORD>(std::size(exe)));
    const std::filesystem::path root = std::filesystem::path(exe).parent_path() / L"plugin_smoke";
    const std::filesystem::path bin = root / L"bin";
    std::error_code ec;
    std::filesystem::remove_all(root, ec);
    std::filesystem::create_directories(bin / L"plugins", ec);
    std::filesystem::create_directories(bin / L"scripts" / L".data", ec);
    const std::filesystem::path asi = bin / L"plugins" / L"vicelife_wallet.asi";
    CHECK(CopyFileW(std::filesystem::path(WALLET_ASI_PATH).c_str(), asi.c_str(), FALSE) != 0);
    const std::filesystem::path req = bin / L"scripts" / L".data" / L"vicelife.json";
    const std::filesystem::path addrFile = bin / L"scripts" / L"lib" / L"vicelife" / L"wallet_addr.luau";
    const std::filesystem::path logFile = bin / L"plugins" / L"vicelife_wallet.log";

    // A request left over from an earlier session is already in the file when the plugin starts.
    storageWrite(req, R"({"other":{"x":[1,2,3]},"wallet_req":{"amount":100,"id":7,"op":"refund"}})");

    HMODULE mod = LoadLibraryW(asi.c_str());
    CHECK(mod != nullptr);
    if (!mod) return 1;
    const auto init = reinterpret_cast<vise_plugin_entry_fn>(reinterpret_cast<void*>(GetProcAddress(mod, "vise_plugin_init")));
    const auto shut = reinterpret_cast<vise_plugin_shutdown_fn>(reinterpret_cast<void*>(GetProcAddress(mod, "vise_plugin_shutdown")));
    CHECK(init != nullptr && shut != nullptr);
    if (!init || !shut) return 1;

    vise_host_api_v1 host{};
    host.size = sizeof(host);
    host.abi_major = VISE_ABI_MAJOR;
    host.abi_minor = VISE_ABI_MINOR;
    host.log = hostLog;
    host.register_tick = hostRegisterTick;
    host.unregister_tick = hostUnregisterTick;
    host.query_capability = hostQuery;
    host.register_ui = hostRegisterUi;
    host.unregister_ui = hostUnregisterUi;
    host.invoke_native = hostNative;
    host.invoke_interface = hostInterface;
    host.resolve_native_name = hostResolve;
    vise_plugin_info_v1 info{};
    const vise_status_t st = init(&host, &info);
    std::printf("  init -> %s; plugin \"%.*s\" %.*s by %.*s\n", vise_status_name(st), static_cast<int>(info.name.len),
                info.name.data, static_cast<int>(info.version.len), info.version.data, static_cast<int>(info.author.len),
                info.author.data);
    CHECK(st == VISE_OK && g_tickFn != nullptr);

    // The address hand-off, read the way Luau's require() would get it.
    const std::string addrText = readText(addrFile);
    std::printf("  wallet_addr.luau: %s", addrText.c_str());
    CHECK(addrText.rfind("return ", 0) == 0 && addrText.back() == '\n');
    const unsigned long long address = std::strtoull(addrText.c_str() + 7, nullptr, 10);
    const auto base = reinterpret_cast<uintptr_t>(mod);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + reinterpret_cast<const IMAGE_DOS_HEADER*>(base)->e_lfanew);
    CHECK(address > base && address + 64 <= base + nt->OptionalHeader.SizeOfImage);  // inside the plugin's own image
    CHECK(address % 64 == 0);
    CHECK(address < (1ull << 53));  // exact as a Luau number
    g_mb = reinterpret_cast<const vlw::Mailbox*>(static_cast<uintptr_t>(address));
    // The leftover refund #7 is taken as handled at start-up (first look): last_id 7, last_result 0, and it is not run.
    CHECK(g_mb->magic == vlw::kMailboxMagic && g_mb->version == 1 && g_mb->last_id == 7 && g_mb->last_result == 0);
    show("after init (refund #7 was in the file at start):");

    CHECK(g_mb->clock_ms == 0 && g_mb->late == 0);  // (1.1.2) the tick clock starts at 0, no late outcome yet
    tick(1);
    const uint64_t hb0 = g_mb->heartbeat;
    const uint64_t clock0 = g_mb->clock_ms;
    tick(5);
    CHECK(g_mb->heartbeat == hb0 + 5);
    // (1.1.2) The tick clock: the sum of the ticks' dt in ms (5 x 16 ms), published every tick; a 5 s stall counts 250 ms.
    CHECK(g_mb->clock_ms >= clock0 + 79 && g_mb->clock_ms <= clock0 + 80);
    {
        const uint64_t c = g_mb->clock_ms;
        tick(1, 5.0);
        CHECK(g_mb->clock_ms == c + 250);
        std::printf("  tick clock: %llu ms after %d ticks (a 5 s tick counted 250 ms)\n",
                    static_cast<unsigned long long>(g_mb->clock_ms), g_ticks);
    }
    settle();
    show("ticks later, the same file:");
    CHECK(g_mb->last_id == 7 && g_mb->last_result == 0);
    CHECK(g_mb->cash == -1 && g_mb->bank == -1 && g_mb->total == -1 && g_mb->state == 0);
    CHECK(readText(logFile).find("request #7: refund") == std::string::npos);  // never run

    storageWrite(req, R"({"other":{"x":[1,2,3,4,5]},"wallet_req":{"amount":100,"id":7,"op":"refund"}})");
    settle();
    show("another key changed, #7 still there:");
    CHECK(g_mb->last_id == 7 && g_mb->last_result == 0);

    storageWrite(req, R"({"other":{"x":[1,2,3]},"wallet_req":{"id":8,"op":"ping"}})");
    settle();
    show("ping #8:");
    CHECK(g_mb->last_id == 8 && g_mb->last_result == vlw::kResultUnavailable);

    storageWrite(req, R"({"other":{"x":[1,2,3]},"wallet_req":{"amount":250,"id":9,"op":"charge"}})");
    settle();
    show("charge #9 (no game):");
    CHECK(g_mb->last_id == 9 && g_mb->last_result == vlw::kResultUnavailable);
    // (1.1.4) The extension after the 64 bytes, and #9's record: not done (nothing was given to a game), answered 2.
    CHECK(extOk() && shared()->ext.journal == 0 && shared()->ext.n_sessions >= 1);
    CHECK(outcome(shared()->ext.session, 9) && outcome(shared()->ext.session, 9)->outcome == vlj::kNotDone &&
          outcome(shared()->ext.session, 9)->result == vlw::kResultUnavailable && outcome(shared()->ext.session, 9)->amount == 250);
    CHECK(!outcome(shared()->ext.session, 8));  // a ping has no record

    storageWrite(req, R"({"other":{"x":[1,2,3,4]},"wallet_req":{"amount":250,"id":9,"op":"charge"}})");
    settle();
    show("the same #9 again, another key changed:");
    CHECK(g_mb->last_id == 9);

    storageWrite(req, R"({"wallet_req":{"amount":250,"id":5,"op":"charge"}})");
    settle();
    show("#5 (below the last handled id):");
    CHECK(g_mb->last_id == 9);

    storageWrite(req, R"({"wallet_req":{"amount":250,"id":10,"op":"steal"}})");
    settle();
    show("#10 unknown op:");
    CHECK(g_mb->last_id == 10 && g_mb->last_result == vlw::kResultBadRequest);

    storageWrite(req, R"({"wallet_req":{"amount":0,"id":11,"op":"refund"}})");
    settle();
    show("#11 refund 0:");
    CHECK(g_mb->last_id == 11 && g_mb->last_result == vlw::kResultBadRequest);

    storageWrite(req, R"({"wallet_req":{"amount":5,"id":0,"op":"refund"}})");
    settle();
    show("id 0 (no usable id):");
    CHECK(g_mb->last_id == 11);

    storageWrite(req, R"({"wallet_req":{"amount":5,"id":12,"op":"refund"})");
    settle();
    show("#12 in a malformed file:");
    CHECK(g_mb->last_id == 11);

    // Two writes inside one tick of the file system's clock, the first without a request.
    storageWrite(req, R"({"a":1})");
    tick(1);
    storageWrite(req, R"({"a":1,"wallet_req":{"id":13,"op":"ping"}})");
    settle();
    show("#13 written right after another write:");
    CHECK(g_mb->last_id == 13);

    // 1.1.0: a refund may say where it goes; without the game it is answered "unavailable" and nothing is touched.
    storageWrite(req, R"({"wallet_req":{"amount":1000,"id":20,"op":"refund","to":"cash"}})");
    settle();
    show("#20 refund 1000 to cash (no game):");
    CHECK(g_mb->last_id == 20 && g_mb->last_result == vlw::kResultUnavailable && g_mb->state == 0);
    CHECK(readText(logFile).find("request #20: refund 1000 to the cash") != std::string::npos);
    storageWrite(req, R"({"wallet_req":{"amount":5000,"id":21,"op":"charge","to":"cash"}})");
    settle();
    show("#21 charge with a to:");
    CHECK(g_mb->last_id == 21 && g_mb->last_result == vlw::kResultBadRequest);
    storageWrite(req, R"({"wallet_req":{"amount":1000,"id":22,"op":"refund","to":"stash"}})");
    settle();
    show("#22 refund to the stash:");
    CHECK(g_mb->last_id == 22 && g_mb->last_result == vlw::kResultBadRequest);

    // 1.1.1: a charge or refund read more than 2 s after its file was written is not started (the core gives up after
    // 10 s); it is answered at once with result 4. A ping is answered either way. The heartbeat moves on every tick.
    storageWrite(req, R"({"wallet_req":{"amount":1500,"id":23,"op":"charge"}})");
    backdate(req, 5000);
    settle();
    show("#23 charge read 5 s after its write:");
    CHECK(g_mb->last_id == 23 && g_mb->last_result == vlw::kResultNotReady && g_mb->state == 0);
    CHECK(readText(logFile).find("request #23: NOT started: read ") != std::string::npos);
    storageWrite(req, R"({"wallet_req":{"amount":1000,"id":24,"op":"refund","to":"bank"}})");
    backdate(req, 2500);
    settle();
    show("#24 refund read 2.5 s after its write:");
    CHECK(g_mb->last_id == 24 && g_mb->last_result == vlw::kResultNotReady);
    storageWrite(req, R"({"wallet_req":{"id":25,"op":"ping"}})");
    backdate(req, 5000);
    settle();
    show("#25 ping read 5 s after its write:");
    CHECK(g_mb->last_id == 25 && g_mb->last_result == vlw::kResultUnavailable);
    storageWrite(req, R"({"wallet_req":{"amount":1500,"id":26,"op":"charge"}})");
    settle();
    show("#26 charge read at once (no game):");
    CHECK(g_mb->last_id == 26 && g_mb->last_result == vlw::kResultUnavailable);
    CHECK(readText(logFile).find("request #26: NOT started") == std::string::npos);
    {
        const uint64_t beat = g_mb->heartbeat;
        tick(10);
        CHECK(g_mb->heartbeat == beat + 10);
    }

    // 1.1.2: a core that copies the mailbox's clock_ms into the request as "at" has the age measured on the tick clock.
    tick(40, 0.25);  // 10 s of game time, so a stamp 3 s back exists
    auto withAt = [](uint32_t id, const char* rest, uint64_t at) {
        char buf[256];
        snprintf(buf, sizeof(buf), R"({"wallet_req":{%s"at":%llu,"id":%u}})", rest, static_cast<unsigned long long>(at), id);
        return std::string(buf);
    };
    storageWrite(req, withAt(27, R"("amount":1500,"op":"charge",)", g_mb->clock_ms));
    settle();
    show("#27 charge stamped with the clock (no game):");
    CHECK(g_mb->last_id == 27 && g_mb->last_result == vlw::kResultUnavailable && g_mb->state == 0);
    CHECK(readText(logFile).find("request #27: charge 1500 (stamped at tick clock ") != std::string::npos);
    CHECK(readText(logFile).find("request #27: NOT started") == std::string::npos);
    storageWrite(req, withAt(28, R"("amount":1500,"op":"charge",)", g_mb->clock_ms - 3000));
    settle();
    show("#28 charge stamped 3 s of game time back:");
    CHECK(g_mb->last_id == 28 && g_mb->last_result == vlw::kResultNotReady);
    CHECK(readText(logFile).find("request #28: NOT started: read ") != std::string::npos);
    storageWrite(req, withAt(29, R"("amount":1000,"op":"refund","to":"cash",)", g_mb->clock_ms + 5000));
    settle();
    show("#29 refund stamped 5 s ahead of the clock:");
    CHECK(g_mb->last_id == 29 && g_mb->last_result == vlw::kResultNotReady);
    CHECK(readText(logFile).find("request #29: NOT started: its \"at\" ") != std::string::npos);
    storageWrite(req, R"({"wallet_req":{"amount":1000,"at":"soon","id":30,"op":"refund"}})");
    settle();
    show("#30 refund with a bad at:");
    CHECK(g_mb->last_id == 30 && g_mb->last_result == vlw::kResultBadRequest);
    // A stall that makes the file look 5 s old does not count when the request carries a fresh "at".
    storageWrite(req, withAt(31, R"("amount":1500,"op":"charge",)", g_mb->clock_ms));
    backdate(req, 5000);
    settle();
    show("#31 fresh at, file time 5 s back:");
    CHECK(g_mb->last_id == 31 && g_mb->last_result == vlw::kResultUnavailable);
    CHECK(readText(logFile).find("request #31: NOT started") == std::string::npos);
    storageWrite(req, withAt(32, R"("op":"ping",)", 1));
    settle();
    show("#32 ping with an old at:");
    CHECK(g_mb->last_id == 32 && g_mb->last_result == vlw::kResultUnavailable);
    CHECK(g_mb->late == 0);  // nothing was given to a game, so no late outcome

    DeleteFileW(req.c_str());
    settle();
    show("file deleted:");
    CHECK(g_mb->last_id == 32 && g_mb->state == 0);

    shut(&host);
    CHECK(g_mb->magic == 0);
    CHECK(g_tickFn == nullptr);
    std::printf("  after shutdown: magic %08X\n", g_mb->magic);
    FreeLibrary(mod);

    // A second session: Luau's last request (charge #14) is still in the file when the plugin starts again.
    storageWrite(req, R"({"other":{"x":[1]},"wallet_req":{"amount":40,"id":14,"op":"charge"}})");
    mod = LoadLibraryW(asi.c_str());
    CHECK(mod != nullptr);
    if (mod) {
        const auto init2 = reinterpret_cast<vise_plugin_entry_fn>(reinterpret_cast<void*>(GetProcAddress(mod, "vise_plugin_init")));
        const auto shut2 = reinterpret_cast<vise_plugin_shutdown_fn>(reinterpret_cast<void*>(GetProcAddress(mod, "vise_plugin_shutdown")));
        vise_plugin_info_v1 info2{};
        CHECK(init2 && shut2 && init2(&host, &info2) == VISE_OK);
        const std::string addr2 = readText(addrFile);
        g_mb = reinterpret_cast<const vlw::Mailbox*>(static_cast<uintptr_t>(std::strtoull(addr2.c_str() + 7, nullptr, 10)));
        show("second session, after init (charge #14 in the file):");
        CHECK(g_mb->magic == vlw::kMailboxMagic && g_mb->last_id == 14 && g_mb->last_result == 0);
        settle();
        CHECK(g_mb->last_id == 14 && g_mb->last_result == 0);
        storageWrite(req, R"({"other":{"x":[1]},"wallet_req":{"id":15,"op":"ping"}})");
        settle();
        show("second session, ping #15:");
        CHECK(g_mb->last_id == 15 && g_mb->last_result == vlw::kResultUnavailable);
        if (shut2) shut2(&host);
        FreeLibrary(mod);
    }

    // ---- (1.1.3) A third session: the TEST build, whose game is tests\fake_game.cpp. money.cpp's real code runs whole
    // operations; the stand-in applies queued transactions at the frame before each tick, or holds them (a slow game).
    std::printf("[the test build vicelife_wallet_fakegame.asi: whole operations against tests\\fake_game.cpp]\n");
    const std::filesystem::path froot = std::filesystem::path(exe).parent_path() / L"plugin_smoke_fake";
    const std::filesystem::path fbin = froot / L"bin";
    std::filesystem::remove_all(froot, ec);
    std::filesystem::create_directories(fbin / L"plugins", ec);
    std::filesystem::create_directories(fbin / L"scripts" / L".data", ec);
    const std::filesystem::path fasi = fbin / L"plugins" / L"vicelife_wallet.asi";
    CHECK(CopyFileW(std::filesystem::path(WALLET_FAKE_ASI_PATH).c_str(), fasi.c_str(), FALSE) != 0);
    const std::filesystem::path freq = fbin / L"scripts" / L".data" / L"vicelife.json";
    const std::filesystem::path faddr = fbin / L"scripts" / L"lib" / L"vicelife" / L"wallet_addr.luau";
    const std::filesystem::path flog = fbin / L"plugins" / L"vicelife_wallet.log";
    HMODULE fm = LoadLibraryW(fasi.c_str());
    CHECK(fm != nullptr);
    if (fm) {
        g_fakeCtl = reinterpret_cast<fakectl::CtlFn>(reinterpret_cast<void*>(GetProcAddress(fm, fakectl::kExport)));
        const auto init3 = reinterpret_cast<vise_plugin_entry_fn>(reinterpret_cast<void*>(GetProcAddress(fm, "vise_plugin_init")));
        const auto shut3 = reinterpret_cast<vise_plugin_shutdown_fn>(reinterpret_cast<void*>(GetProcAddress(fm, "vise_plugin_shutdown")));
        CHECK(g_fakeCtl != nullptr && init3 != nullptr && shut3 != nullptr);
        if (g_fakeCtl && init3 && shut3) {
            g_fakeCtl(fakectl::kReset, 1000, 400000);  // cash 1000 in one stack, bank 400000 in one stack
            vise_plugin_info_v1 info3{};
            CHECK(init3(&host, &info3) == VISE_OK);
            g_mb = reinterpret_cast<const vlw::Mailbox*>(
                static_cast<uintptr_t>(std::strtoull(readText(faddr).c_str() + 7, nullptr, 10)));
            CHECK(g_mb->magic == vlw::kMailboxMagic && g_mb->last_id == 0 && g_mb->late == 0);
            settle();
            show("test build, after init (cash 1000, bank 400000):");
            CHECK(g_mb->cash == 1000 && g_mb->bank == 400000 && g_mb->total == 401000 && g_mb->state == 0);
            CHECK(readText(flog).find("TEST BUILD: the game is a stand-in") != std::string::npos);
            CHECK(readText(flog).find("money: bound (image ") != std::string::npos);  // the 22 routine starts matched

            // F1: charge 1500 = the whole cash stack 1000 + 500 from the bank, applied on the next frame: answered 0.
            storageWrite(freq, withAt(101, R"("amount":1500,"op":"charge",)", g_mb->clock_ms));
            settle();
            show("F1 #101 charge 1500:");
            CHECK(g_mb->last_id == 101 && g_mb->last_result == vlw::kResultOk && g_mb->state == 0);
            CHECK(g_mb->cash == 0 && g_mb->bank == 399500 && g_mb->total == 399500);
            CHECK(g_fakeCtl(fakectl::kCash, 0, 0) == 0 && g_fakeCtl(fakectl::kBank, 0, 0) == 399500);

            // F2: refund 1000 to the bank: answered 0.
            storageWrite(freq, withAt(102, R"("amount":1000,"op":"refund","to":"bank",)", g_mb->clock_ms));
            settle();
            show("F2 #102 refund 1000 to the bank:");
            CHECK(g_mb->last_id == 102 && g_mb->last_result == vlw::kResultOk && g_mb->bank == 400500 && g_mb->cash == 0);

            // F3: the bank has room for 100 only: the 2000 go into cash (there is no cash item: made when applied).
            g_fakeCtl(fakectl::kBankRoom, 100, 0);
            storageWrite(freq, withAt(103, R"("amount":2000,"op":"refund","to":"bank",)", g_mb->clock_ms));
            settle();
            show("F3 #103 refund 2000, the bank full:");
            CHECK(g_mb->last_id == 103 && g_mb->last_result == vlw::kResultOk && g_mb->cash == 2000 && g_mb->bank == 400500);
            CHECK(readText(flog).find("bank full: paid into cash") != std::string::npos);
            g_fakeCtl(fakectl::kBankRoom, -1, 0);

            // F4: a core without "at", and the game holds the charge past 6 s: no answer (state 0, last_id and
            // last_result left as #103 set them: review L6), followed on, changes off meanwhile.
            g_fakeCtl(fakectl::kHold, 1, 0);
            storageWrite(freq, R"({"wallet_req":{"amount":500,"id":104,"op":"charge"}})");
            settle();
            show("F4 #104 charge 500, held by the game:");
            CHECK(g_mb->state == 1 && g_fakeCtl(fakectl::kPending, 0, 0) == 1);
            tick(30, 0.25);
            show("F4 after 7.5 s of game time:");
            CHECK(g_mb->state == 0 && g_mb->last_id == 103 && g_mb->last_result == vlw::kResultOk && g_mb->late == 0);
            CHECK(readText(flog).find("request #104: NOT answered") != std::string::npos);
            CHECK(g_mb->cash == 2000);
            // A refund while it is followed: refused, changes are off (no "at": 2); nothing new given to the game.
            storageWrite(freq, R"({"wallet_req":{"amount":300,"id":105,"op":"refund"}})");
            settle();
            show("F4 #105 refund while #104 is followed:");
            CHECK(g_mb->last_id == 105 && g_mb->last_result == vlw::kResultUnavailable && g_fakeCtl(fakectl::kPending, 0, 0) == 1);
            CHECK(readText(flog).find("back on if that operation is seen applied in full") != std::string::npos);
            // The game applies it: the final outcome is "applied in full", and changes come back on (review L4).
            CHECK(g_fakeCtl(fakectl::kApply, 0, 0) == 1);
            tick(2);
            show("F4 applied:");
            CHECK(g_mb->late == vlw::late_word(104, vlw::Late::Applied));
            CHECK(g_mb->cash == 1500);  // refreshed BEFORE the late word was written (review L8)
            CHECK(readText(flog).find("money CHANGES SWITCHED BACK ON: operation #") != std::string::npos);
            g_fakeCtl(fakectl::kHold, 0, 0);
            storageWrite(freq, withAt(106, R"("amount":100,"op":"charge",)", g_mb->clock_ms));
            settle();
            show("F4 #106 charge 100 after changes came back on:");
            CHECK(g_mb->last_id == 106 && g_mb->last_result == vlw::kResultOk && g_mb->cash == 1400);

            // F5: a core with "at"; the game holds the charge, then applies it in the same frame as +50 from something
            // else on the same stack: never seen (-150, not -200): answered 6 at 6 s; final "partly" (review L1);
            // changes stay off.
            g_fakeCtl(fakectl::kHold, 1, 0);
            storageWrite(freq, withAt(107, R"("amount":200,"op":"charge",)", g_mb->clock_ms));
            settle();
            show("F5 #107 charge 200, held by the game:");
            CHECK(g_mb->state == 1);
            CHECK(g_fakeCtl(fakectl::kExternal, fakectl::kSetCash, 50) == 1450);
            CHECK(g_fakeCtl(fakectl::kApply, 0, 0) == 1);
            tick(30, 0.25);
            show("F5 after 7.5 s of game time:");
            CHECK(g_mb->last_id == 107 && g_mb->last_result == vlw::kResultUnknown && g_mb->state == 0);
            CHECK(g_mb->late == vlw::late_word(104, vlw::Late::Applied));  // #107 is still followed
            tick(500, 0.25);
            show("F5 after 125 s of game time:");
            CHECK(g_mb->late == vlw::late_word(107, vlw::Late::Partly));
            CHECK(readText(flog).find("money changes STAY OFF for this session") != std::string::npos);
            CHECK(g_mb->cash == 1250 && g_mb->bank == 400500);
            g_fakeCtl(fakectl::kHold, 0, 0);
            storageWrite(freq, withAt(108, R"("amount":50,"op":"charge",)", g_mb->clock_ms));
            settle();
            show("F5 #108 charge with \"at\", changes off:");
            CHECK(g_mb->last_id == 108 && g_mb->last_result == vlw::kResultChangesOff);
            CHECK(g_fakeCtl(fakectl::kPending, 0, 0) == 0 && g_fakeCtl(fakectl::kCash, 0, 0) == 1250);  // nothing submitted
            storageWrite(freq, R"({"wallet_req":{"amount":50,"id":109,"op":"charge"}})");
            settle();
            show("F5 #109 charge without \"at\", changes off:");
            CHECK(g_mb->last_id == 109 && g_mb->last_result == vlw::kResultUnavailable);
            storageWrite(freq, withAt(110, R"("op":"ping",)", g_mb->clock_ms));
            settle();
            show("F5 #110 ping, changes off:");
            CHECK(g_mb->last_id == 110 && g_mb->last_result == vlw::kResultOk && g_mb->cash == 1250 && g_mb->bank == 400500);
            CHECK(g_fakeCtl(fakectl::kCash, 0, 0) == 1250 && g_fakeCtl(fakectl::kPending, 0, 0) == 0);
            CHECK(g_fakeCtl(fakectl::kViolations, 0, 0) == 0);  // nothing the game would not take
            // (1.1.4) Every charge and refund of this session in the journal's table, by (session id, request id).
            CHECK(extOk() && shared()->ext.journal == 0);
            const uint64_t sid3 = shared()->ext.session;
            auto oc = [&](uint32_t id) { return outcome(sid3, id); };
            CHECK(oc(101) && oc(101)->outcome == vlj::kApplied && oc(101)->result == 0 && oc(101)->op == 1 &&
                  oc(101)->amount == 1500 && oc(101)->seen == 1500 && oc(101)->at != vlj::kNoAt);
            CHECK(oc(102) && oc(102)->outcome == vlj::kApplied && oc(102)->op == 2 && oc(102)->seen == 1000);
            CHECK(oc(103) && oc(103)->outcome == vlj::kApplied && (oc(103)->flags & vlj::kFlagIntoCash));
            CHECK(oc(104) && oc(104)->outcome == vlj::kApplied && (oc(104)->flags & vlj::kFlagNoAnswer) &&
                  oc(104)->result == vlj::kNoResult && oc(104)->at == vlj::kNoAt && oc(104)->seen == 500);
            CHECK(oc(105) && oc(105)->outcome == vlj::kNotDone && oc(105)->result == vlw::kResultUnavailable);
            CHECK(oc(106) && oc(106)->outcome == vlj::kApplied);
            CHECK(oc(107) && oc(107)->outcome == vlj::kPartly && oc(107)->result == vlw::kResultUnknown &&
                  (oc(107)->flags & vlj::kFlagAnswered6) && oc(107)->seen == 0);
            CHECK(oc(108) && oc(108)->outcome == vlj::kNotDone && oc(108)->result == vlw::kResultChangesOff);
            CHECK(oc(109) && oc(109)->outcome == vlj::kNotDone && oc(109)->result == vlw::kResultUnavailable);
            CHECK(!oc(110));  // a ping
            CHECK(shared()->ext.n_sessions == 1 && sessionOf(sid3) &&
                  sessionOf(sid3)->flags == (vlj::kSessCovered | vlj::kSessCurrent) && sessionOf(sid3)->records == 9);
            CHECK(readText(flog).find("journal: request #101 pending (write-ahead): written") != std::string::npos);
            CHECK(readText(flog).find("money #1: write-ahead: the outcome journal has it") != std::string::npos);
            std::printf("  journal: session %llu, %u record(s) in the table\n", static_cast<unsigned long long>(sid3),
                        shared()->ext.n_outcomes);
            std::printf("  stand-in game: %lld call(s) the game would not take\n",
                        static_cast<long long>(g_fakeCtl(fakectl::kViolations, 0, 0)));
            shut3(&host);
        }
        g_fakeCtl = nullptr;
        FreeLibrary(fm);
    }
    // ---- (1.1.4) Sessions 4 to 6: the test build started again in the same <bin>, so the journal carries over.
    auto startFake = [&](const char* what, vise_plugin_shutdown_fn* shutOut) -> HMODULE {
        HMODULE m = LoadLibraryW(fasi.c_str());
        CHECK(m != nullptr);
        if (!m) return nullptr;
        g_fakeCtl = reinterpret_cast<fakectl::CtlFn>(reinterpret_cast<void*>(GetProcAddress(m, fakectl::kExport)));
        const auto in = reinterpret_cast<vise_plugin_entry_fn>(reinterpret_cast<void*>(GetProcAddress(m, "vise_plugin_init")));
        *shutOut = reinterpret_cast<vise_plugin_shutdown_fn>(reinterpret_cast<void*>(GetProcAddress(m, "vise_plugin_shutdown")));
        CHECK(g_fakeCtl && in && *shutOut);
        if (!g_fakeCtl || !in || !*shutOut) return m;
        g_fakeCtl(fakectl::kReset, 1000, 400000);
        vise_plugin_info_v1 inf{};
        CHECK(in(&host, &inf) == VISE_OK);
        g_mb = reinterpret_cast<const vlw::Mailbox*>(static_cast<uintptr_t>(std::strtoull(readText(faddr).c_str() + 7, nullptr, 10)));
        settle();
        show(what);
        CHECK(extOk());
        return m;
    };
    uint64_t sid3 = 0, sid4 = 0;
    {
        // Session 3's id is the oldest session in session 4's table.
        vise_plugin_shutdown_fn shut4 = nullptr;
        HMODULE m4 = startFake("session 4 (the test build again, same <bin>):", &shut4);
        if (m4 && g_fakeCtl && shut4) {
            sid4 = shared()->ext.session;
            sid3 = shared()->ext.sessions[0].sid;
            CHECK(shared()->ext.n_sessions == 2 && sid3 > 0 && sid4 > sid3);
            CHECK(sessionOf(sid3) && sessionOf(sid3)->flags == (vlj::kSessCovered | vlj::kSessEndedClean));
            CHECK(sessionOf(sid4) && sessionOf(sid4)->flags == (vlj::kSessCovered | vlj::kSessCurrent));
            CHECK(outcome(sid3, 101) && outcome(sid3, 101)->outcome == vlj::kApplied && outcome(sid3, 107) &&
                  outcome(sid3, 107)->outcome == vlj::kPartly);  // read back from the file
            CHECK(readText(flog).find("outcome journal ") != std::string::npos &&
                  readText(flog).find(": the file; generation ") != std::string::npos);
            // A charge with the game when the game closes (VISE shuts the plugin down while it waits).
            g_fakeCtl(fakectl::kHold, 1, 0);
            storageWrite(freq, request(201, "charge", 300, static_cast<int64_t>(g_mb->clock_ms), sid4));
            settle();
            show("session 4 #201 charge 300, held by the game:");
            CHECK(g_mb->state == 1 && g_fakeCtl(fakectl::kPending, 0, 0) == 1);
            CHECK(outcome(sid4, 201) && outcome(sid4, 201)->outcome == vlj::kStillPending && outcome(sid4, 201)->result == vlj::kNoResult);
            shut4(&host);
            CHECK(outcome(sid4, 201) && outcome(sid4, 201)->outcome == vlj::kUnknownForGood &&
                  (outcome(sid4, 201)->flags & vlj::kFlagClosedWhile));
        }
        g_fakeCtl = nullptr;
        if (m4) FreeLibrary(m4);
    }
    uint64_t sid5 = 0;
    {
        vise_plugin_shutdown_fn shut5 = nullptr;
        HMODULE m5 = startFake("session 5:", &shut5);
        if (m5 && g_fakeCtl && shut5) {
            sid5 = shared()->ext.session;
            CHECK(shared()->ext.sessions[shared()->ext.n_sessions - 2].sid == sid4);
            CHECK(outcome(sid4, 201) && outcome(sid4, 201)->outcome == vlj::kUnknownForGood &&
                  (outcome(sid4, 201)->flags & vlj::kFlagClosedWhile));
            CHECK(sessionOf(sid4) && (sessionOf(sid4)->flags & vlj::kSessEndedClean));
            // A charge left unanswered (no "at"), and the game crashes while it is followed: no VISE shutdown at all.
            g_fakeCtl(fakectl::kHold, 1, 0);
            storageWrite(freq, request(301, "charge", 400, -1, sid5));
            settle();
            tick(30, 0.25);
            show("session 5 #301 charge 400, unanswered:");
            CHECK(g_mb->state == 0 && g_mb->last_id != 301);
            CHECK(outcome(sid5, 301) && outcome(sid5, 301)->outcome == vlj::kStillPending &&
                  (outcome(sid5, 301)->flags & vlj::kFlagNoAnswer));
            g_tickFn = nullptr;  // the crash: the host never calls shutdown
        }
        g_fakeCtl = nullptr;
        if (m5) FreeLibrary(m5);
    }
    {
        vise_plugin_shutdown_fn shut6 = nullptr;
        HMODULE m6 = startFake("session 6:", &shut6);
        if (m6 && g_fakeCtl && shut6) {
            const uint64_t sid6 = shared()->ext.session;
            CHECK(sid6 > sid5 && sid5 > sid3);
            CHECK(outcome(sid5, 301) && outcome(sid5, 301)->outcome == vlj::kUnknownForGood &&
                  (outcome(sid5, 301)->flags & vlj::kFlagSettledAtStart) && (outcome(sid5, 301)->flags & vlj::kFlagNoAnswer));
            CHECK(sessionOf(sid5) && !(sessionOf(sid5)->flags & vlj::kSessEndedClean) && (sessionOf(sid5)->flags & vlj::kSessCovered));
            CHECK(readText(flog).find("request #301 of session") != std::string::npos);
            // A request written for another session: refused 4, nothing given to the game, no record under this session.
            storageWrite(freq, request(401, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid5));
            settle();
            show("session 6 #401 with session 5's sid:");
            CHECK(g_mb->last_id == 401 && g_mb->last_result == vlw::kResultNotReady && g_fakeCtl(fakectl::kPending, 0, 0) == 0);
            CHECK(!outcome(sid6, 401) && !outcome(sid5, 401));
            // The journal cannot be written (its .tmp name is taken by a folder): nothing is given to the game (5).
            const std::wstring jtmp = (fbin / L"plugins" / L"vicelife_wallet.outcomes.tmp").wstring();
            CHECK(CreateDirectoryW(jtmp.c_str(), nullptr) != 0);
            storageWrite(freq, request(402, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid6));
            settle();
            show("session 6 #402, the journal not writable:");
            CHECK(g_mb->last_id == 402 && g_mb->last_result == vlw::kResultFault && g_fakeCtl(fakectl::kPending, 0, 0) == 0);
            CHECK(g_fakeCtl(fakectl::kCash, 0, 0) == 1000 && (shared()->ext.journal & vlw::kExtJournalWriteFailed));
            CHECK(readText(flog).find("NOT given to the game: the outcome journal could not take it") != std::string::npos);
            RemoveDirectoryW(jtmp.c_str());
            storageWrite(freq, request(403, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid6));
            settle();
            show("session 6 #403, the journal writable again:");
            CHECK(g_mb->last_id == 403 && g_mb->last_result == vlw::kResultOk && g_mb->cash == 900);
            CHECK(shared()->ext.journal == 0 && outcome(sid6, 403) && outcome(sid6, 403)->outcome == vlj::kApplied);
            CHECK(g_fakeCtl(fakectl::kViolations, 0, 0) == 0);
            // (1.1.5) The lock: held by this game while it runs; a second opener is refused.
            const std::wstring lockPath = (fbin / L"plugins" / L"vicelife_wallet.outcomes.lock").wstring();
            {
                HANDLE other = CreateFileW(lockPath.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS,
                                           FILE_ATTRIBUTE_NORMAL, nullptr);
                const DWORD err = GetLastError();
                CHECK(other == INVALID_HANDLE_VALUE && err == ERROR_SHARING_VIOLATION);
                if (other != INVALID_HANDLE_VALUE) CloseHandle(other);
            }
            // (1.1.5, review S1) A C++ exception right after the write-ahead record (before the operation is followed):
            // never "not done" and never 5: unknown_for_good, answered 6 (it stamps "at"); changes off afterwards.
            g_fakeCtl(fakectl::kThrowAfterGate, 1, 0);
            storageWrite(freq, request(404, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid6));
            settle();
            show("session 6 #404, an exception after the write-ahead:");
            CHECK(g_mb->last_id == 404 && g_mb->last_result == vlw::kResultUnknown && g_mb->state == 0);
            CHECK(outcome(sid6, 404) && outcome(sid6, 404)->outcome == vlj::kUnknownForGood &&
                  (outcome(sid6, 404)->flags & vlj::kFlagInternalError) && outcome(sid6, 404)->result == vlw::kResultUnknown);
            CHECK(readText(flog).find("an internal error (C++ exception) after the request was recorded") != std::string::npos);
            storageWrite(freq, request(405, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid6));
            settle();
            show("session 6 #405, changes off after it:");
            CHECK(g_mb->last_id == 405 && g_mb->last_result == vlw::kResultChangesOff);
            CHECK(outcome(sid6, 405) && outcome(sid6, 405)->outcome == vlj::kNotDone);
            CHECK(shared()->ext.last_taken == 405);
            // The block a core reads, for tests\run_reader_test.py (tests\reader_test.luau): 4096 bytes, one read.
            {
                std::string dump = "addr " + std::to_string(reinterpret_cast<uintptr_t>(g_mb)) + "\nblock ";
                const auto* bytes = reinterpret_cast<const unsigned char*>(g_mb);
                static const char kHex[] = "0123456789abcdef";
                for (size_t i = 0; i < sizeof(vlw::Shared); ++i) {
                    dump += kHex[bytes[i] >> 4];
                    dump += kHex[bytes[i] & 15];
                }
                dump += "\n";
                auto expect = [&](uint64_t sid, uint32_t id, const char* name) {
                    dump += "expect " + std::to_string(sid) + " " + std::to_string(id) + " " + name + "\n";
                };
                expect(sid3, 101, "applied");
                expect(sid3, 104, "applied");
                expect(sid3, 105, "not_done");
                expect(sid3, 107, "partly");
                expect(sid3, 999, "not_done");       // covered, no record: never reached the game
                expect(sid4, 201, "unknown_for_good");
                expect(sid5, 301, "unknown_for_good");
                expect(sid6, 402, "not_done");
                expect(sid6, 403, "applied");
                expect(sid6, 404, "unknown_for_good");
                expect(sid6, 405, "not_done");
                expect(sid6, 1, "not_done");         // this session, at or below last_taken, covered, no record
                expect(sid6, 406, "still_pending");  // this session, above last_taken
                expect(12345, 7, "unknown_for_good");  // a session the wallet does not know
                storageWrite(froot / L"ext_block.txt", dump);
            }
            shut6(&host);
        }
        g_fakeCtl = nullptr;
        if (m6) FreeLibrary(m6);
    }
    {
        // The file after all six sessions: whole, and within its bound.
        vlj::Journal jr;
        std::string jt;
        CHECK(jr.load((fbin / L"plugins" / L"vicelife_wallet.outcomes").wstring(), &jt) == vlj::Source::Main);
        CHECK(jr.n_sessions() == 4 && jr.find(sid3, 101) && jr.find(sid5, 301) &&
              jr.find(sid5, 301)->outcome == vlj::kUnknownForGood);
        std::printf("  the journal file after sessions 3 to 6: %s\n", jt.c_str());
    }
    {
        // (1.1.5) Session 7: another game holds the lock (this test holds it): the journal is off, charges are refused (5),
        // nothing is given to the game, the file is not touched.
        const std::wstring lockPath = (fbin / L"plugins" / L"vicelife_wallet.outcomes.lock").wstring();
        const std::wstring jpath = (fbin / L"plugins" / L"vicelife_wallet.outcomes").wstring();
        HANDLE held = CreateFileW(lockPath.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS,
                                  FILE_ATTRIBUTE_NORMAL | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
        CHECK(held != INVALID_HANDLE_VALUE);  // session 6 let it go at its shutdown
        const std::string before = readText(jpath);
        vise_plugin_shutdown_fn shut7 = nullptr;
        HMODULE m7 = startFake("session 7 (the lock held by another game):", &shut7);
        if (m7 && g_fakeCtl && shut7) {
            CHECK((shared()->ext.journal & vlw::kExtJournalOff) && shared()->ext.n_outcomes == 0);
            CHECK(readText(flog).find("journal: the lock file could not be taken in 10 tries") != std::string::npos);
            CHECK(readText(flog).find("journal: OFF for this game: its lock file") != std::string::npos &&
                  readText(flog).find("is held by another game running on this folder") != std::string::npos);
            const uint64_t sid7 = shared()->ext.session;
            storageWrite(freq, request(501, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid7));
            settle();
            show("session 7 #501 charge 100, the journal off:");
            CHECK(g_mb->last_id == 501 && g_mb->last_result == vlw::kResultFault && g_fakeCtl(fakectl::kPending, 0, 0) == 0);
            CHECK(g_fakeCtl(fakectl::kCash, 0, 0) == 1000 && g_mb->cash == 1000);  // balances go on
            storageWrite(freq, request(502, "ping", 0, -1, 0));
            settle();
            CHECK(g_mb->last_id == 502 && g_mb->last_result == vlw::kResultOk);
            shut7(&host);
        }
        g_fakeCtl = nullptr;
        if (m7) FreeLibrary(m7);
        if (held != INVALID_HANDLE_VALUE) CloseHandle(held);
        CHECK(readText(jpath) == before);  // not touched by the game that did not hold the lock
    }
    {
        // (1.1.5, delta review N1) Session 8: another program holds the lock only for a moment (let go 250 ms into the
        // start): taken on a later try; the journal is on.
        const std::wstring lockPath = (fbin / L"plugins" / L"vicelife_wallet.outcomes.lock").wstring();
        HANDLE held = CreateFileW(lockPath.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS,
                                  FILE_ATTRIBUTE_NORMAL | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
        CHECK(held != INVALID_HANDLE_VALUE);
        std::thread letGo([held] {
            Sleep(250);
            if (held != INVALID_HANDLE_VALUE) CloseHandle(held);
        });
        vise_plugin_shutdown_fn shut8 = nullptr;
        HMODULE m8 = startFake("session 8 (the lock held for a moment):", &shut8);
        letGo.join();
        if (m8 && g_fakeCtl && shut8) {
            CHECK(shared()->ext.journal == 0 && shared()->ext.n_outcomes > 0);
            CHECK(readText(flog).find("journal: the lock file was taken on try ") != std::string::npos);
            const uint64_t sid8 = shared()->ext.session;
            storageWrite(freq, request(601, "charge", 100, static_cast<int64_t>(g_mb->clock_ms), sid8));
            settle();
            show("session 8 #601 charge 100:");
            CHECK(g_mb->last_id == 601 && g_mb->last_result == vlw::kResultOk && outcome(sid8, 601) &&
                  outcome(sid8, 601)->outcome == vlj::kApplied);
            shut8(&host);
        }
        g_fakeCtl = nullptr;
        if (m8) FreeLibrary(m8);
    }

    std::printf("  ---- the test build's log (%s)\n", "plugin_smoke_fake\\bin\\plugins\\vicelife_wallet.log");
    std::printf("%s", readText(flog).c_str());

    std::printf("  ---- the plugin's log (%s)\n", "plugin_smoke\\bin\\plugins\\vicelife_wallet.log");
    const std::string log = readText(logFile);
    std::printf("%s", log.c_str());
    CHECK(log.find("started") != std::string::npos && log.find("request #9") != std::string::npos);
    CHECK(log.find("request #7 was already in the file") != std::string::npos && log.find("request #7: ") == std::string::npos);
    CHECK(log.find("request #14 was already in the file") != std::string::npos && log.find("request #14: ") == std::string::npos);
    std::printf("%d checks passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
