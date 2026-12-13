// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
// The money method (money.cpp) is ported from Kerosene src/wallet.cpp (ACDevkit/Kerosene, MIT), which credits
// KillianG/gta6-mod-sdk src/game/wallet.cpp (MIT) and letilav0/VISE plugins/vise-menu/src/scarlett_runtime.cpp (MIT).
//
// Vice Life wallet - plugin.cpp: vicelife_wallet.asi, a VISE plugin that changes the player's money for Vice Life's
// Luau scripts (Luau can read the money but not change it, and a VISE plugin cannot give Luau new functions).
//
// The channel, built from what VISE already has:
//   Luau -> plugin  vise.storage.set("wallet_req", {id=..., op=..., amount=...}) rewrites <bin>\scripts\.data\vicelife.json
//                   (atomically: a temporary file renamed over it). The plugin looks at the file's last-write time at
//                   most every 100 ms and reads it when it changed.
//   plugin -> Luau  a 64-byte static mailbox in this DLL (layout in walletlink.h), read by Luau with vise.memory.read.
//                   Its address is written at start-up to <bin>\scripts\lib\vicelife\wallet_addr.luau as
//                   "return <address>" (require("vicelife/wallet_addr")).
// The request rule (walletlink.h, RequestTracker): a request already in the file when the plugin starts was left by an
// earlier session and is never run; its id is taken as handled (mailbox last_id = that id, last_result 0). After that,
// a request runs only when its id is above the last handled id.
// 1.1.0: charge and refund are transactions of the game's own (money.cpp), applied by the game on a later frame. A
// request is answered only when the game has applied it (or the wait is over): the mailbox's state stays 1 ("working")
// meanwhile, and the request file is not looked at until it is answered. A refund may say "to":"cash" or "to":"bank"
// (default: the bank, as before). 1.0.1's HUD message is gone: the game's own transactions tell its records themselves.
// 1.1.1: every answer lands inside the core's 10 s wait (walletlink.h, kCoreTimeoutMs): a charge or refund read more than
// 2 s after its file was written is not started (result 4), and the wait for the game ends 6 s after the submit. The
// wait never blocks the tick: on_tick moves the heartbeat first, then looks once (money::poll) and returns.
// 1.1.2: every wait is on the TICK clock (the sum of on_tick's dt, clamped as VISE clamps it for Luau, so stalls count on
// neither side), published in the mailbox at +56 every tick. A core that copies it into wallet_req as "at" gets its
// request's age measured on that clock (else the file time, as in 1.1.1) and learns result 6 ("unknown"): a change given
// to the game whose outcome was not confirmed in time. A core without "at" is never sent 6 (it would read it as a
// definite failure): such a request is left unanswered, so the core's own 10 s timeout ("timeout", taken as unsure)
// answers it. Either way the operation is followed on (money::follow) and its final outcome goes to the mailbox's
// `late` word (+20) and the log; money changes stay off for the session, balances are still read.
// 1.1.3 (the review's non-blocking findings):
//   - L4: changes switched off by an unknown outcome come back on when that operation is followed to the end and was
//     applied in full (money::follow); a not-seen or partial outcome, or any fault, keeps them off for the session.
//   - A charge or refund refused because changes are off is answered 7 ("changes off") to a core that stamps "at"
//     (core-patch\: "money_changes_off"); any other core still gets 2.
//   - L5: a C++ exception in a money operation switches only CHANGES off (g_changesOff); balances and pings go on.
//   - L8: the final outcome is written to `late` after the balances are refreshed, so a core that sees `late` change
//     reads balances that already hold it.
//   - L6: a request left unanswered (no "at", outcome unknown) leaves last_id and last_result as the request before set
//     them: the core's own timeout reply then carries that earlier last_result, which says nothing about this request.
//   - L1: the final outcome is "partly" when something else moved a watched number meanwhile (walletlink.h).
// 1.1.4: the outcome of every charge and refund is kept across game restarts in <bin>\plugins\vicelife_wallet.outcomes
// (journal.h). Each session has an id (Unix ms at start, above every earlier one); a request's key is (session id,
// request id). The record is written BEFORE anything is given to the game (money::setSubmitGate): when it cannot be
// written, nothing is given (result 5). So a request of a covered session without a record was never given to the game.
// At start, a record an earlier session left pending (the game closed or crashed while it was followed) becomes
// "unknown_for_good": the game's money after a restart comes from the save, so nothing later can settle it.
// The records are published right after the mailbox's 64 bytes (vlw::MailboxExt, INTERFACE-1.1.4.md); the 64 bytes are
// as in 1.1.3, so a core of 1.1.3's time sees no change. A request may carry "sid" (the session id it was written for):
// another session's is refused with 4.
// 1.1.5 (review of 1.1.4): the block is 4096 bytes (one vise.memory.read; 116 records); +104 last_taken (the last
// request id this session took: a higher one of this session is not taken yet, for a pruned session too); an internal
// error after the write-ahead record is "unknown_for_good" (answered 6, or no answer), never "not done"; a lock file
// (vicelife_wallet.outcomes.lock, held while the plugin runs) keeps a second game on the same <bin> off the journal:
// that game refuses charges and refunds (5).
// Everything that touches the game or the money runs on the VISE tick. No hooks, no threads, no timers, no network, no
// registry; files: the request file (read), wallet_addr.luau (written once at start), vicelife_wallet.log,
// (1.1.4) vicelife_wallet.outcomes (+ .tmp while it is written).
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <vise.hpp>

#include "journal.h"
#include "money.h"
#include "walletlink.h"

#include <atomic>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <stdexcept>
#include <string>
#include <string_view>

namespace {

constexpr char kVersion[] = "1.1.5";
constexpr ULONGLONG kPollMs = 100;          // the request file's last-write time is looked at no more often than this
constexpr ULONGLONG kRefreshMs = 500;       // the balances in the mailbox are read about twice a second
constexpr int64_t kSettleMs = 250;         // a file written less than this long before it was read is read once more
constexpr uint64_t kMaxLogBytes = 256u * 1024u;

// The mailbox Luau reads. Its address is what wallet_addr.luau returns; it stays put while the plugin is loaded.
// (1.1.4) Followed by its extension (vlw::Shared): the session id and every journal record.
alignas(64) vlw::Shared g_shared = {vlw::kMailboxInitial, {}};

const vise_host_api_v1* g_api = nullptr;
vise_handle_t g_tick{};

std::filesystem::path g_pluginDir;  // <bin>\plugins (the folder of this .asi)
std::filesystem::path g_binDir;     // <bin>
std::wstring g_logPath;             // <bin>\plugins\vicelife_wallet.log
std::wstring g_reqPath;             // <bin>\scripts\.data\vicelife.json
std::wstring g_journalPath;         // (1.1.4) <bin>\plugins\vicelife_wallet.outcomes

vlw::RequestTracker g_tracker;  // first look, last handled id, the wallet_req looked at last (walletlink.h)
bool g_firstLookFailLogged = false;
// (1.1.3, review L5: was g_moneyOff, which also blanked the balances) A C++ exception came out of a money operation: no
// more money CHANGES this session; balances are still read and pings answered.
bool g_changesOff = false;

// The request whose transaction(s) are with the game (money::busy()): answered when money::poll() says it is over.
struct Waiting {
    bool active = false;
    uint32_t id = 0;
    bool has_at = false;  // (1.1.2) its core stamps "at", so it knows result 6
};
Waiting g_waiting;
uint32_t g_lateId = 0;  // (1.1.2) the request whose operation is followed on after an "unknown" (money::Phase::Following)

// (1.1.2) The tick clock: the sum of on_tick's dt (vlw::TickClock). Every wait and the "at" age are measured on it.
vlw::TickClock g_clock;

// (1.1.4) The outcome journal (journal.h) and this session's id.
vlj::Journal g_journal;
uint64_t g_sid = 0;
bool g_journalLost = false;     // the file was torn / foreign / unreadable at start
bool g_journalFailing = false;  // the last write failed
// (1.1.5) The lock file, held for the plugin's life (no sharing): a second game on the same <bin> cannot take it and keeps
// off the journal (g_journalOff: charges and refunds refused, 5). Closed at shutdown, at unload, or by Windows when the
// game ends in any way.
HANDLE g_lock = INVALID_HANDLE_VALUE;
bool g_journalOff = false;
struct LockCloser {
    ~LockCloser() {
        if (g_lock != INVALID_HANDLE_VALUE) CloseHandle(g_lock);
        g_lock = INVALID_HANDLE_VALUE;
    }
};
LockCloser g_lockCloser;
// The charge or refund being handled now (handle()): what the write-ahead gate records.
struct Current {
    bool active = false;
    uint32_t id = 0;
    uint32_t at = vlj::kNoAt;
    bool gated = false;  // its record was written (something may then have been given to the game)
};
Current g_cur;

ULONGLONG g_nextPoll = 0, g_nextRefresh = 0;

struct Stamp {
    FILETIME written{}, created{};
    uint64_t size = 0;
};
bool g_haveStamp = false;
Stamp g_stamp;
bool g_settle = false;  // read the file once more when it has been quiet for kSettleMs
int64_t g_readAgeMs = 0;  // (1.1.1) how long after its last write the request file was read this time (vlw::kMaxStartAgeMs)

std::string utf8(const std::wstring& w) {
    if (w.empty()) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return "?";
    std::string s(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), n, nullptr, nullptr);
    return s;
}

uint64_t fileTime64(const FILETIME& ft) {
    return (static_cast<uint64_t>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
}

// ---- mailbox writes (through volatile, so each one really happens and in this order) ---------------------------------

volatile vlw::Mailbox& mailbox() { return g_shared.mb; }

void publishBalances(bool known, const mk::money::Balances& b) {
    volatile vlw::Mailbox& m = mailbox();
    m.cash = known ? b.cash : -1;
    m.bank = known ? b.bank : -1;
    m.total = known ? b.total : -1;
}

void refreshBalances() {
    mk::money::Balances b;
    std::string why;
    const bool ok = mk::money::balances(&b, &why);
    publishBalances(ok, b);
}

// ---- (1.1.4) the outcome journal and its table after the mailbox -------------------------------------------------------

uint32_t clampU32(int64_t v) { return v < 0 ? 0u : v > 0xFFFFFFFFll ? 0xFFFFFFFFu : static_cast<uint32_t>(v); }

// Copies the journal's sessions and records into the extension (seq odd while it changes, even after).
void publishExt() {
    vlw::MailboxExt& e = g_shared.ext;
    volatile uint32_t& seq = e.seq;
    const uint32_t odd = seq | 1u;
    seq = odd;  // odd: being rewritten
    std::atomic_thread_fence(std::memory_order_release);
    e.magic = vlw::kExtMagic;
    e.version = vlw::kExtVersion;
    e.self = static_cast<uint64_t>(reinterpret_cast<uintptr_t>(&g_shared.mb));
    e.session = g_sid;
    e.journal = (g_journalFailing ? vlw::kExtJournalWriteFailed : 0u) | (g_journalLost ? vlw::kExtJournalLost : 0u) |
                (g_journalOff ? vlw::kExtJournalOff : 0u);
    e.last_taken = g_tracker.last_handled();
    const int ns = g_journal.n_sessions() < vlw::kExtSessions ? g_journal.n_sessions() : vlw::kExtSessions;
    for (int i = 0; i < vlw::kExtSessions; ++i) {
        vlw::ExtSession x{};
        if (i < ns) {
            const vlj::Session& s = g_journal.session_at(i);
            x.sid = s.sid;
            x.flags = s.flags;
            x.records = s.records;
        }
        e.sessions[i] = x;
    }
    const int nr = g_journal.n_records() < vlw::kExtOutcomes ? g_journal.n_records() : vlw::kExtOutcomes;
    for (int i = 0; i < vlw::kExtOutcomes; ++i) {
        vlw::ExtOutcome x{};
        if (i < nr) {
            const vlj::Record& r = g_journal.record(i);
            x.sid = r.sid;
            x.id = r.id;
            x.at = r.at;
            x.op = r.op;
            x.outcome = r.outcome;
            x.result = r.result;
            x.flags = r.flags;
            x.amount = clampU32(r.amount);
            x.seen = clampU32(r.seen);
        }
        e.outcomes[i] = x;
    }
    e.n_sessions = static_cast<uint32_t>(ns);
    e.n_outcomes = static_cast<uint32_t>(nr);
    std::atomic_thread_fence(std::memory_order_release);
    seq = odd + 1u;  // even: whole
}

double msSince(const LARGE_INTEGER& t0) {
    LARGE_INTEGER t1{}, f{};
    QueryPerformanceCounter(&t1);
    QueryPerformanceFrequency(&f);
    return f.QuadPart ? static_cast<double>(t1.QuadPart - t0.QuadPart) * 1000.0 / static_cast<double>(f.QuadPart) : 0.0;
}

// Writes the journal file; logs the result and how long it took. false: not written (the journal in memory is kept).
bool journalSave(const char* what, std::string* text = nullptr) {
    if (g_journalOff) {  // (1.1.5) another game holds the lock: nothing is written (said once, at start)
        if (text) *text = "the journal is off for this game (another game on this folder holds its lock)";
        publishExt();
        return false;
    }
    LARGE_INTEGER t0{};
    QueryPerformanceCounter(&t0);
    std::string t;
    const bool ok = g_journal.save(&t);
    g_journalFailing = !ok;
    mk::logf("journal: %s: %s%s (%.1f ms)", what, ok ? "" : "NOT WRITTEN: ", t.c_str(), msSince(t0));
    if (text) *text = t;
    publishExt();
    return ok;
}

// Sets the record of this session's request `id` (made when there is none) and writes the journal.
void journalRecord(uint32_t id, uint32_t at, uint8_t op, int64_t amount, uint8_t outcome, int32_t result, uint8_t addFlags,
                   int64_t seen, const char* what) {
    if (g_journalOff) return;
    vlj::Record r{};
    if (const vlj::Record* old = g_journal.find(g_sid, id)) {
        r = *old;
    } else {
        r.sid = g_sid;
        r.id = id;
        r.at = at;
        r.op = op;
        r.amount = amount;
        r.before_cash = r.before_bank = -1;
    }
    r.outcome = outcome;
    r.result = (result < 0 || result > 254) ? vlj::kNoResult : static_cast<uint8_t>(result);
    r.flags = static_cast<uint8_t>(r.flags | addFlags);
    if (seen >= 0) r.seen = seen;
    r.wall_ms = vlj::unix_ms_now();
    if (!g_journal.put(r)) {
        mk::logf("journal: request #%u: NOT recorded (no room)", id);
        return;
    }
    mk::logf("journal: request #%u (session %llu): %s, answer %d, %lld of %lld seen applied, flags %02X", id,
             static_cast<unsigned long long>(g_sid), vlj::outcome_name(outcome), static_cast<int>(result),
             static_cast<long long>(r.seen), static_cast<long long>(r.amount), r.flags);
    journalSave(what);
}

uint8_t outcomeOf(vlw::Late l) {
    switch (l) {
    case vlw::Late::Applied: return vlj::kApplied;
    case vlw::Late::NotSeen: return vlj::kNotSeen;
    case vlw::Late::Partly: return vlj::kPartly;
    }
    return vlj::kPartly;
}

// The write-ahead gate (money::setSubmitGate): the request's record, pending, written to the file BEFORE anything is
// given to the game. Not written: nothing is given.
bool submitGate(const mk::money::SubmitInfo& info, std::string* why) {
    if (!g_cur.active) {
        *why = "no request to record it under";
        return false;
    }
    if (g_journalOff) {
        *why = "the outcome journal is off for this game (another game on this folder holds its lock)";
        return false;
    }
    vlj::Record r{};
    r.sid = g_sid;
    r.id = g_cur.id;
    r.at = g_cur.at;
    r.op = info.charge ? 1 : 2;
    r.outcome = vlj::kStillPending;
    r.result = vlj::kNoResult;
    r.flags = info.fellBack ? vlj::kFlagIntoCash : 0;
    r.amount = info.amount;
    r.before_cash = info.b0.cash;
    r.before_bank = info.b0.bank;
    r.wall_ms = vlj::unix_ms_now();
    if (!g_journal.put(r)) {
        *why = "the journal has no room";
        return false;
    }
    std::string t;
    char what[64];
    snprintf(what, sizeof(what), "request #%u pending (write-ahead)", g_cur.id);
    if (!journalSave(what, &t)) {
        g_journal.remove(r.sid, r.id);
        publishExt();
        *why = t;
        return false;
    }
    g_cur.gated = true;
    *why = "request #" + std::to_string(g_cur.id) + " of session " + std::to_string(g_sid) + ", " + t;
#ifdef WALLET_FAKE_GAME
    // (1.1.5) The test build only: a C++ exception right after the write-ahead record (review S1).
    if (mk::fakegame::takeThrowAfterGate()) throw std::runtime_error("test: a C++ exception after the write-ahead record");
#endif
    return true;
}

// last_result (and, before it, the balances) first; then last_id; then idle.
void finish(uint32_t id, int32_t result) {
    volatile vlw::Mailbox& m = mailbox();
    m.last_result = result;
    std::atomic_thread_fence(std::memory_order_release);
    m.last_id = id;
    std::atomic_thread_fence(std::memory_order_release);
    m.state = 0;
}

// ---- requests --------------------------------------------------------------------------------------------------------

// Answers request `id`: the balances read again (unless `balancesDone`), then last_result, last_id, idle; one log line.
void answer(uint32_t id, int32_t result, const std::string& why, bool balancesDone) {
    if (!balancesDone) {
        try {
            refreshBalances();
        } catch (...) {
            publishBalances(false, {});
        }
    }
    g_nextRefresh = GetTickCount64() + kRefreshMs;
    finish(id, result);
    const volatile vlw::Mailbox& m = mailbox();
    mk::logf("request #%u: result %d (%s)%s%s; mailbox cash %lld, bank %lld, total %lld", id, static_cast<int>(result),
             vlw::result_name(result), why.empty() ? "" : ": ", why.c_str(), static_cast<long long>(m.cash),
             static_cast<long long>(m.bank), static_cast<long long>(m.total));
}

// A C++ exception came out of a money operation (out of memory or the like): what the game was given is not known, so no
// more money changes this session (the same rule as money.cpp's switch-off after a fault). (1.1.3, review L5) Only
// changes: the balances are still read and published, pings still answered.
void moneyException(uint32_t id, int32_t* result, std::string* why) {
    g_changesOff = true;
    *result = vlw::kResultFault;
    *why = "internal error (C++ exception) during the operation; money changes are off for this session (balances are "
           "still read)";
    mk::logf("request #%u: FAULT: a C++ exception came out of the money operation; money CHANGES are off for this session "
             "(balances are still read)",
             id);
}

void handle(const vlw::Request& rq) {
    mailbox().state = 1;
    int32_t result = vlw::kResultFault;
    std::string why;
    bool balancesDone = false;
    char amountText[48] = "";
    if (rq.has_amount) snprintf(amountText, sizeof(amountText), " %lld", static_cast<long long>(rq.amount));

    if (!rq.problem.empty()) {
        result = vlw::kResultBadRequest;
        why = rq.problem;
        mk::logf("request #%u: bad request: %s", rq.id, rq.problem.c_str());
    } else {
        char toText[24] = "";
        if (rq.op == vlw::Op::Refund) snprintf(toText, sizeof(toText), " to the %s", vlw::target_name(rq.to));
        // (1.1.2) The age: on the tick clock when the core stamped "at", else from the file's last-write time (1.1.1).
        const uint64_t clockNow = g_clock.ms;
        const int64_t age = vlw::request_age_ms(rq.has_at, rq.at, clockNow, g_readAgeMs);
        char ageText[160];
        if (rq.has_at)
            snprintf(ageText, sizeof(ageText), "stamped at tick clock %llu, read at %llu: %lld ms of game time after it was written",
                     static_cast<unsigned long long>(rq.at), static_cast<unsigned long long>(clockNow), static_cast<long long>(age));
        else
            snprintf(ageText, sizeof(ageText), "no \"at\": read %lld ms after the request file was written",
                     static_cast<long long>(age));
        mk::logf("request #%u: %s%s%s (%s)", rq.id, vlw::op_name(rq.op), rq.op == vlw::Op::Ping ? "" : amountText, toText, ageText);
        char label[48];
        snprintf(label, sizeof(label), "Vice Life request #%u", rq.id);
        const bool moneyChange = rq.op == vlw::Op::Charge || rq.op == vlw::Op::Refund;
        // (1.1.4) The request the write-ahead gate records (journal key: this session's id + its id).
        g_cur = Current{};
        g_cur.active = moneyChange;
        g_cur.id = rq.id;
        g_cur.at = rq.has_at ? (rq.at < vlj::kNoAt ? static_cast<uint32_t>(rq.at) : vlj::kNoAt - 1u) : vlj::kNoAt;
        bool foreign = false;  // (1.1.4) written for another session: not this session's to record
        bool threw = false;    // (1.1.5) a C++ exception came out of the money operation
        try {
            mk::money::Start st = mk::money::Start::Done;
            if (moneyChange && g_changesOff) {
                result = vlw::changes_off_result(rq.has_at);
                why = "money changes are off for this session (an earlier request ran into an internal error); balances are "
                      "still read; nothing was done";
            } else if (moneyChange && rq.has_sid && rq.sid != g_sid) {
                // (1.1.4) Its "sid" is not this session's: written for another session (never this one's to run).
                foreign = true;
                result = vlw::kResultNotReady;
                char text[200];
                snprintf(text, sizeof(text), "written for session %llu, this is session %llu; nothing was done",
                         static_cast<unsigned long long>(rq.sid), static_cast<unsigned long long>(g_sid));
                why = text;
                mk::logf("request #%u: NOT started: %s", rq.id, text);
            } else if (moneyChange && vlw::request_at_ahead(rq.has_at, rq.at, clockNow)) {
                // (1.1.2) An "at" the plugin's clock has not reached: not a stamp of this session's mailbox.
                result = vlw::kResultNotReady;
                char text[200];
                snprintf(text, sizeof(text),
                         "its \"at\" %llu is more than %llu ms ahead of the plugin's tick clock %llu (not a stamp of this "
                         "session); nothing was done",
                         static_cast<unsigned long long>(rq.at), static_cast<unsigned long long>(vlw::kAtAheadMs),
                         static_cast<unsigned long long>(clockNow));
                why = text;
                mk::logf("request #%u: NOT started: %s", rq.id, text);
            } else if (moneyChange && vlw::request_too_old(age)) {
                // (1.1.1) The core gives up 10 s after its write (vlw::kCoreTimeoutMs): a money change read this late
                // might still be with the game when the core refuses the purchase. Not started; safe to ask again.
                result = vlw::kResultNotReady;
                char text[240];
                snprintf(text, sizeof(text),
                         "read %lld ms after it was written (more than %lld ms; %s): too late to finish inside the core's "
                         "%llu s wait; nothing was done",
                         static_cast<long long>(age), static_cast<long long>(vlw::kMaxStartAgeMs),
                         rq.has_at ? "game time, from its \"at\"" : "from the file time",
                         static_cast<unsigned long long>(vlw::kCoreTimeoutMs / 1000));
                why = text;
                mk::logf("request #%u: NOT started: %s", rq.id, text);
            } else if (rq.op == vlw::Op::Ping) {
                mk::money::Balances b;
                const bool ok = mk::money::balances(&b, &why);
                result = mk::money::lastResult();
                publishBalances(ok, b);
                balancesDone = true;
            } else if (rq.op == vlw::Op::Charge) {
                st = mk::money::beginCharge(rq.amount, label, clockNow, &why);
                result = mk::money::lastResult();
            } else if (rq.op == vlw::Op::Refund) {
                st = mk::money::beginRefund(rq.amount, rq.to, label, clockNow, &why);
                result = mk::money::lastResult();
            } else {
                result = vlw::kResultBadRequest;
                why = "unknown op";
            }
            // (1.1.3) Refused because changes are switched off (not because the build is not supported): 7 to a core
            // that stamps "at" (it knows "money_changes_off"), 2 as before to any other.
            if (moneyChange && st == mk::money::Start::Done && result == vlw::kResultUnavailable && mk::money::switchedOff())
                result = vlw::changes_off_result(rq.has_at);
            if (st == mk::money::Start::Started) {
                // With the game: answered from on_tick when money::poll() says it is over (state stays 1 meanwhile).
                g_waiting.active = true;
                g_waiting.id = rq.id;
                g_waiting.has_at = rq.has_at;
                g_cur.active = false;
                mk::logf("request #%u: with the game; answered when it is applied (up to %llu ms of game time; if not "
                         "confirmed by then: %s)",
                         rq.id, static_cast<unsigned long long>(vlw::kConfirmMs),
                         rq.has_at ? "answered 6, outcome unknown" : "NOT answered, so the core's own timeout says unsure");
                return;
            }
        } catch (...) {
            threw = true;
            moneyException(rq.id, &result, &why);
            if (mk::money::phase() == mk::money::Phase::Waiting) {
                // It was given to the game before the exception: followed like any other (an unknown, never a fault).
                g_waiting.active = true;
                g_waiting.id = rq.id;
                g_waiting.has_at = rq.has_at;
                g_cur.active = false;
                return;
            }
        }
        if (threw && g_cur.gated) {
            // (1.1.5, review S1) The exception came after the write-ahead record and before the operation was handed to
            // the follower: a remove may already be with the game. Not "not done" and not 5: unknown for good (nothing
            // follows it), answered 6 to a core that stamps "at", else left to the core's timeout. Changes stay off.
            g_cur.active = false;
            why = "an internal error (C++ exception) after the request was recorded: whether a part of it was given to the "
                  "game is not known; money changes are off for this session";
            try {
                journalRecord(rq.id, g_cur.at, rq.op == vlw::Op::Charge ? 1 : 2, rq.amount, vlj::kUnknownForGood,
                              rq.has_at ? vlw::kResultUnknown : -1,
                              static_cast<uint8_t>(vlj::kFlagInternalError | (rq.has_at ? vlj::kFlagAnswered6 : vlj::kFlagNoAnswer)),
                              0, "an internal error after the write-ahead");
            } catch (...) {
                mk::logf("journal: request #%u: a C++ exception while recording it", rq.id);
            }
            if (rq.has_at) {
                answer(rq.id, vlw::kResultUnknown, why, false);
            } else {
                mailbox().state = 0;
                mk::logf("request #%u: NOT answered (%s): the core's own timeout answers it as unsure", rq.id, why.c_str());
            }
            return;
        }
        // (1.1.4) A charge or refund answered now was not given to the game (money.h: Done): "not_done", with its answer.
        // (A record the gate wrote becomes not_done too: the game refused the submit, or a fault came before it.)
        if (moneyChange && !foreign) {
            try {
                journalRecord(rq.id, g_cur.at, rq.op == vlw::Op::Charge ? 1 : 2, rq.amount, vlj::kNotDone, result,
                              g_cur.gated ? vlj::kFlagGameRefused : 0, 0, "a request refused (nothing given to the game)");
            } catch (...) {
                mk::logf("journal: request #%u: a C++ exception while recording it", rq.id);
            }
        }
        g_cur.active = false;
    }
    answer(rq.id, result, why, balancesDone);
}

// The request waiting for the game: is it over? Called on every tick while g_waiting.active.
void followWaiting() {
    std::string why;
    mk::money::Poll pl = mk::money::Poll::Unknown;
    int32_t result = vlw::kResultUnknown;
    try {
        pl = mk::money::poll(g_clock.ms, &why);
        if (pl == mk::money::Poll::NotYet) return;
        result = mk::money::lastResult();
    } catch (...) {
        // (1.1.2) The operation is with the game: a C++ exception (out of memory) is never taken as a failure. poll()
        // moves its phase only as its last step, so while it is still Waiting it is simply looked at again next tick
        // (the core's own timeout ends the request if that never works).
        if (mk::money::phase() == mk::money::Phase::Waiting) {
            static uint32_t loggedFor = 0;
            if (loggedFor != g_waiting.id)
                mk::logf("request #%u: a C++ exception while looking at the game; looked at again on the next tick", g_waiting.id);
            loggedFor = g_waiting.id;
            return;
        }
        pl = mk::money::phase() == mk::money::Phase::Following ? mk::money::Poll::Unknown : mk::money::Poll::Confirmed;
        result = mk::money::lastResult();
    }
    const uint32_t id = g_waiting.id;
    const bool hasAt = g_waiting.has_at;
    g_waiting.active = false;
    if (pl == mk::money::Poll::Confirmed) {
        // (1.1.4) In the journal before the answer: a core that saw "ok" can also find it after a restart.
        try {
            journalRecord(id, 0, 0, 0, vlj::kApplied, result, 0, mk::money::seenSoFar(), "a request confirmed");
        } catch (...) {
            mk::logf("journal: request #%u: a C++ exception while recording it", id);
        }
        answer(id, result, why, false);
        return;
    }
    g_lateId = id;
    const vlw::Answer a = vlw::answer_for(vlw::Verdict::Unknown, hasAt);
    try {
        // (1.1.4) Still pending (followed on): the answer it got is noted; its outcome comes with the late word.
        journalRecord(id, 0, 0, 0, vlj::kStillPending, a.now ? a.result : -1,
                      a.now ? vlj::kFlagAnswered6 : vlj::kFlagNoAnswer, mk::money::seenSoFar(), "a request not confirmed in time");
    } catch (...) {
        mk::logf("journal: request #%u: a C++ exception while recording it", id);
    }
    if (a.now) {
        answer(id, a.result, why, false);
        return;
    }
    // No "at": this core does not know result 6 (it would take it as a definite failure). The request is left
    // unanswered: last_id stays where it was, and the core's own 10 s wait ends it as "timeout", which the modules take
    // as unsure. The plugin is idle again (state 0) and takes the next request.
    // (1.1.3, review L6) last_result is not touched either: it still holds the answer to the request BEFORE this one,
    // and the current core's timeout reply carries that stale value along. Only its code ("timeout") counts; the final
    // outcome of this one goes to the `late` word.
    mailbox().state = 0;
    mk::logf("request #%u: NOT answered (outcome unknown, and its core sends no \"at\", so it may not know result 6): the "
             "core's own timeout answers it as unsure; %s",
             id, why.c_str());
}

// (1.1.2) The operation answered "unknown" (or left to the core's timeout): one more look each tick until its outcome is
// final; then the mailbox's `late` word and one log line.
void followLate() {
    vlw::Late late = vlw::Late::Partly;
    std::string text;
    try {
        if (!mk::money::follow(g_clock.ms, &late, &text)) return;
    } catch (...) {
        late = vlw::Late::Partly;
        text = "internal error (C++ exception) while following it; check the balances";
    }
    // (1.1.4) The final outcome in the journal (and its table) first.
    try {
        const vlj::Record* r = g_journal.find(g_sid, g_lateId);
        journalRecord(g_lateId, 0, 0, 0, outcomeOf(late), r ? (r->result == vlj::kNoResult ? -1 : r->result) : -1, 0,
                      mk::money::seenSoFar(), "a followed request's final outcome");
    } catch (...) {
        mk::logf("journal: request #%u: a C++ exception while recording it", g_lateId);
    }
    // (1.1.3, review L8) The balances first, then the word: a core that sees `late` change reads balances that already
    // show the outcome.
    try {
        refreshBalances();
    } catch (...) {
        publishBalances(false, {});
    }
    g_nextRefresh = GetTickCount64() + kRefreshMs;
    const uint32_t word = vlw::late_word(g_lateId, late);
    volatile vlw::Mailbox& m = mailbox();
    std::atomic_thread_fence(std::memory_order_release);
    m.late = word;
    const bool on = !g_changesOff && mk::money::changesOn();
    mk::logf("request #%u: final outcome: %s (mailbox late word %08X); money changes are %s; %s", g_lateId,
             vlw::late_name(late), word, on ? "ON" : "still off", text.c_str());
}

void process(const std::string& text) {
    vlw::Request rq;
    std::string_view raw;
    const uint32_t before = g_tracker.last_handled();
    const vlw::Decision d = g_tracker.next(text, &rq, &raw);
    const int shown = raw.size() > 200 ? 200 : static_cast<int>(raw.size());
    switch (d) {
    case vlw::Decision::IgnoreNoId:
        mk::logf("request ignored: wallet_req has no usable id (a whole number from 1 to 4294967295): %.*s", shown, raw.data());
        return;
    case vlw::Decision::IgnoreOld:
        mk::logf("request #%u ignored: its id is not above the last handled id %u", rq.id, before);
        return;
    case vlw::Decision::Handle:
        handle(rq);
        publishExt();  // (1.1.5) last_taken
        return;
    default:
        return;
    }
}

// Reads the request file when its stamp changed, or always when `force`. false: nothing was looked at this time.
// When true, *rs says how the read went (Missing: there is no file).
bool readIfChanged(bool force, vlw::ReadStatus* rs, std::string* text) {
    text->clear();
    WIN32_FILE_ATTRIBUTE_DATA fa{};
    if (!GetFileAttributesExW(g_reqPath.c_str(), GetFileExInfoStandard, &fa)) {
        const DWORD e = GetLastError();
        g_haveStamp = false;
        g_settle = false;
        *rs = (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) ? vlw::ReadStatus::Missing : vlw::ReadStatus::Failed;
        return force;  // no file (yet): nothing to do, except for the first look, which needs to know
    }
    Stamp now;
    now.written = fa.ftLastWriteTime;
    now.created = fa.ftCreationTime;
    now.size = (static_cast<uint64_t>(fa.nFileSizeHigh) << 32) | fa.nFileSizeLow;
    const bool changed = !g_haveStamp || CompareFileTime(&now.written, &g_stamp.written) != 0 ||
                         CompareFileTime(&now.created, &g_stamp.created) != 0 || now.size != g_stamp.size;
    FILETIME clock{};
    GetSystemTimeAsFileTime(&clock);
    const int64_t ageMs = (static_cast<int64_t>(fileTime64(clock)) - static_cast<int64_t>(fileTime64(now.written))) / 10000;
    if (!changed && !force) {
        // Two writes inside one tick of the file system's clock can leave the same last-write time; the file is read
        // once more after it has been quiet for kSettleMs, so the last of them is never missed.
        if (!g_settle || ageMs < kSettleMs) return false;
        g_settle = false;
    } else {
        g_settle = ageMs < kSettleMs;
    }
    g_readAgeMs = ageMs < 0 ? 0 : ageMs;  // a last-write time ahead of the clock (clock set back) counts as 0
    *rs = vlw::read_file_bounded(g_reqPath.c_str(), vlw::kMaxRequestFileBytes, text);
    if (*rs == vlw::ReadStatus::Failed) {
        g_haveStamp = false;  // for example a sharing violation while vise.storage replaced it: again at the next look
        return true;
    }
    g_stamp = now;
    g_haveStamp = true;
    return true;
}

// The first look of the session: a request already in the file was left by an earlier session. It is taken as handled
// and never run; its id goes into the mailbox's last_id (last_result stays 0).
void firstLook() {
    vlw::ReadStatus rs = vlw::ReadStatus::Failed;
    std::string text;
    readIfChanged(true, &rs, &text);
    if (!g_tracker.first_look(rs, text)) {
        if (!g_firstLookFailLogged)
            mk::logf("first look: the request file could not be read; trying again at the next look (no request is run before)");
        g_firstLookFailLogged = true;
        return;
    }
    const uint32_t id = g_tracker.baseline_id();
    if (id) {
        volatile vlw::Mailbox& m = mailbox();
        std::atomic_thread_fence(std::memory_order_release);
        m.last_id = id;
        mk::logf("first look: request #%u was already in the file (left from an earlier session): taken as handled, NOT run; "
                 "only ids above %u are run",
                 id, id);
        return;
    }
    const char* why = "no wallet_req in it";
    if (rs == vlw::ReadStatus::Missing) why = "there is no request file";
    else if (rs == vlw::ReadStatus::TooBig) why = "the file is over 1 MiB (not read)";
    else if (g_tracker.first_find() == vlw::Find::NoValidId) why = "its wallet_req has no usable id";
    mk::logf("first look: %s; the last handled id is 0", why);
}

void poll() {
    if (!g_tracker.started()) {
        firstLook();
        return;
    }
    vlw::ReadStatus rs = vlw::ReadStatus::Failed;
    std::string text;
    if (!readIfChanged(false, &rs, &text)) return;
    if (rs == vlw::ReadStatus::TooBig) {
        mk::logf("the request file is over %u bytes: not read", static_cast<unsigned>(vlw::kMaxRequestFileBytes));
        return;
    }
    if (rs != vlw::ReadStatus::Ok) return;
    process(text);
}

void VISE_CALL on_tick(void*, double dt) {
    volatile vlw::Mailbox& m = mailbox();
    m.heartbeat = m.heartbeat + 1u;
    // (1.1.2) The tick clock moves next and is published at once: a core reading the mailbox on this tick stamps its
    // request with it ("at").
    g_clock.add(dt);
    m.clock_ms = g_clock.ms;
    try {
        // Wall time only paces the file look (kPollMs) and the balance refresh (kRefreshMs); no wait is measured on it.
        const ULONGLONG now = GetTickCount64();
        if (g_waiting.active) {
            // A request is with the game: it is followed on every tick, and the request file is not looked at until it is
            // answered (one money operation at a time; the next request waits in the file, it is not lost).
            followWaiting();
        } else if (now >= g_nextPoll) {
            g_nextPoll = now + kPollMs;
            poll();
        }
        // (1.1.2) An operation answered "unknown" is followed on until its outcome is final (nothing waits for it).
        if (!g_waiting.active && mk::money::phase() == mk::money::Phase::Following) followLate();
        if (now >= g_nextRefresh) {
            g_nextRefresh = now + kRefreshMs;
            refreshBalances();
        }
    } catch (...) {
        if (!g_waiting.active) m.state = 0;
        mk::logf("FAULT: a C++ exception reached the tick (out of memory?); the next tick goes on");
    }
}

// ---- start-up --------------------------------------------------------------------------------------------------------

bool initPaths() {
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&g_shared), &self))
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
    g_logPath = (g_pluginDir / L"vicelife_wallet.log").wstring();
    g_reqPath = (g_binDir / L"scripts" / L".data" / L"vicelife.json").wstring();
    g_journalPath = (g_pluginDir / L"vicelife_wallet.outcomes").wstring();
    return true;
}

// (1.1.4) The journal at start: read, this session begun (records an earlier session left pending become
// unknown_for_good), written, published after the mailbox.
void startJournal() {
    // (1.1.5) The lock first: held (no sharing) while this plugin runs. Taken: another game runs on this <bin>.
    if (g_lock != INVALID_HANDLE_VALUE) CloseHandle(g_lock);
    const std::wstring lockPath = g_journalPath + L".lock";
    // (1.1.5, delta review N1) Another program (an antivirus, a backup) may hold the file for a moment: up to 10 tries,
    // 100 ms apart, before the journal is called off for the session.
    DWORD e = 0;
    int tries = 0;
    for (;;) {
        ++tries;
        g_lock = CreateFileW(lockPath.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS,
                             FILE_ATTRIBUTE_NORMAL | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
        if (g_lock != INVALID_HANDLE_VALUE) break;
        e = GetLastError();
        if (tries >= 10 || (e != ERROR_SHARING_VIOLATION && e != ERROR_ACCESS_DENIED && e != ERROR_LOCK_VIOLATION)) break;
        Sleep(100);
    }
    if (g_lock != INVALID_HANDLE_VALUE && tries > 1)
        mk::logf("journal: the lock file was taken on try %d (error %lu before)", tries, static_cast<unsigned long>(e));
    if (g_lock == INVALID_HANDLE_VALUE) {
        mk::logf("journal: the lock file could not be taken in %d tr%s", tries, tries == 1 ? "y" : "ies");
        g_journalOff = true;
        g_journal = vlj::Journal{};
        g_sid = vlj::unix_ms_now();
        mk::logf("journal: OFF for this game: its lock file %s %s (error %lu); charges and refunds are refused (5, nothing "
                 "given to the game); balances and pings go on",
                 utf8(lockPath).c_str(),
                 e == ERROR_SHARING_VIOLATION ? "is held by another game running on this folder" : "could not be made",
                 static_cast<unsigned long>(e));
        publishExt();
        return;
    }
    g_journalOff = false;
    std::string text;
    const vlj::Source src = g_journal.load(g_journalPath, &text);
    g_journalLost = src == vlj::Source::LostTorn || src == vlj::Source::LostOtherFormat || src == vlj::Source::LostUnreadable;
    mk::logf("%s", text.c_str());
    for (int i = 0; i < g_journal.n_records(); ++i) {
        const vlj::Record& r = g_journal.record(i);
        if (r.outcome == vlj::kStillPending)
            mk::logf("journal: request #%u of session %llu (%s %lld) was still followed when that session ended without a "
                     "word (the game closed or crashed): it becomes unknown_for_good",
                     r.id, static_cast<unsigned long long>(r.sid), r.op == 1 ? "charge" : "refund",
                     static_cast<long long>(r.amount));
    }
    int settled = 0;
    g_sid = g_journal.begin_session(vlj::unix_ms_now(), &settled);
    mk::logf("journal: this session's id is %llu (%d earlier session(s) known, %d record(s); %d settled as unknown_for_good)",
             static_cast<unsigned long long>(g_sid), g_journal.n_sessions() - 1, g_journal.n_records(), settled);
    journalSave("the session begun");
}

// <bin>\scripts\lib\vicelife\wallet_addr.luau = "return <mailbox address>", written to a temporary file and renamed.
bool writeAddressFile(std::string* error) {
    const std::filesystem::path dir = g_binDir / L"scripts" / L"lib" / L"vicelife";
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);
    if (ec) {
        *error = "the folder could not be made: " + ec.message();
        return false;
    }
    const std::wstring target = (dir / L"wallet_addr.luau").wstring();
    const std::wstring tmp = (dir / (L"wallet_addr.luau.tmp." + std::to_wstring(GetCurrentProcessId()))).wstring();
    char text[64];
    const int n = snprintf(text, sizeof(text), "return %llu\n",
                           static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(&g_shared.mb)));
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

// ---- the log (money.cpp logs through this too) ------------------------------------------------------------------------

namespace mk {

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
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           fresh ? CREATE_ALWAYS : OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD wrote = 0;
    if (fresh) {
        static const char kNote[] = "(the log passed 256 KB and was started afresh)\n";
        WriteFile(h, kNote, static_cast<DWORD>(sizeof(kNote) - 1), &wrote, nullptr);
    }
    WriteFile(h, line, static_cast<DWORD>(n), &wrote, nullptr);
    CloseHandle(h);
}

}  // namespace mk

// ---- VISE entry points -----------------------------------------------------------------------------------------------

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    try {
        const vise::Host api(host);
        if (const auto st = api.check(); st != VISE_OK)
            return st;
        if (!initPaths())
            return VISE_ERR_INTERNAL;
        if (!api.has_capability("script_tick") || !api.has_natives()) {
            mk::logf("---- vicelife_wallet %s NOT started: this VISE does not offer script_tick and natives", kVersion);
            return VISE_ERR_NOT_SUPPORTED;
        }
        if (const auto st = vise::fill_info(info, "Vice Life Wallet", kVersion,
                                            "Vice Life (money method: Kerosene, KillianG gta6-mod-sdk, letilav0 VISE; MIT)");
            st != VISE_OK)
            return st;

        g_shared.mb = vlw::kMailboxInitial;
        std::memset(&g_shared.ext, 0, sizeof(g_shared.ext));
        g_tracker = vlw::RequestTracker{};
        g_waiting = Waiting{};
        g_lateId = 0;
        g_clock = vlw::TickClock{};
        g_firstLookFailLogged = false;
        g_changesOff = false;
        g_cur = Current{};
        g_sid = 0;
        g_journalLost = g_journalFailing = g_journalOff = false;
        g_haveStamp = false;
        g_settle = false;
        g_nextPoll = g_nextRefresh = 0;

        const auto address = static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(&g_shared.mb));
        mk::logf("---- vicelife_wallet %s started; bin %s; mailbox at %llu (0x%llX); requests from %s", kVersion,
                 utf8(g_binDir.wstring()).c_str(), address, address, utf8(g_reqPath).c_str());
#ifdef WALLET_FAKE_GAME
        mk::logf("TEST BUILD: the game is a stand-in (tests\\fake_game.cpp); never install this file");
#endif
        std::wstring folder = g_pluginDir.filename().wstring();
        mk::logf("money changes: the game's own transactions (refund: its add along the bank or cash path set, %s; charge: "
                 "its remove by guid, cash first); each request is answered when the game has applied it (up to %llu ms of "
                 "game time after the submit, then \"unknown\": 6 to a core that stamps \"at\", else no answer); a charge or "
                 "refund read more than %lld ms after its write is not started (the core waits %llu ms); an unknown outcome "
                 "is followed for up to %llu ms (money changes are off meanwhile, and back on only if it was applied in "
                 "full; refused changes are answered 7 to a core that stamps \"at\", else 2)",
                 vlw::kBankFullToCash ? "the bank first, cash when the bank is full" : "a full bank refuses",
                 static_cast<unsigned long long>(vlw::kConfirmMs), static_cast<long long>(vlw::kMaxStartAgeMs),
                 static_cast<unsigned long long>(vlw::kCoreTimeoutMs), static_cast<unsigned long long>(vlw::kFollowMs));
        if (_wcsicmp(folder.c_str(), L"plugins") != 0)
            mk::logf("note: this .asi is not in a folder named plugins (it is in %s); <bin> is taken as its parent folder",
                     utf8(folder).c_str());
        // (1.1.4) The outcome journal: read, this session begun, published after the mailbox; the write-ahead gate set.
        startJournal();
        mk::money::setSubmitGate(&submitGate);
        // The first look at the request file, here at start-up: before any tick has run (so before Luau can have sent a
        // request in this session) and before the mailbox's address is published. A failed read (a sharing violation
        // while the file is being replaced) is tried again a few times, then at the next looks on the tick.
        for (int i = 0; i < 10 && !g_tracker.started(); ++i) {
            if (i) Sleep(10);
            firstLook();
        }
        publishExt();  // (1.1.5) last_taken = the first look's baseline
        std::string error;
        if (writeAddressFile(&error))
            mk::logf("wrote scripts\\lib\\vicelife\\wallet_addr.luau (return %llu)", address);
        else
            mk::logf("FAULT: scripts\\lib\\vicelife\\wallet_addr.luau could not be written: %s (Luau cannot find the mailbox)",
                     error.c_str());

        g_api = host;
        if (const auto st = api.register_tick(on_tick, nullptr, &g_tick); st != VISE_OK) {
            mk::logf("FAULT: register_tick failed: %s", vise_status_name(st));
            g_api = nullptr;
            return st;
        }
        api.log(VISE_LOG_INFO, "[vicelife_wallet] started");
        return VISE_OK;
    } catch (...) {
        return VISE_ERR_INTERNAL;
    }
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    if (host != g_api || host == nullptr)
        return;
    vise::Host(host).unregister_tick(g_tick);
    // (1.1.4) A request still with the game, or still followed, when the game closes: its outcome will never be known
    // (the game's money after a restart comes from the save). The session is marked as ended cleanly.
    try {
        uint32_t id = 0;
        if (g_waiting.active) id = g_waiting.id;
        else if (mk::money::phase() == mk::money::Phase::Following) id = g_lateId;
        if (id) {
            const vlj::Record* r = g_journal.find(g_sid, id);
            journalRecord(id, 0, 0, 0, vlj::kUnknownForGood, r ? (r->result == vlj::kNoResult ? -1 : r->result) : -1,
                          vlj::kFlagClosedWhile, mk::money::seenSoFar(), "the game closed while a request was followed");
        }
        if (vlj::Session* s = g_journal.session(g_sid)) s->flags |= vlj::kSessEndedClean;
        journalSave("the session ended (VISE shut the plugin down)");
    } catch (...) {
        mk::logf("journal: a C++ exception at shutdown");
    }
    mk::money::setSubmitGate(nullptr);
    if (g_lock != INVALID_HANDLE_VALUE) {  // (1.1.5) the lock goes with the session
        CloseHandle(g_lock);
        g_lock = INVALID_HANDLE_VALUE;
    }
    volatile vlw::Mailbox& m = mailbox();
    m.state = 0;
    m.magic = 0;  // whoever still reads this address sees that the mailbox is gone
    g_shared.ext.magic = 0;
    mk::logf("stopped (VISE shut the plugin down)");
    g_api = nullptr;
}
