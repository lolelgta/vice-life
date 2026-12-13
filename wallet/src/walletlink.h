// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - walletlink.h: the parts of the Luau <-> plugin channel that need no game. Used by the plugin
// (vicelife_wallet.asi) and by the console test (walletlink_test.exe).
//   - the mailbox the plugin writes and Luau reads with vise.memory.read (layout fixed below, 64 bytes, little-endian)
//   - the finder for the top-level "wallet_req" object in vise.storage's JSON file (<bin>\scripts\.data\vicelife.json)
//   - the id rule (a request is handled only when its id is above the last handled id)
//   - (1.1.0) the money plan and the confirmation rules money.cpp applies to the game's numbers: the charge split (cash
//     first, then the bank), the takes per stack, the add planner's places, and when a submitted transaction counts as
//     applied
//   - (1.1.2) the tick clock, the request age, the confirmation by each change's own effect (StepWatch), the verdict, the
//     answer (result 6 "unknown" only to a core that stamps "at") and the final outcome word (`late`)
//   - (1.1.3) result 7 (changes off, only to a core that stamps "at": changes_off_result) and the final outcome
//     counting changes by something else (review L1)
//   - a bounded file reader
// (1.0.1's HUD follow-up rule is gone in 1.1.0: the "wallet updated" message it posted is the game's metrics message, not
// the on-screen money; the game posts it itself after every transaction it applies.)
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>

namespace vlw {

// ---- mailbox ---------------------------------------------------------------------------------------------------------

constexpr uint32_t kMailboxMagic = 0x31574C56u;  // bytes 'V' 'L' 'W' '1' in memory (little-endian)
constexpr uint32_t kMailboxVersion = 1u;

// last_result values.
enum Result : int32_t {
    kResultOk = 0,
    kResultNotEnoughMoney = 1,
    kResultUnavailable = 2,   // money feature unavailable on this game build, or money changes switched off
    kResultBadRequest = 3,
    kResultNotReady = 4,      // no player or inventory yet, or the request was read too late to start (nothing done)
    kResultFault = 5,         // a fault BEFORE anything was given to the game: nothing was changed
    // (1.1.2) Given to the game, but its outcome could not be confirmed within the wait: the money may have changed (or
    // part of it). Sent only to a core that stamps its requests with "at" (which knows result 6, core-patch\); a core
    // without "at" gets NO answer for such a request, so its own 10 s timeout ("timeout", taken as unsure) answers it.
    // (1.1.3, review L6) No answer means last_id and last_result stay as the request BEFORE left them: a core's own
    // timeout reply then carries that earlier request's last_result, which says nothing about this one.
    // The final outcome follows in the mailbox's `late` word (late_word below) and in vicelife_wallet.log.
    kResultUnknown = 6,
    // (1.1.3) A charge or refund refused (nothing done) because money CHANGES are off for this session: after an
    // outcome that was not known (until it is followed to "applied in full"), after a fault in the game's code, or
    // after an internal error. Balances are still read. Sent only to a core that stamps "at" (core-patch\: the code
    // "money_changes_off"); any other core gets 2, as before.
    kResultChangesOff = 7,
};

const char* result_name(int32_t result);

struct Mailbox {
    uint32_t magic;        // +0   kMailboxMagic
    uint32_t version;      // +4   kMailboxVersion
    uint32_t state;        // +8   0 idle, 1 working on a request
    uint32_t last_id;      // +12  id of the last finished request (0 = none yet)
    int32_t last_result;   // +16  Result
    uint32_t late;         // +20  (1.1.2; was reserved, 0) the final outcome of the last operation whose answer was
                           //      "unknown" (6, or no answer): late_word(); 0 = none yet
    int64_t cash;          // +24  -1 while unknown
    int64_t bank;          // +32  -1 while unknown
    int64_t total;         // +40  -1 while unknown
    uint64_t heartbeat;    // +48  plus one on every tick
    uint64_t clock_ms;     // +56  (1.1.2; was reserved, 0) the plugin's tick clock: the sum of the ticks' dt (each at most
                           //      0.25 s, as VISE clamps it for Luau), in ms. A core copies it into wallet_req as "at".
};
static_assert(sizeof(Mailbox) == 64, "mailbox is 64 bytes");
static_assert(offsetof(Mailbox, magic) == 0, "mailbox layout");
static_assert(offsetof(Mailbox, version) == 4, "mailbox layout");
static_assert(offsetof(Mailbox, state) == 8, "mailbox layout");
static_assert(offsetof(Mailbox, last_id) == 12, "mailbox layout");
static_assert(offsetof(Mailbox, last_result) == 16, "mailbox layout");
static_assert(offsetof(Mailbox, late) == 20, "mailbox layout");
static_assert(offsetof(Mailbox, cash) == 24, "mailbox layout");
static_assert(offsetof(Mailbox, bank) == 32, "mailbox layout");
static_assert(offsetof(Mailbox, total) == 40, "mailbox layout");
static_assert(offsetof(Mailbox, heartbeat) == 48, "mailbox layout");
static_assert(offsetof(Mailbox, clock_ms) == 56, "mailbox layout");

// The state a mailbox starts in: magic and version set, idle, nothing finished, balances unknown.
constexpr Mailbox kMailboxInitial = {kMailboxMagic, kMailboxVersion, 0u, 0u, kResultOk, 0u, -1, -1, -1, 0u, 0u};

// (1.1.4) The mailbox's extension: right after its 64 bytes, at the same address wallet_addr.luau gives (+64 on). A core
// of 1.1.3's time reads only the first 64 bytes, which are as before. A core knows the extension is there when +64 is
// kExtMagic AND +72 is the mailbox's own address (an older plugin has unrelated data there). INTERFACE-1.1.4.md.
constexpr uint32_t kExtMagic = 0x58574C56u;  // "VLWX"
// (1.1.5) Version 2: the whole block (mailbox + extension) is 4096 bytes, the most one vise.memory.read copies (VISE
// plugins/luau/src/guarded_read.hpp: max_memory_read_bytes), so a core reads it in ONE read; 116 records; +104 last_taken.
constexpr uint32_t kExtVersion = 2;
constexpr int kExtSessions = 16;   // = vlj::kMaxSessions
constexpr int kExtOutcomes = 116;  // = vlj::kMaxRecords: every record of the journal is in the table
constexpr size_t kMaxLuauRead = 4096;  // VISE's vise.memory.read limit
enum : uint32_t {
    kExtJournalWriteFailed = 0x01,  // the last journal write failed: charges and refunds are refused (5) until one works
    kExtJournalLost = 0x02,         // the journal file was torn, of another format or unreadable at start: the sessions
                                    // before this one are not known to the wallet
    kExtJournalOff = 0x04,          // (1.1.5) the journal is off for this game: its lock file is held by another game on
                                    // the same <bin> (or could not be made): charges and refunds are refused (5)
};
struct ExtSession {
    uint64_t sid;       // a session id
    uint32_t flags;     // vlj::kSess* (1 covered, 2 ended clean, 4 pruned, 8 current)
    uint32_t records;   // its records in the table
};
struct ExtOutcome {
    uint64_t sid;      // +0  the session id
    uint32_t id;       // +8  the core's request id
    uint32_t at;       // +12 the request's "at" (0xFFFFFFFF: none)
    uint8_t op;        // +16 1 charge, 2 refund
    uint8_t outcome;   // +17 vlj::Outcome (1 applied, 2 not_seen, 3 partly, 4 not_done, 5 unknown_for_good, 6 still_pending)
    uint8_t result;    // +18 the mailbox answer it got (0..7; 255 none)
    uint8_t flags;     // +19 vlj::kFlag*
    uint32_t amount;   // +20 dollars asked
    uint32_t seen;     // +24 dollars seen applied
    uint32_t reserved; // +28 0
};
struct MailboxExt {
    uint32_t magic;       // +64  kExtMagic
    uint32_t version;     // +68  kExtVersion
    uint64_t self;        // +72  the mailbox's own address
    uint64_t session;     // +80  this session's id (Unix ms at the plugin's start, above every earlier one)
    uint32_t seq;         // +88  odd while the plugin rewrites the lists below, even when they are whole
    uint32_t journal;     // +92  kExtJournal* bits (0: all well)
    uint32_t n_sessions;  // +96
    uint32_t n_outcomes;  // +100
    uint32_t last_taken;  // +104 (1.1.5) the id of the last request this session took from the file (0: none yet); a
                          //      request of this session with a higher id has not been taken yet
    uint32_t reserved[5];  // +108
    ExtSession sessions[kExtSessions];  // +128, oldest first
    ExtOutcome outcomes[kExtOutcomes];  // +384, oldest first
};
struct Shared {
    Mailbox mb;
    MailboxExt ext;
};
static_assert(sizeof(ExtSession) == 16 && sizeof(ExtOutcome) == 32, "extension entries");
static_assert(offsetof(Shared, ext) == 64 && offsetof(Shared, ext.self) == 72 && offsetof(Shared, ext.session) == 80 &&
                  offsetof(Shared, ext.seq) == 88 && offsetof(Shared, ext.n_outcomes) == 100 &&
                  offsetof(Shared, ext.last_taken) == 104 && offsetof(Shared, ext.sessions) == 128 &&
                  offsetof(Shared, ext.outcomes) == 384,
              "extension layout");
static_assert(sizeof(Shared) == 4096 && sizeof(Shared) <= kMaxLuauRead, "mailbox + extension: one vise.memory.read");

// ---- requests --------------------------------------------------------------------------------------------------------

enum class Op { None, Ping, Charge, Refund };

const char* op_name(Op op);

// Where a refund goes (1.1.0: the request's "to" field, "bank" or "cash"; no "to" = the bank, as in 1.0.x).
enum class Target { Bank, Cash };

const char* target_name(Target to);

// The largest amount a charge or a refund takes (money.cpp's kMaxCash: clear of 32-bit arithmetic on the HUD side).
constexpr int64_t kMaxAmount = 2000000000LL;
// The largest file read (vise.storage never writes more than 1 MiB).
constexpr size_t kMaxRequestFileBytes = 1024u * 1024u;

struct Request {
    uint32_t id = 0;
    Op op = Op::None;
    bool has_amount = false;
    int64_t amount = 0;
    bool has_to = false;          // (1.1.0) "to" was given (refunds only; a charge with "to" is a bad request)
    Target to = Target::Bank;     // (1.1.0) where a refund goes
    bool has_at = false;          // (1.1.2) "at" was given: the mailbox's clock_ms the core read when it wrote the request
    uint64_t at = 0;              //         (a whole number 0..2^53; charges and refunds; a ping's is not looked at)
    bool has_sid = false;         // (1.1.4) "sid" was given: the session id (mailbox extension) the core read when it
    uint64_t sid = 0;             //         wrote the request (1..2^53; charges and refunds; another session's: refused 4)
    std::string problem;  // empty: a well-formed request; otherwise why it is a bad request (answered with result 3)
};

enum class Find {
    NoRequest,  // not a JSON object, malformed JSON, or no top-level "wallet_req" key: do nothing
    NoValidId,  // "wallet_req" is there but has no usable id (not an object, id missing, not a whole number in
                // 1..4294967295): it cannot be answered, so nothing is done with it
    Found,      // a request with a usable id; `problem` says whether the rest of it is valid
};

// Looks for the top-level key "wallet_req" in a whole JSON document as vise.storage writes it (any key order, any
// other keys and nesting around it, escaped strings; the last of duplicate keys counts, as in VISE's own parser).
// The whole document must be valid JSON with an object at the top, or the answer is NoRequest.
// `raw` (may be null) gets the text of the wallet_req value as it is in the document (a view into `json`).
Find find_wallet_request(std::string_view json, Request* out, std::string_view* raw);

// The id rule: a request is handled only when its id is greater than the last handled id (0 at the start of a session).
inline bool is_new_request(uint32_t id, uint32_t last_handled) { return id > last_handled; }

enum class Decision { Nothing, IgnoreNoId, IgnoreOld, Handle };

// What the plugin does with the result of find_wallet_request().
Decision decide(Find found, const Request& request, uint32_t last_handled);

enum class ReadStatus { Ok, Missing, TooBig, Failed };

// The plugin's request bookkeeping for one session.
//  - The first look at the request file in a session takes the id of a request already in it as handled: that request
//    was left there by an earlier session and is never run (Luau leaves its last wallet_req in the file between
//    sessions). No file, no wallet_req, or a wallet_req without a usable id: the last handled id stays 0. (Malformed JSON
//    or a file over 1 MiB count as "no wallet_req".)
//  - After that, a request is handled only when its id is above the last handled id (is_new_request).
//  - The same wallet_req text as at the last look is not looked at again (the file is rewritten whenever Luau stores
//    any key), so an ignored request is reported once.
class RequestTracker {
public:
    // The first look of the session. `status` is what read_file_bounded answered (Missing: no file) and `text` the file.
    // false (and nothing taken) when the look has to be repeated: status Failed. true once the first look is done.
    bool first_look(ReadStatus status, std::string_view text);
    bool started() const { return started_; }
    // The id taken as handled at the first look (0: none) and what the finder said then.
    uint32_t baseline_id() const { return baseline_; }
    Find first_find() const { return first_find_; }
    uint32_t last_handled() const { return last_; }

    // A later read of the file. Handle: *request is to be run now (the last handled id is already moved to its id).
    // IgnoreNoId / IgnoreOld: a new wallet_req that is not run (worth one log line). Nothing: nothing new.
    // `raw` (may be null) gets the wallet_req text. Before the first look is done, the answer is always Nothing.
    Decision next(std::string_view text, Request* request, std::string_view* raw);

private:
    bool started_ = false;
    uint32_t last_ = 0;
    uint32_t baseline_ = 0;
    Find first_find_ = Find::NoRequest;
    std::string last_raw_;
};

// ---- (1.1.0) the money plan and the confirmations ----------------------------------------------------------------------
// Pure rules; money.cpp gives them the numbers it reads from the game. Every change of money in 1.1.0 is a transaction of
// the game's own that the game applies on a later frame, so "done" is decided by looking again (confirmations below).

// The charge rule (unchanged from 1.0.x): cash on hand pays first, the bank pays the rest. *out gets the split; false
// (and a zero split) when cash_have + bank_have do not cover the amount, or a number is below 0 / the amount below 1.
struct Split {
    int64_t from_cash = 0;
    int64_t from_bank = 0;
};
bool split_charge(int64_t amount, int64_t cash_have, int64_t bank_have, Split* out);

// Takes `need` from the stacks q[0..n) in their order. Whole stacks may go: the game's own remove empties a stack and the
// game deletes it, as after a purchase that spends all your cash (1.0.x kept $1 in each stack because it wrote the
// quantity itself). take_out[i] gets what stack i gives (0 for the rest). false (and every take_out 0) when they hold
// less than `need`, need is below 0, or a quantity is below 0. need 0 is true with nothing taken.
bool plan_takes(const int64_t* q, int n, int64_t need, int64_t* take_out);

// One place the game's add planner (game RVA 0x008F8C70) offers for money: 0x38 bytes, the parent's guid at +0x00 /
// +0x08, the quantity at +0x20, the slot at +0x30.
constexpr size_t kPlacementBytes = 0x38;
struct Placement {
    uint64_t parent_lo = 0;
    uint64_t parent_hi = 0;
    int64_t qty = 0;
    uint32_t slot = 0;
};
// A placement from its 0x38 bytes as the planner writes them.
Placement placement_from_bytes(const unsigned char* bytes);
// The game's own filter in its add (game RVA 0x02EC47E0): a place is used only when its slot is not 0, both halves of
// the parent guid are not 0 and the quantity is above 0.
bool placement_usable(const Placement& p);
// What the usable places of p[0..n) hold together (stops at kMaxAmount + 1, clear of any overflow); *usable (may be
// null) gets how many are usable.
int64_t placements_room(const Placement* p, int n, int* usable);

// (1.1.2) The refund rule (the bank first, cash when the bank is full): a refund to the bank
// (no "to", or "to":"bank") whose places along the bank set cannot hold the whole amount goes to cash instead when cash
// can hold all of it, decided before anything is submitted; neither: refused with result 3. Never split between the two
// (one refund is one all-or-nothing transaction along one set). "to":"cash" goes to cash only. false = 1.1.1's rule (a
// full bank refuses).
constexpr bool kBankFullToCash = true;

// (1.1.2) Confirming a submitted change by its OWN effect, one watched number at a time.
// A charge watches each stack it takes from (its quantity, found again by guid; delta = -take). A refund watches the
// money along the path set it went to, in that inventory (the game's count 0x00B1EF00; delta = +amount). Each look
// compares the number with the one seen at the look before:
//   Landed   it moved by exactly `delta` (or a stack whose last quantity was exactly its take is gone: the game deletes
//            an emptied stack); the change is confirmed, nothing more is looked at
//   NotYet   it did not move
//   Other    it moved by another amount: something else changed it (a pickup, other income); the look goes on from the
//            new number (so changes in other frames never block a confirmation)
//   Lost     a stack is gone with another quantity than its take: what happened to it cannot be told any more
// A change and another one in the very same frame cannot be told apart: that watch never lands, and the wait ends as
// "unknown" (result 6), never as a definite failure.
enum class Step { NotYet, Landed, Other, Lost };
struct StepWatch {
    int64_t last = 0;   // the number at the last look (at the start: before the submit)
    int64_t delta = 0;  // what the change does to it
    bool landed = false;
    bool lost = false;
    int others = 0;     // how many other changes were seen
};
StepWatch step_watch(int64_t before, int64_t delta);
// One look. `found` false: the watched stack is gone (a refund's count is always found).
Step step_observe(StepWatch* w, bool found, int64_t now);
const char* step_name(Step s);

// (1.1.2) The time budget, on the TICK CLOCK: the sum of the ticks' dt, each clamped to at most 0.25 s as VISE clamps
// it for Luau (core_dll.cpp: std::clamp(raw_dt, 0.001, 0.25)). The core's U.clock is that same sum, so a stall (pause
// menu, loading, a hitch) counts on neither side.
// The core (money.luau: TIMEOUT = 10.0) gives up on a request 10 s of its clock after it wrote it. So:
//  - a charge or refund is started only when it is read at most kMaxStartAgeMs after it was written. The age is taken on
//    the tick clock when the request carries "at" (the core copied the mailbox's clock_ms into it), else from the
//    request file's last-write time (wall clock: a stall makes it look older, never younger). Older: answered at once
//    with result 4 and nothing is done. An "at" more than kAtAheadMs ahead of the clock: also result 4;
//  - the wait for the game ends kConfirmMs after the submit (tick clock). Not all confirmed by then: the answer is
//    "unknown" (result 6 to a core that sends "at"; no answer at all to one that does not, so that its own timeout
//    says "timeout"), money CHANGES are switched off for the session (balances are still read), and the operation is
//    followed on, without blocking anything, until its outcome is final or kFollowMs after the submit; that final
//    outcome goes to the log and to the mailbox's `late` word;
//  - a confirmation slower than kSlowConfirmMs (normally a frame or two) is logged as a warning.
// Worst case from the write to the answer: kMaxStartAgeMs + kConfirmMs (+ a tick) = about 8 s, leaving the core at
// least kAnswerMarginMs to see the answer on its own tick.
constexpr uint64_t kCoreTimeoutMs = 10000;
constexpr int64_t kMaxStartAgeMs = 2000;
constexpr uint64_t kAtAheadMs = 1000;
constexpr uint64_t kConfirmMs = 6000;
constexpr uint64_t kSlowConfirmMs = 2000;
constexpr uint64_t kAnswerMarginMs = 1500;
constexpr uint64_t kFollowMs = 120000;
static_assert(static_cast<uint64_t>(kMaxStartAgeMs) + kConfirmMs + kAnswerMarginMs <= kCoreTimeoutMs,
              "every answer must land inside the core's 10 s wait, with a margin");
static_assert(kFollowMs > kCoreTimeoutMs, "the follow-up outlasts the core's wait");
constexpr double kMaxTickDt = 0.25;

// The tick clock: add() each tick's dt (seconds; NaN or below 0 counts 0, above kMaxTickDt counts kMaxTickDt).
struct TickClock {
    uint64_t ms = 0;
    double carry = 0.0;  // the part of a millisecond not yet counted
    void add(double dt_seconds);
};

// How old a request is when read: on the tick clock when it carries "at" (at above now counts 0), else its file age
// (below 0, a clock set back, counts 0).
int64_t request_age_ms(bool has_at, uint64_t at, uint64_t clock_ms, int64_t file_age_ms);
// Is a request that old too old to start?
inline bool request_too_old(int64_t age_ms) { return age_ms > kMaxStartAgeMs; }
// Is a request's "at" too far ahead of the plugin's clock to be one it published (a stale or broken stamp)?
inline bool request_at_ahead(bool has_at, uint64_t at, uint64_t clock_ms) { return has_at && at > clock_ms + kAtAheadMs; }

// (1.1.2) Where a submitted operation stands, from its watches and the time since the submit.
//   Waiting    some watch has not landed, none is beyond following, and the wait is not over
//   Confirmed  every watch landed (and nothing of the operation was refused at submit: `partial` false)
//   Unknown    the wait is over, or every watch has landed or is lost with at least one lost, or it is `partial` (a
//              later remove of a charge was refused or faulted at submit after earlier ones were queued) with every
//              submitted watch settled
enum class Verdict { Waiting, Confirmed, Unknown };
Verdict confirm_verdict(int total, int landed, int lost, bool partial, uint64_t waited_ms, uint64_t limit_ms);
const char* verdict_name(Verdict v);

// What the plugin does with a verdict for request `has_at` (true: the core stamps "at" and knows result 6).
//   Confirmed: answer 0. Unknown: answer 6 when has_at, else no answer. Waiting: nothing yet.
struct Answer {
    bool now = false;    // answer the request now
    int32_t result = 0;  // with this result
};
Answer answer_for(Verdict v, bool has_at);

// (1.1.2) The final outcome of an operation answered "unknown", for the mailbox's `late` word.
//   Applied   every part of it was seen applied, and nothing else moved a watched number meanwhile
//   NotSeen   nothing of it was seen applied within kFollowMs, and nothing else moved a watched number
//   Partly    a part of it was seen applied, or it could not be followed to the end (a stack lost, the inventory gone,
//             a fault), or (1.1.3, review L1) something else moved a watched number (`others` above 0: when that was in
//             the same frame as ours, ours cannot be seen though the money moved): check by the balances
// (1.1.3, review L4) Applied switches money changes back on (money.cpp); NotSeen and Partly leave them off.
enum class Late : uint32_t { Applied = 1, NotSeen = 2, Partly = 3 };
Late late_outcome(int total, int landed, int lost, bool cut_short, int others);

// (1.1.3) The result a charge or refund refused while money changes are off is answered with: 7 to a core that stamps
// "at" (it knows the code), else 2 (as in 1.1.2).
inline int32_t changes_off_result(bool has_at) { return has_at ? kResultChangesOff : kResultUnavailable; }
const char* late_name(Late l);
// The `late` word: the request id's low 30 bits, the outcome in the top 2 bits. 0 never names a request.
inline uint32_t late_word(uint32_t id, Late l) { return (id & 0x3FFFFFFFu) | (static_cast<uint32_t>(l) << 30); }

// ---- files -----------------------------------------------------------------------------------------------------------

// Reads a whole file of at most max_bytes, sharing it with every other reader and writer (vise.storage replaces the
// file by renaming a temporary one over it). Failed is worth another try later (for example a sharing violation).
ReadStatus read_file_bounded(const wchar_t* path, size_t max_bytes, std::string* out);

}  // namespace vlw
