-- Vice Life core 0.1: start, requests, tick, unload (lib\vicelife\core.luau). vicelife.luau only
-- registers C.tick, C.on_request and C.unload. The protocol modules use is described in
-- lib\vicelife_api.luau.
--
-- Start: the core waits for 25 s of a valid player body (as the spikes did), for its storage index
-- (one storage key a tick) and for a live money link (mailbox magic and version right, heartbeat
-- moving). With the player and the index done it becomes ready as soon as the money link is live,
-- or 30 s later without it (money then marked unavailable; charges fail with "money_unavailable").
-- Then it loads prompt_helpers and game_ui and tells every script ("vicelife:status").
--
-- Ticks: no waits anywhere. Each tick does a bounded amount of work: one money step, one prompt
-- pass (at most 4 prompts), mark adds and removals (a few), one notice, one teleport step, one door
-- scan step (16 items), the outbox and the log queue. Requests from modules are answered inside
-- their emit (synchronous).
-- 0.2: op "find_doors" (world.luau's door scan, for modules); when the guarded caller trips the
-- STOPPED rule, a "vicelife:status" with stopped = true goes to every script.
-- 0.2.3: the core times itself with VISE's steady clock (U.now_ms, two reads a tick): the slowest
-- core tick with what it did in it (labels from U.doing), the slowest scan tick and the slowest
-- request (a module's request runs inside that module's tick). Two more "stats:" lines, every
-- 300 s and at unload. VISE's own "max" tick also counts script loading and every script's tick.
-- 0.3: the "Vice Life" page in VISE's menu (lib\vicelife\menu.luau): ops "menu_row" and
-- "menu_remove" for modules, the core's own lines (money link, notices, version).
-- 0.3.2: a teleport freezes the player until collision has loaded around him (world.luau).
-- 0.3.5 (job 21): a charge / refund may carry a mark { ns, key }: money.luau writes the request id and the
-- outcome into that store record (review N3).
-- 0.3.6 (job 23): a marked request whose id cannot be written into its record is not sent ("mark_failed");
-- money requests stay queued on "bye" (their records settle a reloaded module), and vicelife_api.luau's
-- request ids start at a per-load base, so such a late reply matches no request of the new load (N-1).
-- 0.3.7 (job 36): op "wallet_outcome" { sid, r, at } -> { outcome, session, journal } (wallet 1.1.5's table, money.luau);
-- the page's "wallet" line while the wallet's journal is off or was lost (bits 1, 4 / 2).

local U = require("vicelife/util")
local S = require("vicelife/store")
local M = require("vicelife/money")
local P = require("vicelife/prompts")
local K = require("vicelife/ui")
local W = require("vicelife/world")
local N = require("vicelife/menu")

local C = {}

local START_AFTER = 25.0
local MONEY_GRACE = 30.0
local STATS_EVERY = 300.0
local LOG_LINES_PER_TICK = 10
local EVENTS_PER_TICK = 32

local phase = "boot" -- boot, wait, ready
local stop_told = false
local player_ready_at = nil
local next_stats = STATS_EVERY
local modules = {} -- name -> { requests = n, first = clock }
local module_count = 0

function C.status()
    return { ready = phase == "ready", money = M.live, version = U.VERSION, stopped = U.halted,
        notices = K.notice_state }
end

local function broadcast_status()
    U.post("vicelife:status", C.status())
end

M.on_change = function()
    if phase == "ready" then
        broadcast_status()
    end
end

-- 0.2.2: notices degraded ("hint") or off: every script hears it (status.notices)
K.on_change = function()
    if phase == "ready" then
        broadcast_status()
    end
end

-- The core's own lines on the menu page.
local function menu_lines()
    local list = {
        { "money", "Money link: " .. (M.live and "live" or "down"), "The link to the money plugin." },
    }
    local jrow, jtext, jdesc = M.journal_line() -- 0.3.7: a line only while the wallet's journal is not usable
    if jrow ~= nil then
        list[#list + 1] = { jrow, jtext, jdesc }
    end
    list[#list + 1] = { "notices", "Notices: " .. tostring(K.notice_state), "ok: toasts; hint: in the hint box; off: no notices." }
    list[#list + 1] = { "version", "Vice Life core " .. U.VERSION .. (U.halted and " (game calls STOPPED)" or ""), "" }
    return list
end

local function become_ready()
    phase = "ready"
    U.doing("ready (libraries loaded)")
    P.load()
    K.load()
    local parts = {}
    if M.live then
        parts[#parts + 1] = "money link live"
    else
        parts[#parts + 1] = "money UNAVAILABLE (no live mailbox in " .. U.secs(MONEY_GRACE) .. " s)"
    end
    if P.loaded then
        parts[#parts + 1] = "prompts ok"
    else
        parts[#parts + 1] = "prompts off"
    end
    if K.loaded then
        parts[#parts + 1] = "map ok"
    else
        parts[#parts + 1] = "map off"
    end
    U.log("ready at +" .. U.secs(U.clock) .. " s: " .. table.concat(parts, ", ") .. "; storage ~"
        .. U.num(S.file_bytes()) .. " bytes in " .. U.num(S.key_count()) .. " keys")
    N.start(menu_lines)
    broadcast_status()
end

-- 0.2.3: the slowest of each kind since the core loaded: { ms, at = U.clock, label }
local slowest = {}

local function slower(kind, ms)
    local s = slowest[kind]
    return ms ~= nil and ms >= 0 and (s == nil or ms > s.ms)
end

local function slow_text(kind)
    local s = slowest[kind]
    if s == nil then
        return "none yet"
    end
    return string.format("%.2f", s.ms) .. " ms at +" .. U.secs(s.at) .. " s (" .. s.label .. ")"
end

local function stats_line()
    local last_us, max_us = "?", "?"
    local ok, st = pcall(vise.stats)
    if ok and type(st) == "table" then
        last_us = U.num(st.last_tick_us)
        max_us = U.num(st.max_tick_us)
    end
    local s = U.stats
    U.log("stats: up " .. U.num(math.floor(U.clock)) .. " s, " .. U.num(module_count) .. " modules, "
        .. U.num(s.requests) .. " requests, money " .. U.num(s.money_ok) .. " ok / " .. U.num(s.money_failed)
        .. " failed (link " .. (M.live and "live" or "down") .. "), prompts " .. U.num(P.count()) .. " ("
        .. U.num(s.presses) .. " presses (" .. U.num(s.moved_presses) .. " caught on a moved prompt), " .. U.num(s.moves)
        .. " moves, " .. U.num(s.reregistered) .. " registered again), marks "
        .. U.num(K.mark_count()) .. " (" .. U.num(s.readded) .. " added again), store ~" .. U.num(S.file_bytes())
        .. " bytes, " .. U.num(s.errors) .. " errors, VISE tick " .. last_us .. " us (max " .. max_us .. ")")
    U.log("stats: slowest core tick " .. slow_text("core") .. "; slowest scan tick " .. slow_text("scan"))
    local c = K.counts
    U.log("stats: slowest request " .. slow_text("request") .. "; toasts " .. U.num(c.toasts) .. " ok / "
        .. U.num(c.refused) .. " refused, hints " .. U.num(c.hints) .. ", notices " .. K.notice_state)
end

-- ---------------------------------------------------------------------------
-- Requests (vise.events "vicelife:req"), answered inside the emit
-- ---------------------------------------------------------------------------

local function arg_table(p)
    if type(p.a) == "table" then
        return p.a
    end
    return {}
end

local function set_result(reply, ok, code, detail)
    reply.ok = ok == true
    if code ~= nil then
        reply.code = code
    elseif reply.ok then
        reply.code = "ok"
    else
        reply.code = "refused"
    end
    if detail ~= nil then
        reply.detail = detail
    end
end

local function handle(module, op, a, reply)
    if op == "status" then
        set_result(reply, true)
        reply.value = C.status()
        return
    end
    if op == "bye" then
        P.drop_module(module)
        K.drop_module(module)
        N.drop_module(module)
        set_result(reply, true)
        return
    end
    if phase ~= "ready" then
        set_result(reply, false, "not_ready")
        return
    end
    if op == "balance" then
        set_result(reply, true)
        reply.value = M.balance()
    elseif op == "wallet_outcome" then -- 0.3.7 (job 36): wallet 1.1.5's table
        local out, e = M.outcome(a.sid, a.r, a.at)
        if out == nil then
            set_result(reply, false, e)
        else
            set_result(reply, true)
            reply.value = { outcome = out, session = e.session, journal = e.journal }
        end
    elseif op == "charge" or op == "refund" then
        local ok, code = M.enqueue(module, reply.rid, op, a.amount, a.reason, a.mark) -- 0.3.5: a.mark (N3)
        set_result(reply, ok, ok and "queued" or code)
        reply.pending = ok
    elseif op == "own_get" then
        local ok, v = S.get(a.ns, a.key)
        if ok then
            set_result(reply, true)
            reply.value = v
        else
            set_result(reply, false, v)
        end
    elseif op == "own_all" then
        local ok, v = S.all(a.ns)
        if ok then
            set_result(reply, true)
            reply.value = v
        else
            set_result(reply, false, v)
        end
    elseif op == "own_set" or op == "own_remove" then
        local value = nil
        if op == "own_set" then
            value = a.value
            if value == nil then
                set_result(reply, false, "bad_value", "own.set needs a value; use own.remove to remove")
                return
            end
        end
        local ok, code, detail = S.put(module, a.ns, a.key, value)
        set_result(reply, ok, code, detail)
    elseif op == "prompt_show" then
        local id = U.item_id(a.id)
        if id == nil then
            set_result(reply, false, "bad_id")
            return
        end
        local ok, code = P.show(module, id, a.x, a.y, a.z, a.text)
        set_result(reply, ok, code)
    elseif op == "prompt_hide" then
        local id = U.item_id(a.id)
        if id == nil then
            set_result(reply, false, "bad_id")
            return
        end
        local ok, code = P.hide(module, id)
        set_result(reply, ok, code)
    elseif op == "prompt_state" then
        local id = U.item_id(a.id)
        set_result(reply, id ~= nil, id == nil and "bad_id" or nil)
        if id ~= nil then
            reply.value = P.state(module, id)
        end
    elseif op == "mark" then
        local id = U.item_id(a.id)
        if id == nil then
            set_result(reply, false, "bad_id")
            return
        end
        local ok, code = K.mark(module, id, a.x, a.y, a.z, a.look)
        set_result(reply, ok, code)
    elseif op == "unmark" then
        local id = U.item_id(a.id)
        if id == nil then
            set_result(reply, false, "bad_id")
            return
        end
        local ok, code = K.unmark(module, id)
        set_result(reply, ok, code)
    elseif op == "mark_state" then
        local id = U.item_id(a.id)
        set_result(reply, id ~= nil, id == nil and "bad_id" or nil)
        if id ~= nil then
            reply.value = K.state(module, id)
        end
    elseif op == "menu_row" then
        local ok, code = N.set(module, a)
        set_result(reply, ok, code)
    elseif op == "menu_remove" then
        local ok, code = N.remove(module, a.row)
        set_result(reply, ok, code)
    elseif op == "toast" then
        local ok, code = K.toast(a.text, a.seconds)
        set_result(reply, ok, code)
    elseif op == "hint" then
        local ok, code = K.hint(a.title, a.body, a.seconds)
        set_result(reply, ok, code)
    elseif op == "position" then
        if U.halted then
            set_result(reply, false, "stopped")
            return
        end
        local x, y, z, age = W.position()
        if x == nil then
            set_result(reply, false, "no_player_position")
        else
            set_result(reply, true)
            reply.value = { x = x, y = y, z = z, age = age }
        end
    elseif op == "interior_at" or op == "interior_player" then
        if U.halted then
            set_result(reply, false, "stopped")
            return
        end
        local id, err
        if op == "interior_at" then
            id, err = W.interior_at(a.x, a.y, a.z)
        else
            id, err = W.interior_at_player()
        end
        if id == nil then
            set_result(reply, false, "interior_failed", err)
        else
            set_result(reply, true)
            reply.value = id
        end
    elseif op == "teleport" then
        if U.halted then
            set_result(reply, false, "stopped")
            return
        end
        local ok, code = W.teleport(module, reply.rid, a.x, a.y, a.z)
        set_result(reply, ok, ok and "queued" or code)
        reply.pending = ok
    elseif op == "find_doors" then
        if U.halted then
            set_result(reply, false, "stopped")
            return
        end
        local ok, code = W.find_doors(module, reply.rid, a.x, a.y, a.z, a.radius, a.diag == true)
        set_result(reply, ok, ok and "queued" or code)
        reply.pending = ok
    else
        set_result(reply, false, "unknown_op")
    end
end

-- The listener for "vicelife:req": { from = <module>, rid = <number>, op = <string>, a = <table> }.
function C.on_request(p)
    if type(p) ~= "table" or not U.module_name_ok(p.from) or not U.finite(p.rid) or type(p.op) ~= "string" then
        U.error_once("bad-request", "a request without a valid from / rid / op was ignored")
        return
    end
    local module = p.from
    local m = modules[module]
    if m == nil then
        m = { requests = 0, first = U.clock }
        modules[module] = m
        module_count = module_count + 1
    end
    m.requests = m.requests + 1
    U.stats.requests = U.stats.requests + 1
    local reply = { kind = "reply", rid = p.rid }
    local t0 = U.now_ms()
    local ok, err = pcall(handle, module, p.op, arg_table(p), reply)
    local t1 = U.now_ms()
    if t0 ~= nil and t1 ~= nil and slower("request", t1 - t0) then
        slowest.request = { ms = t1 - t0, at = U.clock, label = string.sub(p.op, 1, 24) .. " from " .. module }
    end
    if not ok then
        set_result(reply, false, "core_error", tostring(err))
        U.error_once("handler:" .. p.op, "request " .. p.op .. " from " .. module .. " failed: " .. tostring(err))
    end
    U.send_now("vicelife:to:" .. module, reply)
end

-- ---------------------------------------------------------------------------
-- Tick and unload
-- ---------------------------------------------------------------------------

local function tick_body()
    if phase == "boot" then
        phase = "wait"
        U.log("core " .. U.VERSION .. " loaded; waiting for " .. U.secs(START_AFTER)
            .. " s of a valid player body and for the money link")
    end
    W.tick()
    M.probe()
    if not S.indexed then
        S.index_step()
    end
    if phase == "wait" then
        if W.stable_for() >= START_AFTER and S.indexed then
            if player_ready_at == nil then
                player_ready_at = U.clock
            end
            if M.live or U.clock - player_ready_at >= MONEY_GRACE then
                become_ready()
            end
        end
    elseif phase == "ready" then
        M.tick()
        P.tick()
        K.tick()
        K.tick_notices()
        N.tick()
        W.tick_job()
        if W.scan_busy() then
            local s0 = U.now_ms()
            W.tick_scan()
            local s1 = U.now_ms()
            if s0 ~= nil and s1 ~= nil and slower("scan", s1 - s0) then
                slowest.scan = { ms = s1 - s0, at = U.clock, label = W.last_step }
            end
        else
            W.tick_scan()
        end
        if U.clock >= next_stats then
            next_stats = U.clock + STATS_EVERY
            U.doing("stats")
            stats_line()
        end
    end
end

function C.tick(dt)
    local t0 = U.now_ms()
    if type(dt) == "number" and dt > 0 and dt < 10 then
        U.clock = U.clock + dt
    end
    U.ui_touched = false
    U.did_n = 0
    local ok, err = pcall(tick_body)
    if not ok then
        U.error_once("tick:" .. tostring(err), "core tick failed: " .. tostring(err))
    end
    if U.halted and not stop_told then
        -- 0.2: modules learn that the core stopped its game calls (status.stopped = true)
        stop_told = true
        broadcast_status()
    end
    U.flush_outbox(EVENTS_PER_TICK)
    U.flush_log(LOG_LINES_PER_TICK)
    local t1 = U.now_ms()
    if t0 ~= nil and t1 ~= nil and slower("core", t1 - t0) then
        slowest.core = { ms = t1 - t0, at = U.clock, label = U.did_text() }
    end
end

-- Removes prompts and marks (game calls work at "reload" and "removed", not at "shutdown"),
-- answers the money requests still queued, and tells every script the core is gone.
function C.unload(reason)
    if reason ~= "shutdown" and not U.halted then
        pcall(P.remove_all)
        pcall(K.remove_all)
        pcall(W.destroy_item_set)
    end
    pcall(M.drop_all, "core_unloaded")
    pcall(W.cancel, "core_unloaded", reason == "shutdown" or U.halted)
    pcall(W.cancel_scans, "core_unloaded")
    pcall(N.unload)
    U.flush_outbox(EVENTS_PER_TICK)
    U.send_now("vicelife:status", { ready = false, money = false, version = U.VERSION, reason = "unloaded" })
    pcall(stats_line) -- 0.2.3: the last stats, also for a run shorter than 300 s
    U.log("unloaded (" .. tostring(reason) .. ")")
    U.flush_log(14)
end

return C
