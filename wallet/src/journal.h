// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - journal.h (1.1.4): the outcome of every money request, kept across game restarts (no game involved
// here; plugin.cpp feeds it, walletlink_test drives it offline).
//
// The file: <bin>\plugins\vicelife_wallet.outcomes, beside the plugin and its log (the plugin's own folder: not VISE's
// storage folder, which Luau writes, and not the game's save folder). One per <bin>, like the core's own store.
// Format (little-endian, version 1): a 64-byte header, then n_sessions 16-byte sessions, then n_records 64-byte records.
// At most kMaxSessions sessions and kMaxRecords records: the file is never larger than 64 + 16*16 + 116*64 = 7744 bytes.
// (1.1.5: 116 records, so that the mailbox with every record fits the 4096 bytes one vise.memory.read may copy; a 1.1.4
// file with up to 128 records is still read, its oldest finished records then dropped.)
// The header's crc32 covers the whole file (with the crc field taken as 0); file_bytes is the exact length.
// How it is written (save): the whole file into vicelife_wallet.outcomes.tmp, FlushFileBuffers, close, then
// MoveFileExW(tmp -> main, REPLACE_EXISTING | WRITE_THROUGH). A crash at any point leaves the main file as it was (or the
// new one, once renamed); a tmp file left behind is used only when it is complete (crc right) and newer (generation).
// A main file that is torn or of another format is set aside (.bad / .other) and the journal starts empty: the sessions it
// covered are then not known (never claimed "not done").
//
// The key of a request is (session id, request id). The session id is the plugin's start time in Unix milliseconds,
// made larger than the last session id in the file: unique across restarts even when the core's request ids start again,
// and exact in a Luau number (below 2^53).
#pragma once
#include <cstdint>
#include <string>

namespace vlj {

constexpr uint32_t kMagic = 0x4A574C56u;  // "VLWJ"
constexpr uint32_t kVersion = 1;
constexpr int kMaxRecords = 116;      // (1.1.5; 1.1.4: 128) = vlw::kExtOutcomes
constexpr int kMaxRecordsLoad = 128;  // the most a file may hold to be read (1.1.4 wrote up to 128)
constexpr int kMaxSessions = 16;
constexpr uint32_t kNoAt = 0xFFFFFFFFu;
constexpr uint8_t kNoResult = 0xFF;

// The outcome of one request, as the core reads it (INTERFACE-1.1.4.md).
enum Outcome : uint8_t {
    kNone = 0,
    kApplied = 1,         // every part of it was seen applied (confirmed, or followed to the end)
    kNotSeen = 2,         // given to the game; nothing of it seen applied in 120 s, and nothing else moved what was watched
    kPartly = 3,          // a part seen applied, or not followable to the end, or something else moved what was watched
    kNotDone = 4,         // nothing of it was given to the game (refused before, or the game refused the submit)
    kUnknownForGood = 5,  // given to the game, and the session ended before its outcome was known
    kStillPending = 6,    // given to the game; this session is still waiting for / following it
};
const char* outcome_name(uint8_t o);

// Record flags.
enum : uint8_t {
    kFlagIntoCash = 0x01,       // a refund asked for the bank, paid into cash (the bank was full)
    kFlagClosedWhile = 0x02,    // the game closed (VISE shut the plugin down) while it was followed
    kFlagSettledAtStart = 0x04, // still pending when its session ended without a word (a crash): settled at a later start
    kFlagAnswered6 = 0x08,      // answered 6 ("unknown") at the time
    kFlagNoAnswer = 0x10,       // left unanswered at the time (a core without "at"): its timeout answered it
    kFlagGameRefused = 0x20,    // refused after its record was written (the game refused the submit, or a fault before it)
    kFlagInternalError = 0x40,  // (1.1.5) an internal error (C++ exception) came after its record was written: whether a
                                // part was given to the game is not known
};

// Session flags.
enum : uint32_t {
    kSessCovered = 0x01,  // every charge / refund this session gave to the game was written here BEFORE it was given:
                          // a request of this session that has no record was never given to the game
    kSessEndedClean = 0x02,  // VISE shut the plugin down (the game closed normally)
    kSessPruned = 0x04,      // some of its records were dropped (the file was full): no longer covered
    kSessCurrent = 0x08,     // the session running now
};

#pragma pack(push, 1)
struct Record {
    uint64_t sid;        // the session id
    uint32_t id;         // the core's request id (wallet_req.id)
    uint32_t at;         // the request's "at" (the plugin's tick clock ms when the core wrote it), kNoAt: none
    uint8_t op;          // 1 charge, 2 refund
    uint8_t outcome;     // Outcome
    uint8_t result;      // the answer the mailbox got (0..7), kNoResult: none (yet)
    uint8_t flags;       // kFlag*
    uint32_t seq;        // insertion order (the oldest is pruned first)
    int64_t amount;      // dollars asked
    int64_t seen;        // dollars seen applied
    int64_t before_cash;  // the game's counters just before it was given to the game (-1: not read)
    int64_t before_bank;
    uint64_t wall_ms;    // Unix ms of its last change
};
struct Session {
    uint64_t sid;
    uint32_t flags;    // kSess*
    uint32_t records;  // records of it kept
};
struct FileHeader {
    uint32_t magic;
    uint32_t version;
    uint64_t generation;  // one more on every save; the newer of main and tmp wins
    uint64_t last_sid;
    uint32_t n_sessions;
    uint32_t n_records;
    uint32_t next_seq;
    uint32_t crc;
    uint32_t file_bytes;
    uint8_t reserved[20];
};
#pragma pack(pop)
static_assert(sizeof(Record) == 64, "record layout");
static_assert(sizeof(Session) == 16, "session layout");
static_assert(sizeof(FileHeader) == 64, "header layout");
constexpr uint32_t kMaxFileBytes = sizeof(FileHeader) + kMaxSessions * sizeof(Session) + kMaxRecords * sizeof(Record);

uint32_t crc32(const void* data, size_t n, uint32_t crc = 0);

// What load() found.
enum class Source { Fresh, Main, Tmp, LostTorn, LostOtherFormat, LostUnreadable };
const char* source_name(Source s);

// Test hook (walletlink_test only): save() stops right after step `step` as if the process died there (1 tmp created,
// 2 half of the bytes written, 3 all bytes written, 4 flushed, 5 closed, 6 renamed), or fails at it (`fail`). 0: off.
void set_test_fault(int step, bool fail);

class Journal {
public:
    // Reads the file (main, else a complete newer tmp). Never fails: a torn or foreign file is set aside and the journal
    // starts empty (Source::Lost*). *text gets one line for the log.
    Source load(const std::wstring& main_path, std::string* text);
    // Starts a session: its id is max(now_ms, last + 1). Records of earlier sessions still pending become UnknownForGood
    // (kFlagSettledAtStart); the earlier current session loses kSessCurrent. A 17th session drops the oldest with its
    // records. *settled counts the records settled. Call save() after.
    uint64_t begin_session(uint64_t now_ms, int* settled);
    // Insert or update by (sid, id). The 129th record drops the oldest record that is not pending (its session loses
    // kSessCovered and gets kSessPruned). false: no room (every record pending; cannot happen with one at a time).
    bool put(const Record& r);
    void remove(uint64_t sid, uint32_t id);
    const Record* find(uint64_t sid, uint32_t id) const;
    Session* session(uint64_t sid);
    // Writes the file (see the top). false: not written; *text says where it stopped. The journal in memory is kept.
    bool save(std::string* text);

    uint64_t current() const { return current_; }
    int n_records() const { return n_records_; }
    int n_sessions() const { return n_sessions_; }
    const Record& record(int i) const { return records_[i]; }  // in insertion order
    const Session& session_at(int i) const { return sessions_[i]; }  // oldest first
    uint64_t generation() const { return generation_; }
    const std::wstring& path() const { return path_; }

private:
    void drop_record(int i);
    std::wstring path_;
    uint64_t generation_ = 0;
    uint64_t last_sid_ = 0;
    uint64_t current_ = 0;
    uint32_t next_seq_ = 1;
    int n_records_ = 0;
    int n_sessions_ = 0;
    Record records_[kMaxRecordsLoad] = {};
    Session sessions_[kMaxSessions] = {};
};

// Unix ms now (GetSystemTimeAsFileTime).
uint64_t unix_ms_now();

}  // namespace vlj
