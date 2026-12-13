// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - journal.cpp (1.1.4): the outcome file (journal.h). No game involved.
#include "journal.h"
#include "walletlink.h"  // vlw::read_file_bounded

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <cstdio>
#include <cstring>
#include <vector>

namespace vlj {
namespace {

int g_faultStep = 0;
bool g_faultFail = false;

uint32_t g_crcTable[256];
bool g_crcReady = false;

void crcInit() {
    for (uint32_t i = 0; i < 256; ++i) {
        uint32_t c = i;
        for (int k = 0; k < 8; ++k) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        g_crcTable[i] = c;
    }
    g_crcReady = true;
}

enum class Check { Ok, Torn, OtherFormat };

// Is `b` a whole journal file of this version? (journal.h: the layout.)
Check check(const std::string& b, FileHeader* h) {
    if (b.size() < sizeof(FileHeader)) return Check::Torn;
    std::memcpy(h, b.data(), sizeof(FileHeader));
    if (h->magic != kMagic) return Check::Torn;
    if (h->version != kVersion) return Check::OtherFormat;
    if (h->file_bytes != b.size() || h->n_sessions > static_cast<uint32_t>(kMaxSessions) ||
        h->n_records > static_cast<uint32_t>(kMaxRecordsLoad))
        return Check::Torn;
    if (b.size() != sizeof(FileHeader) + h->n_sessions * sizeof(Session) + h->n_records * sizeof(Record)) return Check::Torn;
    std::string copy = b;
    std::memset(&copy[offsetof(FileHeader, crc)], 0, 4);
    if (crc32(copy.data(), copy.size()) != h->crc) return Check::Torn;
    return Check::Ok;
}

std::string narrow(const std::wstring& w) {
    std::string s;
    for (wchar_t c : w) s += (c < 128) ? static_cast<char>(c) : '?';
    return s;
}

}  // namespace

uint32_t crc32(const void* data, size_t n, uint32_t crc) {
    if (!g_crcReady) crcInit();
    const auto* p = static_cast<const unsigned char*>(data);
    crc = ~crc;
    for (size_t i = 0; i < n; ++i) crc = g_crcTable[(crc ^ p[i]) & 0xFFu] ^ (crc >> 8);
    return ~crc;
}

const char* outcome_name(uint8_t o) {
    switch (o) {
    case kNone: return "none";
    case kApplied: return "applied";
    case kNotSeen: return "not_seen";
    case kPartly: return "partly";
    case kNotDone: return "not_done";
    case kUnknownForGood: return "unknown_for_good";
    case kStillPending: return "still_pending";
    default: return "?";
    }
}

const char* source_name(Source s) {
    switch (s) {
    case Source::Fresh: return "no file yet: a new journal";
    case Source::Main: return "the file";
    case Source::Tmp: return "the newer complete .tmp (the last save stopped before its rename)";
    case Source::LostTorn: return "the file was torn or damaged: set aside as .bad; a new journal";
    case Source::LostOtherFormat: return "the file is of another format: set aside as .other; a new journal";
    case Source::LostUnreadable: return "the file could not be read: a new journal (the file left as it is)";
    }
    return "?";
}

void set_test_fault(int step, bool fail) {
    g_faultStep = step;
    g_faultFail = fail;
}

uint64_t unix_ms_now() {
    FILETIME ft{};
    GetSystemTimeAsFileTime(&ft);
    const uint64_t t = (static_cast<uint64_t>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
    return t > 116444736000000000ull ? (t - 116444736000000000ull) / 10000ull : 0;
}

Source Journal::load(const std::wstring& main_path, std::string* text) {
    path_ = main_path;
    *this = Journal{};
    path_ = main_path;
    const std::wstring tmp = main_path + L".tmp";
    std::string mb, tb;
    const vlw::ReadStatus ms = vlw::read_file_bounded(main_path.c_str(), 65536, &mb);
    const vlw::ReadStatus ts = vlw::read_file_bounded(tmp.c_str(), 65536, &tb);
    FileHeader mh{}, th{};
    const Check mc = ms == vlw::ReadStatus::Ok ? check(mb, &mh) : Check::Torn;
    const Check tc = ts == vlw::ReadStatus::Ok ? check(tb, &th) : Check::Torn;
    const bool mainOk = ms == vlw::ReadStatus::Ok && mc == Check::Ok;
    const bool tmpOk = ts == vlw::ReadStatus::Ok && tc == Check::Ok;
    const std::string* use = nullptr;
    const FileHeader* uh = nullptr;
    Source src = Source::Fresh;
    if (mainOk && (!tmpOk || mh.generation >= th.generation)) {
        use = &mb;
        uh = &mh;
        src = Source::Main;
    } else if (tmpOk) {
        use = &tb;
        uh = &th;
        src = Source::Tmp;
    }
    if (ts != vlw::ReadStatus::Missing && src != Source::Tmp) DeleteFileW(tmp.c_str());  // torn or older: not needed
    if (use) {
        generation_ = uh->generation;
        last_sid_ = uh->last_sid;
        next_seq_ = uh->next_seq ? uh->next_seq : 1;
        n_sessions_ = static_cast<int>(uh->n_sessions);
        n_records_ = static_cast<int>(uh->n_records);
        const char* p = use->data() + sizeof(FileHeader);
        std::memcpy(sessions_, p, n_sessions_ * sizeof(Session));
        p += n_sessions_ * sizeof(Session);
        std::memcpy(records_, p, n_records_ * sizeof(Record));
        // (1.1.5) A 1.1.4 file may hold up to 128 records: the oldest finished ones go (their sessions are then pruned).
        while (n_records_ > kMaxRecords) {
            int victim = -1;
            for (int i = 0; i < n_records_ && victim < 0; ++i)
                if (records_[i].outcome != kStillPending) victim = i;
            if (victim < 0) victim = 0;
            drop_record(victim);
        }
    } else if (ms == vlw::ReadStatus::Ok || ms == vlw::ReadStatus::TooBig) {
        const bool other = ms == vlw::ReadStatus::Ok && mc == Check::OtherFormat;
        src = other ? Source::LostOtherFormat : Source::LostTorn;
        const std::wstring aside = main_path + (other ? L".other" : L".bad");
        MoveFileExW(main_path.c_str(), aside.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
    } else if (ms == vlw::ReadStatus::Failed) {
        src = Source::LostUnreadable;
    }
    char buf[400];
    snprintf(buf, sizeof(buf), "outcome journal %s: %s; generation %llu, %d session(s), %d record(s), last session %llu",
             narrow(main_path).c_str(), source_name(src), static_cast<unsigned long long>(generation_), n_sessions_,
             n_records_, static_cast<unsigned long long>(last_sid_));
    if (text) *text = buf;
    return src;
}

uint64_t Journal::begin_session(uint64_t now_ms, int* settled) {
    int n = 0;
    for (int i = 0; i < n_records_; ++i) {
        Record& r = records_[i];
        if (r.outcome == kStillPending) {
            r.outcome = kUnknownForGood;
            r.flags |= kFlagSettledAtStart;
            ++n;
        }
    }
    for (int i = 0; i < n_sessions_; ++i) sessions_[i].flags &= ~kSessCurrent;
    if (n_sessions_ == kMaxSessions) {
        const uint64_t old = sessions_[0].sid;
        for (int i = n_records_ - 1; i >= 0; --i)
            if (records_[i].sid == old) drop_record(i);
        for (int i = 1; i < n_sessions_; ++i) sessions_[i - 1] = sessions_[i];
        --n_sessions_;
    }
    const uint64_t sid = now_ms > last_sid_ ? now_ms : last_sid_ + 1;
    sessions_[n_sessions_++] = Session{sid, kSessCovered | kSessCurrent, 0};
    current_ = sid;
    last_sid_ = sid;
    if (settled) *settled = n;
    return sid;
}

Session* Journal::session(uint64_t sid) {
    for (int i = 0; i < n_sessions_; ++i)
        if (sessions_[i].sid == sid) return &sessions_[i];
    return nullptr;
}

const Record* Journal::find(uint64_t sid, uint32_t id) const {
    for (int i = 0; i < n_records_; ++i)
        if (records_[i].sid == sid && records_[i].id == id) return &records_[i];
    return nullptr;
}

void Journal::drop_record(int i) {
    if (Session* s = session(records_[i].sid)) {
        if (s->records) --s->records;
        s->flags = (s->flags & ~kSessCovered) | kSessPruned;
    }
    for (int k = i + 1; k < n_records_; ++k) records_[k - 1] = records_[k];
    --n_records_;
}

void Journal::remove(uint64_t sid, uint32_t id) {
    for (int i = 0; i < n_records_; ++i) {
        if (records_[i].sid != sid || records_[i].id != id) continue;
        if (Session* s = session(sid))
            if (s->records) --s->records;
        for (int k = i + 1; k < n_records_; ++k) records_[k - 1] = records_[k];
        --n_records_;
        return;
    }
}

bool Journal::put(const Record& r) {
    for (int i = 0; i < n_records_; ++i) {
        if (records_[i].sid == r.sid && records_[i].id == r.id) {
            const uint32_t seq = records_[i].seq;
            records_[i] = r;
            records_[i].seq = seq;
            return true;
        }
    }
    if (n_records_ == kMaxRecords) {
        int victim = -1;
        for (int i = 0; i < n_records_ && victim < 0; ++i)
            if (records_[i].outcome != kStillPending) victim = i;
        if (victim < 0) return false;
        drop_record(victim);
    }
    records_[n_records_] = r;
    records_[n_records_].seq = next_seq_++;
    ++n_records_;
    if (Session* s = session(r.sid)) ++s->records;
    return true;
}

bool Journal::save(std::string* text) {
    FileHeader h{};
    h.magic = kMagic;
    h.version = kVersion;
    h.generation = generation_ + 1;
    h.last_sid = last_sid_;
    h.n_sessions = static_cast<uint32_t>(n_sessions_);
    h.n_records = static_cast<uint32_t>(n_records_);
    h.next_seq = next_seq_;
    h.file_bytes = static_cast<uint32_t>(sizeof(FileHeader) + n_sessions_ * sizeof(Session) + n_records_ * sizeof(Record));
    std::vector<char> buf(h.file_bytes);
    std::memcpy(buf.data(), &h, sizeof(h));
    std::memcpy(buf.data() + sizeof(h), sessions_, n_sessions_ * sizeof(Session));
    std::memcpy(buf.data() + sizeof(h) + n_sessions_ * sizeof(Session), records_, n_records_ * sizeof(Record));
    h.crc = crc32(buf.data(), buf.size());
    std::memcpy(buf.data() + offsetof(FileHeader, crc), &h.crc, 4);

    const std::wstring tmp = path_ + L".tmp";
    auto stop = [&](int step) { return g_faultStep == step && !g_faultFail; };   // "the process died after this step"
    auto failAt = [&](int step) { return g_faultStep == step && g_faultFail; };  // "this step failed"
    char why[200] = "";
    HANDLE f = failAt(1) ? INVALID_HANDLE_VALUE
                         : CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) {
        snprintf(why, sizeof(why), "the .tmp could not be made (error %lu)", failAt(1) ? 5ul : GetLastError());
        if (text) *text = why;
        return false;
    }
    if (stop(1)) {
        CloseHandle(f);
        if (text) *text = "test: stopped after the .tmp was made";
        return false;
    }
    const DWORD half = static_cast<DWORD>(buf.size() / 2);
    DWORD wrote = 0;
    bool ok = WriteFile(f, buf.data(), half, &wrote, nullptr) && wrote == half;
    if (ok && stop(2)) {
        CloseHandle(f);
        if (text) *text = "test: stopped after half of the bytes were written";
        return false;
    }
    if (ok && failAt(2)) ok = false;
    DWORD wrote2 = 0;
    const DWORD rest = static_cast<DWORD>(buf.size()) - half;
    ok = ok && WriteFile(f, buf.data() + half, rest, &wrote2, nullptr) && wrote2 == rest && !failAt(3);
    if (ok && stop(3)) {
        CloseHandle(f);
        if (text) *text = "test: stopped after all bytes were written (not flushed, not renamed)";
        return false;
    }
    ok = ok && FlushFileBuffers(f) && !failAt(4);
    if (ok && stop(4)) {
        CloseHandle(f);
        if (text) *text = "test: stopped after the flush (not renamed)";
        return false;
    }
    const DWORD writeErr = ok ? 0 : GetLastError();
    CloseHandle(f);
    if (ok && stop(5)) {
        if (text) *text = "test: stopped after the close (not renamed)";
        return false;
    }
    if (!ok || failAt(5)) {
        DeleteFileW(tmp.c_str());
        snprintf(why, sizeof(why), "the .tmp could not be written in full (error %lu; disk full?)", writeErr ? writeErr : 112ul);
        if (text) *text = why;
        return false;
    }
    if (failAt(6) || !MoveFileExW(tmp.c_str(), path_.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        const DWORD e = failAt(6) ? 5ul : GetLastError();
        DeleteFileW(tmp.c_str());
        snprintf(why, sizeof(why), "the .tmp could not be renamed over the file (error %lu)", e);
        if (text) *text = why;
        return false;
    }
    generation_ = h.generation;
    if (stop(6)) {
        if (text) *text = "test: stopped after the rename";
        return false;
    }
    if (text) {
        snprintf(why, sizeof(why), "written: generation %llu, %d session(s), %d record(s), %u bytes",
                 static_cast<unsigned long long>(generation_), n_sessions_, n_records_, h.file_bytes);
        *text = why;
    }
    return true;
}

}  // namespace vlj
