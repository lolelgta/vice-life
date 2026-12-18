// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors.
//
// Vice Life pointer - pointer_core.cpp: see pointer_core.h.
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
#include <limits>

namespace vlp {

const char* reason_name(OffReason r) {
    switch (r) {
    case OffReason::None: return "none";
    case OffReason::Command: return "command";
    case OffReason::Heartbeat: return "heartbeat";
    case OffReason::HookFailed: return "hook_failed";
    case OffReason::Shutdown: return "shutdown";
    case OffReason::TickLost: return "tick_lost";
    case OffReason::ThreadFailed: return "thread_failed";
    }
    return "unknown";
}

// ---- the mailbox -----------------------------------------------------------------------------------------------------

void publish(volatile Mailbox* m, const Payload& p) noexcept {
    const uint32_t s = m->seq & ~1u;  // (a seq left odd by nothing: still made even below)
    m->seq = s + 1u;                   // odd: being written
    std::atomic_thread_fence(std::memory_order_release);
    m->flags = p.flags;
    m->x = p.x;
    m->y = p.y;
    m->w = p.w;
    m->h = p.h;
    m->dx = p.dx;
    m->dy = p.dy;
    m->wheel = p.wheel;
    m->buttons = p.buttons;
    m->owner = p.owner;
    m->session = p.session;
    m->time_ms = p.time_ms;
    std::atomic_thread_fence(std::memory_order_release);
    m->seq = s + 2u;  // even: whole
}

// ---- the virtual cursor ----------------------------------------------------------------------------------------------

int64_t floor_div(int64_t a, int64_t b) {
    int64_t q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) --q;
    return q;
}

namespace {
float clampf(double v, double lo, double hi) {
    if (!(v >= lo)) v = lo;  // (NaN too)
    if (v > hi) v = hi;
    return static_cast<float>(v);
}
int32_t clamp32(int64_t v) {
    if (v < std::numeric_limits<int32_t>::min()) return std::numeric_limits<int32_t>::min();
    if (v > std::numeric_limits<int32_t>::max()) return std::numeric_limits<int32_t>::max();
    return static_cast<int32_t>(v);
}
}  // namespace

void Model::reset_counters() {
    acc_dx = acc_dy = 0;
    wheel_raw = 0;
    buttons = 0;
}

void Model::set_client(int32_t cw, int32_t ch) {
    if (cw <= 0 || ch <= 0) return;
    w = cw;
    h = ch;
    if (!placed) {
        center();
        return;
    }
    x = clampf(x, 0.0, static_cast<double>(w - 1));
    y = clampf(y, 0.0, static_cast<double>(h - 1));
}

void Model::move(int32_t dx, int32_t dy) {
    acc_dx += static_cast<uint32_t>(dx);
    acc_dy += static_cast<uint32_t>(dy);
    if (w <= 0 || h <= 0) return;
    x = clampf(static_cast<double>(x) + dx, 0.0, static_cast<double>(w - 1));
    y = clampf(static_cast<double>(y) + dy, 0.0, static_cast<double>(h - 1));
}

void Model::move_to(int32_t cx, int32_t cy, int32_t dx, int32_t dy) {
    acc_dx += static_cast<uint32_t>(dx);
    acc_dy += static_cast<uint32_t>(dy);
    if (w <= 0 || h <= 0) return;
    x = clampf(static_cast<double>(cx), 0.0, static_cast<double>(w - 1));
    y = clampf(static_cast<double>(cy), 0.0, static_cast<double>(h - 1));
    placed = true;
}

void Model::wheel(int32_t delta) { wheel_raw += delta; }

int32_t Model::wheel_notches() const { return clamp32(floor_div(wheel_raw, kWheelDelta)); }

void Model::button(uint32_t bit, bool down) {
    if (down) buttons |= bit;
    else buttons &= ~bit;
}

void Model::center() {
    if (w <= 0 || h <= 0) {
        placed = false;  // the next known size centers it
        return;
    }
    x = static_cast<float>(w / 2);
    y = static_cast<float>(h / 2);
    placed = true;
}

Payload make_payload(const Model& m, uint32_t flags, uint32_t owner, uint32_t session, uint64_t time_ms) {
    Payload p;
    p.flags = flags;
    p.x = m.x;
    p.y = m.y;
    p.w = m.w;
    p.h = m.h;
    p.dx = static_cast<int32_t>(m.acc_dx);  // modular (C++20)
    p.dy = static_cast<int32_t>(m.acc_dy);
    p.wheel = m.wheel_notches();
    p.buttons = m.buttons;
    p.owner = owner;
    p.session = session;
    p.time_ms = time_ms;
    return p;
}

// ---- one low-level mouse hook call -----------------------------------------------------------------------------------

MouseEvent classify(uint32_t msg, uint32_t mouse_data) {
    MouseEvent e;
    switch (msg) {
    case WM_MOUSEMOVE: e.kind = Kind::Move; break;
    case WM_MOUSEWHEEL:
        e.kind = Kind::Wheel;
        e.wheel = static_cast<int16_t>(static_cast<uint16_t>(mouse_data >> 16));
        break;
    case WM_LBUTTONDOWN: e = {Kind::Button, kButtonLeft, true, 0}; break;
    case WM_LBUTTONUP: e = {Kind::Button, kButtonLeft, false, 0}; break;
    case WM_RBUTTONDOWN: e = {Kind::Button, kButtonRight, true, 0}; break;
    case WM_RBUTTONUP: e = {Kind::Button, kButtonRight, false, 0}; break;
    case WM_MBUTTONDOWN: e = {Kind::Button, kButtonMiddle, true, 0}; break;
    case WM_MBUTTONUP: e = {Kind::Button, kButtonMiddle, false, 0}; break;
    default: break;  // WM_MOUSEHWHEEL, WM_XBUTTON*, anything else
    }
    return e;
}

bool injected(uint32_t ll_flags) { return (ll_flags & (LLMHF_INJECTED | LLMHF_LOWER_IL_INJECTED)) != 0; }

int32_t hook_delta(int32_t hook_pt, int32_t current) {
    return clamp32(static_cast<int64_t>(hook_pt) - static_cast<int64_t>(current));
}

// ---- 1.0.2: the engine's raw mouse stream ----------------------------------------------------------------------------

RawDelta raw_delta(uint32_t cmd, const void* data, uint32_t ret) {
    RawDelta d;
    if (cmd != RID_INPUT || data == nullptr || ret == static_cast<uint32_t>(-1) || ret < sizeof(RAWINPUTHEADER)) return d;
    RAWINPUTHEADER h{};
    std::memcpy(&h, data, sizeof(h));
    if (h.dwType != RIM_TYPEMOUSE) {
        d.kind = RawKind::Other;
        return d;
    }
    if (ret < sizeof(RAWINPUTHEADER) + sizeof(RAWMOUSE)) return d;  // a mouse packet cut short: nothing
    RAWMOUSE m{};
    std::memcpy(&m, static_cast<const unsigned char*>(data) + sizeof(RAWINPUTHEADER), sizeof(m));
    if (m.usFlags & MOUSE_MOVE_ABSOLUTE) {
        d.kind = RawKind::Absolute;
        return d;
    }
    d.kind = RawKind::Move;
    d.dx = m.lLastX;
    d.dy = m.lLastY;
    return d;
}

namespace {

// A NUL-terminated string at rva inside the image, at most cap bytes; false when it runs past the image.
bool image_cstr(const unsigned char* base, size_t size, uint32_t rva, char* out, size_t cap) {
    if (cap == 0 || rva == 0 || rva >= size) return false;
    size_t i = 0;
    for (; rva + i < size && i + 1 < cap; ++i) {
        const char c = static_cast<char>(base[rva + i]);
        out[i] = c;
        if (c == '\0') return true;
    }
    out[i] = '\0';
    return rva + i < size && base[rva + i] == 0;  // exactly cap - 1 characters, then the end
}

template <class T>
bool image_read(const unsigned char* base, size_t size, uint64_t off, T* out) {
    if (off > size || size - off < sizeof(T)) return false;
    std::memcpy(out, base + off, sizeof(T));
    return true;
}

}  // namespace

int find_import_slots(const unsigned char* base, size_t size, const char* fn, ImportSlot* out, int max, std::string* why) {
    IMAGE_DOS_HEADER dos{};
    if (!base || !image_read(base, size, 0, &dos) || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew <= 0) {
        *why = "not a PE image";
        return 0;
    }
    IMAGE_NT_HEADERS64 nt{};
    if (!image_read(base, size, static_cast<uint64_t>(dos.e_lfanew), &nt) || nt.Signature != IMAGE_NT_SIGNATURE ||
        nt.OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
        *why = "not a PE32+ (64-bit) image";
        return 0;
    }
    if (nt.OptionalHeader.NumberOfRvaAndSizes <= IMAGE_DIRECTORY_ENTRY_IMPORT ||
        nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress == 0) {
        *why = "the image has no import table";
        return 0;
    }
    const uint32_t dir = nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    int found = 0, no_names = 0;
    for (uint32_t k = 0; k < 4096; ++k) {
        IMAGE_IMPORT_DESCRIPTOR d{};
        if (!image_read(base, size, static_cast<uint64_t>(dir) + uint64_t{k} * sizeof(d), &d)) break;
        if (d.Name == 0 && d.FirstThunk == 0) break;  // the end
        if (d.OriginalFirstThunk == 0 || d.FirstThunk == 0) {
            ++no_names;  // no name table: its functions cannot be told apart by name
            continue;
        }
        char dll[64] = {};
        if (!image_cstr(base, size, d.Name, dll, sizeof(dll))) snprintf(dll, sizeof(dll), "?");
        for (uint32_t i = 0; i < 65536; ++i) {
            uint64_t thunk = 0;
            if (!image_read(base, size, static_cast<uint64_t>(d.OriginalFirstThunk) + uint64_t{i} * 8u, &thunk) || thunk == 0) break;
            if (thunk & IMAGE_ORDINAL_FLAG64) continue;  // by ordinal
            char name[128];
            if (!image_cstr(base, size, static_cast<uint32_t>(thunk & 0x7FFFFFFFu) + 2u, name, sizeof(name))) continue;
            if (std::strcmp(name, fn) != 0) continue;
            const uint64_t slot = static_cast<uint64_t>(d.FirstThunk) + uint64_t{i} * 8u;
            if (slot > size || size - slot < 8) continue;
            if (found < max) {
                out[found].iat_rva = static_cast<uint32_t>(slot);
                std::memcpy(out[found].dll, dll, sizeof(dll));
            }
            ++found;
        }
    }
    if (found == 0)
        *why = std::string(fn) + " is not imported by name" + (no_names ? " (some imports have no name table)" : "");
    return found < max ? found : max;
}

const char* source_name(Source s) { return s == Source::Raw ? "raw" : "hook"; }

void SourceChoice::start(bool tap_in) {
    tap = tap_in;
    src = tap_in ? Source::Raw : Source::Hook;
    waiting = false;
    wait_from = 0;
    burst = 0;
    burst_from = 0;
}

bool SourceChoice::hook_move(uint64_t now_ms) {
    if (src != Source::Raw) return false;
    if (!waiting) {
        waiting = true;
        wait_from = now_ms;
        return false;
    }
    return tick(now_ms);
}

bool SourceChoice::raw_packets(uint64_t now_ms, uint32_t n) {
    if (n == 0 || !tap) return false;
    waiting = false;  // the engine reads raw input: hook moves start counting afresh
    if (src == Source::Raw) return false;
    if (burst == 0 || now_ms - burst_from > kRawBurstMs) {
        burst = 0;
        burst_from = now_ms;
    }
    burst += n;
    if (burst < kRawBurst) return false;
    src = Source::Raw;
    burst = 0;
    return true;
}

bool SourceChoice::tick(uint64_t now_ms) {
    if (src != Source::Raw || !waiting || now_ms < wait_from || now_ms - wait_from < kRawWaitMs) return false;
    src = Source::Hook;
    waiting = false;
    burst = 0;
    return true;
}

bool is_recentre(int32_t dx, int32_t dy, int32_t client_w) {
    if (client_w <= 0) return false;
    const int64_t limit = client_w / 3;
    const int64_t ax = dx < 0 ? -static_cast<int64_t>(dx) : dx, ay = dy < 0 ? -static_cast<int64_t>(dy) : dy;
    return ax > limit || ay > limit;
}

// ---- commands --------------------------------------------------------------------------------------------------------

const char* cmd_name(Cmd c) {
    switch (c) {
    case Cmd::On: return "on";
    case Cmd::Off: return "off";
    case Cmd::Center: return "center";
    case Cmd::Beat: return "beat";
    }
    return "?";
}

namespace {

// A small strict JSON reader: enough to find "cmd" and "who" in a flat object and to step over anything else.
class Json {
public:
    explicit Json(std::string_view s) : s_(s) {}

    void ws() {
        while (p_ < s_.size() && (s_[p_] == ' ' || s_[p_] == '\t' || s_[p_] == '\n' || s_[p_] == '\r')) ++p_;
    }
    bool at_end() {
        ws();
        return p_ == s_.size();
    }
    char peek() {
        ws();
        return p_ < s_.size() ? s_[p_] : '\0';
    }
    bool eat(char c) {
        if (peek() != c) return false;
        ++p_;
        return true;
    }
    // A string; escapes decoded (\uXXXX outside ASCII becomes '?').
    bool string(std::string* out) {
        if (!eat('"')) return false;
        out->clear();
        while (p_ < s_.size()) {
            const char c = s_[p_++];
            if (c == '"') return true;
            if (static_cast<unsigned char>(c) < 0x20) return false;
            if (c != '\\') {
                out->push_back(c);
                continue;
            }
            if (p_ >= s_.size()) return false;
            const char e = s_[p_++];
            switch (e) {
            case '"': out->push_back('"'); break;
            case '\\': out->push_back('\\'); break;
            case '/': out->push_back('/'); break;
            case 'b': out->push_back('\b'); break;
            case 'f': out->push_back('\f'); break;
            case 'n': out->push_back('\n'); break;
            case 'r': out->push_back('\r'); break;
            case 't': out->push_back('\t'); break;
            case 'u': {
                if (p_ + 4 > s_.size()) return false;
                unsigned v = 0;
                for (int i = 0; i < 4; ++i) {
                    const char h = s_[p_++];
                    v <<= 4;
                    if (h >= '0' && h <= '9') v |= static_cast<unsigned>(h - '0');
                    else if (h >= 'a' && h <= 'f') v |= static_cast<unsigned>(h - 'a' + 10);
                    else if (h >= 'A' && h <= 'F') v |= static_cast<unsigned>(h - 'A' + 10);
                    else return false;
                }
                out->push_back(v < 0x80 ? static_cast<char>(v) : '?');
                break;
            }
            default: return false;
            }
        }
        return false;
    }
    // A number token (JSON grammar); *text gets it.
    bool number(std::string_view* text) {
        ws();
        const size_t start = p_;
        if (p_ < s_.size() && s_[p_] == '-') ++p_;
        if (p_ >= s_.size()) return false;
        if (s_[p_] == '0') {
            ++p_;
        } else if (s_[p_] >= '1' && s_[p_] <= '9') {
            while (p_ < s_.size() && s_[p_] >= '0' && s_[p_] <= '9') ++p_;
        } else {
            return false;
        }
        if (p_ < s_.size() && s_[p_] == '.') {
            ++p_;
            if (p_ >= s_.size() || s_[p_] < '0' || s_[p_] > '9') return false;
            while (p_ < s_.size() && s_[p_] >= '0' && s_[p_] <= '9') ++p_;
        }
        if (p_ < s_.size() && (s_[p_] == 'e' || s_[p_] == 'E')) {
            ++p_;
            if (p_ < s_.size() && (s_[p_] == '+' || s_[p_] == '-')) ++p_;
            if (p_ >= s_.size() || s_[p_] < '0' || s_[p_] > '9') return false;
            while (p_ < s_.size() && s_[p_] >= '0' && s_[p_] <= '9') ++p_;
        }
        *text = s_.substr(start, p_ - start);
        return true;
    }
    bool literal(std::string_view word) {
        ws();
        if (s_.substr(p_, word.size()) != word) return false;
        p_ += word.size();
        return true;
    }
    // Steps over any value.
    bool skip(int depth = 0) {
        if (depth > 32) return false;
        const char c = peek();
        if (c == '"') {
            std::string t;
            return string(&t);
        }
        if (c == '{') {
            ++p_;
            if (eat('}')) return true;
            for (;;) {
                std::string k;
                if (!string(&k) || !eat(':') || !skip(depth + 1)) return false;
                if (eat(',')) continue;
                return eat('}');
            }
        }
        if (c == '[') {
            ++p_;
            if (eat(']')) return true;
            for (;;) {
                if (!skip(depth + 1)) return false;
                if (eat(',')) continue;
                return eat(']');
            }
        }
        if (c == 't') return literal("true");
        if (c == 'f') return literal("false");
        if (c == 'n') return literal("null");
        std::string_view n;
        return number(&n);
    }

private:
    std::string_view s_;
    size_t p_ = 0;
};

bool cmd_from(const std::string& s, Cmd* out) {
    if (s == "on") *out = Cmd::On;
    else if (s == "off") *out = Cmd::Off;
    else if (s == "center") *out = Cmd::Center;
    else if (s == "beat") *out = Cmd::Beat;
    else return false;
    return true;
}

// A whole number 0..4294967295 written as plain digits.
bool who_from(std::string_view t, uint32_t* out) {
    if (t.empty() || t.size() > 10) return false;
    uint64_t v = 0;
    for (const char c : t) {
        if (c < '0' || c > '9') return false;
        v = v * 10u + static_cast<uint64_t>(c - '0');
    }
    if (t.size() > 1 && t[0] == '0') return false;
    if (v > 0xFFFFFFFFull) return false;
    *out = static_cast<uint32_t>(v);
    return true;
}

}  // namespace

bool parse_command(std::string_view json, Command* out, std::string* why) {
    Json j(json);
    std::string text;
    const char first = j.peek();
    if (first == '"') {
        Command c;
        if (!j.string(&text) || !j.at_end()) {
            *why = "not a JSON string";
            return false;
        }
        if (!cmd_from(text, &c.cmd)) {
            *why = "unknown command \"" + text.substr(0, 32) + "\"";
            return false;
        }
        *out = c;
        return true;
    }
    if (first != '{') {
        *why = json.empty() ? "no payload" : "neither a JSON object nor a string";
        return false;
    }
    j.eat('{');
    bool haveCmd = false, cmdBad = false, whoBad = false;
    Command c;
    std::string badCmd;
    if (!j.eat('}')) {
        for (;;) {
            std::string key;
            if (!j.string(&key) || !j.eat(':')) {
                *why = "malformed JSON object";
                return false;
            }
            if (key == "cmd") {
                if (j.peek() == '"') {
                    if (!j.string(&text)) {
                        *why = "malformed JSON string";
                        return false;
                    }
                    cmdBad = !cmd_from(text, &c.cmd);
                    if (cmdBad) badCmd = text.substr(0, 32);
                    haveCmd = true;
                } else {
                    if (!j.skip()) {
                        *why = "malformed JSON value";
                        return false;
                    }
                    cmdBad = true;
                    haveCmd = true;
                    badCmd = "(not a string)";
                }
            } else if (key == "who") {
                std::string_view n;
                const char f = j.peek();
                if ((f == '-' || (f >= '0' && f <= '9')) && j.number(&n)) {
                    whoBad = !who_from(n, &c.who);
                } else {
                    if (!j.skip()) {
                        *why = "malformed JSON value";
                        return false;
                    }
                    whoBad = true;
                }
            } else if (!j.skip()) {
                *why = "malformed JSON value";
                return false;
            }
            if (j.eat(',')) continue;
            if (j.eat('}')) break;
            *why = "malformed JSON object";
            return false;
        }
    }
    if (!j.at_end()) {
        *why = "text after the JSON object";
        return false;
    }
    if (!haveCmd) {
        *why = "no \"cmd\"";
        return false;
    }
    if (cmdBad) {
        *why = "unknown command \"" + badCmd + "\"";
        return false;
    }
    if (whoBad) {
        *why = "\"who\" is not a whole number from 0 to 4294967295";
        return false;
    }
    *out = c;
    return true;
}

// ---- the controller --------------------------------------------------------------------------------------------------

Step Controller::command(const Command& c, uint64_t now_ms) {
    Step s;
    switch (c.cmd) {
    case Cmd::On:
        if (!on_) {
            on_ = true;
            owner_ = c.who;
            last_beat_ = now_ms;
            ++session_;
            s.start = true;
        } else {
            if (c.who != owner_) {
                s.owner_changed = true;
                s.previous_owner = owner_;
                owner_ = c.who;
            }
            last_beat_ = now_ms;
        }
        break;
    case Cmd::Off:
        if (on_ && (c.who == owner_ || c.who == 0)) {
            on_ = false;
            reason_ = OffReason::Command;
            s.stop = true;
            s.reason = OffReason::Command;
        } else {
            s.ignored = true;
        }
        break;
    case Cmd::Center:
        if (!on_) {
            center_pending_ = true;
            s.deferred = true;
        } else if (c.who == owner_ || c.who == 0) {
            s.center = true;
            if (c.who == owner_) last_beat_ = now_ms;
        } else {
            s.ignored = true;
        }
        break;
    case Cmd::Beat:
        if (on_ && c.who == owner_) last_beat_ = now_ms;
        else s.ignored = true;
        break;
    }
    return s;
}

Step Controller::tick(uint64_t now_ms) {
    Step s;
    if (on_ && now_ms > last_beat_ && now_ms - last_beat_ > kHeartbeatTimeoutMs) {
        on_ = false;
        reason_ = OffReason::Heartbeat;
        s.stop = true;
        s.reason = OffReason::Heartbeat;
    }
    return s;
}

void Controller::ended(OffReason r) {
    if (!on_) return;
    on_ = false;
    reason_ = r;
}

// ---- the game window -------------------------------------------------------------------------------------------------

bool window_eligible(const WindowFacts& f) {
    if (!f.same_process || !f.visible || f.iconic || f.cloaked) return false;
    if (f.style & WS_CHILD) return false;
    if (f.ex_style & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) return false;
    if ((f.ex_style & WS_EX_LAYERED) && (f.ex_style & WS_EX_TRANSPARENT)) return false;
    return f.client_w >= 64 && f.client_h >= 64;
}

// ---- the tick clock --------------------------------------------------------------------------------------------------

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

}  // namespace vlp
