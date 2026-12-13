-- vicelife_api (scripts\lib\vicelife_api.luau): the library a Vice Life MODULE requires to use the
-- Vice Life core (scripts\vicelife.luau; 0.1 or later, VL.menu needs 0.3). GTA VI 1.0.2.1, VISE 0.3.2.
--
-- USE
--   local VL = require("vicelife_api").connect("mymodule")  -- at the TOP of your script, at load
--   VL.on_ready(function(status) ... end)                   -- the core is ready (status.money says
--                                                           -- whether charges can work)
--   Then, from your tick handlers or from callbacks, never at load:
--   VL.balance()                       -> { available, cash, bank, total } | nil, code (core 0.3.4:
--                                      -- also clock_ms, late_id, late: the wallet's late word, money.luau)
--   VL.charge(amount, reason, cb)      -- cb(r): r.ok, r.code, r.result (plugin code), r.cash,
--   VL.refund(amount, reason, cb)      --        r.bank, r.total (after), r.id. Not sure: F.unsure.
--                                      -- core 0.3.5: a 4th argument mark = { ns, key }: a record you wrote
--                                      -- before asking; the core writes r (the request id) into it when it
--                                      -- sends and o (the code) when it is done, only while it is there
--                                      -- (core 0.3.6: no r written, nothing sent: "mark_failed")
--   VL.wallet_outcome(sid, r, at)      -> { outcome, session, journal } | nil, code (core 0.3.7, wallet 1.1.5: the outcome
--                                      -- of request r of the wallet's session sid, both as the core wrote them into your
--                                      -- marked record: "applied", "not_seen", "partly", "not_done", "unknown_for_good",
--                                      -- "still_pending"; nil, "no_table": a wallet without the table (1.1.3), "not_readable":
--                                      -- read again next tick, "unknown_op": a core before 0.3.7). Core 0.3.7 also writes
--                                      -- sid (the wallet's session) with r into the marked record.
--   VL.own.get(ns, key)                -> value, nil | nil, code     (value may be nil: not set)
--   VL.own.set(ns, key, value)         -> true | false, code, detail (value: scalar or small table)
--   VL.own.remove(ns, key)             -> true | false, code
--   VL.own.all(ns)                     -> { [key] = value } | nil, code
--   VL.own.on_change(fn)               -- fn({ ns, key, by, removed }) for every write by anyone
--   VL.prompt.show(id, x, y, z, text)  -> true | false, code  (again with new words: no new prompt;
--                                         at a new place: registered again there, and a press on the
--                                         old one is still passed on, once (core 0.3.1))
--   VL.prompt.hide(id)                 -> true | false, code
--   VL.prompt.on_press(id, fn)         -- fn(id) each time the player presses it (Y)
--   VL.prompt.state(id)                -> "shown" (registered in the game; run 1112: that does not
--                                         mean drawn: put it at the player) | "pending" | nil
--   VL.notice.toast(text, seconds)     -> true | false, code  (one line at the right)
--   VL.notice.hint(title, body, seconds) -> true | false, code (the large panel)
--   VL.map.mark(id, x, y, z, look)     -> true | false, code  (look: { style, color, sprite, scale })
--   VL.map.unmark(id)                  -> true | false, code
--   VL.map.state(id)                   -> "shown" | "pending" | nil
--   VL.world.position()                -> x, y, z | nil, code
--   VL.world.interior_at(x, y, z)      -> interior id (0 outside) | nil, code
--   VL.world.interior_at_player()      -> interior id | nil, code
--   VL.world.teleport(x, y, z, cb)     -- cb(r): r.ok, r.code, r.x, r.y, r.z, r.collision (core 0.3.2: the
--                                      -- player is frozen until collision has loaded, at most 6 s, then
--                                      -- held 2 s: code "ok" (r.collision = seconds it took) or
--                                      -- "ok_collision_not_loaded" (r.collision = false); 2 to 8 s)
--   VL.world.find_doors(x, y, z, radius, cb, opts) -- (core 0.2) cb(r): r.ok, r.code, r.doors = {
--                                      -- door keys, "0x" + 16 hex as VISE gives a u64; the door
--                                      -- natives take them as u64 }, r.things, r.objects, r.full (the
--                                      -- game lists at most 256 things: a full scan may miss doors,
--                                      -- so scan small, 4 m), r.size, r.items. radius 0..15. One scan
--                                      -- per module at a time ("busy" otherwise). Core 0.2.2 reads up
--                                      -- to 96 things in the tick of the scan. opts.diag = true (tests
--                                      -- only): r.items_later = how many of the set's slots still
--                                      -- read a tick later. No door positions: a door object reads 0.
--   VL.menu.toggle(row, label, value, fn, description) -> true | false, code  (core 0.3) a switch on
--                                      -- the core's "Vice Life" page in VISE's menu (F4 > Extensions &
--                                      -- Custom Menus > Vice Life); fn(value) runs on your tick when the
--                                      -- player switches it. Call again to show another value or label
--                                      -- (keep the value saved yourself; the menu only shows it).
--   VL.menu.line(row, text, description, fn) -> true | false, code  a line that only shows text (an
--                                      -- action row in the menu; a press writes it to vise.log and
--                                      -- runs fn() on your tick if you gave one). Call again to change it.
--   VL.menu.remove(row)                -> true | false, code
--                                      -- row: 1..24 of a-z 0-9 _; label / text: 1..80 bytes, description
--                                      -- 0..240; at most 8 rows a module. Your rows come in the order you
--                                      -- add them, above the core's lines (money link, notices, version).
--                                      -- Without VISE's menu plugin nothing shows and nothing fails; the
--                                      -- core says so in one log line at ready. Rows go when you unload.
--   VL.ready(), VL.status(), VL.on_status(fn), VL.update(dt)
--   Ids (prompts, marks) are your own: a string of 1..32 bytes or a whole number; they are yours
--   only (the core keeps every module's ids apart). At most 4 prompts and 32 marks in all modules.
--
-- PROTOCOL (what crosses vise.events; you only need it to write your own client)
--   1. Request: emit "vicelife:req" with { from = <module name>, rid = <number>, op = <string>,
--      a = <table of arguments> }. Module names are 1..24 of a-z 0-9 _ and must be unique. Make rid
--      unique across your script's loads too: the core keeps a queued charge after "bye" and answers
--      it later to the module's name (this library starts each load at VISE's clock in ms x 1000).
--   2. vise.events.emit is synchronous (plugin.cpp: EventBus::emit calls every listener before it
--      returns). The core answers EVERY request inside that emit, by emitting "vicelife:to:<module>"
--      { kind = "reply", rid, ok, code, value?, detail?, pending? }; so the reply has arrived when
--      your emit returns. emit returns how many listeners got it: 0 means the core is not loaded.
--   3. Charges, refunds, teleports, door scans answer { ok = true, code = "queued", pending = true } at once
--      and later { kind = "done", rid, ok, code, ... } on "vicelife:to:<module>" from the core's tick.
--   4. A press of your prompt arrives as { kind = "press", prompt = <id> } on "vicelife:to:<module>";
--      a menu row used by the player as { kind = "menu", row = <row>, value = <boolean> } (a toggle)
--      or { kind = "menu", row = <row>, action = true } (a line) (core 0.3; ops "menu_row" { row,
--      kind = "toggle" | "line", label, desc, value } and "menu_remove" { row }).
--   5. Broadcasts: "vicelife:status" { ready, money, version, stopped, notices, reason? } when the
--      core gets ready, when the money link comes or goes, when notices degrade (core 0.2.2), and
--      { ready = false } when the core unloads;
--      "vicelife:own_changed" { ns, key, by, removed } after each ownership write.
--   6. Ask "status" any time (also before ready); every other op answers "not_ready" until ready.
--   7. Emit only from a tick handler, a timer or a listener running in one: VISE delivers an emit
--      made while your script loads only after the load, and lets the core call natives for you
--      only when you emit from a tick (VISE's allow_natives rule).
--   8. Listeners cannot wait (vise.wait) and run nested inside someone else's emit. This library
--      therefore only stores what arrives and runs your callbacks on your own tick (its tick
--      handler, or VL.update when connect could not register one).
--   9. Payloads are copied (functions cannot cross); tables need string keys or 1..N keys, not both;
--      strings at most 4096 bytes; at most 512 values and 8 levels in one payload.
--  10. On your script's unload this library emits op "bye": the core removes your prompts and marks.
--
-- CODES: ok, queued, not_ready, core_missing, no_reply, money_unavailable, queue_full, bad_amount,
--   bad_reason, timeout (the plugin did not answer in 10 s: the money may or may not have moved),
--   write_failed, mark_failed (core 0.3.6: the mark's record could not take the request id: not sent,
--   nothing moved), not_enough_money, bad_request, game_not_ready, fault (nothing was changed),
--   result_unknown (given to the game, not confirmed in time: the money may have moved),
--   money_changes_off (refused, nothing done: the plugin has money changes off) (plugin results;
--   the plugin's "unavailable" comes as money_unavailable since wallet 1.1.3),
--   bad_namespace, bad_key, bad_value, value_too_big, namespace_full, store_full, too_many_namespaces,
--   too_many_prompts, no_such_prompt, prompts_unavailable, too_many_marks, no_such_mark, menu_full, no_such_row,
--   map_unavailable, bad_text, bad_seconds, too_many_notices, notices_off, bad_position, bad_id, busy, stopped,
--   no_player_position, interior_failed, bad_radius, scan_failed, core_unloaded, core_error, unknown_op.
--   status.stopped = true: the core tripped the STOPPED rule (a crash inside the game that VISE
--   caught) and makes no game calls any more; a module should stop its own game calls too.
--   status.notices (core 0.2.2): "ok"; "hint" (toasts now show in the hint box for 3 s: since core
--   0.2.3 after 3 toasts in a row came back refused, or a toast call raised; a single refused
--   toast is shown in the hint box alone and the next one is tried as a toast again); "off" (the
--   hint box faulted too: notice.toast / notice.hint answer "notices_off"). A notice fault never
--   stops anything else. Core 0.2.3: a notice waits while a charge is with the money plugin and
--   2 s after it, so a "bought" toast queued in the charge callback shows about 2 s later.

local API = {}

local BACKSTOP = 120.0 -- a queued request with no "done" after this long gets code "no_reply"

local name = nil
local reply_event = nil
local rid = 0 -- core 0.3.6 (N-1): set to a per-load base by connect (id_base)
local stale_said = 0
local waiting = nil -- the rid of the request being emitted now
local box = {} -- rid -> its synchronous reply
local inbox = {} -- what arrived, handled on our tick
local callbacks = {} -- rid -> { fn, t }
local press_fns = {} -- prompt id (text) -> fn
local menu_fns = {} -- menu row -> fn
local ready_fns, status_fns, change_fns = {}, {}, {}
local status = nil
local ready_seen = false
local clock = 0.0
local next_status_ask = 0.0
local manual = false

-- Core 0.3.6 (job 23, N-1): the first request id of this load. The core keeps a module's queued charges and
-- refunds after its "bye" (their records settle the reloaded module) and answers them later to the module's
-- name; ids that began at 1 again would hand such a late reply to a new request of the same number. VISE's
-- steady clock (ms since VISE started) x 1000 lies above every id an earlier load could have used (that would
-- take 1000 requests a millisecond). No clock: 0, as before.
local function id_base()
    local ok, st = pcall(vise.stats)
    local ms = (ok and type(st) == "table") and st.uptime_ms or nil
    if type(ms) == "number" and ms == ms and ms >= 0 and ms < 1e12 then
        return math.floor(ms) * 1000
    end
    return 0
end

local function id_text(id)
    if type(id) == "number" then
        return string.format("%.0f", id)
    end
    return tostring(id)
end

-- ---------------------------------------------------------------------------
-- Listeners: they only store (they run nested inside someone else's emit)
-- ---------------------------------------------------------------------------

local function on_message(p)
    if type(p) ~= "table" then
        return
    end
    if p.kind == "reply" and waiting ~= nil and p.rid == waiting then
        box[p.rid] = p
        return
    end
    inbox[#inbox + 1] = p
end

local function on_status(p)
    if type(p) == "table" then
        inbox[#inbox + 1] = { kind = "status", status = p }
    end
end

local function on_change(p)
    if type(p) == "table" then
        inbox[#inbox + 1] = { kind = "own_changed", change = p }
    end
end

-- ---------------------------------------------------------------------------
-- Requests
-- ---------------------------------------------------------------------------

-- Emits one request and returns the core's synchronous reply, or nil and a code.
local function request(op, a)
    if name == nil then
        return nil, "not_connected"
    end
    rid = rid + 1
    local my = rid
    waiting = my
    local ok, delivered = pcall(vise.events.emit, "vicelife:req", { from = name, rid = my, op = op, a = a or {} })
    waiting = nil
    local rep = box[my]
    box[my] = nil
    if not ok then
        return nil, "bad_request", tostring(delivered)
    end
    if delivered == 0 then
        return nil, "core_missing"
    end
    if rep == nil then
        return nil, "no_reply"
    end
    return rep
end

local function call_later(fn, r)
    if type(fn) == "function" then
        inbox[#inbox + 1] = { kind = "call", fn = fn, data = r }
    end
end

-- A request whose result comes later (charge, refund, teleport).
local function request_later(op, a, cb)
    local rep, code, detail = request(op, a)
    if rep == nil then
        call_later(cb, { ok = false, code = code, detail = detail })
        return false, code
    end
    if rep.ok and rep.pending then
        callbacks[rep.rid] = { fn = cb, t = clock }
        return true
    end
    call_later(cb, rep)
    return false, rep.code
end

-- A request whose reply is the answer: returns value, nil or nil, code, detail.
local function ask(op, a)
    local rep, code, detail = request(op, a)
    if rep == nil then
        return nil, code, detail
    end
    if not rep.ok then
        return nil, rep.code, rep.detail
    end
    return rep.value, nil
end

-- A request that is done or refused at once: returns true or false, code, detail.
local function act(op, a)
    local rep, code, detail = request(op, a)
    if rep == nil then
        return false, code, detail
    end
    if not rep.ok then
        return false, rep.code, rep.detail
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Our tick: status, the inbox, the backstop
-- ---------------------------------------------------------------------------

local function run(fn, arg)
    local ok, err = pcall(fn, arg)
    if not ok then
        pcall(vise.log, "vicelife_api (" .. tostring(name) .. "): a callback failed: " .. tostring(err))
    end
end

local function take_status(s)
    status = s
    for i = 1, #status_fns do
        run(status_fns[i], s)
    end
    if s.ready == true and not ready_seen then
        ready_seen = true
        for i = 1, #ready_fns do
            run(ready_fns[i], s)
        end
    elseif s.ready ~= true then
        ready_seen = false -- a core that loads again makes on_ready run again
    end
end

function API.update(dt)
    if type(dt) == "number" and dt > 0 and dt < 10 then
        clock = clock + dt
    end
    if name == nil then
        return
    end
    -- until the core has answered once, ask it every 2 s
    if status == nil and clock >= next_status_ask then
        next_status_ask = clock + 2.0
        local value = ask("status")
        if type(value) == "table" then
            take_status(value)
        end
    end
    local items = inbox
    inbox = {}
    for i = 1, #items do
        local p = items[i]
        if p.kind == "status" then
            take_status(p.status)
        elseif p.kind == "own_changed" then
            for j = 1, #change_fns do
                run(change_fns[j], p.change)
            end
        elseif p.kind == "done" or p.kind == "reply" then
            local c = callbacks[p.rid]
            if c ~= nil then
                callbacks[p.rid] = nil
                if type(c.fn) == "function" then
                    run(c.fn, p)
                end
            elseif p.kind == "done" and stale_said < 3 then -- (an earlier load's, or after the backstop)
                stale_said = stale_said + 1
                pcall(vise.log, "vicelife_api (" .. tostring(name) .. "): a reply to no request of this load ignored (rid "
                    .. id_text(p.rid) .. ", " .. tostring(p.code) .. ")")
            end
        elseif p.kind == "press" then
            local fn = press_fns[id_text(p.prompt)]
            if fn ~= nil then
                run(fn, p.prompt)
            end
        elseif p.kind == "menu" then
            local fn = menu_fns[tostring(p.row)]
            if type(fn) == "function" then
                run(fn, p.value)
            end
        elseif p.kind == "call" then
            run(p.fn, p.data)
        end
    end
    -- backstop: a queued request that never got its "done"
    local late = nil
    for r, c in pairs(callbacks) do
        if clock - c.t > BACKSTOP then
            late = late or {}
            late[#late + 1] = r
        end
    end
    if late ~= nil then
        for i = 1, #late do
            local c = callbacks[late[i]]
            callbacks[late[i]] = nil
            if type(c.fn) == "function" then
                run(c.fn, { ok = false, code = "no_reply", rid = late[i] })
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Connect
-- ---------------------------------------------------------------------------

-- Call once, at the top of your script. Registers this library's listeners, a tick handler and an
-- unload handler in your script. Returns the API table.
function API.connect(module_name)
    if name ~= nil then
        return API
    end
    if type(module_name) ~= "string" or #module_name < 1 or #module_name > 24
        or string.match(module_name, "^[a-z0-9_]+$") == nil then
        error("vicelife_api.connect: the module name must be 1..24 of a-z, 0-9 and _")
    end
    name = module_name
    rid = id_base() -- N-1: ids unique across this script's loads
    reply_event = "vicelife:to:" .. name
    vise.events.on(reply_event, on_message)
    vise.events.on("vicelife:status", on_status)
    vise.events.on("vicelife:own_changed", on_change)
    local ok = pcall(vise.on_tick, function(dt)
        API.update(dt)
    end)
    manual = not ok -- connect was called after load: call VL.update(dt) from your own tick
    pcall(vise.on_unload, function(reason)
        if reason ~= "shutdown" then
            pcall(vise.events.emit, "vicelife:req", { from = name, rid = 0, op = "bye", a = {} })
        end
    end)
    return API
end

function API.name()
    return name
end

function API.needs_update()
    return manual
end

function API.ready()
    return ready_seen
end

function API.status()
    return status
end

function API.on_ready(fn)
    ready_fns[#ready_fns + 1] = fn
    if ready_seen then
        call_later(fn, status)
    end
end

function API.on_status(fn)
    status_fns[#status_fns + 1] = fn
end

-- ---------------------------------------------------------------------------
-- Money
-- ---------------------------------------------------------------------------

function API.balance()
    local value, code, detail = ask("balance")
    if value == nil then
        return nil, code, detail
    end
    if value.available ~= true then
        return nil, "money_unavailable"
    end
    return value
end

-- core 0.3.7 (job 36): see the header.
function API.wallet_outcome(sid, r, at)
    local value, code = ask("wallet_outcome", { sid = sid, r = r, at = at })
    if value == nil then
        return nil, code
    end
    return value
end

function API.charge(amount, reason, cb, mark)
    return request_later("charge", { amount = amount, reason = reason, mark = mark }, cb)
end

function API.refund(amount, reason, cb, mark)
    return request_later("refund", { amount = amount, reason = reason, mark = mark }, cb)
end

-- ---------------------------------------------------------------------------
-- Ownership
-- ---------------------------------------------------------------------------

API.own = {}

function API.own.get(ns, key)
    return ask("own_get", { ns = ns, key = key })
end

function API.own.set(ns, key, value)
    return act("own_set", { ns = ns, key = key, value = value })
end

function API.own.remove(ns, key)
    return act("own_remove", { ns = ns, key = key })
end

function API.own.all(ns)
    local value, code, detail = ask("own_all", { ns = ns })
    if code ~= nil then
        return nil, code, detail
    end
    return value or {}
end

function API.own.on_change(fn)
    change_fns[#change_fns + 1] = fn
end

-- ---------------------------------------------------------------------------
-- Prompts, notices, map
-- ---------------------------------------------------------------------------

API.prompt = {}

function API.prompt.show(id, x, y, z, text)
    return act("prompt_show", { id = id, x = x, y = y, z = z, text = text })
end

function API.prompt.hide(id)
    return act("prompt_hide", { id = id })
end

function API.prompt.on_press(id, fn)
    press_fns[id_text(id)] = fn
end

function API.prompt.state(id)
    return ask("prompt_state", { id = id })
end

API.notice = {}

function API.notice.toast(text, seconds)
    return act("toast", { text = text, seconds = seconds })
end

function API.notice.hint(title, body, seconds)
    return act("hint", { title = title, body = body, seconds = seconds })
end

API.map = {}

function API.map.mark(id, x, y, z, look)
    return act("mark", { id = id, x = x, y = y, z = z, look = look })
end

function API.map.unmark(id)
    return act("unmark", { id = id })
end

function API.map.state(id)
    return ask("mark_state", { id = id })
end

-- ---------------------------------------------------------------------------
-- Menu (core 0.3)
-- ---------------------------------------------------------------------------

API.menu = {}

function API.menu.toggle(row, label, value, fn, description)
    if type(row) == "string" then
        menu_fns[row] = fn
    end
    return act("menu_row", { row = row, kind = "toggle", label = label, value = value == true, desc = description })
end

function API.menu.line(row, text, description, fn)
    if type(row) == "string" then
        menu_fns[row] = fn
    end
    return act("menu_row", { row = row, kind = "line", label = text, desc = description })
end

function API.menu.remove(row)
    if type(row) == "string" then
        menu_fns[row] = nil
    end
    return act("menu_remove", { row = row })
end

-- ---------------------------------------------------------------------------
-- World
-- ---------------------------------------------------------------------------

API.world = {}

function API.world.position()
    local value, code, detail = ask("position")
    if value == nil then
        return nil, code, detail
    end
    return value.x, value.y, value.z
end

function API.world.interior_at(x, y, z)
    return ask("interior_at", { x = x, y = y, z = z })
end

function API.world.interior_at_player()
    return ask("interior_player")
end

function API.world.teleport(x, y, z, cb)
    return request_later("teleport", { x = x, y = y, z = z }, cb)
end

function API.world.find_doors(x, y, z, radius, cb, opts)
    local diag = type(opts) == "table" and opts.diag == true
    return request_later("find_doors", { x = x, y = y, z = z, radius = radius, diag = diag }, cb)
end

return API
