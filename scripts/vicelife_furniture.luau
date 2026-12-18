-- Vice Life Furniture 1.1.0 (scripts\vicelife_furniture.luau), 2026-12-17: a mouse-driven furniture editor for every
-- place the player owns, a Vice Life module (VISE 0.6.0 Luau, GTA VI 1.0.2.1). H (furn_config KEY) in a place you own
-- opens it, H again closes it. Every piece is paid when it is put down (the catalogue's price); taking one away gives no
-- money back; moving one is free.
--
-- Needs, beside Vice Life release 0.4.13d: lib\vicelife\furn_*.luau (this module's parts and the catalogue data),
-- lib\vicelife\vl_pointer.luau and plugins\vl_pointer.asi (the mouse), VISE's ui_kit*.luau and ui_kit_atlas.png in
-- scripts\lib (the drawing). Its own storage: scripts\.data\vicelife_furniture.json (the pieces of every place, the
-- on / off switch). Waiting payments: the core's store, namespace "furn_pending".
--
-- This file is the wiring only: the parts are
--   furn_config (settings), furn_game (every native, the STOP RULE), furn_places (owned places, zones), furn_catalog
--   (the 2,304 pieces), furn_store (saved pieces), furn_view (camera, projection, rays), furn_objects (the objects in
--   the world), furn_input (mouse and keys), furn_editor (states and rules), furn_ui (everything drawn), furn_pay
--   (charging), furn_room (the room's own furniture: model hides), furn_test and furn_test_room (the self-test, only
--   with furn_config TESTS = true).
-- Log lines start with "vicelife: furn ".
--
-- 1.1.0 (2026-12-17, the specification's version 2, not yet run in the game): THE ROOM'S OWN FURNITURE (furn_room). In the
--   editor an object of the room (type 3, not a door, upright, its model known) glows under the cursor like our pieces;
--   a click records it, hides the original (a model hide at its own position, radius 0.1) and makes our copy, which is
--   then carried like a bought piece, free (held only once the game reads the original hidden: one that stays visible,
--   e.g. an object another script made, is left where it was; a copy that does not come: the hide taken back at once;
--   let go before it was put down elsewhere: the original back, nothing saved); Delete twice removes it (hidden,
--   recorded); Backspace on a moved one puts it back; the F4 row "Put the room's own furniture back: <place> (<n>)" puts
--   every one of a place back. The hides are applied again each time the player comes near, and taken back beyond FAR,
--   at "Furniture: off", when the place is not his and at unload (a registry: each exactly once, as set; a failed
--   take-back tried again each second). furn_room; furn_test_room (the self-test's steps 11 to 15).
-- 1.0.1 (2026-12-17, after two game runs of 1.0.0; 1.0.1 itself has not run in the game):
--   * pieces with physics (a game run: a cushion fell before it was found and was left in the world): the wide search
--     (furn_objects M.find_new) finds an object of ours that moved, freezes it and puts it on its pose; each request
--     keeps its own spot and "before" set; a retry is asked 1.5 m above; every request given up or dropped is watched
--     5 minutes and its object deleted (never a stray object);
--   * the floor under the player's feet (a game run: the editor took a bed's top for the floor): furn_editor M.floor_under;
--   * picking also by the ray entering a piece's box (pieces with no collision), the route logged per pick;
--     furn_objects M.model_box falls back to the catalogue's box; placement by the box's middle (a game run: an armchair's
--     origin sits 0.46 m off its middle);
--   * the self-test looks round the room for a free floor spot and removes any second bought piece.

local VERSION = "1.1.0"

local VL = require("vicelife_api").connect("furniture")
local F = require("vicelife/kit")
local CFG = require("vicelife/furn_config")
local G = require("vicelife/furn_game")
local V = require("vicelife/furn_view")
local O = require("vicelife/furn_objects")
local PL = require("vicelife/furn_places")
local CAT = require("vicelife/furn_catalog")
local STORE = require("vicelife/furn_store")
local UIF = require("vicelife/furn_ui")
local Kit = require("ui_kit")
local Ptr = require("vicelife/vl_pointer")
local INPUT = require("vicelife/furn_input")
local PAYM = require("vicelife/furn_pay")
local ED = require("vicelife/furn_editor")
local RM = require("vicelife/furn_room")

local Q = F.log_queue("vicelife: furn ", 300, nil, 64)
local log = Q.log

local M = { clock = 0.0, started = false, enabled = true, places_dirty = true, next_stream = 0.0, next_retry = 0.0,
    ui_until = -1.0, stop_done = false, vm = nil, errors = 0, next_sprite_log = 0.0, streamed = {} }

local function now()
    return M.clock
end

local function notice(text)
    F.toast(VL, text, 6, function(code)
        log("notice refused (" .. tostring(code) .. "): " .. text)
    end)
end

G.setup(log, function(name, err)
    log("the STOP RULE: no further game call (" .. tostring(name) .. ": " .. tostring(err) .. ")")
    if M.on_stop ~= nil then
        M.on_stop() -- at once, inside the call that faulted: nothing of this tick goes on to the kit's game calls
    end
end)
V.setup(G, CFG, log)
O.setup(G, CFG, log)
RM.setup(G, CFG, log)
-- The catalogue's box of a model (its size and minimum offsets), for furn_objects M.model_box when the game's own size
-- is not read (DIMENSIONS_NATIVE false) or not usable. nil, false while the catalogue is not loaded (asked again later).
O.set_catalog_box(function(key)
    if not CAT.loaded() then
        return nil, false
    end
    local i = CAT.by_key(key)
    local inf = i and CAT.info(i)
    if inf == nil or not inf.sized then
        return nil, true
    end
    return { xmin = inf.xmin, ymin = inf.ymin, zmin = inf.zmin, xmax = inf.xmin + inf.w, ymax = inf.ymin + inf.d,
        zmax = inf.zmin + inf.h, src = "catalogue" }, true
end)
PL.setup(VL, CFG, log)

local S = STORE.new(vise.storage, CFG)

-- The input the editor reads: the pointer plugin's, or the self-test's (M.use_input).
local IN = INPUT.new(Ptr, CFG)
local input_proxy = {
    present = function()
        return IN.present()
    end,
    begin = function()
        IN.begin()
    end,
    finish = function()
        IN.finish()
    end,
}
M.input0 = IN -- the real one (the self-test puts it back)
function M.use_input(i)
    IN = i or M.input0
end

local function money()
    local b = VL.balance()
    return type(b) == "table" and b.total or nil
end

-- A paid piece goes into the store (the same table when the editor still holds it). True once saved.
local function on_paid(rec)
    local piece = rec.piece or STORE.unpack(rec.k)
    if piece == nil then
        log("pay: the record " .. tostring(rec.id) .. " holds no readable piece (" .. tostring(rec.k) .. ")")
        return false
    end
    rec.piece = piece
    local list = S.pieces(rec.pl)
    for _, q in ipairs(list) do
        if q == piece then
            return true -- saved before (a record that could not be removed)
        end
    end
    if not rec.mine then -- a record from before a reload: its piece is a new table; compare the packed strings
        for _, q in ipairs(list) do
            if S.packed(q) == rec.k then
                return true
            end
        end
    end
    local ok, why = S.add(rec.pl, piece, true) -- paid: it may use the file's margin (never past VISE's cap)
    if not ok then
        log("pay: the paid piece " .. tostring(rec.k) .. " at " .. tostring(rec.pl) .. " was not saved (" .. tostring(why) .. ")")
    end
    return ok == true
end

local function on_gone(rec, code)
    if rec.piece ~= nil then
        O.drop(rec.piece)
    end
    log("pay: the waiting piece " .. tostring(rec.k) .. " goes (" .. tostring(code) .. ")")
end

local PAY = PAYM.new(VL, { log = log, toast = notice, clock = now, cfg = CFG, pack = STORE.pack, unpack = STORE.unpack,
    on_paid = on_paid, on_gone = on_gone })

local E = ED.new({ cfg = CFG, log = log, clock = now, notice = notice, money = money, game = G, view = V, objects = O,
    places = PL, store = S, catalog = CAT, pay = PAY, ui = UIF, input = input_proxy, room = RM })

-- ---------------------------------------------------------------------------------------------------------------------
-- The editor's screen in VISE's ui_kit: focused while the editor is open, so the kit switches the game's own controls
-- off every tick (walking, attack, aim, the phone, the weapon wheel ...) and draws what furn_ui draws.
-- ---------------------------------------------------------------------------------------------------------------------

local screen = { blur = false }
function screen.update(_self, _dt)
    return E.is_open()
end
function screen.draw(_self, _on_top)
    if M.vm ~= nil then
        UIF.draw(M.vm)
    end
end
function screen._closed(_self)
    if E.is_open() then
        E.close("Another menu took the screen. The editor closed.", G.halted()) -- after a fault: no notice
    end
end

local function sprite_line()
    local parts = {}
    for st, n in pairs(UIF.peak or {}) do
        table.insert(parts, st .. " " .. n)
    end
    table.sort(parts)
    return table.concat(parts, ", ")
end

local function editor_closed()
    Kit.unfocus(screen)
    M.vm = nil
    M.ui_until = M.clock + 1.0 -- the kit keeps the controls off until its buttons are let go
    log("ui: most sprites in one frame: " .. sprite_line())
end

-- Opening (the key, or the self-test) and closing from outside the editor's own tick. A refusal after the KEY is
-- said as a notice only where the press was meant for the editor: never outside an owned place's zone or in a vehicle
-- (H is the headlights there), never while the game is not ready, and at most once in 5 s.
local QUIET = { zone = true, vehicle = true, notready = true }
function M.open_editor(by_key)
    local ok, why, code = E.open()
    if ok then
        Kit.focus(screen)
        M.next_sprite_log = M.clock + (CFG.SPRITE_LOG_EVERY or 60)
    elseif why ~= nil then
        if not (by_key and QUIET[code]) and (not by_key or M.clock >= (M.next_refusal or 0)) then
            M.next_refusal = M.clock + 5.0
            notice(why)
        end
        if not (by_key and code == "zone") then
            log("editor not opened (" .. tostring(code) .. "): " .. why)
        end
    end
    return ok, why, code
end

function M.close_editor(why)
    if E.is_open() then
        E.close(why)
        editor_closed()
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Pieces in the world: made within NEAR m of a place's anchor, taken away beyond FAR m
-- ---------------------------------------------------------------------------------------------------------------------

local function claims(p)
    local st = E.state()
    if st == nil then
        return false
    end
    return st.held == p or st.paying == p or (st.new ~= nil and st.new.piece == p) or (st.room_wait ~= nil and st.room_wait.piece == p)
end

local function stream()
    local px, py = G.player()
    if px == nil then
        return
    end
    local seen = {}
    for _, pl in ipairs(PL.owned()) do
        seen[pl.id] = true
        local d = math.sqrt((px - pl.x) ^ 2 + (py - pl.y) ^ 2)
        local list = S.pieces(pl.id)
        local waiting = PAY.pieces(pl.id)
        if d <= (CFG.NEAR or 60) then
            M.streamed[pl.id] = true
            for _, p in ipairs(list) do
                if p.room ~= nil then
                    RM.hide(pl.id, p.key, p.room.x, p.room.y, p.room.z) -- once (the registry knows it); again each session
                end
                if not p.removed then
                    O.want(p, (not claims(p)) and "solid" or nil)
                end
            end
            for _, p in ipairs(waiting) do
                O.want(p, (not claims(p)) and ((PAY.state_of(p) == "paid") and "solid" or "ghost") or nil)
            end
        elseif d > (CFG.FAR or 90) and M.streamed[pl.id] then
            M.streamed[pl.id] = nil
            for _, p in ipairs(list) do
                O.drop(p)
            end
            for _, p in ipairs(waiting) do
                O.drop(p)
            end
            local n = RM.unhide_place(pl.id)
            log("pieces of " .. pl.id .. " taken away (" .. string.format("%.0f", d) .. " m); " .. n .. " room hide(s) taken back")
        end
    end
    for id in pairs(M.streamed) do
        if not seen[id] then -- no longer owned: its pieces go
            M.streamed[id] = nil
            for _, p in ipairs(S.pieces(id)) do
                O.drop(p)
            end
            for _, p in ipairs(PAY.pieces(id)) do
                O.drop(p)
            end
            local n = RM.unhide_place(id)
            log("pieces of " .. id .. " taken away (no longer owned); " .. n .. " room hide(s) taken back")
        end
    end
end

local function drop_all()
    for id in pairs(M.streamed) do
        for _, p in ipairs(S.pieces(id)) do
            O.drop(p)
        end
        for _, p in ipairs(PAY.pieces(id)) do
            O.drop(p)
        end
    end
    M.streamed = {}
    local n, failed = RM.unhide_all()
    if n + failed > 0 then
        log("room hides taken back: " .. n .. (failed > 0 and (", " .. failed .. " failed (tried again each second)") or ""))
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- 1.1.0: putting the room's own furniture of a place back (the F4 row)
-- ---------------------------------------------------------------------------------------------------------------------

local function room_pieces(id)
    local out = {}
    for _, p in ipairs(S.pieces(id)) do
        if p.room ~= nil then
            table.insert(out, p)
        end
    end
    return out
end

function M.put_back_place(id)
    local place = PL.get(id)
    if E.is_open() and E.place() ~= nil and E.place().id == id then
        M.close_editor("The editor closed to put the room's furniture back.")
    end
    local list = room_pieces(id)
    local back, failed = 0, 0
    for _, p in ipairs(list) do
        if RM.unhide(id, p.key, p.room.x, p.room.y, p.room.z) then
            back += 1
        else
            failed += 1
        end
        O.drop(p)
        S.remove(id, p)
    end
    log("put back the room's own furniture of " .. id .. ": " .. #list .. " record(s), " .. back .. " hide(s) taken back"
        .. (failed > 0 and (", " .. failed .. " take-back(s) failed (tried again each second)") or ""))
    notice("The room's own furniture of " .. ((place and place.name) or id) .. " is back where it was.")
    M.back_row = nil -- the row is written again
end

-- The F4 row for the open place, else the nearest owned place (within FAR) whose own furniture was moved or removed.
local function back_row()
    local target = nil
    if E.is_open() and E.place() ~= nil then
        target = E.place()
    else
        local px, py = G.player()
        local best = math.huge
        if px ~= nil then
            for _, pl in ipairs(PL.owned()) do
                local d = math.sqrt((px - pl.x) ^ 2 + (py - pl.y) ^ 2)
                if d <= (CFG.FAR or 90) and d < best and #room_pieces(pl.id) > 0 then
                    best, target = d, pl
                end
            end
        end
    end
    local n = target and #room_pieces(target.id) or 0
    local key = (target and n > 0) and (target.id .. "|" .. n) or "none"
    if key == M.back_row then
        return
    end
    M.back_row = key
    if target == nil or n == 0 then
        VL.menu.remove("furn_back")
        return
    end
    local id = target.id
    VL.menu.line("furn_back", "Put the room's own furniture back: " .. target.name .. " (" .. n .. ")",
        "Brings back every piece of this place's own furniture you moved or removed, where it stood. Free.", function()
            M.put_back_place(id)
        end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Start, the menu row, the tick
-- ---------------------------------------------------------------------------------------------------------------------

local function menu_row()
    VL.menu.toggle("furn_on", "Furniture: " .. (M.enabled and "on" or "off"), M.enabled, function(v)
        M.enabled = v == true
        pcall(vise.storage.set, "enabled", M.enabled)
        log("switched " .. (M.enabled and "ON" or "OFF") .. " on the F4 page")
        if not M.enabled then
            M.close_editor("Furniture is switched off.")
            drop_all()
        end
        menu_row()
    end, "On: " .. tostring(CFG.KEY or "H") .. " opens the furniture editor in a place you own and your pieces are shown. "
        .. "Off: neither.")
end

local function start()
    M.started = true
    local okE, en = pcall(vise.storage.get, "enabled")
    M.enabled = not (okE and en == false)
    local places, pieces, problems = S.load() -- the place ids with pieces, the number of pieces, problem lines
    for _, line in ipairs(problems or {}) do
        log("store: " .. line)
    end
    local okp, n = PAY.load()
    M.pay_loaded = okp == true
    if PL.refresh() == nil then
        M.places_dirty = true -- read again next tick
    end
    menu_row()
    log(string.format("Vice Life Furniture %s ready: %s; %d pieces in %d places saved (~%d bytes); %s payments waiting; key %s",
        VERSION, M.enabled and "on" or "off", pieces or 0, type(places) == "table" and #places or 0, math.floor(S.bytes()), okp and tostring(n) or ("? (" .. tostring(n) .. ")"),
        tostring(CFG.KEY)))
end

VL.own.on_change(function(c)
    if type(c) == "table" and c.ns == "property" then
        M.places_dirty = true
    end
end)

local function on_stop()
    if M.stop_done then
        return
    end
    M.stop_done = true
    G.last_rites(V.cam())
    pcall(Ptr.off)
    log("STOPPED after a fault: the camera was given back once; nothing else is called (" .. tostring(G.halt_why()) .. ")")
end
M.on_stop = on_stop

-- At the next tick after a fault (not inside the call that faulted, where the editor's own tick still runs): the
-- editor's state closed quietly and the kit's screen let go. Both make no game call once G is halted.
local function after_stop()
    if M.stop_closed then
        return
    end
    M.stop_closed = true
    if E.is_open() then
        pcall(E.close, "stopped", true)
    end
    pcall(Kit.close_all)
end

local function tick(dt)
    local d = math.clamp(type(dt) == "number" and dt or 0, 0, 0.25)
    M.clock += d
    local t = M.clock
    G.new_tick()
    if G.halted() then
        on_stop()
        after_stop()
        return
    end
    if not VL.ready() then
        return
    end
    if not M.started then
        start()
    end
    PAY.upkeep()
    if M.places_dirty then
        M.places_dirty = false
        if PL.refresh() == nil then
            M.places_dirty = true -- the core did not answer: again next tick
        end
    end
    if t >= M.next_retry then
        M.next_retry = t + 1.0
        if not M.pay_loaded then -- the payments from before must be read before anything is bought
            local okp = PAY.load()
            M.pay_loaded = okp == true
        end
        S.retry()
        local fixed = O.take_fixed()
        if #fixed > 0 then -- pieces the room fix moved: each of their places saved once
            local set = {}
            for _, p in ipairs(fixed) do
                set[p] = true
            end
            for _, pl in ipairs(PL.owned()) do
                for _, q in ipairs(S.pieces(pl.id)) do
                    if set[q] then
                        S.save(pl.id)
                        break
                    end
                end
            end
        end
    end
    if not M.enabled then
        O.tick(t)
        RM.tick(t)
        return
    end
    if t >= M.next_stream then
        M.next_stream = t + 1.0
        stream()
        back_row()
    end
    O.tick(t)
    RM.tick(t)
    if G.halted() then
        return
    end
    if not E.is_open() then
        local okk, pressed = pcall(vise.input.just_pressed, CFG.KEY or "H")
        if okk and pressed == true then
            M.open_editor(true)
            return -- the same press must not reach the editor
        end
        if t < M.ui_until and not G.halted() then
            Kit.tick(d)
        end
        return
    end
    local f = IN.read(d)
    M.vm = E.tick(d, f)
    if G.halted() then
        return -- the STOP RULE: not even the kit's own game calls after a fault
    end
    if not E.is_open() then
        editor_closed()
        Kit.tick(d)
        return
    end
    Kit.tick(d)
    if t >= M.next_sprite_log then
        M.next_sprite_log = t + (CFG.SPRITE_LOG_EVERY or 60)
        log("ui: most sprites in one frame so far: " .. sprite_line())
    end
end

-- The self-test part: only with furn_config TESTS = true (a test stage) and its storage key.
if CFG.TESTS then
    local okT, T = pcall(require, "vicelife/furn_test")
    if okT and type(T) == "table" then
        T.attach({ VL = VL, M = M, E = E, S = S, PAY = PAY, O = O, V = V, G = G, PL = PL, CAT = CAT, UIF = UIF, Kit = Kit,
            INPUT = INPUT, CFG = CFG, log = log, clock = now, store_mod = STORE, stream = stream, RM = RM })
    else
        log("TESTS is on but furn_test did not load: " .. tostring(T))
    end
end

vise.on_tick(function(dt)
    local ok, err = pcall(tick, dt)
    if not ok then
        M.errors += 1
        Q.error_once("tick:" .. tostring(err), "a script error: " .. tostring(err))
        if E.is_open() then
            pcall(E.close, "A script error closed the editor (see the log).")
            pcall(editor_closed)
        end
    end
    Q.flush(CFG.LOG_PER_TICK or 8)
end)

vise.on_unload(function(reason)
    if reason == "shutdown" then
        return -- natives are not available; the game is closing
    end
    if E.is_open() then
        pcall(E.close, "unloaded", true)
    end
    local okr, n, failed = pcall(RM.unhide_all)
    local left = O.clear_all()
    pcall(Ptr.off)
    if okr then
        log("unload: " .. tostring(n) .. " room hide(s) taken back" .. ((failed or 0) > 0 and (", " .. failed .. " failed") or ""))
    end
    log("unloaded (" .. tostring(reason) .. "): objects deleted" .. (left > 0 and (", " .. left .. " requests may still come") or ""))
    Q.flush(40)
end)

log("Vice Life Furniture " .. VERSION .. " loaded; waiting for the Vice Life core")
