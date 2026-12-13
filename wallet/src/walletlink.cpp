// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - walletlink.cpp: the request finder, the id rule, (1.1.0) the money plan and confirmation rules, and
// the bounded file reader (no game involved).
// The JSON grammar checked here is the one VISE's own storage parser accepts (plugins/luau/src/storage.cpp,
// JsonParser): objects, arrays, strings with \" \\ \/ \b \f \n \r \t \uXXXX escapes (surrogates paired), numbers
// -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)?, true, false, null; whitespace is space, tab, CR and LF; nothing may
// follow the top-level value.
#include "walletlink.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <cstring>

namespace vlw {

const char* result_name(int32_t result) {
    switch (result) {
    case kResultOk: return "ok";
    case kResultNotEnoughMoney: return "not enough money";
    case kResultUnavailable: return "money feature unavailable";
    case kResultBadRequest: return "bad request";
    case kResultNotReady: return "game not ready";
    case kResultFault: return "fault during the operation";
    case kResultUnknown: return "outcome unknown";
    case kResultChangesOff: return "money changes off";
    default: return "?";
    }
}

const char* op_name(Op op) {
    switch (op) {
    case Op::Ping: return "ping";
    case Op::Charge: return "charge";
    case Op::Refund: return "refund";
    default: return "?";
    }
}

const char* target_name(Target to) {
    switch (to) {
    case Target::Bank: return "bank";
    case Target::Cash: return "cash";
    }
    return "?";
}

namespace {

// Deeper nesting than this is treated as malformed (vise.storage itself never writes more than 10 levels).
constexpr int kMaxDepth = 64;

class Parser {
public:
    explicit Parser(std::string_view text) : s_(text) {}

    size_t pos() const { return pos_; }
    bool at_end() const { return pos_ >= s_.size(); }
    char peek() const { return pos_ < s_.size() ? s_[pos_] : '\0'; }

    void ws() {
        while (pos_ < s_.size()) {
            const char c = s_[pos_];
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n') ++pos_;
            else break;
        }
    }

    bool eat(char c) {
        if (pos_ < s_.size() && s_[pos_] == c) {
            ++pos_;
            return true;
        }
        return false;
    }

    // A string at pos_. Decoded into *out when out is not null.
    bool string(std::string* out) {
        if (!eat('"')) return false;
        if (out) out->clear();
        while (pos_ < s_.size()) {
            const char c = s_[pos_++];
            if (c == '"') return true;
            if (static_cast<unsigned char>(c) < 0x20u) return false;
            if (c != '\\') {
                if (out) out->push_back(c);
                continue;
            }
            if (pos_ >= s_.size()) return false;
            const char e = s_[pos_++];
            char plain = 0;
            switch (e) {
            case '"': plain = '"'; break;
            case '\\': plain = '\\'; break;
            case '/': plain = '/'; break;
            case 'b': plain = '\b'; break;
            case 'f': plain = '\f'; break;
            case 'n': plain = '\n'; break;
            case 'r': plain = '\r'; break;
            case 't': plain = '\t'; break;
            case 'u': {
                uint32_t cp = 0;
                if (!hex4(&cp)) return false;
                if (cp >= 0xD800u && cp <= 0xDBFFu) {
                    if (!eat('\\') || !eat('u')) return false;
                    uint32_t low = 0;
                    if (!hex4(&low) || low < 0xDC00u || low > 0xDFFFu) return false;
                    cp = 0x10000u + (((cp - 0xD800u) << 10) | (low - 0xDC00u));
                } else if (cp >= 0xDC00u && cp <= 0xDFFFu) {
                    return false;
                }
                if (out) utf8(cp, out);
                continue;
            }
            default: return false;
            }
            if (out) out->push_back(plain);
        }
        return false;  // no closing quote
    }

    // A number at pos_; *token gets its text.
    bool number(std::string_view* token) {
        const size_t start = pos_;
        eat('-');
        if (at_end()) return false;
        if (s_[pos_] == '0') {
            ++pos_;
        } else if (s_[pos_] >= '1' && s_[pos_] <= '9') {
            while (!at_end() && digit(s_[pos_])) ++pos_;
        } else {
            return false;
        }
        if (eat('.')) {
            if (at_end() || !digit(s_[pos_])) return false;
            while (!at_end() && digit(s_[pos_])) ++pos_;
        }
        if (!at_end() && (s_[pos_] == 'e' || s_[pos_] == 'E')) {
            ++pos_;
            if (!at_end() && (s_[pos_] == '+' || s_[pos_] == '-')) ++pos_;
            if (at_end() || !digit(s_[pos_])) return false;
            while (!at_end() && digit(s_[pos_])) ++pos_;
        }
        if (token) *token = s_.substr(start, pos_ - start);
        return true;
    }

    // Any value at pos_ (leading whitespace allowed), checked and skipped.
    bool value(int depth) {
        if (depth > kMaxDepth) return false;
        ws();
        switch (peek()) {
        case '"': return string(nullptr);
        case 't': return literal("true");
        case 'f': return literal("false");
        case 'n': return literal("null");
        case '[': {
            ++pos_;
            ws();
            if (eat(']')) return true;
            for (;;) {
                if (!value(depth + 1)) return false;
                ws();
                if (eat(']')) return true;
                if (!eat(',')) return false;
            }
        }
        case '{': {
            ++pos_;
            ws();
            if (eat('}')) return true;
            for (;;) {
                ws();
                if (!string(nullptr)) return false;
                ws();
                if (!eat(':')) return false;
                if (!value(depth + 1)) return false;
                ws();
                if (eat('}')) return true;
                if (!eat(',')) return false;
            }
        }
        default: {
            const char c = peek();
            if (c == '-' || digit(c)) return number(nullptr);
            return false;
        }
        }
    }

private:
    static bool digit(char c) { return c >= '0' && c <= '9'; }

    bool literal(std::string_view lit) {
        if (s_.size() - pos_ < lit.size() || s_.substr(pos_, lit.size()) != lit) return false;
        pos_ += lit.size();
        return true;
    }

    bool hex4(uint32_t* out) {
        if (s_.size() - pos_ < 4u) return false;
        uint32_t v = 0;
        for (int i = 0; i < 4; ++i) {
            const char c = s_[pos_++];
            uint32_t d = 0;
            if (c >= '0' && c <= '9') d = static_cast<uint32_t>(c - '0');
            else if (c >= 'a' && c <= 'f') d = 10u + static_cast<uint32_t>(c - 'a');
            else if (c >= 'A' && c <= 'F') d = 10u + static_cast<uint32_t>(c - 'A');
            else return false;
            v = (v << 4) | d;
        }
        *out = v;
        return true;
    }

    static void utf8(uint32_t cp, std::string* out) {
        if (cp <= 0x7Fu) {
            out->push_back(static_cast<char>(cp));
        } else if (cp <= 0x7FFu) {
            out->push_back(static_cast<char>(0xC0u | (cp >> 6)));
            out->push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        } else if (cp <= 0xFFFFu) {
            out->push_back(static_cast<char>(0xE0u | (cp >> 12)));
            out->push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
            out->push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        } else {
            out->push_back(static_cast<char>(0xF0u | (cp >> 18)));
            out->push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
            out->push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
            out->push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        }
    }

    std::string_view s_;
    size_t pos_ = 0;
};

// A whole number written as plain digits (no fraction, no exponent), as vise.storage writes every whole number up to
// 2^53. false when the token is not of that form or does not fit an int64.
bool parse_whole(std::string_view token, int64_t* out) {
    if (token.empty()) return false;
    bool neg = false;
    size_t i = 0;
    if (token[0] == '-') {
        neg = true;
        i = 1;
    }
    if (i >= token.size()) return false;
    uint64_t v = 0;
    for (; i < token.size(); ++i) {
        const char c = token[i];
        if (c < '0' || c > '9') return false;
        const uint64_t d = static_cast<uint64_t>(c - '0');
        if (v > (UINT64_MAX - d) / 10u) return false;
        v = v * 10u + d;
    }
    if (neg) {
        if (v > static_cast<uint64_t>(INT64_MAX) + 1u) return false;
        *out = v == static_cast<uint64_t>(INT64_MAX) + 1u ? INT64_MIN : -static_cast<int64_t>(v);
    } else {
        if (v > static_cast<uint64_t>(INT64_MAX)) return false;
        *out = static_cast<int64_t>(v);
    }
    return true;
}

// The members of the wallet_req object (known to be valid JSON already).
struct Fields {
    bool is_object = false;
    bool has_id = false, id_number = false;
    std::string_view id_token;
    bool has_op = false, op_string = false;
    std::string op;
    bool has_amount = false, amount_number = false;
    std::string_view amount_token;
    bool has_to = false, to_string = false;  // (1.1.0)
    std::string to;
    bool has_at = false, at_number = false;  // (1.1.2)
    std::string_view at_token;
    bool has_sid = false, sid_number = false;  // (1.1.4)
    std::string_view sid_token;
};

bool read_fields(std::string_view raw, Fields* f) {
    Parser p(raw);
    p.ws();
    if (!p.eat('{')) return true;  // not an object: is_object stays false
    f->is_object = true;
    p.ws();
    if (p.eat('}')) return true;
    std::string key;
    for (;;) {
        p.ws();
        if (!p.string(&key)) return false;
        p.ws();
        if (!p.eat(':')) return false;
        p.ws();
        const char c = p.peek();
        if (key == "id" || key == "amount" || key == "at" || key == "sid") {
            const int which = key == "id" ? 0 : key == "amount" ? 1 : key == "at" ? 2 : 3;
            bool& has = which == 0 ? f->has_id : which == 1 ? f->has_amount : which == 2 ? f->has_at : f->has_sid;
            bool& isNumber = which == 0 ? f->id_number : which == 1 ? f->amount_number : which == 2 ? f->at_number : f->sid_number;
            std::string_view& token = which == 0 ? f->id_token : which == 1 ? f->amount_token : which == 2 ? f->at_token : f->sid_token;
            has = true;  // the last of duplicate keys counts
            if (c == '-' || (c >= '0' && c <= '9')) {
                isNumber = true;
                if (!p.number(&token)) return false;
            } else {
                isNumber = false;
                token = {};
                if (!p.value(1)) return false;
            }
        } else if (key == "op" || key == "to") {
            const bool isOp = key == "op";
            bool& has = isOp ? f->has_op : f->has_to;
            bool& isString = isOp ? f->op_string : f->to_string;
            std::string& text = isOp ? f->op : f->to;
            has = true;  // the last of duplicate keys counts
            if (c == '"') {
                isString = true;
                if (!p.string(&text)) return false;
            } else {
                isString = false;
                text.clear();
                if (!p.value(1)) return false;
            }
        } else {
            if (!p.value(1)) return false;
        }
        p.ws();
        if (p.eat('}')) return true;
        if (!p.eat(',')) return false;
    }
}

}  // namespace

Find find_wallet_request(std::string_view json, Request* out, std::string_view* raw) {
    *out = Request{};
    if (raw) *raw = {};
    Parser p(json);
    p.ws();
    if (!p.eat('{')) return Find::NoRequest;
    bool found = false;
    size_t rawStart = 0, rawEnd = 0;
    p.ws();
    if (!p.eat('}')) {
        std::string key;
        for (;;) {
            p.ws();
            if (!p.string(&key)) return Find::NoRequest;
            p.ws();
            if (!p.eat(':')) return Find::NoRequest;
            p.ws();
            const size_t start = p.pos();
            if (!p.value(1)) return Find::NoRequest;
            if (key == "wallet_req") {  // the last of duplicate keys counts
                found = true;
                rawStart = start;
                rawEnd = p.pos();
            }
            p.ws();
            if (p.eat('}')) break;
            if (!p.eat(',')) return Find::NoRequest;
        }
    }
    p.ws();
    if (!p.at_end()) return Find::NoRequest;  // something after the top-level object
    if (!found) return Find::NoRequest;

    const std::string_view value = json.substr(rawStart, rawEnd - rawStart);
    if (raw) *raw = value;
    Fields f;
    if (!read_fields(value, &f)) return Find::NoRequest;  // cannot happen after the check above; kept as a guard
    if (!f.is_object || !f.has_id || !f.id_number) return Find::NoValidId;
    int64_t id = 0;
    if (!parse_whole(f.id_token, &id) || id < 1 || id > static_cast<int64_t>(UINT32_MAX)) return Find::NoValidId;
    out->id = static_cast<uint32_t>(id);

    if (!f.has_op) {
        out->problem = "no op";
        return Find::Found;
    }
    if (!f.op_string) {
        out->problem = "op is not a string";
        return Find::Found;
    }
    if (f.op == "ping") out->op = Op::Ping;
    else if (f.op == "charge") out->op = Op::Charge;
    else if (f.op == "refund") out->op = Op::Refund;
    else {
        out->problem = "unknown op";
        return Find::Found;
    }

    if (f.has_amount && f.amount_number) {
        int64_t amount = 0;
        if (parse_whole(f.amount_token, &amount)) {
            out->has_amount = true;
            out->amount = amount;
        }
    }
    if (out->op == Op::Ping) return Find::Found;  // a ping needs no amount (nor a "to"); one that is there is not looked at
    if (!f.has_amount) out->problem = "no amount";
    else if (!f.amount_number) out->problem = "amount is not a number";
    else if (!out->has_amount) out->problem = "amount is not a whole number (or out of range)";
    else if (out->amount < 1) out->problem = "amount is below 1";
    else if (out->amount > kMaxAmount) out->problem = "amount is above 2000000000";
    if (!out->problem.empty()) return Find::Found;
    if (f.has_to) {
        // (1.1.0) "to": where a refund goes. A charge has no "to": it always takes cash first, then the bank.
        out->has_to = true;
        if (out->op == Op::Charge) out->problem = "to is for refunds only (a charge takes cash first, then the bank)";
        else if (!f.to_string) out->problem = "to is not a string";
        else if (f.to == "bank") out->to = Target::Bank;
        else if (f.to == "cash") out->to = Target::Cash;
        else out->problem = "to must be \"cash\" or \"bank\"";
        if (!out->problem.empty()) return Find::Found;
    }  // no "to": a refund goes to the bank, as in 1.0.x
    if (f.has_at) {
        // (1.1.2) "at": the mailbox's clock_ms when the core wrote the request (milliseconds, a whole number 0..2^53).
        int64_t at = -1;
        if (!f.at_number || !parse_whole(f.at_token, &at) || at < 0 || at > 9007199254740992LL)
            out->problem = "at is not a whole number of milliseconds (0 to 2^53)";
        else {
            out->has_at = true;
            out->at = static_cast<uint64_t>(at);
        }
        if (!out->problem.empty()) return Find::Found;
    }
    if (f.has_sid) {
        // (1.1.4) "sid": the session id the core read from the mailbox's extension when it wrote the request.
        int64_t sid = -1;
        if (!f.sid_number || !parse_whole(f.sid_token, &sid) || sid < 1 || sid > 9007199254740992LL)
            out->problem = "sid is not a whole number from 1 to 2^53";
        else {
            out->has_sid = true;
            out->sid = static_cast<uint64_t>(sid);
        }
    }
    return Find::Found;
}

Decision decide(Find found, const Request& request, uint32_t last_handled) {
    if (found == Find::NoRequest) return Decision::Nothing;
    if (found == Find::NoValidId) return Decision::IgnoreNoId;
    return is_new_request(request.id, last_handled) ? Decision::Handle : Decision::IgnoreOld;
}

bool RequestTracker::first_look(ReadStatus status, std::string_view text) {
    if (started_) return true;
    if (status == ReadStatus::Failed) return false;
    started_ = true;
    last_ = baseline_ = 0;
    first_find_ = Find::NoRequest;
    last_raw_.clear();
    if (status != ReadStatus::Ok) return true;  // no file, or over the size limit: nothing to take
    Request rq;
    std::string_view raw;
    first_find_ = find_wallet_request(text, &rq, &raw);
    if (first_find_ != Find::NoRequest) last_raw_.assign(raw.data(), raw.size());
    if (first_find_ == Find::Found) last_ = baseline_ = rq.id;  // left from an earlier session: taken as handled
    return true;
}

Decision RequestTracker::next(std::string_view text, Request* request, std::string_view* raw) {
    *request = Request{};
    if (raw) *raw = {};
    if (!started_) return Decision::Nothing;
    std::string_view r;
    const Find found = find_wallet_request(text, request, &r);
    if (raw) *raw = r;
    if (found == Find::NoRequest) {
        last_raw_.clear();
        return Decision::Nothing;
    }
    if (r == last_raw_) return Decision::Nothing;  // the same wallet_req as at the last look: already dealt with
    last_raw_.assign(r.data(), r.size());
    const Decision d = decide(found, *request, last_);
    if (d == Decision::Handle) last_ = request->id;
    return d;
}

// ---- (1.1.0) the money plan and the confirmations ----------------------------------------------------------------------

bool split_charge(int64_t amount, int64_t cash_have, int64_t bank_have, Split* out) {
    *out = Split{};
    if (amount < 1 || cash_have < 0 || bank_have < 0) return false;
    const int64_t from_cash = amount < cash_have ? amount : cash_have;
    const int64_t from_bank = amount - from_cash;
    if (from_bank > bank_have) return false;
    out->from_cash = from_cash;
    out->from_bank = from_bank;
    return true;
}

bool plan_takes(const int64_t* q, int n, int64_t need, int64_t* take_out) {
    for (int i = 0; i < n; ++i) take_out[i] = 0;
    if (need < 0) return false;
    for (int i = 0; i < n; ++i)
        if (q[i] < 0) return false;
    int64_t left = need;
    for (int i = 0; i < n && left > 0; ++i) {
        const int64_t take = left < q[i] ? left : q[i];
        take_out[i] = take;
        left -= take;
    }
    if (left == 0) return true;
    for (int i = 0; i < n; ++i) take_out[i] = 0;
    return false;
}

Placement placement_from_bytes(const unsigned char* bytes) {
    Placement p;
    std::memcpy(&p.parent_lo, bytes + 0x00, 8);
    std::memcpy(&p.parent_hi, bytes + 0x08, 8);
    std::memcpy(&p.qty, bytes + 0x20, 8);
    std::memcpy(&p.slot, bytes + 0x30, 4);
    return p;
}

bool placement_usable(const Placement& p) { return p.slot != 0 && p.parent_lo != 0 && p.parent_hi != 0 && p.qty > 0; }

int64_t placements_room(const Placement* p, int n, int* usable) {
    int64_t room = 0;
    int count = 0;
    for (int i = 0; i < n; ++i) {
        if (!placement_usable(p[i])) continue;
        ++count;
        room = p[i].qty > kMaxAmount + 1 - room ? kMaxAmount + 1 : room + p[i].qty;
    }
    if (usable) *usable = count;
    return room;
}

// ---- (1.1.2) confirmation by each change's own effect, the tick clock, the verdict and the answer ----------------------

StepWatch step_watch(int64_t before, int64_t delta) {
    StepWatch w;
    w.last = before;
    w.delta = delta;
    return w;
}

Step step_observe(StepWatch* w, bool found, int64_t now) {
    if (w->landed) return Step::Landed;
    if (w->lost) return Step::Lost;
    if (!found) {
        // A stack the game deleted: ours only when its last quantity was exactly what the remove takes.
        if (w->delta < 0 && w->last + w->delta == 0) {
            w->landed = true;
            w->last = 0;
            return Step::Landed;
        }
        w->lost = true;
        return Step::Lost;
    }
    if (now - w->last == w->delta) {
        w->landed = true;
        w->last = now;
        return Step::Landed;
    }
    if (now == w->last) return Step::NotYet;
    ++w->others;
    w->last = now;
    return Step::Other;
}

const char* step_name(Step s) {
    switch (s) {
    case Step::NotYet: return "not yet";
    case Step::Landed: return "landed";
    case Step::Other: return "moved by something else";
    case Step::Lost: return "lost";
    }
    return "?";
}

void TickClock::add(double dt_seconds) {
    double dt = dt_seconds;
    if (!(dt > 0.0)) dt = 0.0;  // NaN, 0 and below
    if (dt > kMaxTickDt) dt = kMaxTickDt;
    carry += dt * 1000.0;
    if (carry >= 1.0) {
        const double whole = static_cast<double>(static_cast<uint64_t>(carry));
        ms += static_cast<uint64_t>(whole);
        carry -= whole;
    }
}

int64_t request_age_ms(bool has_at, uint64_t at, uint64_t clock_ms, int64_t file_age_ms) {
    if (has_at) return clock_ms > at ? static_cast<int64_t>(clock_ms - at) : 0;
    return file_age_ms < 0 ? 0 : file_age_ms;
}

Verdict confirm_verdict(int total, int landed, int lost, bool partial, uint64_t waited_ms, uint64_t limit_ms) {
    if (total <= 0) return Verdict::Unknown;  // nothing to watch: cannot be confirmed
    if (landed >= total && !partial) return Verdict::Confirmed;
    if (landed + lost >= total) return Verdict::Unknown;  // every watch settled, some lost or the charge was cut short
    if (waited_ms >= limit_ms) return Verdict::Unknown;
    return Verdict::Waiting;
}

const char* verdict_name(Verdict v) {
    switch (v) {
    case Verdict::Waiting: return "waiting";
    case Verdict::Confirmed: return "confirmed";
    case Verdict::Unknown: return "unknown";
    }
    return "?";
}

Answer answer_for(Verdict v, bool has_at) {
    Answer a;
    if (v == Verdict::Confirmed) {
        a.now = true;
        a.result = kResultOk;
    } else if (v == Verdict::Unknown) {
        a.now = has_at;  // a core without "at" does not know 6: its own timeout answers it ("timeout", unsure)
        a.result = kResultUnknown;
    }
    return a;
}

Late late_outcome(int total, int landed, int lost, bool cut_short, int others) {
    // (1.1.3, review L1) A change by something else on a watched number can hide ours (same frame: the number moved
    // by the sum), so "applied" and "not seen" are only said when nothing else moved one.
    const bool clean = lost == 0 && !cut_short && others <= 0;
    if (total > 0 && landed >= total && clean) return Late::Applied;
    if (landed == 0 && clean) return Late::NotSeen;
    return Late::Partly;
}

const char* late_name(Late l) {
    switch (l) {
    case Late::Applied: return "applied in full";
    case Late::NotSeen: return "not seen applied";
    case Late::Partly: return "partly applied, or not followed to the end";
    }
    return "?";
}

ReadStatus read_file_bounded(const wchar_t* path, size_t max_bytes, std::string* out) {
    out->clear();
    HANDLE h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (h == INVALID_HANDLE_VALUE) {
        const DWORD e = GetLastError();
        return (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) ? ReadStatus::Missing : ReadStatus::Failed;
    }
    ReadStatus status = ReadStatus::Ok;
    LARGE_INTEGER size{};
    if (!GetFileSizeEx(h, &size) || size.QuadPart < 0) {
        status = ReadStatus::Failed;
    } else if (static_cast<unsigned long long>(size.QuadPart) > max_bytes) {
        status = ReadStatus::TooBig;
    } else {
        const size_t n = static_cast<size_t>(size.QuadPart);
        out->resize(n);
        size_t done = 0;
        while (done < n) {
            DWORD got = 0;
            const DWORD want = static_cast<DWORD>(n - done);
            if (!ReadFile(h, out->data() + done, want, &got, nullptr)) {
                status = ReadStatus::Failed;
                break;
            }
            if (got == 0) break;  // shorter than its size said: what was read is all there is
            done += got;
        }
        out->resize(done);
    }
    CloseHandle(h);
    if (status != ReadStatus::Ok) out->clear();
    return status;
}

}  // namespace vlw
