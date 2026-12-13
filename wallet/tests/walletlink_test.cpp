// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// walletlink_test: the parts of the Vice Life wallet that need no game.
//   1. the mailbox layout (offsets, size, the bytes a reader sees)
//   2. the request finder against hand-written samples (other keys before and after, nested tables, escaped quotes,
//      malformed JSON, bad ids, bad ops and amounts)
//   3. the id rule and what the plugin decides for each answer of the finder; the first look of a session (a request
//      already in the file at start is taken as handled and never run)
//   4. (1.1.0) the refund's "to" field; the money rules money.cpp applies to the game's numbers: the charge split, the
//      takes per stack, the add planner's places, and when a submitted transaction counts as applied
//   4b. (1.1.2) the "at" stamp and the request's age; the tick clock; the watches (each change confirmed by its own
//      effect, other changes meanwhile); the verdict and the answer poll() gives (6 only with "at"); the final outcome
//      word; whole runs tick by tick (stalls, same-frame income, a partial charge, a lost stack, a late landing)
//   4c. (1.1.4) the outcome journal: kills between its write steps, failing writes, a torn file, a full file, an
//      old-format file, two sessions with the same request ids; the request's "sid"; the mailbox extension's layout
//   5. when built with VISE's own storage.cpp (WALLETLINK_WITH_VISE_STORAGE): files written by vise.storage's real
//      serializer (ScriptStorage::set, the same code vise.storage.set runs), read back with the plugin's own file reader
// Writes only inside its own folder: <folder of this exe>\walletlink_test_data\.
#include "journal.h"
#include "walletlink.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <chrono>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <limits>
#include <string>
#include <string_view>

#ifdef WALLETLINK_WITH_VISE_STORAGE
#include "storage.hpp"  // VISE plugins/luau/src/storage.hpp
#endif

namespace {

int g_pass = 0, g_fail = 0;

void check(bool ok, int line) {
    if (ok) {
        ++g_pass;
    } else {
        ++g_fail;
        std::printf("  FAIL: the check at walletlink_test.cpp line %d\n", line);
    }
}
// No #cond here: MSVC mangles raw string literals when a macro argument holding them is turned into a string.
#define CHECK(cond) check((cond), __LINE__)

const char* findName(vlw::Find f) {
    switch (f) {
    case vlw::Find::NoRequest: return "NoRequest";
    case vlw::Find::NoValidId: return "NoValidId";
    case vlw::Find::Found: return "Found";
    }
    return "?";
}

// Runs the finder and prints one line about it.
vlw::Find run(const char* name, std::string_view json, vlw::Request* rq, std::string_view* raw = nullptr) {
    std::string_view r;
    const vlw::Find f = vlw::find_wallet_request(json, rq, &r);
    if (raw) *raw = r;
    std::printf("  %-44s -> %-9s", name, findName(f));
    if (f == vlw::Find::Found) {
        std::printf(" id %u, op %s", rq->id, vlw::op_name(rq->op));
        if (rq->has_amount) std::printf(", amount %lld", static_cast<long long>(rq->amount));
        if (!rq->problem.empty()) std::printf(", BAD: %s", rq->problem.c_str());
    }
    std::printf("\n");
    return f;
}

// A well-formed request with these fields.
bool good(const vlw::Request& rq, uint32_t id, vlw::Op op, int64_t amount) {
    return rq.problem.empty() && rq.id == id && rq.op == op && (op == vlw::Op::Ping || (rq.has_amount && rq.amount == amount));
}

void testMailbox() {
    std::printf("[mailbox layout]\n");
    static_assert(sizeof(vlw::Mailbox) == 64);
    static_assert(offsetof(vlw::Mailbox, magic) == 0 && offsetof(vlw::Mailbox, version) == 4);
    static_assert(offsetof(vlw::Mailbox, state) == 8 && offsetof(vlw::Mailbox, last_id) == 12);
    static_assert(offsetof(vlw::Mailbox, last_result) == 16 && offsetof(vlw::Mailbox, late) == 20);
    static_assert(offsetof(vlw::Mailbox, cash) == 24 && offsetof(vlw::Mailbox, bank) == 32);
    static_assert(offsetof(vlw::Mailbox, total) == 40 && offsetof(vlw::Mailbox, heartbeat) == 48);
    static_assert(offsetof(vlw::Mailbox, clock_ms) == 56);

    vlw::Mailbox m = vlw::kMailboxInitial;
    unsigned char b[64];
    std::memcpy(b, &m, 64);
    CHECK(std::memcmp(b, "VLW1", 4) == 0);  // magic 0x31574C56 little-endian
    CHECK(b[4] == 1 && b[5] == 0 && b[6] == 0 && b[7] == 0);  // version 1
    bool unknown = true;
    for (int i = 24; i < 48; ++i) unknown = unknown && b[i] == 0xFF;  // cash, bank, total = -1
    CHECK(unknown);
    CHECK(m.state == 0 && m.last_id == 0 && m.last_result == 0 && m.heartbeat == 0 && m.late == 0 && m.clock_ms == 0);

    m.state = 1;
    m.last_id = 0x01020304u;
    m.last_result = vlw::kResultNotEnoughMoney;
    m.cash = 20000;
    m.bank = 999999999;
    m.total = 0x0102030405060708LL;
    m.heartbeat = 0x1122334455667788ull;
    std::memcpy(b, &m, 64);
    CHECK(b[8] == 1);
    CHECK(b[12] == 0x04 && b[13] == 0x03 && b[14] == 0x02 && b[15] == 0x01);
    CHECK(b[16] == 1 && b[17] == 0);
    int64_t cash = 0, bank = 0, total = 0;
    uint64_t hb = 0;
    std::memcpy(&cash, b + 24, 8);
    std::memcpy(&bank, b + 32, 8);
    std::memcpy(&total, b + 40, 8);
    std::memcpy(&hb, b + 48, 8);
    CHECK(cash == 20000 && bank == 999999999 && total == 0x0102030405060708LL && hb == 0x1122334455667788ull);
    CHECK(b[40] == 0x08 && b[47] == 0x01);  // little-endian
    // (1.1.2) the late word at +20 and the tick clock at +56, as Luau reads them (readu32 / two readu32)
    m.late = vlw::late_word(7000, vlw::Late::Applied);
    m.clock_ms = 0x0000000A00000001ull;
    std::memcpy(b, &m, 64);
    uint32_t late = 0, clo = 0, chi = 0;
    std::memcpy(&late, b + 20, 4);
    std::memcpy(&clo, b + 56, 4);
    std::memcpy(&chi, b + 60, 4);
    CHECK(late == (7000u | 0x40000000u) && clo == 1 && chi == 0x0A);
    CHECK(std::strcmp(vlw::result_name(vlw::kResultUnknown), "outcome unknown") == 0 && vlw::kResultUnknown == 6);
    std::printf("  size %zu, magic bytes \"%.4s\", offsets 0/4/8/12/16/20/24/32/40/48/56 checked\n", sizeof(vlw::Mailbox),
                reinterpret_cast<const char*>(&vlw::kMailboxInitial.magic));
}

void testFinder() {
    std::printf("[request finder: samples]\n");
    vlw::Request rq;
    std::string_view raw;

    // What vise.storage writes: compact, keys sorted (std::map), other keys before and after, nested tables.
    CHECK(run("storage-style, keys around it",
              R"({"aaa":1,"cart":{"items":[{"name":"say \"hi\"","price":5},{"name":"x\\y","price":7.5}],"total":12.5},)"
              R"("wallet_req":{"amount":2500,"id":7,"op":"charge"},"zzz":"tail \"wallet_req\":{\"id\":99}"})",
              &rq, &raw) == vlw::Find::Found);
    CHECK(good(rq, 7, vlw::Op::Charge, 2500));
    CHECK(raw == R"({"amount":2500,"id":7,"op":"charge"})");

    CHECK(run("the key text inside a string value",
              R"({"note":"\"wallet_req\":{\"amount\":5,\"id\":99,\"op\":\"refund\"}","wallet_req":{"amount":1,"id":3,"op":"ping"}})",
              &rq) == vlw::Find::Found);
    CHECK(good(rq, 3, vlw::Op::Ping, 0));
    CHECK(run("only inside a string value", R"({"note":"{\"wallet_req\":{\"amount\":5,\"id\":99,\"op\":\"refund\"}}"})", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("nested, not top level", R"({"other":{"wallet_req":{"amount":5,"id":50,"op":"refund"}}})", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("in an array, not top level", R"({"list":[{"wallet_req":{"amount":5,"id":50,"op":"refund"}}]})", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("no wallet_req", R"({"a":1,"b":[1,2,{"c":null}],"d":true})", &rq) == vlw::Find::NoRequest);
    CHECK(run("empty object", "{}", &rq) == vlw::Find::NoRequest);
    CHECK(run("empty file", "", &rq) == vlw::Find::NoRequest);
    CHECK(run("whitespace only", " \r\n\t ", &rq) == vlw::Find::NoRequest);
    CHECK(run("top level is an array", R"([{"wallet_req":{"amount":5,"id":1,"op":"refund"}}])", &rq) == vlw::Find::NoRequest);

    CHECK(run("pretty-printed, CRLF, other key order",
              "{\r\n  \"wallet_req\" : {\r\n    \"op\" : \"refund\",\r\n    \"id\" : 12,\r\n    \"amount\" : 999\r\n  },\r\n"
              "  \"zz\" : [ ]\r\n}\r\n",
              &rq) == vlw::Find::Found);
    CHECK(good(rq, 12, vlw::Op::Refund, 999));
    CHECK(run("escaped key (wallet\\u005freq)", R"({"wallet\u005freq":{"amount":10,"id":4,"op":"charge"}})", &rq) ==
          vlw::Find::Found);
    CHECK(good(rq, 4, vlw::Op::Charge, 10));
    CHECK(run("escaped op (\\u0070ing)", R"({"wallet_req":{"id":5,"op":"\u0070ing"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 5, vlw::Op::Ping, 0));
    CHECK(run("duplicate wallet_req: the last counts",
              R"({"wallet_req":{"amount":1,"id":1,"op":"charge"},"x":0,"wallet_req":{"amount":2,"id":2,"op":"refund"}})",
              &rq) == vlw::Find::Found);
    CHECK(good(rq, 2, vlw::Op::Refund, 2));
    CHECK(run("duplicate id inside: the last counts", R"({"wallet_req":{"id":1,"op":"ping","id":9}})", &rq) == vlw::Find::Found);
    CHECK(rq.id == 9);
    CHECK(run("extra fields inside are ignored", R"({"wallet_req":{"amount":3,"id":6,"note":{"a":[1,"\""]},"op":"charge"}})",
              &rq) == vlw::Find::Found);
    CHECK(good(rq, 6, vlw::Op::Charge, 3));
    CHECK(run("surrogate pair and unicode in other strings",
              R"({"name":"\ud83d\ude00 caf\u00e9 \u4e2d","wallet_req":{"amount":8,"id":10,"op":"charge"}})", &rq) ==
          vlw::Find::Found);
    CHECK(good(rq, 10, vlw::Op::Charge, 8));
    CHECK(run("raw UTF-8 in other strings", "{\"name\":\"caf\xC3\xA9\",\"wallet_req\":{\"amount\":8,\"id\":11,\"op\":\"charge\"}}",
              &rq) == vlw::Find::Found);
    CHECK(run("string ending in an escaped backslash", R"({"p":"C:\\x\\","wallet_req":{"amount":1,"id":13,"op":"refund"}})",
              &rq) == vlw::Find::Found);
    CHECK(good(rq, 13, vlw::Op::Refund, 1));

    std::printf("[request finder: malformed JSON -> nothing is done]\n");
    CHECK(run("truncated", R"({"wallet_req":{"amount":1,"id":1,"op":"charge"})", &rq) == vlw::Find::NoRequest);
    CHECK(run("trailing comma", R"({"wallet_req":{"amount":1,"id":1,"op":"charge"},})", &rq) == vlw::Find::NoRequest);
    CHECK(run("text after the object", R"({"wallet_req":{"amount":1,"id":1,"op":"charge"}} x)", &rq) == vlw::Find::NoRequest);
    CHECK(run("two objects", R"({"a":1}{"wallet_req":{"amount":1,"id":1,"op":"charge"}})", &rq) == vlw::Find::NoRequest);
    CHECK(run("single quotes", R"({'wallet_req':{'amount':1,'id':1,'op':'charge'}})", &rq) == vlw::Find::NoRequest);
    CHECK(run("bad escape elsewhere", R"({"a":"\q","wallet_req":{"amount":1,"id":1,"op":"charge"}})", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("lone low surrogate elsewhere", R"({"a":"\udc00","wallet_req":{"amount":1,"id":1,"op":"charge"}})", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("raw newline inside a string", "{\"a\":\"x\ny\",\"wallet_req\":{\"amount\":1,\"id\":1,\"op\":\"charge\"}}", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("leading zero number elsewhere", R"({"a":01,"wallet_req":{"amount":1,"id":1,"op":"charge"}})", &rq) ==
          vlw::Find::NoRequest);
    CHECK(run("UTF-8 BOM (VISE's parser rejects it too)", "\xEF\xBB\xBF{\"wallet_req\":{\"amount\":1,\"id\":1,\"op\":\"ping\"}}",
              &rq) == vlw::Find::NoRequest);
    CHECK(run("NaN", R"({"a":NaN,"wallet_req":{"amount":1,"id":1,"op":"charge"}})", &rq) == vlw::Find::NoRequest);
    {
        std::string deep = "{\"wallet_req\":{\"amount\":1,\"id\":1,\"op\":\"charge\"},\"d\":";
        for (int i = 0; i < 100; ++i) deep += "[";
        for (int i = 0; i < 100; ++i) deep += "]";
        deep += "}";
        CHECK(run("nesting deeper than 64", deep, &rq) == vlw::Find::NoRequest);
    }

    std::printf("[request finder: ids -> a request without a usable id is not answered]\n");
    CHECK(run("not an object (string)", R"({"wallet_req":"charge 5"})", &rq) == vlw::Find::NoValidId);
    CHECK(run("not an object (array)", R"({"wallet_req":[1,"charge",5]})", &rq) == vlw::Find::NoValidId);
    CHECK(run("not an object (null)", R"({"wallet_req":null})", &rq) == vlw::Find::NoValidId);
    CHECK(run("no id", R"({"wallet_req":{"amount":5,"op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id 0", R"({"wallet_req":{"amount":5,"id":0,"op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id -3", R"({"wallet_req":{"amount":5,"id":-3,"op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id 1.5", R"({"wallet_req":{"amount":5,"id":1.5,"op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id 1e2", R"({"wallet_req":{"amount":5,"id":1e2,"op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id as a string", R"({"wallet_req":{"amount":5,"id":"7","op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id 4294967296", R"({"wallet_req":{"amount":5,"id":4294967296,"op":"charge"}})", &rq) == vlw::Find::NoValidId);
    CHECK(run("id 99999999999999999999999", R"({"wallet_req":{"id":99999999999999999999999,"op":"ping"}})", &rq) ==
          vlw::Find::NoValidId);
    CHECK(run("id 4294967295", R"({"wallet_req":{"id":4294967295,"op":"ping"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 4294967295u, vlw::Op::Ping, 0));

    std::printf("[request finder: ops and amounts -> answered with result 3]\n");
    CHECK(run("unknown op", R"({"wallet_req":{"amount":5,"id":20,"op":"steal"}})", &rq) == vlw::Find::Found);
    CHECK(rq.id == 20 && !rq.problem.empty());
    CHECK(run("op in capitals", R"({"wallet_req":{"amount":5,"id":21,"op":"CHARGE"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("no op", R"({"wallet_req":{"amount":5,"id":22}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("op not a string", R"({"wallet_req":{"amount":5,"id":23,"op":1}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge without amount", R"({"wallet_req":{"id":24,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge 0", R"({"wallet_req":{"amount":0,"id":25,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge -5", R"({"wallet_req":{"amount":-5,"id":26,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge 12.5", R"({"wallet_req":{"amount":12.5,"id":27,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge 1e3", R"({"wallet_req":{"amount":1e3,"id":28,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge \"5\"", R"({"wallet_req":{"amount":"5","id":29,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge 2000000001", R"({"wallet_req":{"amount":2000000001,"id":30,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("refund 99999999999999999999", R"({"wallet_req":{"amount":99999999999999999999,"id":31,"op":"refund"}})", &rq) ==
          vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("charge 2000000000 (the most)", R"({"wallet_req":{"amount":2000000000,"id":32,"op":"charge"}})", &rq) ==
          vlw::Find::Found);
    CHECK(good(rq, 32, vlw::Op::Charge, 2000000000));
    CHECK(run("refund 1 (the least)", R"({"wallet_req":{"amount":1,"id":33,"op":"refund"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 33, vlw::Op::Refund, 1));
    CHECK(run("ping with a junk amount", R"({"wallet_req":{"amount":"x","id":34,"op":"ping"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 34, vlw::Op::Ping, 0));

    std::printf("[request finder: a 1 MiB file]\n");
    {
        std::string big = "{\"blob\":\"";
        big.append(1000000, 'a');
        big += "\",\"list\":[";
        for (int i = 0; i < 2000; ++i) big += (i ? ",{\"k\":\"v\\\"\"}" : "{\"k\":\"v\\\"\"}");
        big += "],\"wallet_req\":{\"amount\":77,\"id\":40,\"op\":\"refund\"}}";
        const auto t0 = std::chrono::steady_clock::now();
        const vlw::Find f = vlw::find_wallet_request(big, &rq, nullptr);
        const auto us = std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - t0).count();
        std::printf("  %zu bytes -> %s id %u, op %s, amount %lld in %lld us\n", big.size(), findName(f), rq.id,
                    vlw::op_name(rq.op), static_cast<long long>(rq.amount), static_cast<long long>(us));
        CHECK(big.size() <= vlw::kMaxRequestFileBytes);
        CHECK(f == vlw::Find::Found && good(rq, 40, vlw::Op::Refund, 77));
    }
}

void testIdRule() {
    std::printf("[id rule]\n");
    CHECK(vlw::is_new_request(1, 0));
    CHECK(!vlw::is_new_request(0, 0));
    CHECK(!vlw::is_new_request(5, 5));
    CHECK(!vlw::is_new_request(4, 5));
    CHECK(vlw::is_new_request(6, 5));
    CHECK(vlw::is_new_request(4294967295u, 4294967294u));

    // A session as the plugin sees it: the last handled id starts at 0 and only goes up.
    struct Step {
        const char* json;
        vlw::Decision want;
    };
    const Step steps[] = {
        {R"({"wallet_req":{"id":1,"op":"ping"}})", vlw::Decision::Handle},
        {R"({"wallet_req":{"id":1,"op":"ping"}})", vlw::Decision::IgnoreOld},                 // the same id again
        {R"({"wallet_req":{"amount":5,"id":3,"op":"charge"}})", vlw::Decision::Handle},       // gaps are fine
        {R"({"wallet_req":{"amount":5,"id":2,"op":"charge"}})", vlw::Decision::IgnoreOld},    // lower than the last
        {R"({"wallet_req":{"amount":5,"id":4,"op":"nope"}})", vlw::Decision::Handle},         // handled: answered with 3
        {R"({"wallet_req":{"amount":5,"id":0,"op":"charge"}})", vlw::Decision::IgnoreNoId},
        {R"({"other":1})", vlw::Decision::Nothing},
        {R"({"wallet_req":{"amount":5,"id":4,)", vlw::Decision::Nothing},                     // malformed
        {R"({"wallet_req":{"amount":9,"id":10,"op":"refund"}})", vlw::Decision::Handle},
    };
    uint32_t last = 0;
    int i = 0;
    for (const Step& s : steps) {
        vlw::Request rq;
        const vlw::Find f = vlw::find_wallet_request(s.json, &rq, nullptr);
        const vlw::Decision d = vlw::decide(f, rq, last);
        static const char* const kNames[] = {"Nothing", "IgnoreNoId", "IgnoreOld", "Handle"};
        std::printf("  step %d: last handled %u, %s -> %s%s\n", ++i, last, findName(f), kNames[static_cast<int>(d)],
                    d == s.want ? "" : "   <-- unexpected");
        CHECK(d == s.want);
        if (d == vlw::Decision::Handle) last = rq.id;
    }
    CHECK(last == 10);
}

const char* decisionName(vlw::Decision d) {
    static const char* const kNames[] = {"Nothing", "IgnoreNoId", "IgnoreOld", "Handle"};
    return kNames[static_cast<int>(d)];
}

// One later read through the tracker, printed.
vlw::Decision step(vlw::RequestTracker& t, const char* name, std::string_view json, vlw::Request* rq) {
    const uint32_t before = t.last_handled();
    const vlw::Decision d = t.next(json, rq, nullptr);
    std::printf("    %-46s last handled %u -> %-10s (now %u)\n", name, before, decisionName(d), t.last_handled());
    return d;
}

void testFirstLook() {
    std::printf("[first look: a request already in the file at start is never run]\n");
    vlw::Request rq;
    const char* kOld = R"({"other":{"x":[1,2]},"wallet_req":{"amount":100,"id":7,"op":"refund"}})";
    {
        std::printf("  file holds refund #7 from an earlier session:\n");
        vlw::RequestTracker t;
        CHECK(t.first_look(vlw::ReadStatus::Ok, kOld));
        std::printf("    first look -> taken as handled: %u, last handled %u\n", t.baseline_id(), t.last_handled());
        CHECK(t.started() && t.baseline_id() == 7 && t.last_handled() == 7 && t.first_find() == vlw::Find::Found);
        CHECK(step(t, "the same file again", kOld, &rq) == vlw::Decision::Nothing);
        CHECK(step(t, "another key changed, same #7",
                   R"({"other":{"x":[1,2,3]},"wallet_req":{"amount":100,"id":7,"op":"refund"}})", &rq) ==
              vlw::Decision::Nothing);
        CHECK(step(t, "#7 again with another amount", R"({"wallet_req":{"amount":5,"id":7,"op":"refund"}})", &rq) ==
              vlw::Decision::IgnoreOld);
        CHECK(step(t, "#6", R"({"wallet_req":{"amount":5,"id":6,"op":"charge"}})", &rq) == vlw::Decision::IgnoreOld);
        CHECK(step(t, "#8 (new in this session)", R"({"wallet_req":{"amount":5,"id":8,"op":"charge"}})", &rq) ==
              vlw::Decision::Handle);
        CHECK(rq.id == 8 && rq.op == vlw::Op::Charge && t.last_handled() == 8);
        CHECK(step(t, "#8 again", R"({"wallet_req":{"amount":5,"id":8,"op":"charge"}})", &rq) == vlw::Decision::Nothing);
    }
    {
        std::printf("  no request file at start:\n");
        vlw::RequestTracker t;
        CHECK(t.first_look(vlw::ReadStatus::Missing, ""));
        CHECK(t.started() && t.baseline_id() == 0 && t.last_handled() == 0);
        CHECK(step(t, "#1 (the file appears later)", R"({"wallet_req":{"id":1,"op":"ping"}})", &rq) == vlw::Decision::Handle);
    }
    {
        std::printf("  file without wallet_req at start:\n");
        vlw::RequestTracker t;
        CHECK(t.first_look(vlw::ReadStatus::Ok, R"({"other":1})"));
        CHECK(t.baseline_id() == 0 && t.last_handled() == 0);
        CHECK(step(t, "#1", R"({"other":1,"wallet_req":{"amount":3,"id":1,"op":"refund"}})", &rq) == vlw::Decision::Handle);
    }
    {
        std::printf("  read failed at the first look (sharing violation), then the file:\n");
        vlw::RequestTracker t;
        CHECK(!t.first_look(vlw::ReadStatus::Failed, ""));
        CHECK(!t.started());
        CHECK(step(t, "#9 before the first look is done", R"({"wallet_req":{"id":9,"op":"ping"}})", &rq) ==
              vlw::Decision::Nothing);
        CHECK(t.first_look(vlw::ReadStatus::Ok, R"({"wallet_req":{"amount":40,"id":9,"op":"charge"}})"));
        CHECK(t.started() && t.baseline_id() == 9 && t.last_handled() == 9);
        CHECK(step(t, "#9 again", R"({"wallet_req":{"amount":40,"id":9,"op":"charge"}})", &rq) == vlw::Decision::Nothing);
        CHECK(step(t, "#10", R"({"wallet_req":{"amount":40,"id":10,"op":"charge"}})", &rq) == vlw::Decision::Handle);
        CHECK(t.first_look(vlw::ReadStatus::Ok, R"({"wallet_req":{"id":99,"op":"ping"}})"));  // a second first look changes nothing
        CHECK(t.baseline_id() == 9 && t.last_handled() == 10);
    }
    {
        std::printf("  a bad request (unknown op) left at start still counts:\n");
        vlw::RequestTracker t;
        CHECK(t.first_look(vlw::ReadStatus::Ok, R"({"wallet_req":{"amount":1,"id":5,"op":"steal"}})"));
        CHECK(t.baseline_id() == 5 && t.last_handled() == 5);
    }
    {
        std::printf("  wallet_req without a usable id at start:\n");
        vlw::RequestTracker t;
        const char* kNoId = R"({"wallet_req":{"amount":1,"id":0,"op":"charge"}})";
        CHECK(t.first_look(vlw::ReadStatus::Ok, kNoId));
        CHECK(t.baseline_id() == 0 && t.last_handled() == 0 && t.first_find() == vlw::Find::NoValidId);
        CHECK(step(t, "the same again", kNoId, &rq) == vlw::Decision::Nothing);
        CHECK(step(t, "#1", R"({"wallet_req":{"amount":1,"id":1,"op":"charge"}})", &rq) == vlw::Decision::Handle);
    }
    {
        std::printf("  malformed file or a file over 1 MiB at start count as no wallet_req:\n");
        vlw::RequestTracker t1, t2;
        CHECK(t1.first_look(vlw::ReadStatus::Ok, R"({"wallet_req":{"amount":1,"id":4,"op":"charge"})"));
        CHECK(t1.baseline_id() == 0 && t1.last_handled() == 0);
        CHECK(t2.first_look(vlw::ReadStatus::TooBig, ""));
        CHECK(t2.baseline_id() == 0 && t2.last_handled() == 0);
    }
}

std::filesystem::path testDir() {
    wchar_t path[MAX_PATH * 4] = {};
    GetModuleFileNameW(nullptr, path, static_cast<DWORD>(std::size(path)));
    return std::filesystem::path(path).parent_path() / L"walletlink_test_data";
}

void testFileReader() {
    std::printf("[file reader]\n");
    const std::filesystem::path dir = testDir();
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);
    std::string text;
    const std::wstring missing = (dir / L"does_not_exist.json").wstring();
    CHECK(vlw::read_file_bounded(missing.c_str(), 1024, &text) == vlw::ReadStatus::Missing);
    const std::wstring missingDir = (dir / L"no_dir" / L"x.json").wstring();
    CHECK(vlw::read_file_bounded(missingDir.c_str(), 1024, &text) == vlw::ReadStatus::Missing);

    const std::wstring small = (dir / L"small.json").wstring();
    const char kSmall[] = R"({"wallet_req":{"id":1,"op":"ping"}})";
    HANDLE h = CreateFileW(small.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    CHECK(h != INVALID_HANDLE_VALUE);
    if (h != INVALID_HANDLE_VALUE) {
        DWORD w = 0;
        WriteFile(h, kSmall, static_cast<DWORD>(sizeof(kSmall) - 1), &w, nullptr);
        CloseHandle(h);
    }
    CHECK(vlw::read_file_bounded(small.c_str(), 1024, &text) == vlw::ReadStatus::Ok && text == kSmall);
    CHECK(vlw::read_file_bounded(small.c_str(), 10, &text) == vlw::ReadStatus::TooBig && text.empty());
    std::printf("  missing file, missing folder, small file, over the size limit: checked\n");
}

// (1.1.0) A refund's "to" field.
void testTo() {
    std::printf("[request finder: the refund's \"to\" field (1.1.0)]\n");
    vlw::Request rq;
    CHECK(std::strcmp(vlw::target_name(vlw::Target::Bank), "bank") == 0 && std::strcmp(vlw::target_name(vlw::Target::Cash), "cash") == 0);

    // Requests as 1.0.x wrote them stay valid: a refund without "to" goes to the bank.
    CHECK(run("refund without to (1.0.x): the bank", R"({"wallet_req":{"amount":1000,"id":50,"op":"refund"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 50, vlw::Op::Refund, 1000) && !rq.has_to && rq.to == vlw::Target::Bank);
    CHECK(run("charge without to (1.0.x)", R"({"wallet_req":{"amount":5000,"id":51,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 51, vlw::Op::Charge, 5000) && !rq.has_to);
    CHECK(run("ping without to (1.0.x)", R"({"wallet_req":{"id":52,"op":"ping"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 52, vlw::Op::Ping, 0));

    CHECK(run("refund to cash", R"({"wallet_req":{"amount":1000,"id":53,"op":"refund","to":"cash"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 53, vlw::Op::Refund, 1000) && rq.has_to && rq.to == vlw::Target::Cash);
    CHECK(run("refund to bank", R"({"wallet_req":{"amount":1000,"id":54,"op":"refund","to":"bank"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 54, vlw::Op::Refund, 1000) && rq.has_to && rq.to == vlw::Target::Bank);
    // vise.storage sorts the keys: "to" may come before or after the others.
    CHECK(run("to first, op last", R"({"wallet_req":{"to":"cash","amount":7,"id":55,"op":"refund"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 55, vlw::Op::Refund, 7) && rq.to == vlw::Target::Cash);
    CHECK(run("to escaped (\\u0063ash)", R"({"wallet_req":{"amount":7,"id":56,"op":"refund","to":"cash"}})", &rq) ==
          vlw::Find::Found);
    CHECK(good(rq, 56, vlw::Op::Refund, 7) && rq.to == vlw::Target::Cash);
    CHECK(run("duplicate to: the last counts", R"({"wallet_req":{"amount":7,"id":57,"op":"refund","to":"bank","to":"cash"}})", &rq) ==
          vlw::Find::Found);
    CHECK(good(rq, 57, vlw::Op::Refund, 7) && rq.to == vlw::Target::Cash);

    std::printf("[request finder: bad \"to\" -> answered with result 3]\n");
    CHECK(run("to stash", R"({"wallet_req":{"amount":7,"id":60,"op":"refund","to":"stash"}})", &rq) == vlw::Find::Found);
    CHECK(rq.id == 60 && !rq.problem.empty());
    CHECK(run("to in capitals", R"({"wallet_req":{"amount":7,"id":61,"op":"refund","to":"CASH"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("to empty", R"({"wallet_req":{"amount":7,"id":62,"op":"refund","to":""}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("to a number", R"({"wallet_req":{"amount":7,"id":63,"op":"refund","to":1}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("to null", R"({"wallet_req":{"amount":7,"id":64,"op":"refund","to":null}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("to a table", R"({"wallet_req":{"amount":7,"id":65,"op":"refund","to":{"x":"cash"}}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    // A charge always takes cash first, then the bank: "to" on a charge is a mistake, not silently ignored.
    CHECK(run("charge with to", R"({"wallet_req":{"amount":7,"id":66,"op":"charge","to":"cash"}})", &rq) == vlw::Find::Found);
    CHECK(rq.id == 66 && !rq.problem.empty());
    // A ping has nothing to send anywhere: "to" is ignored there, like a junk amount.
    CHECK(run("ping with to", R"({"wallet_req":{"id":67,"op":"ping","to":"stash"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 67, vlw::Op::Ping, 0));
    // A bad amount is reported before a bad "to" (one problem per answer).
    CHECK(run("bad amount and bad to", R"({"wallet_req":{"amount":0,"id":68,"op":"refund","to":"x"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty() && rq.problem.find("amount") != std::string::npos);
}

// (1.1.0) The money rules.
void testMoneyRules() {
    std::printf("[money rules: the charge split, cash first (1.1.0)]\n");
    vlw::Split s;
    CHECK(vlw::split_charge(5000, 7202, 0, &s) && s.from_cash == 5000 && s.from_bank == 0);
    CHECK(vlw::split_charge(38000, 7202, 1000000, &s) && s.from_cash == 7202 && s.from_bank == 30798);
    CHECK(vlw::split_charge(5000, 0, 5000, &s) && s.from_cash == 0 && s.from_bank == 5000);
    CHECK(vlw::split_charge(5000, 5000, 0, &s) && s.from_cash == 5000 && s.from_bank == 0);  // all the cash may go
    CHECK(vlw::split_charge(10000, 5000, 5000, &s) && s.from_cash == 5000 && s.from_bank == 5000);
    CHECK(!vlw::split_charge(10001, 5000, 5000, &s) && s.from_cash == 0 && s.from_bank == 0);
    CHECK(!vlw::split_charge(1, 0, 0, &s));
    CHECK(!vlw::split_charge(0, 10, 10, &s) && !vlw::split_charge(-5, 10, 10, &s));
    CHECK(!vlw::split_charge(5, -1, 10, &s) && !vlw::split_charge(5, 10, -1, &s));
    CHECK(vlw::split_charge(vlw::kMaxAmount, 1000000000000LL, 0, &s) && s.from_cash == vlw::kMaxAmount);
    // The user's charge #3004 ($2.5M at Delights) against cash 1,800 and a bank of 5,000,867.
    CHECK(vlw::split_charge(2500000, 1800, 5000867, &s) && s.from_cash == 1800 && s.from_bank == 2498200);
    std::printf("  covered, cash only, bank only, all of the cash, short by $1, $0, bad numbers: checked\n");

    std::printf("[money rules: the takes per stack (1.1.0)]\n");
    {
        int64_t take[4] = {9, 9, 9, 9};
        const int64_t q1[1] = {5000};
        CHECK(vlw::plan_takes(q1, 1, 5000, take) && take[0] == 5000);  // the whole stack (the game deletes it)
        CHECK(vlw::plan_takes(q1, 1, 1000, take) && take[0] == 1000);
        CHECK(!vlw::plan_takes(q1, 1, 5001, take) && take[0] == 0);
        CHECK(vlw::plan_takes(q1, 1, 0, take) && take[0] == 0);
        CHECK(!vlw::plan_takes(q1, 1, -1, take));
        const int64_t q3[3] = {100, 0, 250};
        CHECK(vlw::plan_takes(q3, 3, 300, take) && take[0] == 100 && take[1] == 0 && take[2] == 200);
        CHECK(vlw::plan_takes(q3, 3, 350, take) && take[0] == 100 && take[1] == 0 && take[2] == 250);
        CHECK(!vlw::plan_takes(q3, 3, 351, take) && take[0] == 0 && take[1] == 0 && take[2] == 0);
        CHECK(vlw::plan_takes(q3, 3, 50, take) && take[0] == 50 && take[1] == 0 && take[2] == 0);
        const int64_t qbad[2] = {100, -1};
        CHECK(!vlw::plan_takes(qbad, 2, 50, take) && take[0] == 0 && take[1] == 0);
        CHECK(vlw::plan_takes(nullptr, 0, 0, take));
        CHECK(!vlw::plan_takes(nullptr, 0, 1, take));
        // Two bank stacks as the user's bank was at 21:52: 5,000,867 in one, 1,800 in the other set.
        const int64_t qb[2] = {5000867, 1800};
        CHECK(vlw::plan_takes(qb, 2, 2498200, take) && take[0] == 2498200 && take[1] == 0);
        CHECK(vlw::plan_takes(qb, 2, 5002000, take) && take[0] == 5000867 && take[1] == 1133);
        std::printf("  whole stack, part of a stack, several stacks in order, empty stacks, short, bad numbers: checked\n");
    }

    std::printf("[money rules: the add planner's places (1.1.0)]\n");
    {
        CHECK(vlw::kPlacementBytes == 0x38);
        unsigned char b[2 * vlw::kPlacementBytes] = {};
        const uint64_t lo = 0x1122334455667788ull, hi = 0x99AABBCCDDEEFF01ull;
        const int64_t qty = 1000;
        const uint32_t slot = 0x81CC2559u;  // the bank slot of our own earlier $1 deposit test (run 931)
        std::memcpy(b + 0x00, &lo, 8);
        std::memcpy(b + 0x08, &hi, 8);
        std::memset(b + 0x10, 0xEE, 0x10);  // what lies between is not read
        std::memcpy(b + 0x20, &qty, 8);
        std::memset(b + 0x28, 0xEE, 8);
        std::memcpy(b + 0x30, &slot, 4);
        std::memset(b + 0x34, 0xEE, 4);
        const vlw::Placement p = vlw::placement_from_bytes(b);
        CHECK(p.parent_lo == lo && p.parent_hi == hi && p.qty == 1000 && p.slot == slot);
        CHECK(vlw::placement_usable(p));
        vlw::Placement q = p;
        q.slot = 0;
        CHECK(!vlw::placement_usable(q));
        q = p;
        q.parent_lo = 0;
        CHECK(!vlw::placement_usable(q));
        q = p;
        q.parent_hi = 0;
        CHECK(!vlw::placement_usable(q));
        q = p;
        q.qty = 0;
        CHECK(!vlw::placement_usable(q));
        q.qty = -5;
        CHECK(!vlw::placement_usable(q));

        int usable = -1;
        CHECK(vlw::placements_room(nullptr, 0, &usable) == 0 && usable == 0);
        vlw::Placement list[4] = {p, p, p, p};
        list[1].qty = 500;
        list[2].slot = 0;  // not usable: not counted
        list[3].qty = 250;
        CHECK(vlw::placements_room(list, 4, &usable) == 1750 && usable == 3);
        CHECK(vlw::placements_room(list, 4, nullptr) == 1750);
        list[0].qty = vlw::kMaxAmount;
        list[1].qty = vlw::kMaxAmount;
        CHECK(vlw::placements_room(list, 4, &usable) == vlw::kMaxAmount + 1 && usable == 3);  // capped, never overflows
        list[0].qty = INT64_MAX;
        list[1].qty = INT64_MAX;
        CHECK(vlw::placements_room(list, 4, &usable) == vlw::kMaxAmount + 1);
        std::printf("  the 0x38-byte layout, the game's filter, the room of several places, the cap: checked\n");
    }

    std::printf("[money rules: every answer lands inside the core's 10 s wait (1.1.1, on the tick clock in 1.1.2)]\n");
    {
        // The core (money.luau): TIMEOUT = 10.0 s of its U.clock (the sum of the ticks' dt) from its write of the request.
        CHECK(vlw::kCoreTimeoutMs == 10000);
        CHECK(vlw::kConfirmMs == 6000 && vlw::kMaxStartAgeMs == 2000 && vlw::kSlowConfirmMs == 2000);
        CHECK(vlw::kAtAheadMs == 1000 && vlw::kAnswerMarginMs == 1500 && vlw::kFollowMs == 120000 && vlw::kMaxTickDt == 0.25);
        CHECK(!vlw::request_too_old(0) && !vlw::request_too_old(150) && !vlw::request_too_old(2000));
        CHECK(vlw::request_too_old(2001) && vlw::request_too_old(9000));
        CHECK(!vlw::request_too_old(-5000));  // a last-write time ahead of the clock
        // Every read age the plugin starts on, with the full confirm wait and a 100 ms frame to notice it is over:
        // the answer is in the mailbox at least kAnswerMarginMs before the core gives up.
        bool inside = true;
        uint64_t worst = 0;
        for (int64_t age = 0; age <= 12000; age += 50) {
            if (vlw::request_too_old(age)) continue;  // answered at once with result 4, nothing started
            const uint64_t answeredAt = static_cast<uint64_t>(age) + vlw::kConfirmMs + 100;
            if (answeredAt > worst) worst = answeredAt;
            if (answeredAt + vlw::kAnswerMarginMs > vlw::kCoreTimeoutMs) inside = false;
        }
        CHECK(inside && worst == 8100);
        // The plugin looks at the file every 100 ms: a normal read age (up to about 250 ms with a slow frame) starts.
        CHECK(!vlw::request_too_old(100 + 150));
        std::printf("  started when read within %lld ms of the write; worst answer %llu ms after the write (core: %llu ms): checked\n",
                    static_cast<long long>(vlw::kMaxStartAgeMs), static_cast<unsigned long long>(worst),
                    static_cast<unsigned long long>(vlw::kCoreTimeoutMs));
    }
    std::printf("[money rules: the bank-full rule (1.1.2, the user's word: the bank first, cash when the bank is full)]\n");
    CHECK(vlw::kBankFullToCash);
}

// (1.1.2) The request's "at" stamp.
void testAt() {
    std::printf("[request finder: the \"at\" stamp (1.1.2)]\n");
    vlw::Request rq;
    CHECK(run("charge with at", R"({"wallet_req":{"amount":1500,"at":123456,"id":70,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 70, vlw::Op::Charge, 1500) && rq.has_at && rq.at == 123456);
    CHECK(run("refund with at and to", R"({"wallet_req":{"amount":1000,"at":0,"id":71,"op":"refund","to":"cash"}})", &rq) ==
          vlw::Find::Found);
    CHECK(good(rq, 71, vlw::Op::Refund, 1000) && rq.has_at && rq.at == 0 && rq.to == vlw::Target::Cash);
    CHECK(run("at 2^53", R"({"wallet_req":{"amount":1,"at":9007199254740992,"id":72,"op":"refund"}})", &rq) == vlw::Find::Found);
    CHECK(rq.problem.empty() && rq.has_at && rq.at == 9007199254740992ull);
    CHECK(run("no at (current core)", R"({"wallet_req":{"amount":1,"id":73,"op":"refund"}})", &rq) == vlw::Find::Found);
    CHECK(rq.problem.empty() && !rq.has_at && rq.at == 0);
    CHECK(run("duplicate at: the last counts", R"({"wallet_req":{"amount":1,"at":5,"at":9,"id":74,"op":"charge"}})", &rq) ==
          vlw::Find::Found);
    CHECK(rq.problem.empty() && rq.at == 9);
    std::printf("[request finder: bad \"at\" -> answered with result 3]\n");
    CHECK(run("at negative", R"({"wallet_req":{"amount":1,"at":-1,"id":75,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(rq.id == 75 && !rq.problem.empty() && !rq.has_at);
    CHECK(run("at above 2^53", R"({"wallet_req":{"amount":1,"at":9007199254740993,"id":76,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty() && !rq.has_at);
    CHECK(run("at 12.5", R"({"wallet_req":{"amount":1,"at":12.5,"id":77,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("at 1e3", R"({"wallet_req":{"amount":1,"at":1e3,"id":78,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    CHECK(run("at a string", R"({"wallet_req":{"amount":1,"at":"5","id":79,"op":"charge"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty() && rq.problem.find("at") != std::string::npos);
    CHECK(run("at null", R"({"wallet_req":{"amount":1,"at":null,"id":80,"op":"refund"}})", &rq) == vlw::Find::Found);
    CHECK(!rq.problem.empty());
    // A ping's "at" is not looked at (a ping changes nothing, so its age does not matter).
    CHECK(run("ping with a bad at", R"({"wallet_req":{"at":"x","id":81,"op":"ping"}})", &rq) == vlw::Find::Found);
    CHECK(good(rq, 81, vlw::Op::Ping, 0) && !rq.has_at);
    // One problem per answer: a bad "to" is reported before a bad "at".
    CHECK(run("bad to and bad at", R"({"wallet_req":{"amount":1,"at":-1,"id":82,"op":"refund","to":"x"}})", &rq) == vlw::Find::Found);
    CHECK(rq.problem.find("to ") == 0);

    std::printf("[the request's age: \"at\" on the tick clock, else the file time (1.1.2)]\n");
    CHECK(vlw::request_age_ms(true, 1000, 1150, 99999) == 150);   // "at" wins over a stalled file time
    CHECK(vlw::request_age_ms(true, 1000, 1000, 0) == 0);
    CHECK(vlw::request_age_ms(true, 1200, 1000, 0) == 0);         // ahead: counts 0 (request_at_ahead decides)
    CHECK(vlw::request_age_ms(true, 1000, 3001, 0) == 2001 && vlw::request_too_old(vlw::request_age_ms(true, 1000, 3001, 0)));
    CHECK(!vlw::request_too_old(vlw::request_age_ms(true, 1000, 3000, 0)));
    CHECK(vlw::request_age_ms(false, 0, 5000, 180) == 180);       // no "at": the file time (1.1.1)
    CHECK(vlw::request_age_ms(false, 0, 5000, -40) == 0);         // a clock set back
    CHECK(!vlw::request_at_ahead(false, 999999, 0));
    CHECK(!vlw::request_at_ahead(true, 1000, 1000) && !vlw::request_at_ahead(true, 2000, 1000));
    CHECK(vlw::request_at_ahead(true, 2001, 1000));
    CHECK(vlw::request_at_ahead(true, 50000, 0));  // a stamp from another session (the plugin started again at 0)
    std::printf("  \"at\" parsed (0 to 2^53, whole), bad stamps refused, the age on the tick clock, a stamp ahead: checked\n");
}

// (1.1.2) The tick clock, the watches, the verdict, the answer and the final outcome: what poll() and follow() decide,
// as pure functions, and a few whole runs of them tick by tick.
struct SimResult {
    vlw::Verdict verdict = vlw::Verdict::Waiting;
    uint64_t at_ms = 0;   // the tick clock when the verdict came, from the submit
    int ticks = 0;
};

// One operation watched tick by tick. `numbers(tick, watch)` gives each watch's number at that tick (found = false: a
// stack gone). Stops at the first verdict that is not Waiting.
template <class Numbers>
SimResult simulate(vlw::StepWatch* w, int n, bool partial, double dt, int max_ticks, Numbers numbers) {
    vlw::TickClock clock;
    const uint64_t start = clock.ms;
    SimResult r;
    for (int t = 1; t <= max_ticks; ++t) {
        clock.add(dt);
        int landed = 0, lost = 0;
        for (int i = 0; i < n; ++i) {
            if (!w[i].landed && !w[i].lost) {
                bool found = true;
                const int64_t now = numbers(t, i, &found);
                vlw::step_observe(&w[i], found, now);
            }
            landed += w[i].landed ? 1 : 0;
            lost += w[i].lost ? 1 : 0;
        }
        const vlw::Verdict v = vlw::confirm_verdict(n, landed, lost, partial, clock.ms - start, vlw::kConfirmMs);
        r.ticks = t;
        r.at_ms = clock.ms - start;
        if (v != vlw::Verdict::Waiting) {
            r.verdict = v;
            return r;
        }
    }
    return r;
}

void testConfirm() {
    std::printf("[the tick clock (1.1.2): the sum of the ticks' dt, each at most 0.25 s, as VISE gives Luau]\n");
    {
        vlw::TickClock c;
        for (int i = 0; i < 60; ++i) c.add(1.0 / 60.0);
        CHECK(c.ms == 1000 || c.ms == 999);  // a second of 60 fps frames (the carry keeps the fractions)
        vlw::TickClock d;
        d.add(0.0166);
        d.add(0.0166);
        d.add(0.0166);
        CHECK(d.ms == 49);  // 49.8 ms: the 0.8 waits in the carry
        d.add(0.0003);
        CHECK(d.ms == 50);
        vlw::TickClock s;
        s.add(30.0);  // a 30 s stall (pause menu, loading): one tick of 0.25 s, as on the core's U.clock
        CHECK(s.ms == 250);
        s.add(-1.0);
        s.add(std::numeric_limits<double>::quiet_NaN());
        s.add(std::numeric_limits<double>::infinity());
        CHECK(s.ms == 500);  // below 0 and NaN count 0; infinity counts 0.25 s
        vlw::TickClock big;
        for (int i = 0; i < 100000; ++i) big.add(0.25);
        CHECK(big.ms == 25000000);
        std::printf("  60 fps frames, fractions carried, a 30 s stall counts 250 ms, NaN / below 0 / infinity: checked\n");
    }

    std::printf("[the watches (1.1.2): each change confirmed by its own effect]\n");
    {
        using S = vlw::Step;
        // A partial take: a stack of 400000, take 500.
        vlw::StepWatch w = vlw::step_watch(400000, -500);
        CHECK(vlw::step_observe(&w, true, 400000) == S::NotYet && !w.landed);
        CHECK(vlw::step_observe(&w, true, 399500) == S::Landed && w.landed && w.last == 399500);
        CHECK(vlw::step_observe(&w, true, 1) == S::Landed);  // stays landed: nothing more is looked at
        // A whole stack: the game deletes the emptied stack.
        w = vlw::step_watch(1800, -1800);
        CHECK(vlw::step_observe(&w, false, 0) == S::Landed && w.landed);
        // ... or keeps it at 0.
        w = vlw::step_watch(1800, -1800);
        CHECK(vlw::step_observe(&w, true, 0) == S::Landed);
        // A partial take whose stack is gone: lost.
        w = vlw::step_watch(1000, -400);
        CHECK(vlw::step_observe(&w, false, 0) == S::Lost && w.lost && !w.landed);
        CHECK(vlw::step_observe(&w, true, 600) == S::Lost);  // stays lost
        // Changed by something else in another frame (a pickup of 250), then ours lands: confirmed.
        w = vlw::step_watch(1000, -400);
        CHECK(vlw::step_observe(&w, true, 1250) == S::Other && w.others == 1 && w.last == 1250);
        CHECK(vlw::step_observe(&w, true, 850) == S::Landed);
        // A stack emptied by something else first, so its last quantity is the take: gone counts as ours.
        w = vlw::step_watch(1000, -400);
        CHECK(vlw::step_observe(&w, true, 400) == S::Other);
        CHECK(vlw::step_observe(&w, false, 0) == S::Landed);
        // A refund along a set: +1000 from 0 (run 1159, #7000 and #8000).
        w = vlw::step_watch(0, 1000);
        CHECK(vlw::step_observe(&w, true, 0) == S::NotYet);
        CHECK(vlw::step_observe(&w, true, 1000) == S::Landed);
        // Another mod's income of 300 in one frame, the refund in the next.
        w = vlw::step_watch(500, 1000);
        CHECK(vlw::step_observe(&w, true, 800) == S::Other);
        CHECK(vlw::step_observe(&w, true, 1800) == S::Landed);
        // Both in the same frame (1300 instead of 1000): never lands.
        w = vlw::step_watch(500, 1000);
        CHECK(vlw::step_observe(&w, true, 1800) == S::Other);
        CHECK(vlw::step_observe(&w, true, 1800) == S::NotYet && !w.landed);
        CHECK(std::strcmp(vlw::step_name(S::Landed), "landed") == 0 && std::strcmp(vlw::step_name(S::Other), "moved by something else") == 0);
        std::printf("  partial take, whole stack deleted or kept, lost stack, other changes before ours, same-frame changes: checked\n");
    }

    std::printf("[the verdict and the answer (1.1.2): what poll() decides]\n");
    {
        using V = vlw::Verdict;
        CHECK(vlw::confirm_verdict(2, 2, 0, false, 15, 6000) == V::Confirmed);
        CHECK(vlw::confirm_verdict(2, 1, 0, false, 15, 6000) == V::Waiting);
        CHECK(vlw::confirm_verdict(2, 1, 0, false, 6000, 6000) == V::Unknown);  // the wait is over
        CHECK(vlw::confirm_verdict(2, 0, 0, false, 5999, 6000) == V::Waiting);
        CHECK(vlw::confirm_verdict(2, 1, 1, false, 15, 6000) == V::Unknown);    // settled, one lost: no need to wait
        CHECK(vlw::confirm_verdict(2, 0, 1, false, 15, 6000) == V::Waiting);    // one lost, one still open
        CHECK(vlw::confirm_verdict(1, 1, 0, true, 15, 6000) == V::Unknown);     // a partial charge never confirms
        CHECK(vlw::confirm_verdict(1, 0, 0, true, 15, 6000) == V::Waiting);     // ... its submitted part is still followed
        CHECK(vlw::confirm_verdict(0, 0, 0, false, 0, 6000) == V::Unknown);     // nothing to watch: not confirmable
        CHECK(std::strcmp(vlw::verdict_name(V::Unknown), "unknown") == 0);
        vlw::Answer a = vlw::answer_for(V::Confirmed, false);
        CHECK(a.now && a.result == vlw::kResultOk);
        a = vlw::answer_for(V::Confirmed, true);
        CHECK(a.now && a.result == vlw::kResultOk);
        a = vlw::answer_for(V::Unknown, true);  // a core that stamps "at" knows 6
        CHECK(a.now && a.result == vlw::kResultUnknown);
        a = vlw::answer_for(V::Unknown, false);  // the current core: no answer; its own timeout says "timeout" (unsure)
        CHECK(!a.now);
        a = vlw::answer_for(V::Waiting, true);
        CHECK(!a.now);
        // Never 5 for anything given to the game.
        CHECK(vlw::answer_for(V::Unknown, true).result != vlw::kResultFault);
        std::printf("  confirmed, waiting, over, lost, partial, nothing to watch; answers with and without \"at\": checked\n");
    }

    std::printf("[the final outcome (1.1.2): the mailbox's late word]\n");
    {
        using L = vlw::Late;
        CHECK(vlw::late_outcome(2, 2, 0, false, 0) == L::Applied);
        CHECK(vlw::late_outcome(2, 0, 0, false, 0) == L::NotSeen);
        CHECK(vlw::late_outcome(2, 1, 0, false, 0) == L::Partly);
        CHECK(vlw::late_outcome(2, 2, 0, true, 0) == L::Partly);   // a partial charge whose submitted part all landed
        CHECK(vlw::late_outcome(2, 1, 1, false, 0) == L::Partly);
        CHECK(vlw::late_outcome(1, 0, 0, true, 0) == L::Partly);   // cut short: must be checked by the balances
        CHECK(vlw::late_outcome(1, 0, 1, false, 0) == L::Partly);
        CHECK(vlw::late_word(7000, L::Applied) == (7000u | 0x40000000u));
        CHECK(vlw::late_word(7000, L::NotSeen) == (7000u | 0x80000000u));
        CHECK(vlw::late_word(7000, L::Partly) == (7000u | 0xC0000000u));
        CHECK(vlw::late_word(0xFFFFFFFFu, L::Applied) == 0x7FFFFFFFu);  // the id's low 30 bits
        CHECK(vlw::late_word(0, L::Applied) != 0);                       // 0 never names an outcome
        CHECK(std::strcmp(vlw::late_name(L::NotSeen), "not seen applied") == 0);
        // (1.1.3, review L1) something else moved a watched number: never Applied or NotSeen.
        CHECK(vlw::late_outcome(2, 0, 0, false, 1) == L::Partly);
        CHECK(vlw::late_outcome(2, 2, 0, false, 1) == L::Partly);
        CHECK(vlw::late_outcome(2, 2, 0, false, 0) == L::Applied);
        CHECK(vlw::late_outcome(0, 0, 0, false, 0) == L::NotSeen);
        // (1.1.3) result 7, only to a core that stamps "at"
        CHECK(vlw::kResultChangesOff == 7);
        CHECK(vlw::changes_off_result(true) == vlw::kResultChangesOff);
        CHECK(vlw::changes_off_result(false) == vlw::kResultUnavailable);
        CHECK(std::strcmp(vlw::result_name(vlw::kResultChangesOff), "money changes off") == 0);
        CHECK(std::strcmp(vlw::result_name(vlw::kResultUnknown), "outcome unknown") == 0);
        std::printf("  applied, not seen, partly (part, partial charge, lost, cut short, others); the word's id and outcome "
                    "bits; result 7: checked\n");
    }

    std::printf("[whole runs, tick by tick (1.1.2)]\n");
    {
        // Run 1159 #9000: charge 1500 = cash stack 1000 (whole) + bank stack 400000 (500), both applied on the 1st frame.
        vlw::StepWatch w[2] = {vlw::step_watch(1000, -1000), vlw::step_watch(400000, -500)};
        SimResult r = simulate(w, 2, false, 1.0 / 60.0, 1000, [](int t, int i, bool* found) -> int64_t {
            if (t < 1) return i == 0 ? 1000 : 400000;
            if (i == 0) {
                *found = false;  // the emptied cash stack is deleted
                return 0;
            }
            return 399500;
        });
        CHECK(r.verdict == vlw::Verdict::Confirmed && r.ticks == 1 && r.at_ms <= 17);
        CHECK(vlw::answer_for(r.verdict, false).result == vlw::kResultOk);

        // A refund of 1000 while another mod pays 250 on tick 3; the refund lands on tick 5: confirmed, not a fault.
        vlw::StepWatch rf[1] = {vlw::step_watch(5000, 1000)};
        r = simulate(rf, 1, false, 1.0 / 60.0, 1000, [](int t, int, bool*) -> int64_t {
            if (t < 3) return 5000;
            if (t < 5) return 5250;
            return 6250;
        });
        CHECK(r.verdict == vlw::Verdict::Confirmed && r.ticks == 5);

        // The refund and a pickup in the very same frame: not confirmable; unknown at 6 s of tick time, never 5.
        vlw::StepWatch same[1] = {vlw::step_watch(5000, 1000)};
        r = simulate(same, 1, false, 1.0 / 60.0, 100000, [](int t, int, bool*) -> int64_t { return t < 2 ? 5000 : 6100; });
        CHECK(r.verdict == vlw::Verdict::Unknown && r.at_ms >= vlw::kConfirmMs && r.at_ms < vlw::kConfirmMs + 20);
        CHECK(vlw::answer_for(r.verdict, true).result == vlw::kResultUnknown && !vlw::answer_for(r.verdict, false).now);

        // Stalls: every tick is a 2 s hitch. GetTickCount64 would be at 6 s after 3 ticks; the tick clock (and the core's
        // U.clock) counts 0.25 s per tick, so the wait ends only after 24 ticks: still inside the core's 10 s.
        vlw::StepWatch st[1] = {vlw::step_watch(0, 1000)};
        r = simulate(st, 1, false, 2.0, 1000, [](int, int, bool*) -> int64_t { return 0; });
        CHECK(r.verdict == vlw::Verdict::Unknown && r.ticks == 24 && r.at_ms == vlw::kConfirmMs);
        // ... and a change applied after 5 such stalls is confirmed (wall time would have given up after 3).
        vlw::StepWatch st2[1] = {vlw::step_watch(0, 1000)};
        r = simulate(st2, 1, false, 2.0, 1000, [](int t, int, bool*) -> int64_t { return t < 5 ? 0 : 1000; });
        CHECK(r.verdict == vlw::Verdict::Confirmed && r.ticks == 5 && r.at_ms == 1250);

        // A partial charge (the 2nd remove refused at submit): the 1st lands on tick 2 -> unknown at once, late Partly.
        vlw::StepWatch pc[1] = {vlw::step_watch(1000, -1000)};
        r = simulate(pc, 1, true, 1.0 / 60.0, 1000, [](int t, int, bool* found) -> int64_t {
            if (t < 2) return 1000;
            *found = false;
            return 0;
        });
        CHECK(r.verdict == vlw::Verdict::Unknown && r.ticks == 2);
        CHECK(vlw::late_outcome(1, 1, 0, true, 0) == vlw::Late::Partly);

        // A stack taken in part is gone on tick 3 (something else spent it): lost -> unknown at once.
        vlw::StepWatch ls[2] = {vlw::step_watch(1000, -1000), vlw::step_watch(5000, -300)};
        r = simulate(ls, 2, false, 1.0 / 60.0, 1000, [](int t, int i, bool* found) -> int64_t {
            if (i == 0) {
                if (t >= 1) *found = false;
                return 0;
            }
            if (t < 3) return 5000;
            *found = false;
            return 0;
        });
        CHECK(r.verdict == vlw::Verdict::Unknown && r.ticks == 3);
        CHECK(ls[0].landed && ls[1].lost && vlw::late_outcome(2, 1, 1, false, 0) == vlw::Late::Partly);

        // Followed on after an unknown: applied at 8 s of tick time -> late Applied (follow() ends when all settled).
        vlw::StepWatch fl = vlw::step_watch(0, 1000);
        vlw::TickClock c;
        vlw::Verdict v = vlw::Verdict::Waiting;
        uint64_t settledAt = 0;
        for (int t = 1; t <= 100000 && settledAt == 0; ++t) {
            c.add(1.0 / 60.0);
            vlw::step_observe(&fl, true, c.ms >= 8000 ? 1000 : 0);
            if (v == vlw::Verdict::Waiting) v = vlw::confirm_verdict(1, fl.landed ? 1 : 0, 0, false, c.ms, vlw::kConfirmMs);
            if (v == vlw::Verdict::Unknown && (fl.landed || c.ms >= vlw::kFollowMs)) settledAt = c.ms;
        }
        CHECK(v == vlw::Verdict::Unknown && settledAt >= 8000 && settledAt < 8020);
        CHECK(fl.others == 0 && vlw::late_outcome(1, fl.landed ? 1 : 0, 0, false, fl.others) == vlw::Late::Applied);

        // (1.1.3, review L1) The refund and a pickup in the same frame, followed to the end: ours is never seen, but
        // the money moved. 1.1.2 said "nothing seen applied"; with the watch's others counted it is Partly.
        vlw::StepWatch sf = vlw::step_watch(5000, 1000);
        vlw::TickClock c2;
        for (int t = 1; c2.ms < vlw::kFollowMs; ++t) {
            c2.add(1.0 / 60.0);
            vlw::step_observe(&sf, true, t < 2 ? 5000 : 6100);
        }
        CHECK(!sf.landed && !sf.lost && sf.others == 1);
        CHECK(vlw::late_outcome(1, 0, 0, false, sf.others) == vlw::Late::Partly);
        CHECK(vlw::late_outcome(1, 0, 0, false, 0) == vlw::Late::NotSeen);  // 1.1.2's word without the others
        std::printf("  same-frame income followed to the end: partly (L1)\n");
        std::printf("  run 1159's charge, other income first, same-frame income, 2 s stalls, a partial charge, a lost stack, "
                    "a late landing: checked\n");
    }
}

#ifdef WALLETLINK_WITH_VISE_STORAGE
void testViseStorage() {
    using vise::luau::DataArray;
    using vise::luau::DataObject;
    using vise::luau::DataValue;
    std::printf("[files written by VISE's own vise.storage code (plugins/luau/src/storage.cpp)]\n");
    const std::filesystem::path dir = testDir() / L"scripts";
    std::error_code ec;
    std::filesystem::remove_all(dir, ec);
    std::filesystem::create_directories(dir, ec);
    const auto path = vise::luau::resolve_storage_path(dir, "vicelife");  // what VISE computes for scripts\vicelife.luau
    CHECK(path.has_value());
    if (!path) return;
    std::printf("  storage file: scripts\\.data\\%s\n", path->filename().string().c_str());
    const std::wstring wpath = path->wstring();

    vise::luau::ScriptStorage store(*path, 1024u * 1024u);
    CHECK(store.load());

    // Other keys, with nested tables, escaped quotes and backslashes, and a fake request inside a string.
    DataObject cart;
    DataArray items;
    items.push_back(DataValue(DataObject{{"name", DataValue(std::string("say \"hi\" \\ \"wallet_req\":{\"id\":999}"))},
                                         {"price", DataValue(12.5)}}));
    items.push_back(DataValue(DataObject{{"name", DataValue(std::string("tab\there\nnewline"))}, {"price", DataValue(3.0)}}));
    cart.emplace("items", DataValue(std::move(items)));
    cart.emplace("total", DataValue(15.5));
    cart.emplace("wallet_req", DataValue(DataObject{{"id", DataValue(500.0)}, {"op", DataValue(std::string("refund"))},
                                                    {"amount", DataValue(1.0)}}));  // nested: must not count
    CHECK(store.set("aaa_cart", DataValue(std::move(cart))));
    CHECK(store.set("zzz_settings", DataValue(DataObject{{"flags", DataValue(DataArray{DataValue(true), DataValue(false),
                                                                                      DataValue(nullptr)})},
                                                        {"path", DataValue(std::string("C:\\games\\x"))}})));

    std::string text;
    vlw::Request rq;
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, no request yet", text, &rq) == vlw::Find::NoRequest);

    // vise.storage.set("wallet_req", {id = 1, op = "ping"})
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(1.0)}, {"op", DataValue(std::string("ping"))}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    std::printf("  the file vise.storage wrote (%zu bytes):\n    %s\n", text.size(), text.c_str());
    CHECK(run("storage file, ping", text, &rq) == vlw::Find::Found);
    CHECK(good(rq, 1, vlw::Op::Ping, 0));

    // vise.storage.set("wallet_req", {id = 2, op = "charge", amount = 2500})
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(2.0)}, {"op", DataValue(std::string("charge"))},
                                                       {"amount", DataValue(2500.0)}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, charge 2500", text, &rq) == vlw::Find::Found);
    CHECK(good(rq, 2, vlw::Op::Charge, 2500));

    // A key after wallet_req in the sorted order, and the largest amount.
    CHECK(store.set("zzzz_after", DataValue(std::string("\"}{\\"))));
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(4294967295.0)}, {"op", DataValue(std::string("refund"))},
                                                       {"amount", DataValue(2000000000.0)}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, refund 2000000000, id max", text, &rq) == vlw::Find::Found);
    CHECK(good(rq, 4294967295u, vlw::Op::Refund, 2000000000));

    // Luau numbers are doubles: 12.5 and 1e300 as vise.storage writes them.
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(5.0)}, {"op", DataValue(std::string("charge"))},
                                                       {"amount", DataValue(12.5)}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, amount 12.5", text, &rq) == vlw::Find::Found);
    CHECK(rq.id == 5 && !rq.problem.empty());
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(6.0)}, {"op", DataValue(std::string("charge"))},
                                                       {"amount", DataValue(1e300)}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, amount 1e300", text, &rq) == vlw::Find::Found);
    CHECK(rq.id == 6 && !rq.problem.empty());
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(7.5)}, {"op", DataValue(std::string("ping"))}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, id 7.5", text, &rq) == vlw::Find::NoValidId);

    // (1.1.2) The core's "at" stamp (a Luau number, the mailbox's clock_ms) as vise.storage writes it: a whole number.
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(8.0)}, {"op", DataValue(std::string("charge"))},
                                                       {"amount", DataValue(1500.0)}, {"at", DataValue(1099511627776.0)}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, charge with at 2^40", text, &rq) == vlw::Find::Found);
    CHECK(good(rq, 8, vlw::Op::Charge, 1500) && rq.has_at && rq.at == 1099511627776ull);
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(9.0)}, {"op", DataValue(std::string("refund"))},
                                                       {"amount", DataValue(1000.0)}, {"to", DataValue(std::string("cash"))},
                                                       {"at", DataValue(83250.0)}})));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, refund to cash with at", text, &rq) == vlw::Find::Found);
    CHECK(good(rq, 9, vlw::Op::Refund, 1000) && rq.has_at && rq.at == 83250 && rq.to == vlw::Target::Cash);

    // A session ends with a charge left in the file; the next session's first look must take it as handled.
    CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(20.0)}, {"op", DataValue(std::string("charge"))},
                                                       {"amount", DataValue(750.0)}})));
    {
        vlw::RequestTracker next;
        const vlw::ReadStatus rs = vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text);
        CHECK(rs == vlw::ReadStatus::Ok);
        CHECK(next.first_look(rs, text));
        std::printf("  next session, first look at the storage file: charge #%u taken as handled (not run)\n", next.baseline_id());
        CHECK(next.baseline_id() == 20 && next.last_handled() == 20);
        CHECK(next.next(text, &rq, nullptr) == vlw::Decision::Nothing);
        CHECK(store.set("wallet_req", DataValue(DataObject{{"id", DataValue(21.0)}, {"op", DataValue(std::string("charge"))},
                                                           {"amount", DataValue(750.0)}})));
        CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
        CHECK(next.next(text, &rq, nullptr) == vlw::Decision::Handle && rq.id == 21);
    }

    // vise.storage.set("wallet_req", nil) removes the key.
    CHECK(store.set("wallet_req", DataValue(nullptr)));
    CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
    CHECK(run("storage file, wallet_req removed", text, &rq) == vlw::Find::NoRequest);

    // Near the 1 MiB limit: a big other value written by vise.storage, then the request.
    {
        vise::luau::ScriptStorage bigStore(*path, 1024u * 1024u);
        CHECK(bigStore.load());
        DataArray chunks;
        for (int i = 0; i < 62; ++i) chunks.push_back(DataValue(std::string(16000, static_cast<char>('a' + i % 26))));
        CHECK(bigStore.set("blob", DataValue(std::move(chunks))));
        CHECK(bigStore.set("wallet_req", DataValue(DataObject{{"id", DataValue(9.0)}, {"op", DataValue(std::string("refund"))},
                                                              {"amount", DataValue(300.0)}})));
        CHECK(vlw::read_file_bounded(wpath.c_str(), vlw::kMaxRequestFileBytes, &text) == vlw::ReadStatus::Ok);
        CHECK(run("storage file of about 1 MB", text, &rq) == vlw::Find::Found);
        std::printf("  (that file is %zu bytes)\n", text.size());
        CHECK(good(rq, 9, vlw::Op::Refund, 300));
    }
}
#endif

// ---- (1.1.4) the outcome journal -----------------------------------------------------------------------------------

vlj::Record rec(uint64_t sid, uint32_t id, uint8_t outcome, int64_t amount) {
    vlj::Record r{};
    r.sid = sid;
    r.id = id;
    r.at = 1000 + id;
    r.op = 1;
    r.outcome = outcome;
    r.result = 0;
    r.amount = amount;
    r.seen = outcome == vlj::kApplied ? amount : 0;
    r.before_cash = r.before_bank = -1;
    r.wall_ms = 1;
    return r;
}

bool fileExists(const std::wstring& p) { return GetFileAttributesW(p.c_str()) != INVALID_FILE_ATTRIBUTES; }

void writeBytes(const std::wstring& p, const std::string& b) {
    HANDLE h = CreateFileW(p.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD w = 0;
    if (!b.empty()) WriteFile(h, b.data(), static_cast<DWORD>(b.size()), &w, nullptr);
    CloseHandle(h);
}

std::string readBytes(const std::wstring& p) {
    std::string b;
    vlw::read_file_bounded(p.c_str(), 1u << 20, &b);
    return b;
}

void testJournal() {
    std::printf("[the outcome journal (1.1.4)]\n");
    using vlj::Source;
    const std::filesystem::path dir = testDir() / L"journal";
    std::error_code ec;
    std::filesystem::remove_all(dir, ec);
    std::filesystem::create_directories(dir, ec);
    const std::wstring path = (dir / L"vicelife_wallet.outcomes").wstring();
    const std::wstring tmp = path + L".tmp";
    std::string text;

    // The first start: no file yet.
    vlj::Journal j;
    CHECK(j.load(path, &text) == Source::Fresh && j.n_records() == 0 && j.n_sessions() == 0);
    int settled = -1;
    const uint64_t s1 = j.begin_session(1765500000000ull, &settled);
    CHECK(s1 == 1765500000000ull && settled == 0 && j.n_sessions() == 1 && j.current() == s1);
    CHECK(j.session(s1) && j.session(s1)->flags == (vlj::kSessCovered | vlj::kSessCurrent));
    CHECK(j.put(rec(s1, 5, vlj::kApplied, 1500)) && j.put(rec(s1, 6, vlj::kStillPending, 200)));
    CHECK(j.save(&text) && fileExists(path) && !fileExists(tmp));
    CHECK(readBytes(path).size() == sizeof(vlj::FileHeader) + 1 * sizeof(vlj::Session) + 2 * sizeof(vlj::Record));
    vlj::Journal j2;
    CHECK(j2.load(path, &text) == Source::Main && j2.n_records() == 2 && j2.generation() == 1);
    CHECK(j2.find(s1, 5) && j2.find(s1, 5)->outcome == vlj::kApplied && j2.find(s1, 5)->amount == 1500 &&
          j2.find(s1, 5)->at == 1005);

    // The next start (s1 ended without a word: a crash), with the clock set back: the new id is still above the last;
    // the record s1 left pending becomes unknown_for_good. The same request id 5 in both sessions: two records.
    const uint64_t s2 = j2.begin_session(1765400000000ull, &settled);
    CHECK(s2 == s1 + 1 && settled == 1);
    CHECK(j2.find(s1, 6)->outcome == vlj::kUnknownForGood && (j2.find(s1, 6)->flags & vlj::kFlagSettledAtStart));
    CHECK(!(j2.session(s1)->flags & vlj::kSessCurrent) && (j2.session(s2)->flags & vlj::kSessCurrent));
    CHECK(j2.put(rec(s2, 5, vlj::kNotDone, 700)));
    CHECK(j2.find(s1, 5)->outcome == vlj::kApplied && j2.find(s2, 5)->outcome == vlj::kNotDone &&
          j2.find(s2, 5)->amount == 700 && j2.n_records() == 3);
    CHECK(j2.put(rec(s2, 5, vlj::kApplied, 700)) && j2.n_records() == 3 && j2.find(s2, 5)->outcome == vlj::kApplied);
    CHECK(j2.save(&text));
    std::printf("  two sessions with request id 5: kept apart by the session id (%llu, %llu)\n",
                static_cast<unsigned long long>(s1), static_cast<unsigned long long>(s2));

    // Killed after each write step: the next start reads the old file or the new one, never a broken one.
    for (int step = 1; step <= 6; ++step) {
        vlj::Journal a;
        a.load(path, &text);
        const uint64_t gen0 = a.generation();
        const uint32_t newId = 100u + static_cast<uint32_t>(step);
        CHECK(a.put(rec(s2, newId, vlj::kApplied, step)));
        vlj::set_test_fault(step, false);
        const bool saved = a.save(&text);
        vlj::set_test_fault(0, false);
        CHECK(!saved);
        vlj::Journal b;
        const Source src = b.load(path, &text);
        const bool hasNew = b.find(s2, newId) != nullptr;
        if (step <= 2) CHECK(src == Source::Main && !hasNew && b.generation() == gen0 && !fileExists(tmp));
        else if (step <= 5) CHECK(src == Source::Tmp && hasNew && b.generation() == gen0 + 1);
        else CHECK(src == Source::Main && hasNew && b.generation() == gen0 + 1 && !fileExists(tmp));
        CHECK(b.find(s1, 5) && b.find(s2, 5) && b.find(s1, 6));  // nothing written before is ever lost
        CHECK(b.save(&text) && !fileExists(tmp));                // the next save makes it the file
        std::printf("  killed after write step %d: the next start reads %s\n", step, vlj::source_name(src));
    }
    // A write failing at each step (disk full, no access): false, the file as it was, no .tmp left.
    for (int step = 1; step <= 6; ++step) {
        vlj::Journal a;
        a.load(path, &text);
        const uint64_t gen0 = a.generation();
        CHECK(a.put(rec(s2, 200u + static_cast<uint32_t>(step), vlj::kApplied, 1)));
        vlj::set_test_fault(step, true);
        const bool saved = a.save(&text);
        vlj::set_test_fault(0, false);
        CHECK(!saved && !fileExists(tmp));
        vlj::Journal b;
        CHECK(b.load(path, &text) == Source::Main && b.generation() == gen0 && !b.find(s2, 200u + static_cast<uint32_t>(step)));
    }
    std::printf("  a write failing at each of its 6 steps: the file stays as it was, no .tmp left\n");

    const std::string good = readBytes(path);
    CHECK(good.size() > sizeof(vlj::FileHeader));
    // A torn file (one byte changed), no .tmp: set aside as .bad; a new journal knows no earlier session.
    {
        std::string bad = good;
        bad[bad.size() / 2] = static_cast<char>(bad[bad.size() / 2] ^ 0x5A);
        writeBytes(path, bad);
        vlj::Journal t;
        CHECK(t.load(path, &text) == Source::LostTorn && t.n_records() == 0 && t.n_sessions() == 0);
        CHECK(fileExists(path + L".bad") && !fileExists(path) && readBytes(path + L".bad") == bad);
        const uint64_t s = t.begin_session(1765600000000ull, &settled);
        CHECK(s == 1765600000000ull && t.n_sessions() == 1 && !t.find(s1, 5));
        std::printf("  a torn file: %s\n", text.c_str());
    }
    // Cut short, empty, or too big: torn as well.
    for (const size_t keep : {good.size() - 10, size_t{0}, size_t{40}}) {
        writeBytes(path, good.substr(0, keep));
        vlj::Journal t;
        CHECK(t.load(path, &text) == Source::LostTorn && t.n_records() == 0);
    }
    writeBytes(path, std::string(70000, 'x'));
    {
        vlj::Journal t;
        CHECK(t.load(path, &text) == Source::LostTorn);
    }
    // A torn file but a whole .tmp (the last save died before its rename): the .tmp is used.
    {
        writeBytes(path, good.substr(0, good.size() / 2));
        writeBytes(tmp, good);
        vlj::Journal t;
        CHECK(t.load(path, &text) == Source::Tmp && t.find(s1, 5) && t.find(s2, 5));
        CHECK(t.save(&text) && !fileExists(tmp) && readBytes(path).size() == good.size());
    }
    // An old-format (or newer) file: set aside as .other, a new journal.
    for (const uint32_t version : {0u, 2u}) {
        std::string other = good;
        std::memcpy(&other[offsetof(vlj::FileHeader, version)], &version, 4);
        writeBytes(path, other);
        vlj::Journal t;
        CHECK(t.load(path, &text) == Source::LostOtherFormat && t.n_records() == 0);
        CHECK(fileExists(path + L".other") && !fileExists(path));
        std::printf("  a version %u file: %s\n", version, text.c_str());
    }
    // Another program's file (wrong magic): torn.
    {
        std::string foreign = good;
        foreign[0] = 'X';
        writeBytes(path, foreign);
        vlj::Journal t;
        CHECK(t.load(path, &text) == Source::LostTorn);
    }

    // A full journal: 128 records at most; the oldest finished record goes first, its session is then not covered
    // (a missing record of it no longer proves "never given to the game"); a pending record is never dropped.
    {
        DeleteFileW(path.c_str());
        vlj::Journal f;
        CHECK(f.load(path, &text) == Source::Fresh);
        const uint64_t a = f.begin_session(1765700000000ull, &settled);
        CHECK(f.put(rec(a, 1, vlj::kStillPending, 10)));
        for (uint32_t i = 2; i <= 60; ++i) f.put(rec(a, i, vlj::kApplied, i));
        const uint64_t b = f.begin_session(1765700000001ull, &settled);  // a's #1 becomes unknown_for_good
        CHECK(settled == 1);
        CHECK(f.put(rec(b, 1, vlj::kStillPending, 10)));
        for (uint32_t i = 2; i <= 100; ++i) f.put(rec(b, i, vlj::kApplied, i));
        CHECK(f.n_records() == vlj::kMaxRecords);
        CHECK(f.find(b, 1) && f.find(b, 1)->outcome == vlj::kStillPending);  // pending: kept
        CHECK(!f.find(a, 1) && f.find(a, 60));  // the oldest went first
        CHECK((f.session(a)->flags & vlj::kSessPruned) && !(f.session(a)->flags & vlj::kSessCovered));
        CHECK((f.session(b)->flags & vlj::kSessCovered) && !(f.session(b)->flags & vlj::kSessPruned));
        CHECK(f.session(a)->records + f.session(b)->records == static_cast<uint32_t>(vlj::kMaxRecords));
        CHECK(f.save(&text) && readBytes(path).size() <= vlj::kMaxFileBytes);
        vlj::Journal g;
        CHECK(g.load(path, &text) == Source::Main && g.n_records() == vlj::kMaxRecords);
        std::printf("  a full journal: %d records kept, the file %zu bytes (at most %u)\n", g.n_records(),
                    readBytes(path).size(), vlj::kMaxFileBytes);
        // 20 sessions: 16 kept; the oldest go with their records.
        for (int i = 0; i < 18; ++i) g.begin_session(1765800000000ull + static_cast<uint64_t>(i), &settled);
        CHECK(g.n_sessions() == vlj::kMaxSessions && !g.session(a) && !g.session(b) && !g.find(a, 60) && !g.find(b, 50));
        CHECK(g.save(&text) && readBytes(path).size() <= vlj::kMaxFileBytes);
        std::printf("  20 sessions: %d kept, %d record(s) left\n", g.n_sessions(), g.n_records());
    }
    // (1.1.5) A file 1.1.4 wrote with 128 records: read, and trimmed to 116 (the oldest finished records go, their
    // session is then not covered).
    {
        DeleteFileW(path.c_str());
        vlj::Journal f;
        f.load(path, &text);
        const uint64_t a = f.begin_session(1765900000000ull, &settled);
        for (uint32_t i = 1; i <= static_cast<uint32_t>(vlj::kMaxRecords); ++i) f.put(rec(a, i, vlj::kApplied, i));
        CHECK(f.save(&text));
        std::string b = readBytes(path);
        vlj::FileHeader h{};
        std::memcpy(&h, b.data(), sizeof(h));
        for (uint32_t i = 1; i <= 12; ++i) {
            vlj::Record r = rec(a, 1000 + i, vlj::kApplied, 1);
            r.seq = h.next_seq++;
            b.append(reinterpret_cast<const char*>(&r), sizeof(r));
        }
        h.n_records += 12;
        h.file_bytes = static_cast<uint32_t>(b.size());
        h.crc = 0;
        std::memcpy(&b[0], &h, sizeof(h));
        h.crc = vlj::crc32(b.data(), b.size());
        std::memcpy(&b[offsetof(vlj::FileHeader, crc)], &h.crc, 4);
        writeBytes(path, b);
        CHECK(h.n_records == static_cast<uint32_t>(vlj::kMaxRecordsLoad));
        vlj::Journal g;
        CHECK(g.load(path, &text) == Source::Main && g.n_records() == vlj::kMaxRecords);
        CHECK(!g.find(a, 1) && !g.find(a, 12) && g.find(a, 13) && g.find(a, 1012));
        CHECK(g.session(a) && (g.session(a)->flags & vlj::kSessPruned) && !(g.session(a)->flags & vlj::kSessCovered));
        std::printf("  a 1.1.4 file with 128 records: read, %d kept\n", g.n_records());
    }

    // The request's "sid" (1.1.4).
    {
        vlw::Request rq;
        CHECK(vlw::find_wallet_request(R"({"wallet_req":{"amount":5,"at":12,"id":3,"op":"charge","sid":1765500000000}})", &rq, nullptr) ==
                  vlw::Find::Found &&
              rq.problem.empty() && rq.has_sid && rq.sid == 1765500000000ull && rq.has_at && rq.at == 12);
        CHECK(vlw::find_wallet_request(R"({"wallet_req":{"amount":5,"id":3,"op":"charge"}})", &rq, nullptr) == vlw::Find::Found &&
              rq.problem.empty() && !rq.has_sid);
        CHECK(vlw::find_wallet_request(R"({"wallet_req":{"amount":5,"id":3,"op":"charge","sid":0}})", &rq, nullptr) == vlw::Find::Found &&
              !rq.problem.empty());
        CHECK(vlw::find_wallet_request(R"({"wallet_req":{"amount":5,"id":3,"op":"charge","sid":"x"}})", &rq, nullptr) ==
                  vlw::Find::Found &&
              !rq.problem.empty());
        std::printf("  the request's sid: read; 0 and a string are bad requests\n");
    }
    // The mailbox extension (static_asserts in walletlink.h hold the offsets).
    // (1.1.5) One vise.memory.read copies at most 4096 bytes: the whole block fits it, every record in it.
    CHECK(sizeof(vlw::Shared) == 4096 && sizeof(vlw::Shared) <= vlw::kMaxLuauRead && offsetof(vlw::Shared, ext.outcomes) == 384);
    CHECK(384 + vlw::kExtOutcomes * sizeof(vlw::ExtOutcome) == 4096 && vlw::kExtOutcomes == vlj::kMaxRecords);
    CHECK(offsetof(vlw::Shared, ext.last_taken) == 104 && vlw::kExtVersion == 2);
    CHECK(vlj::crc32("123456789", 9) == 0xCBF43926u);  // the standard check value
}

}  // namespace

int main() {
    std::printf("walletlink_test (Vice Life wallet, the parts that need no game)\n");
    testMailbox();
    testFinder();
    testIdRule();
    testFirstLook();
    testFileReader();
    testTo();
    testMoneyRules();
    testAt();
    testConfirm();
    testJournal();
#ifdef WALLETLINK_WITH_VISE_STORAGE
    testViseStorage();
#else
    std::printf("[VISE storage.cpp not built in: the vise.storage round trip was skipped]\n");
#endif
    std::printf("%d checks passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
