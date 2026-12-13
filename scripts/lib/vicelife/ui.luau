-- Vice Life core 0.1: map marks and notices (lib\vicelife\ui.luau).
-- Marks: minimap blips through VISE's game_ui.luau map part (GameUI.map.blip / remove_blip, proven
-- in run 1104). Modules say which marks they want; the core's tick adds them, checks every 5 s with
-- MAP::DOES_BLIP_EXIST and adds again what the game dropped.
-- Notices: toast = vise.gameui.notice("toast"), the one line at the right (the text goes in the body:
-- VISE fills a toast's line from the body, or the title when the body is empty); hint =
-- VISE::_SHOW_HINT, the large panel. At most one notice every 1.5 s (0.2.2 / 0.2.3: see "Notices"
-- below for the refusal and fault rules and the spacing).

local U = require("vicelife/util")

local K = {}

local MAX_MARKS = 32
local CHECK_EVERY = 5.0
local RETRY = 3.0
local MAX_NOTICES = 8

local G = nil -- game_ui
K.loaded = false

local marks = {} -- key -> mark
local mark_count = 0
local unmark_queue = {} -- blip ids to remove on the next ticks
local next_check = 0.0
local notices = {}

function K.load()
    local ok, m = pcall(require, "game_ui")
    if ok and type(m) == "table" and type(m.map) == "table" and type(m.map.blip) == "function" then
        G = m
        K.loaded = true
        return true
    end
    U.error_once("game-ui-lib", "lib/game_ui.luau not loaded (" .. tostring(m) .. "); map marks are off")
    return false
end

function K.mark_count()
    return mark_count
end

local function key_of(module, id)
    return module .. "/" .. id
end

-- Optional look: { style, color, sprite, scale } as game_ui takes them (u32 hashes, scale > 0).
local function look_of(opts)
    if type(opts) ~= "table" then
        return {}
    end
    local look = {}
    for _, field in ipairs({ "style", "color", "sprite" }) do
        local v = opts[field]
        if U.finite(v) and v == math.floor(v) and v >= 0 and v <= 4294967295 then
            look[field] = v
        end
    end
    if U.finite(opts.scale) and opts.scale > 0 and opts.scale < 10 then
        look.scale = opts.scale
    end
    return look
end

function K.mark(module, id, x, y, z, opts)
    if not K.loaded then
        return false, "map_unavailable"
    end
    if not U.point(x, y, z) then
        return false, "bad_position"
    end
    local key = key_of(module, id)
    local m = marks[key]
    if m == nil then
        if mark_count >= MAX_MARKS then
            return false, "too_many_marks"
        end
        mark_count = mark_count + 1
        m = { module = module, id = id, blip = nil, next_try = 0 }
        marks[key] = m
    elseif m.blip ~= nil and (m.x ~= x or m.y ~= y or m.z ~= z) then
        unmark_queue[#unmark_queue + 1] = m.blip
        m.blip = nil
        m.next_try = 0
    end
    m.x, m.y, m.z = x, y, z
    m.look = look_of(opts)
    return true
end

function K.unmark(module, id)
    local key = key_of(module, id)
    local m = marks[key]
    if m == nil then
        return false, "no_such_mark"
    end
    if m.blip ~= nil then
        unmark_queue[#unmark_queue + 1] = m.blip
    end
    marks[key] = nil
    mark_count = mark_count - 1
    return true
end

function K.state(module, id)
    local m = marks[key_of(module, id)]
    if m == nil then
        return nil
    end
    if m.blip ~= nil then
        return "shown"
    end
    return "pending"
end

function K.drop_module(module)
    local ids = {}
    for _, m in pairs(marks) do
        if m.module == module then
            ids[#ids + 1] = m.id
        end
    end
    for i = 1, #ids do
        K.unmark(module, ids[i])
    end
end

local function blip_exists(blip)
    local ok, alive = U.call("MAP::DOES_BLIP_EXIST", "i32->b", blip)
    if not ok then
        return nil
    end
    return alive == true
end

local function remove_blip(blip)
    local ok, removed, why = pcall(G.map.remove_blip, blip)
    if not ok then
        why = removed
    end
    if why ~= nil then
        U.note_error("game_ui map.remove_blip", why)
    end
end

function K.tick()
    if G == nil or U.halted then
        return
    end
    -- removals: up to 8 a tick
    local n = 0
    while #unmark_queue > 0 and n < 8 and not U.halted do
        U.doing("blip remove")
        remove_blip(table.remove(unmark_queue, 1))
        U.ui_touched = true
        n = n + 1
    end
    -- adds: up to 4 a tick
    local added = 0
    for _, m in pairs(marks) do
        if added >= 4 or U.halted then
            break
        end
        if m.blip == nil and U.clock >= m.next_try then
            added = added + 1
            U.doing("blip add")
            local look = m.look or {}
            local ok, blip, err = pcall(G.map.blip, { x = m.x, y = m.y, z = m.z }, {
                style = look.style, color = look.color, sprite = look.sprite, scale = look.scale })
            if not ok then
                err = blip
                blip = nil
            end
            U.ui_touched = true
            if blip == nil then
                U.note_error("game_ui map.blip", err)
                U.error_once("blip:" .. tostring(err), "a map mark could not be added: " .. tostring(err))
                m.next_try = U.clock + RETRY
            else
                m.blip = blip
            end
        end
    end
    -- every 5 s: is each blip still there?
    if U.clock >= next_check then
        next_check = U.clock + CHECK_EVERY
        if mark_count > 0 then
            U.doing("blip check")
        end
        for _, m in pairs(marks) do
            if U.halted then
                break
            end
            if m.blip ~= nil and blip_exists(m.blip) == false then
                U.stats.readded = U.stats.readded + 1
                m.blip = nil
                m.next_try = 0
            end
        end
    end
end

function K.remove_all()
    if G == nil or U.halted then
        return
    end
    for i = 1, #unmark_queue do
        remove_blip(unmark_queue[i])
    end
    unmark_queue = {}
    for key, m in pairs(marks) do
        if m.blip ~= nil then
            remove_blip(m.blip)
        end
        marks[key] = nil
    end
    mark_count = 0
end

-- ---------------------------------------------------------------------------
-- Notices
-- ---------------------------------------------------------------------------

-- 0.2.2: notices have their own fault rule; they never trip the global STOPPED.
-- VISE's notice bridge (core\src\game_ui.cpp, post_notice_impl) answers "internal" in two cases: a
-- fault it caught while it built the record (it then turns notices off itself, until the game
-- restarts, and writes "game ui: HUD ... faulted" to vise.log), and a plain refusal with no fault
-- (no message manager at that moment, or the game's queue refused the record: build.id == 0). Run
-- 1109's vise.log has no "faulted" line: that toast was a refusal. In both the game is safe, so:
--   0.2.3: a toast that comes back "internal" is shown in the hint box at once (TOAST_AS_HINT s),
--     and the next toast is tried as a toast again; REFUSALS_TO_HINT refusals in a row move toasts
--     to the hint box for the session (K.notice_state "hint"). Each refusal is one log line with
--     its count and the time since the last charge;
--   a toast call that raises -> toasts go to the hint box for the session at once (0.2.2's rule);
--   VISE::_SHOW_HINT that raises "internal" (its native turns itself off after a fault) -> notices
--     are off for the session (K.notice_state "off"); toast and hint then answer "notices_off".
-- Each state change is one log line and a "vicelife:status" broadcast (status.notices).
-- Spacing: a notice waits until at least NOTICE_GAP seconds after the last one, and never goes out
-- in a tick in which the core registered or removed a prompt or added or removed a map mark
-- (U.ui_touched); notices always go out from the core's own tick, never from a module's callback.
-- 0.2.3: notices also wait while a charge is with the money plugin and CHARGE_QUIET seconds after
-- it. A charge paid from cash makes the plugin post the game's own "wallet updated" HUD message in
-- that moment (wallet\src\money.cpp); the purchase toast, refused in 2 of 3 runs, went out a few
-- frames after it, the self-test toast (never refused) about a second later. That the game's queue
-- refuses a toast because of that message is a guess (VISE's code cannot tell what the queue's
-- filter refuses); the next runs test it.

local NOTICE_GAP = 1.5
local TOAST_AS_HINT = 3
local REFUSALS_TO_HINT = 3
local CHARGE_QUIET = 2.0

local M = require("vicelife/money")

K.notice_state = "ok" -- "ok", "hint" (toasts go to the hint box) or "off"
K.on_change = nil -- set by the core: tells every script
K.counts = { toasts = 0, refused = 0, hints = 0 } -- for the stats line
local last_notice_at = -100.0
local refused_in_row = 0

local function seconds_ok(s)
    return s == nil or (U.finite(s) and s >= 0 and s <= 60)
end

local function degrade(state, why)
    local rank = { ok = 0, hint = 1, off = 2 }
    if rank[state] <= rank[K.notice_state] then
        return
    end
    K.notice_state = state
    U.log("notices: " .. why)
    if K.on_change ~= nil then
        K.on_change()
    end
end

function K.toast(text, seconds)
    if K.notice_state == "off" then
        return false, "notices_off"
    end
    if not U.text_ok(text, false) then
        return false, "bad_text"
    end
    if not seconds_ok(seconds) then
        return false, "bad_seconds"
    end
    if #notices >= MAX_NOTICES then
        return false, "too_many_notices"
    end
    notices[#notices + 1] = { kind = "toast", body = text, seconds = seconds or 5 }
    return true
end

function K.hint(title, body, seconds)
    if K.notice_state == "off" then
        return false, "notices_off"
    end
    if not U.text_ok(title, true) or not U.text_ok(body, false) then
        return false, "bad_text"
    end
    if not seconds_ok(seconds) then
        return false, "bad_seconds"
    end
    if #notices >= MAX_NOTICES then
        return false, "too_many_notices"
    end
    notices[#notices + 1] = { kind = "hint", title = title, body = body, seconds = seconds or 6 }
    return true
end

local function text_buffer(s)
    local b = buffer.create(#s + 1) -- zero-filled, so the last byte is the NUL
    buffer.writestring(b, 0, s)
    return b
end

-- The hint box, outside the global guarded caller: a fault here turns notices off, nothing else.
-- (VISE::_SHOW_HINT answers 0, not an error, when the game's queue refuses the hint.)
local function show_hint(title, body, seconds)
    U.doing("hint")
    local ok, id = pcall(vise.native.call, "VISE::_SHOW_HINT", "buf,buf,f32,u32,u32,u32,u32->i32",
        text_buffer(title), text_buffer(body), seconds, 0, 0, 0, 0)
    if not ok then
        local err = tostring(id)
        if string.find(err, "internal", 1, true) then
            degrade("off", "VISE::_SHOW_HINT faulted (" .. err .. "); notices are off for this session")
        else
            U.error_once("hint-raise:" .. err, "VISE::_SHOW_HINT raised: " .. err)
        end
    elseif id == 0 then
        U.error_once("hint-zero", "the game turned a hint down (VISE::_SHOW_HINT returned 0)")
    else
        K.counts.hints = K.counts.hints + 1
    end
end

local function since_charge()
    if M.last_charge_at == nil then
        return "no charge before it"
    end
    return U.secs(U.clock - M.last_charge_at) .. " s after the last charge"
end

-- One toast as a toast: true when the game took it.
local function post_toast(n)
    U.doing("toast")
    local res = table.pack(pcall(function()
        return vise.gameui.notice("toast", "", n.body, nil, n.seconds)
    end))
    if not res[1] then
        degrade("hint", "vise.gameui.notice raised (" .. tostring(res[2]) .. "); toasts go to the hint box now")
        show_hint("", n.body, TOAST_AS_HINT)
        return
    end
    if U.finite(res[2]) then
        refused_in_row = 0
        K.counts.toasts = K.counts.toasts + 1
        return
    end
    local status = tostring(res[3])
    if status ~= "internal" then
        U.error_once("toast:" .. status, "a toast was refused: " .. status)
        return
    end
    -- "internal" with no fault line in vise.log: the game's queue refused it (see above)
    refused_in_row = refused_in_row + 1
    K.counts.refused = K.counts.refused + 1
    U.log("notices: a toast was refused (\"internal\"), " .. U.num(refused_in_row) .. " in a row, " .. since_charge()
        .. "; shown in the hint box")
    show_hint("", n.body, TOAST_AS_HINT)
    if refused_in_row >= REFUSALS_TO_HINT then
        degrade("hint", U.num(REFUSALS_TO_HINT) .. " toasts in a row were refused; toasts go to the hint box for this session")
    end
end

function K.tick_notices()
    if #notices == 0 or U.halted or K.notice_state == "off" then
        return
    end
    if U.ui_touched or U.clock - last_notice_at < NOTICE_GAP or M.charge_quiet(CHARGE_QUIET) then
        return
    end
    local n = table.remove(notices, 1)
    last_notice_at = U.clock
    if n.kind == "toast" and K.notice_state == "ok" then
        post_toast(n)
    elseif n.kind == "toast" then
        show_hint("", n.body, TOAST_AS_HINT)
    else
        show_hint(n.title, n.body, n.seconds)
    end
end

return K
