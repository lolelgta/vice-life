-- Vice Life core 0.1: shared helpers (lib\vicelife\util.luau). Loaded by the core's modules only.
-- Holds the clock, the log queue (lines start with "vicelife: "), the event outbox, the one guarded
-- native caller with the STOPPED rule, text helpers and the storage size estimate. The log queue, the
-- guarded caller, finite and num are the shared kit's (lib\vicelife\kit.luau, 0.3.3).

local F = require("vicelife/kit")

local U = {}

U.VERSION = "0.3.7" -- 0.3.7 (job 36): wallet 1.1.5's payment outcomes (money.luau, op wallet_outcome); 0.2: world.find_doors (door scans for modules); status broadcast on STOPPED
-- 0.2.1: find_doors follows spike 3 step for step (fresh item set, first items in the fill's tick)
-- 0.2.2: notices have their own fault rule (hint box, then off; never the global STOPPED);
--        find_doors reads the whole set (up to 96 items) in the fill's tick; diag re-read
-- 0.2.3: a refused toast goes to the hint box alone (3 in a row: the session); notices wait while
--        a charge is in flight and 2 s after it; slowest core tick, scan tick and request in stats
-- 0.3.0: the "Vice Life" page in VISE's menu (menu.luau; modules add rows through VL.menu)
-- 0.3.1: a moved prompt's old id is asked for a press once more before it is removed (prompts.luau)
-- 0.3.2: a teleport freezes the player until collision has loaded around him (world.luau)
-- 0.3.3: the log queue, the guarded caller, finite, num and secs come from the shared kit (kit.luau; the
--        unused where went); no behaviour change
-- 0.3.4 (job 19): wallet 1.1.3 (money.luau, store.luau: "at", results 6 and 7, the late word); VL.balance()
-- 0.3.5 (job 21, review N3): VL.charge / VL.refund take a mark { ns, key }: the core writes r (the money request id)
-- and o (the outcome code) into that store record, so a module that reloads before its reply still settles it
--        also gives clock_ms, late_id and late (Property's pending purchases settle from it)
-- 0.3.6 (job 23, review (a), N-1): a marked request whose r cannot be written into its record is not sent
--        ("mark_failed"; r = 0 proves "never sent"); vicelife_api.luau's request ids start at a per-load base
U.TAG = "vicelife: "
U.clock = 0.0 -- seconds of host tick time since the core loaded
U.halted = false -- true after a crash inside the game: no more game calls this session
U.ui_touched = false -- true in a tick in which the core changed a prompt or a map mark in the game
U.stats = {
    requests = 0,
    money_ok = 0,
    money_failed = 0,
    presses = 0,
    moves = 0, -- 0.3.1: prompts moved (registered again at a new place)
    moved_presses = 0, -- 0.3.1: presses found on the old id of a prompt that had just moved
    reregistered = 0,
    readded = 0,
    errors = 0,
}

-- ---------------------------------------------------------------------------
-- Timing (0.2.3): what the core did in this tick, and a wall clock
-- ---------------------------------------------------------------------------

-- Short labels of the work done in the current core tick (reset at the start of each tick).
U.did = {}
U.did_n = 0

function U.doing(label)
    for i = 1, U.did_n do
        if U.did[i] == label then
            return
        end
    end
    if U.did_n < 8 then
        U.did_n = U.did_n + 1
        U.did[U.did_n] = label
    end
end

function U.did_text()
    if U.did_n == 0 then
        return "nothing but the checks"
    end
    return table.concat(U.did, ", ", 1, U.did_n)
end

-- Milliseconds of VISE's own steady clock (vise.stats().uptime_ms; VISE's Luau sandbox has no os.clock),
-- or nil when it cannot be read.
function U.now_ms()
    local ok, st = pcall(vise.stats)
    if ok and type(st) == "table" then
        local v = st.uptime_ms
        if F.finite(v) then
            return v
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Log: queued, written by the core's tick at most a few lines a tick
-- ---------------------------------------------------------------------------

-- (more than 200 waiting: dropped; lines cut at 240; at most 64 different errors a session)
local Q = F.log_queue(U.TAG, 200, function() U.doing("log lines") end, 64)

U.log = Q.log

function U.flush_log(max_lines)
    Q.flush(max_lines)
end

-- Logs an error once per key (and at most 64 different ones a session).
function U.error_once(key, text)
    if Q.error_once(key, text) then
        U.stats.errors = U.stats.errors + 1
    end
end

-- ---------------------------------------------------------------------------
-- Events: the outbox is emitted by the core's tick; send_now emits at once
-- ---------------------------------------------------------------------------

local outbox = {}
local out_head, out_tail = 1, 0

function U.post(event, payload)
    if out_tail - out_head > 500 then
        U.error_once("outbox", "too many events waiting; some were dropped")
        return
    end
    out_tail = out_tail + 1
    outbox[out_tail] = { event = event, payload = payload }
end

function U.send_now(event, payload)
    local ok, err = pcall(vise.events.emit, event, payload)
    if not ok then
        U.error_once("emit:" .. event, "emitting " .. event .. " failed: " .. tostring(err))
    end
    return ok
end

function U.flush_outbox(max_events)
    local n = 0
    if out_head <= out_tail then
        U.doing("events")
    end
    while out_head <= out_tail and n < max_events do
        local item = outbox[out_head]
        outbox[out_head] = nil
        out_head = out_head + 1
        n = n + 1
        U.send_now(item.event, item.payload)
    end
end

-- ---------------------------------------------------------------------------
-- The one guarded native caller
-- ---------------------------------------------------------------------------

-- Every error text from a game call or a VISE library goes through here: "internal" means a crash
-- inside the game that VISE caught, and then the core makes no more game calls this session.
function U.note_error(where_from, err)
    local text = tostring(err)
    if not U.halted and string.find(text, "internal", 1, true) then
        U.halted = true
        U.log("STOPPED " .. where_from .. " (" .. text .. "); no more game calls this session")
    end
    return text
end

-- Calls a native inside pcall. Returns true and the results, or false and the error text.
U.call = F.guarded(function() return U.halted end, function(name, _sig, err) U.note_error(name, err) end)

-- ---------------------------------------------------------------------------
-- Text and checks
-- ---------------------------------------------------------------------------

U.finite = F.finite
U.num = F.num

U.secs = F.f1 -- seconds with one decimal, "?" when not finite

function U.hex32(v)
    if not U.finite(v) then
        return tostring(v)
    end
    local n = math.floor(v)
    if n < 0 then
        n = n + 4294967296
    end
    return string.format("0x%04X%04X", math.floor(n / 65536) % 65536, n % 65536)
end

-- A module name: 1..24 of a-z, 0-9, _ (it becomes part of event names).
function U.module_name_ok(s)
    return type(s) == "string" and #s >= 1 and #s <= 24 and string.match(s, "^[a-z0-9_]+$") ~= nil
end

-- An id a module gives a prompt or a mark: a string of 1..32 printable bytes, or a whole number.
function U.item_id(v)
    if type(v) == "number" and U.finite(v) and v == math.floor(v) and math.abs(v) < 1e12 then
        return U.num(v)
    end
    if type(v) == "string" and #v >= 1 and #v <= 32 and not string.find(v, "%c") then
        return v
    end
    return nil
end

-- Text the game shows: 1..255 bytes without control characters (empty allowed when may_be_empty).
function U.text_ok(s, may_be_empty)
    if type(s) ~= "string" or #s > 255 or string.find(s, "%c") then
        return false
    end
    return may_be_empty or #s > 0
end

function U.point(x, y, z)
    return U.finite(x) and U.finite(y) and U.finite(z) and math.abs(x) < 100000 and math.abs(y) < 100000
        and math.abs(z) < 100000
end

-- ---------------------------------------------------------------------------
-- Storage size estimate: what VISE's compact JSON writer makes of a value
-- ---------------------------------------------------------------------------

-- Deep enough for small tables, and shallow enough that a stored value still fits VISE's depth
-- limit of 8 once it is wrapped in an event payload (payload > a > value > ...).
U.MAX_VALUE_DEPTH = 4

function U.string_bytes(s)
    local _, quotes = string.gsub(s, "[\"\\]", "")
    local _, controls = string.gsub(s, "%c", "")
    return #s + 2 + quotes + controls * 5
end

-- Returns bytes, values (VISE counts one per value, tables included), or nil and why it cannot
-- be stored. depth starts at 0 for a storage key's own value.
function U.estimate(v, depth)
    local t = type(v)
    if t == "nil" then
        return 4, 1
    end
    if t == "boolean" then
        return 5, 1
    end
    if t == "number" then
        if not U.finite(v) then
            return nil, "a number that is not finite"
        end
        if v == math.floor(v) and math.abs(v) <= 9007199254740992 then
            return #string.format("%.0f", v), 1
        end
        return 25, 1
    end
    if t == "string" then
        if #v > 4000 then
            return nil, "a string over 4000 bytes"
        end
        return U.string_bytes(v), 1
    end
    if t ~= "table" then
        return nil, "a " .. t .. " (only tables, strings, numbers and booleans can be stored)"
    end
    if depth > U.MAX_VALUE_DEPTH then
        return nil, "tables nested too deep"
    end
    local bytes, values = 2, 1
    local kind = nil
    local count, top = 0, 0
    for k, item in pairs(v) do
        count = count + 1
        if type(k) == "string" then
            if kind == "array" then
                return nil, "a table that mixes string and number keys"
            end
            kind = "object"
            bytes = bytes + U.string_bytes(k) + 1
        elseif type(k) == "number" and k == math.floor(k) and k >= 1 and k <= 512 then
            if kind == "object" then
                return nil, "a table that mixes string and number keys"
            end
            kind = "array"
            if k > top then
                top = k
            end
        else
            return nil, "a table key that is neither a string nor 1..N"
        end
        local b, n = U.estimate(item, depth + 1)
        if b == nil then
            return nil, n
        end
        bytes = bytes + b + 1
        values = values + n
        if values > 512 then
            return nil, "more than 512 values"
        end
    end
    if kind == "array" and top ~= count then
        return nil, "an array with holes"
    end
    return bytes, values
end

return U
