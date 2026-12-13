-- Vice Life core 0.1: money (lib\vicelife\money.luau). Balances come from the money plugin's
-- mailbox only (the inventory natives do not give the player's cash and bank: run 1104). Charges and
-- refunds go one at a time through the storage key "wallet_req".
--
-- Mailbox (64 bytes, little-endian, address from lib\vicelife\wallet_addr.luau = return <decimal>):
--   +0 u32 magic 0x31574C56, +4 u32 version 1, +8 u32 state (0 idle, 1 working), +12 u32 last_id,
--   +16 i32 last_result (0 ok, 1 not enough money, 2 money unavailable, 3 bad request, 4 game not
--   ready, 5 fault: nothing was changed, 6 unknown: given to the game but not confirmed in time, the
--   money may have changed, 7 money changes off: refused, nothing was done; 6 and 7 come only to a
--   request that carries "at"), +20 u32 late (the final outcome of the last request answered 6 or left
--   to time out: request id in the low 30 bits, 1 applied / 2 not seen applied / 3 partly in the top
--   2), +24 i64 cash, +32 i64 bank, +40 i64 total, +48 u64 heartbeat (one more each tick), +56 u64
--   clock_ms (wallet 1.1.2: the plugin's tick clock, the sum of the ticks' dt in ms, the same clock
--   as U.clock).
-- A request { id, op = "charge" | "refund" | "ping", amount, at } is done when last_id equals its id.
-- "at" is the mailbox's clock_ms when the request was written (the plugin measures the request's age
-- with it, and answers 6 and 7 only to a request that has it).
-- Nothing is all or nothing once given to the game: an unknown outcome is "result_unknown", never a
-- failure; the core never retries one by itself.
-- A request the plugin leaves unanswered (wallet 1.1.2+ with a core that sends no "at") ends here as
-- "timeout"; last_id and last_result then still hold the request BEFORE it, so a timeout reply
-- carries no plugin result (wallet 1.1.3 review, L6).
-- Core 0.3.5 (job 21, review N3): a request may carry a MARK { ns, key }: a record its module wrote in the store
-- BEFORE it asked (a pending purchase, a pending safe move). The core writes into that record (only if it is still
-- there, never a new one) r = the money request id when it sends the request and o = its code when it finishes
-- (before the module's "done" reply), so a module that reloads in between still learns the outcome from the store.
-- Core 0.3.6 (job 23, review (a)): a marked request whose r cannot be written into its record (the write refused,
-- or the record gone) is NOT sent: it ends "mark_failed" (nothing moved). So r = 0 in a record proves "never sent".
-- Core 0.3.7 (job 36, wallet 1.1.5, its INTERFACE-1.1.5.md): the wallet keeps every charge's and refund's outcome
-- across restarts in a table after the mailbox (lib\vicelife\wallet_ext.luau, as the wallet ships it: ONE read of
-- 4096 bytes), read here at most once a tick. A request goes with "sid" = the table's session in wallet_req, and the
-- core writes sid (and r) into its mark record in the same write before it goes out (the interface names that field
-- "s"; the modules' records already use s for their own state, so the field is "sid"). A wallet that showed its table
-- once must show it again for a request to go (an odd seq: the next tick; after EXT_WAIT s the request goes without
-- sid, said once). No table ever (wallet 1.1.3): no sid, as 0.3.6. M.outcome(sid, r, at): the request's outcome from
-- the table (W.outcome) | nil, "no_table" / "not_readable". M.journal(): seen, the journal bits, the session.
-- Money changes off (wallet 1.1.3): after an unknown outcome the plugin refuses charges and refunds
-- ("money_changes_off") until that operation is seen applied in full (the late word says "applied"),
-- else until the game is restarted; after a fault until the game is restarted. Balances are still
-- published either way.

local U = require("vicelife/util")
local S = require("vicelife/store")
local WX = require("vicelife/wallet_ext") -- 0.3.7: the wallet's outcome table (as wallet 1.1.5 ships it)

local M = {}

local MAGIC = 0x31574C56
local VERSION = 1
local TIMEOUT = 10.0
local QUEUE_MAX = 16
local MAX_AMOUNT = 1e12
local LOST_AFTER = 5.0 -- seconds without a heartbeat move before the link counts as lost
local EXT_WAIT = 2.0 -- 0.3.7: s a request waits for a wallet's outcome table that showed before (odd seq: rewritten)

M.live = false -- mailbox right and heartbeat moving
M.on_change = nil -- set by the core: called when M.live changes
-- 0.2.3: when the last charge finished (U.clock). A charge paid from cash makes the money plugin
-- post the game's own "wallet updated" HUD message (wallet\src\money.cpp, kHudRva) in the same
-- moment; notices wait for it (M.charge_quiet).
M.last_charge_at = nil

local addr = nil
local addr_tried = -100.0
local last_beat = nil
local last_beat_move = 0.0
local next_probe = 0.0
local queue = {}
local current = nil
local last_sent = 0
local last_late = 0
local ext = { t = nil, e = nil, seen = false, journal = nil, session = nil, wait_since = nil } -- 0.3.7: the outcome table

local CODES = {
    [0] = "ok",
    [1] = "not_enough_money",
    [2] = "money_unavailable", -- wallet 1.1.3: was "unavailable"; the same code as an unlive link
    [3] = "bad_request",
    [4] = "game_not_ready",
    [5] = "fault",
    [6] = "result_unknown", -- wallet 1.1.2: given to the game, not confirmed in time (kit: F.unsure)
    [7] = "money_changes_off", -- wallet 1.1.3: refused, nothing done; changes are off (see the top)
}

-- The late word's outcome (wallet 1.1.2; 1.1.3: "not seen" counts only when nothing else moved the
-- money it watched, else it is "partly").
local LATE = { [1] = "applied", [2] = "not_seen", [3] = "partly" }

local function code_of(result)
    local c = CODES[result]
    if c == nil then
        return "result_" .. U.num(result)
    end
    return c
end

local function read_i64(b, at)
    return buffer.readu32(b, at) + buffer.readi32(b, at + 4) * 4294967296
end

local function read_u64(b, at)
    return buffer.readu32(b, at) + buffer.readu32(b, at + 4) * 4294967296
end

local function read_mailbox()
    if addr == nil then
        return nil
    end
    local ok, b = pcall(vise.memory.read, addr, 64)
    if not ok or b == nil then
        return nil
    end
    local mb = {
        magic = buffer.readu32(b, 0),
        version = buffer.readu32(b, 4),
        state = buffer.readu32(b, 8),
        last_id = buffer.readu32(b, 12),
        last_result = buffer.readi32(b, 16),
        late = buffer.readu32(b, 20),
        cash = read_i64(b, 24),
        bank = read_i64(b, 32),
        total = read_i64(b, 40),
        heartbeat = read_u64(b, 48),
        clock_ms = read_u64(b, 56),
    }
    if mb.magic ~= MAGIC or mb.version ~= VERSION then
        return nil, mb
    end
    return mb
end

-- 0.3.7: the wallet's outcome table now (one read a tick at most), or nil (none, or being rewritten).
local function ext_now()
    if addr == nil then
        return nil
    end
    if ext.t == U.clock then
        return ext.e
    end
    ext.t = U.clock
    local ok, e = pcall(WX.read, addr)
    ext.e = (ok and type(e) == "table") and e or nil
    if ext.e ~= nil then
        if not ext.seen or ext.journal ~= ext.e.journal then
            U.log("money: the wallet keeps payment outcomes (session " .. U.num(ext.e.session) .. "); its journal bits "
                .. U.num(ext.e.journal) .. (ext.e.journal == 0 and " (on)" or ""))
        end
        ext.seen, ext.journal, ext.session = true, ext.e.journal, ext.e.session
    end
    return ext.e
end

-- 0.3.7: the outcome of request r of session sid from the wallet's table: name, the table | nil, "no_table" (a wallet
-- without it: 1.1.3) or "not_readable" (it showed before: read again next tick).
function M.outcome(sid, r, at)
    local e = ext_now()
    if e == nil then
        return nil, ext.seen and "not_readable" or "no_table"
    end
    return WX.outcome(e, sid, r, at), e
end

-- 0.3.7: has the wallet shown its table, its journal bits (1 a write failed, 2 lost at start, 4 off), its session.
function M.journal()
    return ext.seen, ext.journal, ext.session
end

-- 0.3.7: the core page's line while the wallet's journal is not usable: row, text, description | nil (usable, or no
-- table: a wallet before 1.1.5 shows nothing, as before).
function M.journal_line()
    local bits = (ext.seen and type(ext.journal) == "number") and ext.journal or 0
    local failed, lost, off = bits % 2 == 1, math.floor(bits / 2) % 2 == 1, math.floor(bits / 4) % 2 == 1
    if failed or off then
        return "wallet", "The wallet cannot record payments: payments are refused",
            off and "Another game holds the wallet's journal on this folder (or its lock could not be made)."
                or "The wallet's journal could not be written; it refuses charges and refunds until a write works."
    elseif lost then
        return "wallet", "The wallet's journal was lost at start: earlier payments are unknown",
            "Its file was torn, foreign or unreadable; payments from now on are recorded."
    end
    return nil
end

local function wallet_address(v)
    if type(v) == "number" then
        if U.finite(v) and v == math.floor(v) and v >= 65536 and v < 9007199254740992 then
            return v
        end
        return nil
    end
    if type(v) == "string" and (string.match(v, "^0[xX]%x+$") or string.match(v, "^%d+$")) then
        return v
    end
    return nil
end

local function set_live(live, why)
    if live == M.live then
        return
    end
    M.live = live
    if live then
        U.log("money link live")
    else
        U.log("money link lost: " .. tostring(why))
    end
    if M.on_change ~= nil then
        M.on_change()
    end
end

-- Every half second: find the mailbox, check it, and watch the heartbeat.
function M.probe()
    if U.clock < next_probe then
        return
    end
    next_probe = U.clock + 0.5
    if addr == nil then
        local every = 1.0
        if M.live == false and U.clock > 120 then
            every = 5.0
        end
        if U.clock - addr_tried < every then
            return
        end
        addr_tried = U.clock
        U.doing("wallet address lookup")
        local ok, v = pcall(require, "vicelife/wallet_addr")
        if not ok then
            return -- the money plugin has not written its library (yet)
        end
        addr = wallet_address(v)
        if addr == nil then
            U.error_once("wallet-addr", "lib/vicelife/wallet_addr.luau gives " .. type(v) .. " " .. tostring(v)
                .. ", not an address")
            return
        end
    end
    local mb, raw = read_mailbox()
    if mb == nil then
        if raw ~= nil then
            set_live(false, "the mailbox has magic " .. U.hex32(raw.magic) .. " version " .. U.num(raw.version))
        else
            set_live(false, "the mailbox is not readable")
        end
        last_beat = nil
        return
    end
    if last_beat == nil then
        last_beat = mb.heartbeat
        last_beat_move = U.clock
        return
    end
    if mb.heartbeat ~= last_beat then
        last_beat = mb.heartbeat
        last_beat_move = U.clock
        set_live(true)
    elseif U.clock - last_beat_move > LOST_AFTER then
        set_live(false, "the heartbeat has not moved for " .. U.secs(U.clock - last_beat_move) .. " s")
    end
    ext_now() -- 0.3.7: the table and its journal bits kept fresh (the menu's line)
    -- wallet 1.1.2: the final outcome of a request answered "result_unknown" (or left to time out).
    -- wallet 1.1.3: "applied" also means money changes are on again; "not_seen" / "partly" mean they
    -- stay off until the game is restarted.
    if mb.late ~= last_late then
        last_late = mb.late
        if mb.late ~= 0 then
            local id = mb.late % 1073741824
            local outcome = LATE[math.floor(mb.late / 1073741824)] or "unknown"
            M.late = { id = id, outcome = outcome }
            local after = "money changes stay off until the game is restarted"
            if outcome == "applied" then
                -- review P1: on again only with wallet 1.1.3+ (1.1.2 keeps them off for the session)
                after = "money changes are on again with wallet 1.1.3+ (1.1.2: off until the game is restarted)"
            end
            U.log("money: final outcome of request id " .. U.num(id) .. " (answered unknown or timed out): "
                .. outcome .. "; " .. after .. "; balances: cash " .. U.num(mb.cash) .. ", bank " .. U.num(mb.bank))
        end
    end
end

-- { available, cash, bank, total, clock_ms, late_id, late } from the mailbox now. Core 0.3.4 (job 19): the
-- plugin's tick clock (0 before wallet 1.1.2) and the late word last read (late_id 0 and late nil: none), for a
-- module that settles a request whose result was not sure (Property's pending purchases).
function M.balance()
    local mb = read_mailbox()
    if mb == nil or not M.live then
        return { available = false }
    end
    local late = M.late
    return { available = true, cash = mb.cash, bank = mb.bank, total = mb.total, clock_ms = mb.clock_ms,
        late_id = late and late.id or 0, late = late and late.outcome or nil }
end

-- 0.3.5 (N3): fields into the record a request's mark names: only into a table that is there (the module may have
-- removed it), the other fields kept. A refused write is logged once; the module's own reply still comes.
-- 0.3.6 (job 23): true when written (or no mark); false when the record is gone or the write was refused.
local function mark_write(r, fields)
    local mk = r.mark
    if mk == nil then
        return true
    end
    local ok, v = S.get(mk.ns, mk.key)
    if not ok or type(v) ~= "table" then
        return false
    end
    local t = {}
    for k, x in pairs(v) do
        t[k] = x
    end
    for k, x in pairs(fields) do
        t[k] = x
    end
    local okp, code = S.put("core", mk.ns, mk.key, t)
    if not okp then
        U.error_once("mark:" .. tostring(code), "money: the request's mark " .. mk.ns .. "/" .. mk.key .. " could not be written: "
            .. tostring(code))
        return false
    end
    return true
end

local function mark_of(mark)
    if mark == nil then
        return true, nil
    end
    if type(mark) ~= "table" or type(mark.ns) ~= "string" or type(mark.key) ~= "string" then
        return false
    end
    local ok = S.get(mark.ns, mark.key)
    if not ok then
        return false
    end
    return true, { ns = mark.ns, key = mark.key }
end

-- Puts a charge or refund in the queue. Returns true, or false and a code. mark (0.3.5): nil or { ns, key }.
function M.enqueue(module, rid, op, amount, reason, mark)
    if op ~= "charge" and op ~= "refund" then
        return false, "bad_request"
    end
    if not U.finite(amount) or amount ~= math.floor(amount) or amount < 1 or amount > MAX_AMOUNT then
        return false, "bad_amount"
    end
    if reason ~= nil and (type(reason) ~= "string" or #reason > 64) then
        return false, "bad_reason"
    end
    local okm, mk = mark_of(mark)
    if not okm then
        return false, "bad_request"
    end
    if not M.live then
        return false, "money_unavailable"
    end
    if #queue >= QUEUE_MAX then
        return false, "queue_full"
    end
    queue[#queue + 1] = { module = module, rid = rid, op = op, amount = amount, reason = reason or "", mark = mk }
    return true
end

function M.pending()
    local n = #queue
    if current ~= nil then
        n = n + 1
    end
    return n
end

-- True while a charge is with the plugin, and for `seconds` after the last one finished (0.2.3).
function M.charge_quiet(seconds)
    if current ~= nil and current.op == "charge" and current.phase == "wait" then
        return true
    end
    return M.last_charge_at ~= nil and U.clock - M.last_charge_at < seconds
end

local function finish(r, ok, code, mb)
    current = nil
    U.doing("money done")
    if r.op == "charge" then
        M.last_charge_at = U.clock
    end
    if ok then
        U.stats.money_ok = U.stats.money_ok + 1
    else
        U.stats.money_failed = U.stats.money_failed + 1
    end
    local took = 0
    if r.t_sent ~= nil then
        took = U.clock - r.t_sent
    end
    local before = "?"
    if r.before ~= nil then
        before = U.num(r.before.total)
    end
    local after = "?"
    if mb ~= nil then
        after = U.num(mb.total)
    end
    U.log("money " .. r.op .. " " .. U.num(r.amount) .. " for " .. r.module .. " (" .. r.reason .. "), id "
        .. U.num(r.id or 0) .. ": " .. code .. " in " .. U.secs(took) .. " s; total " .. before .. " -> " .. after)
    mark_write(r, { r = r.id or 0, o = code }) -- 0.3.5 (N3): the outcome in the module's record first
    local reply = { kind = "done", rid = r.rid, ok = ok, code = code, id = r.id }
    if mb ~= nil then
        -- wallet 1.1.3 review L6: last_result belongs to this request only when last_id is its id (a
        -- timeout leaves both as the request before set them)
        if mb.last_id == r.id then
            reply.result = mb.last_result
        end
        reply.cash = mb.cash
        reply.bank = mb.bank
        reply.total = mb.total
    end
    U.post("vicelife:to:" .. r.module, reply)
end

-- One step of the request at the head of the queue (called every tick once ready).
function M.tick()
    if current == nil then
        if #queue == 0 then
            return
        end
        -- 0.3.7: the session id for the request; a wallet that showed its table must show it now (next tick, EXT_WAIT s)
        local e = ext_now()
        if e == nil and ext.seen then
            ext.wait_since = ext.wait_since or U.clock
            if U.clock - ext.wait_since < EXT_WAIT then
                return
            end
            U.error_once("ext-wait", "money: the wallet's outcome table not readable for " .. U.secs(EXT_WAIT) .. " s: a request "
                .. "goes without its session id (its outcome cannot be looked up after a restart)")
        end
        ext.wait_since = nil
        local r = table.remove(queue, 1)
        r.sid = e ~= nil and e.session or nil
        local mb = read_mailbox()
        if not M.live or mb == nil then
            finish(r, false, "money_unavailable", nil)
            return
        end
        local id = mb.last_id
        if S.request_id() > id then
            id = S.request_id()
        end
        if last_sent > id then
            id = last_sent
        end
        r.id = math.floor(id) + 1
        if not mark_write(r, r.sid ~= nil and { r = r.id, sid = r.sid } or { r = r.id }) then -- 0.3.5 (N3): the id (0.3.7: and sid), before it goes out
            -- 0.3.6 (job 23, (a)): no id in the record, no request: its r = 0 then proves "never sent"
            U.log("money " .. r.op .. " " .. U.num(r.amount) .. " for " .. r.module .. ": NOT sent: its record "
                .. r.mark.ns .. "/" .. r.mark.key .. " could not take the request id")
            r.id = nil
            finish(r, false, "mark_failed", nil)
            return
        end
        r.before = mb
        r.attempts = 0
        r.next_try = U.clock
        r.phase = "write"
        current = r
    end
    local r = current
    if r.phase == "write" then
        if U.clock < r.next_try then
            return
        end
        r.attempts = r.attempts + 1
        U.doing("money request written")
        -- wallet 1.1.2: stamp the request with the plugin's tick clock as read now ("at"); the plugin
        -- measures its age on that clock and may answer 6 (result_unknown) or 7 (money_changes_off)
        -- to it. No mailbox: no stamp.
        local mbw = read_mailbox()
        local at = nil
        if mbw ~= nil then
            at = mbw.clock_ms
        end
        local ok, err = S.write_request(r.id, r.op, r.amount, at, r.sid) -- 0.3.7: sid
        if ok then
            last_sent = r.id
            r.phase = "wait"
            r.t_sent = U.clock
            return
        end
        if r.attempts >= 5 then
            U.error_once("request-write", "the money request could not be written: " .. tostring(err))
            finish(r, false, "write_failed", nil)
            return
        end
        r.next_try = U.clock + 0.1 * r.attempts -- 0.1, 0.2, 0.3, 0.4 s between tries
        return
    end
    -- waiting for the answer
    local mb = read_mailbox()
    if mb ~= nil and mb.last_id == r.id then
        if mb.last_result == 0 and mb.total == r.before.total then
            -- the result is in; give the balance a moment to show it
            if r.settle == nil then
                r.settle = U.clock
            end
            if U.clock - r.settle < 1.0 then
                return
            end
        end
        finish(r, mb.last_result == 0, code_of(mb.last_result), mb)
        return
    end
    if U.clock - r.t_sent > TIMEOUT then
        finish(r, false, "timeout", mb)
    end
end

-- When the core goes away: the requests still waiting are answered, none is sent. A request
-- already written may still be carried out by the plugin: its code says so.
function M.drop_all(code)
    if current ~= nil then
        local r = current
        if r.phase == "wait" then
            finish(r, false, code .. "_result_unknown", read_mailbox())
        else
            finish(r, false, code, nil)
        end
    end
    while #queue > 0 do
        local r = table.remove(queue, 1)
        finish(r, false, code, nil)
    end
end

return M
