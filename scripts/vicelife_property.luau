-- Vice Life Property 0.5.7 (scripts\vicelife_property.luau): buy places. A module of the Vice Life
-- core (scripts\vicelife.luau, 0.3 or later: it uses the core's menu page). Everything the core offers
-- goes through vicelife_api; the door calls and the bits this module holds are in
-- lib\vicelife\property_doors.luau (read its header for the door layers and the restore formula), the
-- places in lib\vicelife\property_places.luau, open or locked in lib\vicelife\property_access.luau, the
-- pure helpers and rules in property_rules.luau, the tests in lib\vicelife\property_test.luau,
-- property_realtest.luau, property_tour.luau and property_gatetest.luau.
--
-- 0.5.0, ACCESS (the kind table at the top of the place data; a place's own `access` wins): the
-- businesses (bars, clubs, the marina, studio, bowling, garage, storage, warehouse: 12 places) are OPEN:
-- while not owned this module writes nothing on their doors and has no gate, jump rule or suspension for
-- them. Motels, hotels, homes and condos (8) are LOCKED, as in 0.4.5. Walk up to a door (an open place
-- without doors: within 4 m of its buy spot, its anchor by default): the game's own prompt shows "Buy
-- <name>: $<price>". 0.5.0, the CONFIRM (every place, every prompt): a first press charges nothing; for
-- BUY_CONFIRM_S (5) s the prompt reads "Confirm: buy <name> for $<price>" and a toast says "Press again to
-- buy ..."; a second press in that time (0.5 s or more after the first) pays from the game's money through
-- the core (all or nothing); none: the prompt's own words again. Leaving the prompt's reach ends it. Not
-- enough money is said at the first press. Then the place is yours: its doors open for you, it is marked on
-- the map, a toast confirms. One-off purchase. The tests' own purchase path buys at once.
-- 0.5.1, ROLES (front for all, back owner-only): a listed door's `role` in the data, "front" or "back" (the
-- default). At an open place a FRONT door the game locks is opened for everybody (the owner's key's write),
-- given back with the formula at switch-off, unload, a test's lock; a BACK door stays the game's until the
-- owner is within 3 m (property_access.luau). OPEN_UNLOCKS_GAME_DOORS (below, off): true counts every door
-- the game locks at an open place as front. Everything below about locking, the gate and the jump rule is
-- for LOCKED places. 0.5.2: the data gives 5 doors the front role (property_places.luau).
-- 0.5.3: the shared kit (lib\vicelife\kit.luau): the log queue, the toast, the unsure-money check, the
-- guarded door caller and the number helpers come from it; no behaviour change.
-- 0.5.4 (job 15, run 1153: Business's real test owned Delights in its own entries, this module still offered
-- "Buy Delights" at a sweep stand 2.9 m from its door and took the pad's presses): a TEST HOLD, in memory only
-- (never in the store): the event "vicelife_property:test_hold" { id, on } from Business's real test; while
-- a place is held it is not offered for sale (no buy prompt). It ends with { on = false } (the test's end,
-- Business's unload) or TEST_HOLD_S after it began. In play nobody sends it.
-- 0.5.5 (job 19, core 0.3.4, wallet 1.1.3): BUYING lives in lib\vicelife\property_buy.luau (read its header):
-- money_changes_off / money_unavailable said; the refund's "went back to you" only from its ok result; a charge
-- whose result is not sure leaves a PENDING PURCHASE (store "property_pending"; the place not for sale) that only
-- the wallet's late word (or, at once, the balances) settles: never charged twice, never handed over unpaid.
-- 0.5.6 (job 21, core 0.3.5, review N2, N3, N5): the purchase record is written BEFORE the charge ("asked") and
-- the core writes the request id and its code into it, so a reload in between still settles it; with a wallet
-- that gives the late word only that word or the core's code decides (the balances only for wallets before
-- 1.1.2); a purchase settled while the module is off is not marked on the map until it is switched on.
-- 0.5.7 (job 23, core 0.3.6): no refund while the purchase record is still there (kept "paid": handed over
-- once recorded); settled records that cannot be removed are kept "paid" / "void" (property_buy.luau).
--
-- Doors:
--   * A place whose data lists `doors` (from the door survey) knows them from the start; one without
--     learns its doors by scan inside its zone (0.1's way) and keeps them in the store; `adopt = true`
--     lets a listed place learn more by scan.
--   * Near a place (its zone + 40 m, or 40 m from a listed door) its known doors are looked at once a
--     second: an ordinary door is locked, closed if open, made stuck once closed; a door the GAME
--     holds locked (it reads locked while this module holds nothing on it) gets nothing written while
--     the place is not owned, and becomes ordinary once it reads unlocked.
--   * The buy prompt stands AT THE PLAYER (0.3.1; run 1112: a prompt registered at the door's origin,
--     1 m down and 2 m off, was "shown" for the game but never drawn nor pressed). Listed doors: it
--     shows while the player is within 3.0 m of a listed door measured flat and within 3 m in height,
--     from both sides, no scan needed; it follows him (registered again once he is 1.0 m from where it
--     stands) and goes when he is more than 4 m from that door (flat) or 4 m in height. Doors without
--     a position: 0.1's way (at the player while a scan has just seen the door; moved after 3 m).
--   * Owned places: this module's lock and stuck go at once; a door the game holds locked is opened
--     when the owner is within 3 m of it and stays open for the session.
--   * 0.3.2: a door the game PROPS OPEN (stuck open, unlocked, nothing of ours on it; Jacob's Tavern)
--     is unstuck on our layer, closed, then locked and stuck; given back, it is driven back to the
--     ratio first seen before our layer lets go (property_doors.luau; D.upkeep every tick). 0.3.3: the
--     drive reads the ratio every 0.25 s and asks the other sign when the door went the other way
--     (run 1116); a door left open the other way is done, not an error; one log line per give-back.
--   * Giving back (switch-off, unload, a place no longer owned, a release below) never clears a bit
--     the game's own script set on the script layer: the formula in property_doors.luau.
-- 0.4.0, the GATE (lib\vicelife\property_gate.luau; its header has 0.4.1 to 0.4.4): a locked place
--   WITHOUT doors whose data has `gate` (interior ids, or a radius and height) is guarded: the player's
--   last outside spot is remembered while he is near (zone + 40 m); getting inside while it is not his
--   puts him back there (his vehicle with him, the screen faded: GATE_FADE), facing the way he came, with
--   a toast and the buy prompt at him. The jump rule as for doors. Never during the module's tests
--   (unless the gate test asks) nor while a purchase is asked. A locked place with neither doors nor
--   `gate` does nothing and is not counted in "Places owned".
--   0.4.5: the door path's jump rule reads the player himself too (DOOR_INSIDE_BY), after 3 s (below).
-- Nobody locked in (0.3). A place's doors are RELEASED (this module's bits given back, nothing
-- closed) while:
--   * INSIDE: the player is in one of the interior ids the place's data lists (`interiors`) inside
--     its zone. No list: this rule is off for the place (the test porch is in an interior while one
--     stands outside its door).
--   * SUSPENDED, until the player is 5 m out of the zone (and 20 m from its listed doors):
--     - the player was inside its zone when the module began watching (load, switch on);
--     - he arrived in its zone by a jump of more than 60 m (teleport, save load) AND, 3 s later, he is
--       inside a building by his own reading (0.4.5, DOOR_INSIDE_BY = "entity": his ped's interior is
--       not 0 and his room key is not 0; "coords": the interior at his coordinates is not 0, read once
--       a second until 5 s). For those 3 s the doors of the places in whose zone he arrived are left
--       exactly as they are (nothing new locked, nothing released); outside after them: they lock at
--       once; not read by 5 s: suspended. A jump to the street in front locks the doors after 3 s;
--     - one of its doors was open with him at it (2.5 m from a listed door, or seen by a scan).
--   Everybody else gets out through the menu switch (VISE menu, F4 > Extensions & Custom Menus >
--   Vice Life > Property locks), the prompt at the door from inside, or the way he came.
--
-- Store (through the core): "property" = { [id] = { p = price paid } } (owned places);
-- "property_doors" = { [id] = "KEY,KEY,..." } (doors learned by scan, 16 hex digits each);
-- "property_settings" = { enabled = true | false }; 0.5.5: "property_pending" (property_buy.luau).
-- Switch: the menu row "Property locks", or emit "vicelife_property:set_enabled" { enabled = bool }
-- (from a tick), or write property_settings/enabled through the core. Off: every bit is given back,
-- the prompt and the marks go, and the module does nothing until switched on. Saved.
-- Tests: lib\vicelife\property_runner.luau (their events, the runner) and the test libraries above.
-- Unload (reload or removed): every bit this module holds is given back.

local VL = require("vicelife_api").connect("property")
local PLACES = require("vicelife/property_places")
local D = require("vicelife/property_doors")
local G = require("vicelife/property_gate")
local A = require("vicelife/property_access")
local R = require("vicelife/property_rules")
local F = require("vicelife/kit") -- 0.5.3: the shared kit

local VERSION = "0.5.10" -- 0.5.8 (job 36): wallet 1.1.5, F4 rows; 0.5.8b: its review; 0.5.9 (job 45): stores open to customers, test switches; 0.5.10 (job 46): Hotel Sapphire open
local OPEN_UNLOCKS_GAME_DOORS = false -- 0.5.1: true: every door the game locks at an OPEN place is a front door (open for all)
local BUY_CONFIRM_S = 5.0 -- 0.5.0: s a first press of the buy prompt waits for the second (the confirm) that buys
local CONFIRM_GAP = 0.5 -- 0.5.0: s: a second press sooner than this after the first is not the confirm
local GATE_FADE = true -- the screen fade around a put-back (0.4.4: on in play; run 1122 showed it come back)
-- 0.4.5: the door path's jump rule: "entity" (his ped's interior and room key not 0) or "coords" (the
-- interior at his coordinates not 0, as before; runs 1118-1121: it answers for whole bounds, yards too).
local DOOR_INSIDE_BY = "entity"

local TAG = "vicelife: property "
local NS_OWNED = "property"
local NS_DOORS = "property_doors"
local NS_SET = "property_settings"
local PROMPT_ID = "buy"
local TEST_PREFIX = "test_" -- ids of the self-test's places

local LOCK_EXTRA = 40.0 -- metres around a zone, and around each listed door, where known doors are kept locked
local DOOR_ZONE = 15.0 -- within this of a listed door counts as inside the place's zone too
local LEAVE_MARGIN = 5.0 -- a suspension ends this far out of the zone
local SCAN_RADIUS = 4.0
local SCAN_EVERY = 0.3
local SCAN_FRESH = 1.0 -- a scan this young still counts as "at a door"
local POS_EVERY = 0.25
local RECHECK = 1.0
local DOORS_PER_TICK = 2
local PROMPT_MOVE = 3.0 -- the scan way's prompt (at the player) moves after this
local PROMPT_HIDE = 8.0
local PROMPT_DOOR = 3.0 -- the prompt shows within this of a listed door, measured flat (it stands at the player)
local PROMPT_DOOR_Z = 3.0 -- ... and within this in height
local PROMPT_DOOR_HIDE = 4.0 -- it goes beyond this from its door (flat) ...
local PROMPT_DOOR_HIDE_Z = 4.0 -- ... or this in height
local PROMPT_FOLLOW = 1.0 -- registered again at the player once he is this far from where it stands
local OWNER_DOOR = 3.0 -- the owner this close to a door the game holds locked opens it
local GRACE_DIST = 2.5 -- doorway grace: the player this close to an open door (open: property_rules.luau)
local JUMP = 60.0 -- a move this long between two position reads (0.25 s apart) is a jump
local LANDING_SETTLE, LANDING_WATCH = R.LANDING_SETTLE, R.LANDING_WATCH -- 0.4.5: the jump rule's times (property_rules.luau)
local INTERIOR_EVERY = 1.0
local LOG_LINES_PER_TICK = 8

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

local clock = 0.0
local loaded = false
local enabled = true
local need_remark = false
local switch_request = nil
local settings_dirty = false
local watch_fresh = true -- the next position read is the first since the module began watching

local places = {} -- the list (data + the tests' places while they run)
local by_id = {}
local owned = {} -- id -> true
local door_owner = {} -- door key -> place id
local next_check = {} -- door key -> clock of its next look
local seen_near = {} -- door key -> clock of the last scan (4 m around the player) that listed it
local pos = nil -- { x, y, z } the player
local next_pos = 0.0
local near = {} -- the places near the player, nearest first
local active = nil -- near[1]
local watch = {} -- { p, k }: the doors of the near places, looked at in turn
local watch_i = 0
local next_interior = 0.0
local landing = nil -- { t, x, y, z, dist, list, hold = { [p] = true }, next } a jump into zones, not decided yet
local scan_pending = false
local scan_asked = -10.0
local scans_asked = 0
local scan_req = nil -- { t, x, y, z, r, place, in_zone } the scan in flight
local scan_watch = nil -- the self-test's: fn(r, req) for every scan answer
local last_scan = nil -- { t, place = the unowned place with a door without position in reach }
local prompt = nil -- { place, x, y, z, text, key = the listed door it stands at, or nil }
local confirm = nil -- 0.5.0: { place, t } a first press of the prompt waiting for the second (BUY_CONFIRM_S)
local B = nil -- 0.5.5: buying (lib\vicelife\property_buy.luau, set below): B.purchase in flight, B.last, B.pending
local test_name = nil -- "self-test" / "real-place test" while one runs
local press_open = false -- a test waits for a real press
local presses_ignored = 0
local gate_allowed = false -- 0.4.0: the gate test lets the gate move the player while it runs

-- ---------------------------------------------------------------------------
-- Log
-- ---------------------------------------------------------------------------

-- 0.5.3: the kit's log queue (lines cut at 240; more than 101 waiting: the new one is dropped); error_once
-- writes "error: <text>" once per key, note_once a line once per key (keys of their own); flush_log(max)
-- writes up to max lines a tick.
local Q = F.log_queue(TAG, 100)
local log, error_once, note_once, flush_log = Q.log, Q.error_once, Q.once, Q.flush

D.log = log
D.note_once = note_once
D.clock = function() return clock end

-- 0.4.0: the gate (its natives go through D.call: the same STOPPED rule)
G.call = function(name, sig, ...) return D.call(name, sig, ...) end
G.log = log
G.clock = function() return clock end
G.fade = GATE_FADE
G.owned = function(id) return owned[id] == true end
G.blocked = function()
    if B ~= nil and B.purchase ~= nil then
        return "a purchase is being asked"
    end
    if test_name ~= nil and not gate_allowed then
        return "the " .. test_name .. " runs"
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Helpers and the rules (pure: lib\vicelife\property_rules.luau since 0.5.0)
-- ---------------------------------------------------------------------------

local finite, money, dist2, dist3, norm_key = R.finite, R.money, R.dist2, R.dist3, R.norm_key
local grace_applies, inside_by_interior = R.grace_applies, R.inside_by_interior
local building_inside, landing_decide = R.building_inside, R.landing_decide

local function toast_refused(code)
    error_once("toast:" .. tostring(code), "a toast was refused: " .. tostring(code))
end

local function toast(text)
    F.toast(VL, text, 6, toast_refused) -- 0.5.3: the kit's
end

G.toast = toast
G.money = money

local function is_test_id(id)
    return type(id) == "string" and string.sub(id, 1, #TEST_PREFIX) == TEST_PREFIX
end

-- ---------------------------------------------------------------------------
-- Places, door keys, ownership
-- ---------------------------------------------------------------------------

local function claim(key, p)
    local other = door_owner[key]
    if other ~= nil and other ~= p.id then
        error_once("claim:" .. key, "door " .. key .. " is listed for " .. other .. " and " .. tostring(p.id) .. "; it stays with "
            .. other)
        return false
    end
    door_owner[key] = p.id
    return true
end

-- A place from its data entry (or a test entry). Listed doors are its own from the start.
local function add_place(src)
    -- 0.5.0: open or locked (property_access.luau); p.access_data: the data's, p.access: now (a test may set it)
    local access, why = A.of(src, PLACES.access)
    if why ~= nil then
        note_once("access:" .. tostring(src.id), "place " .. tostring(src.id) .. ": " .. why .. ": " .. access)
    end
    local p = { id = src.id, name = src.name, price = src.price, x = src.x, y = src.y, z = src.z,
        radius = src.radius or 25, kind = src.kind, enabled = src.enabled == true, doors = {}, door_pos = {},
        listed = type(src.doors) == "table", suspended = false, inside = false, in_zone = false,
        d_anchor = math.huge, d_door = math.huge, nearness = math.huge, access = access, access_data = access,
        open = access == "open" }
    if src.adopt == nil then
        p.adopt = not p.listed and not p.open -- 0.5.0: an open place learns no doors by scan
    else
        p.adopt = src.adopt == true
    end
    if type(src.interiors) == "table" and #src.interiors > 0 then
        p.interiors = {}
        for i = 1, #src.interiors do
            if finite(src.interiors[i]) then
                p.interiors[src.interiors[i]] = true
            end
        end
    end
    if src.gate ~= nil then
        -- 0.4.0: a place without doors may have a gate; one with doors keeps the door path
        if p.listed then
            error_once("gate-doors:" .. tostring(p.id), "place " .. tostring(p.id) .. " lists doors and a gate: the gate is"
                .. " left out (the doors are used)")
        else
            local gate, why = G.parse(src.gate)
            if gate == nil then
                error_once("gate-bad:" .. tostring(p.id), "place " .. tostring(p.id) .. ": its gate is left out: " .. tostring(why))
            else
                p.gate_def = gate -- 0.5.0: p.gate only while the place is locked
                p.adopt = false -- a gated place learns no doors by scan
            end
        end
    end
    if not p.open then
        p.gate = p.gate_def
    end
    if p.listed then
        for i = 1, #src.doors do
            local d = src.doors[i]
            local key = nil
            if type(d) == "table" then
                key = norm_key(d.k)
            end
            if key == nil or not finite(d.x) or not finite(d.y) or not finite(d.z) then
                error_once("bad-door:" .. tostring(p.id) .. ":" .. i, "place " .. tostring(p.id) .. ", door " .. i
                    .. ": no usable key and position; left out")
            elseif p.door_pos[key] == nil and claim(key, p) then
                p.door_pos[key] = { x = d.x, y = d.y, z = d.z }
                p.doors[#p.doors + 1] = key
                local l8 = type(d.l8) == "table" and d.l8 or {}
                local role, rwhy = A.role(d.role) -- 0.5.1
                if rwhy ~= nil then
                    note_once("role:" .. key, "place " .. tostring(p.id) .. ", door " .. key .. ": " .. rwhy)
                end
                D.info[key] = { place = p.id, g = d.g == true, m = finite(l8.m) and l8.m or 0,
                    v = finite(l8.v) and l8.v or 0, role = role }
            end
        end
    end
    if next(p.door_pos) == nil then
        -- 0.5.0: the buy spot (its `buy`, else the anchor), used while the place is open
        local s, bad = A.spot(src)
        if bad ~= nil then
            error_once("buy:" .. tostring(p.id), "place " .. tostring(p.id) .. ": " .. bad)
        end
        p.buy_def = s
        if p.open then
            p.buy = s
        end
    end
    places[#places + 1] = p
    by_id[p.id] = p
    return p
end

for i = 1, #PLACES do
    add_place(PLACES[i])
end

-- Only the doors learned by scan go to the store (listed ones are in the data).
local function save_doors(place)
    local parts = {}
    for i = 1, #place.doors do
        local key = place.doors[i]
        if place.door_pos[key] == nil then
            parts[#parts + 1] = string.sub(key, 3)
        end
    end
    local ok, code, detail = VL.own.set(NS_DOORS, place.id, table.concat(parts, ","))
    if not ok then
        error_once("save-doors:" .. tostring(code), "door keys of " .. place.id .. " not stored: " .. tostring(code)
            .. " " .. tostring(detail))
    end
end

local function remember(key, place)
    place.doors[#place.doors + 1] = key
    door_owner[key] = place.id
    save_doors(place)
    log("door " .. key .. " remembered for " .. place.id)
end

local function mark_owned()
    for id in pairs(owned) do
        local p = by_id[id]
        if p ~= nil then
            VL.map.mark(id, p.x, p.y, p.z)
        end
    end
end

local function unmark_owned()
    for id in pairs(owned) do
        VL.map.unmark(id)
    end
end

-- ---------------------------------------------------------------------------
-- The menu rows (the core's "Vice Life" page): the switch and the places owned
-- ---------------------------------------------------------------------------

local menu_owned = nil

local function menu_locks()
    local ok, code = VL.menu.toggle("locks", "Property locks", enabled, function(v)
        if type(v) == "boolean" then
            switch_request = v
        end
    end, "On: the motels, hotels, homes and condos you do not own are locked (doors locked; a place without doors"
        .. " puts you back outside); bars, clubs and other businesses stay open. Off: every door is given back. Saved.")
    if not ok then
        error_once("menu:" .. tostring(code), "the menu row was refused: " .. tostring(code))
    end
end

-- 0.4.0: a place counts (it can be bought) when it has doors, or a gate, or is owned already; one with
-- neither does nothing. 0.5.0: or a buy spot (an open place without doors).
local function sells(p)
    return p.enabled and not is_test_id(p.id) and (#p.doors > 0 or p.gate ~= nil or p.buy ~= nil or owned[p.id] == true)
end

local function menu_update(force)
    local n, m, o = 0, 0, 0
    for i = 1, #places do
        local p = places[i]
        if sells(p) then
            m = m + 1
            if owned[p.id] then
                n = n + 1
            end
            if p.open then
                o = o + 1
            end
        end
    end
    local text = "Places owned: " .. n .. " of " .. m .. " (" .. o .. " open, " .. (m - o) .. " locked)"
    if force or text ~= menu_owned then
        if VL.menu.line("owned", text, "The places you have bought (Property module). Open: businesses anyone may use;"
            .. " locked: motels, hotels, homes and condos, until bought.") then
            menu_owned = text
        end
    end
end

-- Loads settings, ownership and the learned door keys from the store (once the core is ready).
local function start()
    local setting, scode = VL.own.get(NS_SET, "enabled")
    if scode ~= nil then
        error_once("start-setting:" .. tostring(scode), "the switch could not be read: " .. tostring(scode))
        return false
    end
    local all, acode = VL.own.all(NS_OWNED)
    if all == nil then
        error_once("start-owned", "ownership not read: " .. tostring(acode))
        return false
    end
    local doors, dcode = VL.own.all(NS_DOORS)
    if doors == nil then
        error_once("start-doors", "door keys not read: " .. tostring(dcode))
        return false
    end
    local okp, n_pending = B.load() -- 0.5.5: the pending purchases (not for sale until settled)
    if not okp then
        error_once("start-pending", "pending purchases not read: " .. tostring(n_pending))
        return false
    end
    enabled = setting ~= false
    local n_owned = 0
    for id in pairs(all) do
        if is_test_id(id) then
            VL.own.remove(NS_OWNED, id) -- left over from an interrupted self-test
        elseif by_id[id] ~= nil then
            owned[id] = true
            n_owned = n_owned + 1
        end
    end
    local n_keys = 0
    for id, text in pairs(doors) do
        if is_test_id(id) then
            VL.own.remove(NS_DOORS, id)
        elseif by_id[id] ~= nil and type(text) == "string" then
            local list = by_id[id].doors
            for hex in string.gmatch(text, "%x+") do
                local key = norm_key(hex)
                if key ~= nil and door_owner[key] == nil then
                    door_owner[key] = id
                    list[#list + 1] = key
                    n_keys = n_keys + 1
                end
            end
        end
    end
    local n_listed, n_l8 = 0, 0
    for i = 1, #places do
        if places[i].enabled then
            for key in pairs(places[i].door_pos) do
                n_listed = n_listed + 1
                if D.info[key] ~= nil and D.info[key].m ~= 0 then
                    n_l8 = n_l8 + 1
                end
            end
        end
    end
    loaded = true
    watch_fresh = true
    if enabled then
        mark_owned()
    end
    menu_locks()
    menu_update(true)
    local c = A.counts(places, sells)
    log("start: Property " .. VERSION .. ", " .. c.enabled .. " places enabled (" .. #places .. " listed), " .. n_owned
        .. " owned, " .. n_pending .. " pending, " .. c.open .. " open for business, " .. c.doors .. " locked by doors, " .. c.gated .. " gated (inside by "
        .. G.INSIDE_BY .. "), " .. c.idle .. " locked with neither (not sold); switched " .. (enabled and "on" or "off"))
    local f, b = A.game_doors(places, D.info, OPEN_UNLOCKS_GAME_DOORS)
    log("start: " .. n_listed .. " doors from the data (" .. n_l8 .. " with the game's layer 8), " .. n_keys .. " learned by"
        .. " scan; game-held doors at open places: " .. f .. " front (opened for all), " .. b .. " back (owner's key)")
    return true
end

-- ---------------------------------------------------------------------------
-- The prompt
-- ---------------------------------------------------------------------------

local function prompt_text(place)
    return "Buy " .. place.name .. ": $" .. money(place.price)
end

-- 0.5.0: the words while a first press waits for the confirm
local function confirm_text(place)
    return "Confirm: buy " .. place.name .. " for $" .. money(place.price)
end

local function hide_prompt()
    confirm = nil -- 0.5.0: out of the prompt's reach (or switched off, bought...): a pending confirm ends
    if prompt ~= nil then
        VL.prompt.hide(PROMPT_ID)
        prompt = nil
    end
end

local function show_prompt(w)
    if confirm ~= nil and confirm.place ~= w.place then
        confirm = nil -- 0.5.0: another place's prompt: the confirm ends
    end
    local text = confirm ~= nil and confirm_text(w.place) or prompt_text(w.place)
    local ok, code = VL.prompt.show(PROMPT_ID, w.x, w.y, w.z, text)
    if ok then
        prompt = { place = w.place, x = w.x, y = w.y, z = w.z, text = text, key = w.key, gate = w.gate, spot = w.spot }
    else
        error_once("prompt:" .. tostring(code), "the prompt was refused: " .. tostring(code))
    end
end

-- 0.5.5: a place just owned (property_buy.luau records it): its doors given back, marked, the prompt gone.
local function on_bought(place)
    place.suspended = false
    place.inside = false
    for i = 1, #place.doors do
        D.give_back(place.doors[i])
        next_check[place.doors[i]] = 0
    end
    if enabled then -- 0.5.6 (review N5): off, the marks wait for the switch (mark_owned)
        VL.map.mark(place.id, place.x, place.y, place.z)
    end
    if prompt ~= nil and prompt.place == place then
        hide_prompt()
    end
    menu_update()
end

B = require("vicelife/property_buy")({ VL = VL, log = log, toast = toast, money = money, finite = finite,
    clock = function() return clock end, owned = owned, by_id = function(id) return by_id[id] end, NS_OWNED = NS_OWNED,
    bought = on_bought, is_test_id = is_test_id })
local purchase_place, purchase_upkeep = B.start, B.upkeep

-- 0.5.4: places Business's real test holds (id -> clock until): not for sale meanwhile (in memory only)
local test_hold = {}
local TEST_HOLD_S = 1800.0

local function buyable(p)
    return p ~= nil and p.enabled and by_id[p.id] == p and not owned[p.id] and not (test_hold[p.id] and clock < test_hold[p.id])
        and B.pending[p.id] == nil -- 0.5.5: a pending purchase
end

-- The player within flat / height of the listed door dp.
local function door_reach(dp, flat, height)
    return dist2(pos.x, pos.y, dp.x, dp.y) <= flat and math.abs(pos.z - dp.z) <= height
end

-- Where the prompt should be, always at the player: for the nearest listed door (measured flat)
-- within PROMPT_DOOR flat and PROMPT_DOOR_Z in height, else (0.1's way) while a scan has just seen a
-- door without position.
local function prompt_want()
    local best, best_key, best_d = nil, nil, PROMPT_DOOR
    for i = 1, #near do
        local p = near[i]
        if buyable(p) then
            for key, dp in pairs(p.door_pos) do
                local d = dist2(pos.x, pos.y, dp.x, dp.y)
                if d <= best_d and math.abs(pos.z - dp.z) <= PROMPT_DOOR_Z then
                    best, best_key, best_d = p, key, d
                end
            end
        end
    end
    if best ~= nil then
        return { place = best, x = pos.x, y = pos.y, z = pos.z, key = best_key }
    end
    -- 0.5.0: an open place without listed doors: within A.BUY_NEAR of its buy spot
    for i = 1, #near do
        local p = near[i]
        if p.buy ~= nil and buyable(p) and A.reach(p.buy, pos.x, pos.y, pos.z, A.BUY_NEAR) then
            return { place = p, x = pos.x, y = pos.y, z = pos.z, spot = p.buy }
        end
    end
    -- 0.4.0: a gated place: within 3 m of a spot the gate put the player back to this session
    for i = 1, #near do
        local p = near[i]
        if p.gate ~= nil and buyable(p) then
            local s = G.prompt_spot(p, pos.x, pos.y, pos.z)
            if s ~= nil then
                return { place = p, x = pos.x, y = pos.y, z = pos.z, gate = s }
            end
        end
    end
    if last_scan ~= nil and clock - last_scan.t <= SCAN_FRESH and buyable(last_scan.place) then
        return { place = last_scan.place, x = pos.x, y = pos.y, z = pos.z }
    end
    return nil
end

local function prompt_upkeep()
    if confirm ~= nil and clock - confirm.t > BUY_CONFIRM_S then
        confirm = nil -- 0.5.0: no second press in time: the prompt's own words again, nothing happened
        if prompt ~= nil then
            show_prompt(prompt)
        end
    end
    local want = prompt_want()
    if prompt ~= nil and not buyable(prompt.place) then
        hide_prompt()
    end
    if prompt == nil then
        if want ~= nil then
            show_prompt(want)
        end
        return
    end
    if prompt.spot ~= nil then
        -- 0.5.0: an open place's buy spot: it stays while he is within A.BUY_KEEP of it
        if want == nil then
            if not A.reach(prompt.spot, pos.x, pos.y, pos.z, A.BUY_KEEP) then
                hide_prompt()
                return
            end
            want = { place = prompt.place, x = pos.x, y = pos.y, z = pos.z, spot = prompt.spot }
        end
        if want.place ~= prompt.place or want.spot ~= prompt.spot or dist3(pos, prompt) > PROMPT_FOLLOW then
            show_prompt(want) -- follows the player (or another place's prompt instead)
        end
        return
    end
    if prompt.gate ~= nil then
        -- 0.4.0: at a spot the gate put the player back to: it stays while he is within 4 m of that spot
        if want ~= nil and want.gate == nil then
            show_prompt(want) -- a door's (or a scan's) prompt instead
            return
        end
        if want == nil then
            if not G.prompt_keep(prompt.gate, pos.x, pos.y, pos.z) then
                hide_prompt()
                return
            end
            want = { place = prompt.place, x = pos.x, y = pos.y, z = pos.z, gate = prompt.gate }
        end
        if want.place ~= prompt.place or dist3(pos, prompt) > PROMPT_FOLLOW then
            show_prompt(want) -- follows the player
        else
            prompt.gate = want.gate
        end
        return
    end
    if prompt.key ~= nil then
        -- for a listed door: it stays while the player is within PROMPT_DOOR_HIDE of that door
        if want == nil or want.key == nil then
            local dp = prompt.place.door_pos[prompt.key]
            if dp == nil or not door_reach(dp, PROMPT_DOOR_HIDE, PROMPT_DOOR_HIDE_Z) then
                hide_prompt()
                if want ~= nil then
                    show_prompt(want)
                end
                return
            end
            want = { place = prompt.place, x = pos.x, y = pos.y, z = pos.z, key = prompt.key }
        end
        if want.place ~= prompt.place or dist3(pos, prompt) > PROMPT_FOLLOW then
            show_prompt(want) -- follows the player (and changes the words if it is another place)
        else
            prompt.key = want.key
        end
        return
    end
    -- 0.1's way (at the player while a scan sees a door without position)
    if want == nil then
        if dist3(pos, prompt) > PROMPT_HIDE then
            hide_prompt()
        end
        return
    end
    if want.key ~= nil or want.spot ~= nil or want.place ~= prompt.place or dist3(pos, prompt) > PROMPT_MOVE then
        show_prompt(want) -- moves it (and changes the words if it is another place)
    end
end

-- ---------------------------------------------------------------------------
-- Buying
-- ---------------------------------------------------------------------------

-- 0.5.5: the purchase, its record, the refund and the pending purchases: lib\vicelife\property_buy.luau (B above).

-- A press of the buy prompt. 0.5.0, the confirm: the first press charges nothing, says the price and
-- asks for a second press (the prompt's words change for BUY_CONFIRM_S s); a second press in that time,
-- CONFIRM_GAP s or more after the first, buys. Not enough money is said at the first press.
local function on_press(_id)
    if test_name ~= nil and not press_open then
        presses_ignored = presses_ignored + 1
        log("a press of the buy prompt was ignored (" .. presses_ignored .. "): the " .. test_name .. " is running")
        return
    end
    if prompt == nil or not enabled or D.halted then
        return
    end
    local place = prompt.place
    local via = test_name and "press during the " .. test_name or "press"
    local b = VL.balance()
    local what = R.press(confirm, place, clock, b and b.total, B.purchase ~= nil or B.pending[place.id] ~= nil, BUY_CONFIRM_S, CONFIRM_GAP)
    local head = "buy " .. place.id .. " $" .. money(place.price)
    if what == "busy" then
        toast("A payment is still being checked.")
    elseif what == "poor" then
        toast(place.name .. " costs $" .. money(place.price) .. ". You have $" .. money(b.total) .. ".")
        log(head .. ": not enough money (total " .. money(b.total) .. "); no confirm asked (" .. via .. ")")
    elseif what == "ask" then
        confirm = { place = place, t = clock }
        show_prompt(prompt)
        toast("Press again to buy " .. place.name .. " for $" .. money(place.price))
        log(head .. ": confirm asked (" .. via .. ")")
    elseif what == "buy" then
        confirm = nil
        show_prompt(prompt) -- its own words again while the payment is asked
        purchase_place(place, nil, via .. ", confirmed")
    end
end

VL.prompt.on_press(PROMPT_ID, on_press)

-- No longer owned (the real-place test's undo): ownership removed, mark gone, every bit given back
-- with the formula; the doors are looked at again at once.
local function unown(id)
    local p = by_id[id]
    if p == nil then
        return false, "no_such_place"
    end
    local ok, code = VL.own.remove(NS_OWNED, id)
    if not ok then
        return false, code
    end
    owned[id] = nil
    VL.map.unmark(id)
    for i = 1, #p.doors do
        D.give_back(p.doors[i])
        next_check[p.doors[i]] = 0
    end
    G.unowned(p) -- 0.4.0: a gated place: suspended while the player is inside (not moved without a fresh spot)
    menu_update()
    log(id .. ": no longer owned; its doors were given back and are looked at again")
    return true
end

-- ---------------------------------------------------------------------------
-- Near, inside, suspended
-- ---------------------------------------------------------------------------

local function measure(p)
    local da = dist2(pos.x, pos.y, p.x, p.y)
    local dd = math.huge
    for _, dp in pairs(p.door_pos) do
        local d = dist3(pos, dp)
        if d < dd then
            dd = d
        end
    end
    p.d_anchor, p.d_door = da, dd
    p.in_zone = da <= p.radius or dd <= DOOR_ZONE
    return da, dd
end

local function look_again(p)
    for i = 1, #p.doors do
        next_check[p.doors[i]] = 0
    end
end

local function suspend(p, why)
    if p.suspended or owned[p.id] then
        return
    end
    p.suspended = true
    p.suspend_why = why
    log(p.id .. ": " .. why .. ": its doors stay unlocked until the player leaves its zone")
    look_again(p)
end

local function resume(p, why)
    if not p.suspended then
        return
    end
    p.suspended = false
    log(p.id .. ": " .. (why or "the player left its zone") .. "; its doors lock again")
    look_again(p)
end

-- The unowned, not suspended places whose zone the player is in (0.4.0: not the gated ones; the gate
-- has its own jump rule; 0.5.0: not the open ones, which have none).
local function zone_places()
    local list = {}
    for i = 1, #places do
        local p = places[i]
        if p.enabled and not owned[p.id] and p.gate == nil and not p.open then
            measure(p)
            if p.in_zone and not p.suspended then
                list[#list + 1] = p
            end
        end
    end
    return list
end

local function choose_places()
    local list = {}
    for i = 1, #places do
        local p = places[i]
        if p.enabled then
            local da, dd = measure(p)
            if p.suspended and da > p.radius + LEAVE_MARGIN and dd > DOOR_ZONE + LEAVE_MARGIN then
                resume(p)
            end
            if da <= p.radius + LOCK_EXTRA or dd <= LOCK_EXTRA then
                p.nearness = math.min(da, dd)
                list[#list + 1] = p
            else
                p.inside = false
            end
        end
    end
    table.sort(list, function(a, b)
        return a.nearness < b.nearness
    end)
    near = list
    active = list[1]
    local w = {}
    for i = 1, #list do
        local p = list[i]
        for j = 1, #p.doors do
            w[#w + 1] = { p = p, k = p.doors[j] }
        end
    end
    watch = w
    if watch_i > #w then
        watch_i = 0
    end
end

-- 0.4.5: is the player inside a building, by DOOR_INSIDE_BY? Returns true / false / nil (not read) and
-- the reading as text ("ped interior <e>, room key <r>" / "interior <id> at his coordinates").
local function player_in_building()
    if DOOR_INSIDE_BY == "coords" then
        local id, code = VL.world.interior_at_player()
        if type(id) ~= "number" then
            return nil, "interior at his coordinates not read (" .. tostring(code) .. ")"
        end
        return id ~= 0, "interior " .. string.format("%.0f", id) .. " at his coordinates"
    end
    local okp, ped = D.call("PLAYER::PLAYER_PED_ID", "->h")
    if not okp or not vise.native.handle_valid(ped) then
        return nil, "his ped not read"
    end
    local _, e, r = G.readings(ped, pos.x, pos.y, pos.z, "entity")
    if e == nil then
        return nil, "his ped's interior not read"
    end
    return building_inside(e, r), "ped interior " .. string.format("%.0f", e) .. ", room key "
        .. (r ~= nil and string.format("%.0f", r) or "n/a")
end

-- A jump into zones (0.4.5): for LANDING_SETTLE s the places in whose zone he arrived are left as they
-- are (check_door skips them: nothing new locked, nothing released); then his own reading decides, once a
-- second until LANDING_WATCH s if it is not read yet (landing_decide): inside a building -> the places are
-- suspended; outside -> their doors are looked at at once (locked); never read -> suspended.
local function landing_check()
    local l = landing
    local waited = clock - l.t
    local inside, text = nil, "not read yet"
    if waited >= LANDING_SETTLE then
        inside, text = player_in_building()
    end
    local what = landing_decide(waited, inside, DOOR_INSIDE_BY)
    if what == "wait" then
        l.next = math.max(clock + 1.0, l.t + LANDING_SETTLE)
        return
    end
    landing = nil
    local head = "the player arrived in its zone by a jump of " .. string.format("%.0f", l.dist) .. " m"
    local at = string.format("%.1f", waited) .. " s after the jump"
    for i = 1, #l.list do
        local p = l.list[i]
        if owned[p.id] then
            -- bought meanwhile: the owner's rule has it already
        elseif what == "suspend" and inside == true then
            suspend(p, head .. " and is inside a building (" .. text .. ", " .. at .. ")")
        elseif what == "suspend" then
            suspend(p, head .. "; his reading failed for " .. string.format("%.0f", LANDING_WATCH) .. " s (" .. text .. ")")
        else
            log(p.id .. ": " .. head .. " and is outside (" .. text .. ", " .. at .. "): its doors lock")
            look_again(p)
        end
    end
end

local function update_position()
    local x, y, z = VL.world.position()
    if x == nil then
        return
    end
    local prev = pos
    pos = { x = x, y = y, z = z }
    if watch_fresh then
        watch_fresh = false
        landing = nil
        G.fresh() -- 0.4.0: the gate's next look suspends the gated places he is inside
        local list = zone_places()
        for i = 1, #list do
            suspend(list[i], "the player was inside its zone when the module began watching")
        end
    elseif prev ~= nil and dist3(prev, pos) > JUMP then
        G.jumped(dist3(prev, pos)) -- 0.4.0: the gate forgets its spots, suspends the gated places he lands in
        local list = zone_places()
        landing = nil
        if #list > 0 then
            -- 0.4.5: these places are left as they are until the rule decides (LANDING_SETTLE s at the least)
            local hold = {}
            for i = 1, #list do
                hold[list[i]] = true
                log(list[i].id .. ": the player arrived in its zone by a jump of " .. string.format("%.0f", dist3(prev, pos))
                    .. " m: its doors are left as they are for " .. string.format("%.0f", LANDING_SETTLE) .. " s while his"
                    .. " reading settles")
            end
            landing = { t = clock, x = x, y = y, z = z, dist = dist3(prev, pos), list = list, hold = hold,
                next = clock + LANDING_SETTLE }
        end
    end
    choose_places()
end

-- Once a second near an unowned place in whose zone the player is and which lists interiors.
local function interior_upkeep()
    if clock < next_interior then
        return
    end
    local any = false
    for i = 1, #near do
        local p = near[i]
        if p.interiors ~= nil and (p.in_zone or p.inside) and not owned[p.id] and not p.open then
            any = true
        end
    end
    if not any then
        return
    end
    next_interior = clock + INTERIOR_EVERY
    local id = VL.world.interior_at_player()
    if type(id) ~= "number" then
        return -- unknown: each place keeps what it had
    end
    for i = 1, #near do
        local p = near[i]
        local inside = p.in_zone and not owned[p.id] and inside_by_interior(p, id)
        if inside ~= p.inside then
            p.inside = inside
            look_again(p)
            if inside then
                note_once("inside:" .. p.id, p.id .. ": the player is in interior " .. string.format("%.0f", id)
                    .. " (listed for it) inside its zone: its doors stay unlocked while he is in there")
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Doors: the rule for one door, the pass, the scan
-- ---------------------------------------------------------------------------

local function door_is_near(p, key)
    local dp = p.door_pos[key]
    if dp ~= nil then
        return dist3(pos, dp) <= GRACE_DIST
    end
    local t = seen_near[key]
    return t ~= nil and clock - t <= SCAN_FRESH
end

local function is_front(p, key)
    return A.front(p, D.info[key], OPEN_UNLOCKS_GAME_DOORS)
end

local function check_door(p, key)
    local front = is_front(p, key) -- 0.5.1: open for all (owner or not)
    if owned[p.id] or front then
        D.release_ours(key)
        local dp = p.door_pos[key]
        if front or (dp ~= nil and dist3(pos, dp) <= OWNER_DOOR) then
            D.owner_door(key, p.id, front)
        end
        return
    end
    if p.open then
        D.give_back(key) -- 0.5.0: an open place he does not own: nothing of ours (no call when nothing is held)
        return
    end
    if landing ~= nil and landing.hold[p] then
        return -- 0.4.5: a jump into its zone is not decided yet: the door is left as it is
    end
    if p.suspended or p.inside then
        D.give_back(key)
        return
    end
    if door_is_near(p, key) and grace_applies(true, D.ratio(key)) then
        suspend(p, "door " .. key .. " was open with the player at it")
        D.give_back(key)
        return
    end
    D.enforce(key, p.id)
end

-- The doors of the near places, DOORS_PER_TICK a tick, each once a second.
local function door_pass()
    local total = #watch
    local n, tries = 0, 0
    while n < DOORS_PER_TICK and tries < total and not D.halted do
        tries = tries + 1
        watch_i = watch_i % total + 1
        local w = watch[watch_i]
        if (next_check[w.k] or 0) <= clock then
            next_check[w.k] = clock + RECHECK
            n = n + 1
            check_door(w.p, w.k)
        end
    end
end

-- A scan learns doors only for a place without a list (or with adopt) whose zone the player is in
-- (0.5.0: not for an open place unless its data says adopt = true).
local function wants_scan(p)
    return p ~= nil and p.in_zone and p.gate == nil and (p.adopt or (not p.listed and not p.open))
end

local function on_scan(r)
    scan_pending = false
    if scan_watch ~= nil then
        pcall(scan_watch, r, scan_req)
    end
    if type(r) ~= "table" or not r.ok then
        if type(r) == "table" and r.code ~= "busy" then
            error_once("scan:" .. tostring(r.code), "a door scan failed: " .. tostring(r.code) .. " " .. tostring(r.detail))
        end
        return
    end
    if D.halted or not enabled or pos == nil then
        return
    end
    local scan_place = nil
    local doors = r.doors or {}
    for i = 1, #doors do
        local key = norm_key(doors[i])
        if key ~= nil then
            seen_near[key] = clock
            local id = door_owner[key]
            if id == nil and active ~= nil and active.in_zone and active.adopt then
                remember(key, active)
                id = active.id
            end
            local p = nil
            if id ~= nil then
                p = by_id[id]
            end
            if p ~= nil and p.enabled then
                if owned[id] then
                    D.owner_door(key, id)
                else
                    next_check[key] = clock + RECHECK
                    check_door(p, key)
                    if p.door_pos[key] == nil and (scan_place == nil or p == active) then
                        scan_place = p
                    end
                end
            end
        end
    end
    last_scan = { t = clock, place = scan_place }
end

-- ---------------------------------------------------------------------------
-- The tick
-- ---------------------------------------------------------------------------

local function apply_enabled(v)
    if v == enabled then
        menu_locks() -- the menu shows what really holds
        return
    end
    enabled = v
    if not v then
        D.give_back_all()
        G.stop("switched off") -- 0.4.0: nothing to give back; a fade under way ends
        hide_prompt()
        unmark_owned()
        landing = nil
        log("switched off: every door bit given back")
    else
        watch_fresh = true
        mark_owned()
        log("switched on")
    end
    menu_locks()
end

local function step()
    if not VL.ready() then
        return
    end
    local st = VL.status()
    if st ~= nil and st.stopped and not D.halted then
        D.halted = true
        log("the core stopped its game calls after a crash; property stops its own too")
    end
    if D.halted then
        return
    end
    if not loaded then
        start()
        return
    end
    if need_remark then
        need_remark = false
        prompt = nil -- the core that came back does not have it any more
        if enabled then
            mark_owned()
        end
        menu_locks()
        menu_update(true)
    end
    if switch_request ~= nil then
        local v = switch_request
        switch_request = nil
        local ok, code = VL.own.set(NS_SET, "enabled", v)
        if not ok then
            error_once("switch:" .. tostring(code), "the switch could not be stored: " .. tostring(code))
        end
        apply_enabled(v)
    end
    if settings_dirty then
        settings_dirty = false
        local v, code = VL.own.get(NS_SET, "enabled")
        if code == nil then
            apply_enabled(v ~= false)
        end
    end
    purchase_upkeep()
    D.upkeep() -- 0.3.2: give-backs of doors the game props open, under way (also while switched off)
    if not enabled then
        return
    end
    if clock >= next_pos then
        next_pos = clock + POS_EVERY
        update_position()
    end
    if pos == nil then
        return
    end
    if landing ~= nil and clock >= landing.next then
        landing_check()
    end
    interior_upkeep()
    if G.upkeep(near, pos.x, pos.y) then
        next_pos = 0 -- 0.4.0: the gate moved the player: his position is read again next tick
    end
    door_pass()
    if scan_pending and clock - scan_asked > 5.0 then
        scan_pending = false -- an answer that never came (the core went away)
    end
    if wants_scan(active) and not scan_pending and clock - scan_asked >= SCAN_EVERY then
        scan_pending = true
        scan_asked = clock
        scans_asked = scans_asked + 1
        scan_req = { t = clock, x = pos.x, y = pos.y, z = pos.z, r = SCAN_RADIUS, place = active.id, in_zone = active.in_zone }
        VL.world.find_doors(pos.x, pos.y, pos.z, SCAN_RADIUS, on_scan)
    end
    prompt_upkeep()
end

-- ---------------------------------------------------------------------------
-- Tests: lib\vicelife\property_test.luau, property_realtest.luau and property_tour.luau, given these inner parts
-- ---------------------------------------------------------------------------

local function remove_place(id)
    local p = by_id[id]
    if p == nil then
        return
    end
    for i = 1, #p.doors do
        local key = p.doors[i]
        D.give_back(key)
        if door_owner[key] == id then
            door_owner[key] = nil
            D.info[key] = nil
        end
        next_check[key] = nil
        seen_near[key] = nil
    end
    if prompt ~= nil and prompt.place == p then
        hide_prompt()
    end
    if last_scan ~= nil and last_scan.place == p then
        last_scan = nil
    end
    VL.map.unmark(id)
    VL.own.remove(NS_OWNED, id)
    VL.own.remove(NS_DOORS, id)
    owned[id] = nil
    by_id[id] = nil
    for i = #places, 1, -1 do
        if places[i] == p then
            table.remove(places, i)
        end
    end
    if pos ~= nil then
        choose_places()
    else
        near, active, watch = {}, nil, {}
    end
end

-- 0.5.0, the tests' override: the place's access for a test's run ("open" / "locked"; nil: the data's
-- again). The bits this module holds on its doors are given back; the next look applies the new rule.
local function set_access(id, v)
    local p = by_id[id]
    if p == nil or (v ~= nil and v ~= "open" and v ~= "locked") then
        return false
    end
    p.access = v or p.access_data
    p.open = p.access == "open"
    p.gate = not p.open and p.gate_def or nil
    p.buy = p.open and p.buy_def or nil
    p.suspended, p.inside = false, false
    p.gs = nil -- the gate's state for it starts afresh
    look_again(p)
    for i = 1, #p.doors do
        D.give_back(p.doors[i])
    end
    if prompt ~= nil and prompt.place == p then
        hide_prompt()
    end
    log(id .. ": access " .. p.access .. (v and " for a test's run" or " (its data's)"))
    menu_update() -- 0.5.1: the open / locked counts at once
    return true
end

local inner = {
    VL = VL,
    D = D,
    A = A, -- 0.5.0
    R = R, -- 0.5.0: the pure rules (the confirm's press decision among them)
    KINDS = PLACES.access, -- 0.5.0: the data's access by kind
    OPEN_UNLOCKS_GAME_DOORS = OPEN_UNLOCKS_GAME_DOORS,
    set_access = set_access,
    front = is_front,
    BUY_CONFIRM_S = BUY_CONFIRM_S, -- 0.5.0, the confirm
    CONFIRM_GAP = CONFIRM_GAP,
    confirm = function() return confirm end,
    press = on_press, -- a press of the buy prompt, as the game's would come (the press gate applies)
    confirm_text = confirm_text,
    log = log,
    NS_OWNED = NS_OWNED,
    NS_DOORS = NS_DOORS,
    PROMPT_ID = PROMPT_ID,
    PROMPT_FOLLOW = PROMPT_FOLLOW,
    SCAN_RADIUS = SCAN_RADIUS,
    clock = function() return clock end,
    loaded = function() return loaded end,
    enabled = function() return enabled end,
    -- 0.3.3: the switch as the menu row "Property locks" works it (the next tick stores and applies it)
    switch = function(v)
        if type(v) == "boolean" then
            switch_request = v
        end
    end,
    prompt = function() return prompt end,
    -- 0.4.0: the gate (its state per place: G.state(p)); the gate test lets it move the player and may
    -- turn the screen fade on for its own run
    G = G,
    gate_allow = function(v) gate_allowed = v == true end,
    gate_fade = function(v)
        if v == nil then
            G.fade = GATE_FADE
        else
            G.fade = v == true
        end
    end,
    by_id = function(id) return by_id[id] end,
    places = function() return places end,
    owned = function(id) return owned[id] == true end,
    scans_asked = function() return scans_asked end,
    set_scan_watch = function(fn) scan_watch = fn end,
    press_gate = function(open) press_open = open == true end,
    presses_ignored = function() return presses_ignored end,
    last_purchase = function() return B.last end,
    purchasing = function() return B.purchase ~= nil and B.purchase.place.id or nil end,
    pending = function(id) return B.pending[id] end, -- 0.5.5
    prompt_text = prompt_text,
    purchase = purchase_place,
    unown = unown,
    remove_place = remove_place,
    suspend = suspend,
    resume = resume,
    grace_applies = grace_applies,
    inside_by_interior = inside_by_interior,
    building_inside = building_inside, -- 0.4.5
    landing_decide = landing_decide, -- 0.4.5
    LANDING_SETTLE = LANDING_SETTLE,
    LANDING_WATCH = LANDING_WATCH,
    add_place = function(src)
        if by_id[src.id] ~= nil then
            remove_place(src.id)
        end
        local p = add_place(src)
        next_pos = 0 -- the next tick reads the position and takes the place in
        return p
    end,
}

vise.events.on("vicelife_property:set_enabled", function(payload)
    if type(payload) == "table" and type(payload.enabled) == "boolean" then
        switch_request = payload.enabled
    end
end)

vise.events.on("vicelife_property:test_hold", function(payload) -- 0.5.4 (see the header)
    if type(payload) == "table" and type(payload.id) == "string" and by_id[payload.id] ~= nil then
        test_hold[payload.id] = payload.on == true and clock + TEST_HOLD_S or nil
        log("test hold " .. payload.id .. ": " .. (payload.on == true and "held by Business's real test, not offered for sale (in memory)"
            or "released, offered for sale again unless owned"))
    end
end)

VL.own.on_change(function(c)
    if type(c) == "table" and c.ns == NS_SET and c.key == "enabled" and c.by ~= "property" then
        settings_dirty = true
    end
end)

VL.on_ready(function(_status)
    if loaded then
        need_remark = true
    end
end)

-- The module, every tick (no waits).
vise.on_tick(function(dt)
    if type(dt) == "number" and dt > 0 and dt < 10 then
        clock = clock + dt
    end
    local ok, err = pcall(step)
    if not ok then
        error_once("tick:" .. tostring(err), "tick failed: " .. tostring(err))
    end
    flush_log(LOG_LINES_PER_TICK)
end)

-- 0.4.4: the gate's fade FAILSAFE, a handler of its own (step may return early or fail before the
-- gate's upkeep): a fade-out not revoked 2 s after it was asked is revoked here.
vise.on_tick(function(dt)
    local ok, err = pcall(G.failsafe, dt)
    if not ok then
        error_once("failsafe:" .. tostring(err), "fade failsafe failed: " .. tostring(err))
    end
end)

-- The tests: their events and the runner tick (lib\vicelife\property_runner.luau since 0.5.0); a test
-- waits inside that tick while the module keeps running beside it.
require("vicelife/property_runner")({
    inner = inner,
    log = log,
    halted = function() return D.halted end,
    begin = function(label)
        test_name = label
        press_open = false
    end,
    finish = function()
        press_open = false
        test_name = nil
    end,
    gate_reset = function()
        gate_allowed = false
        G.fade = GATE_FADE
    end,
})

-- Leaving no mess: every bit this module holds goes back (game calls work at "reload" and
-- "removed"; at "shutdown" the game is going away with its doors).
vise.on_unload(function(reason)
    if reason ~= "shutdown" then
        -- 0.4.4: also when the calls are STOPPED: a fade-out not revoked is revoked (then its only call)
        pcall(G.stop, "unload")
    end
    if reason ~= "shutdown" and not D.halted then
        D.give_back_all(true) -- 0.3.2: a propped door's give-back in one tick (no time to wait here)
        for id in pairs(by_id) do
            if is_test_id(id) then
                VL.own.remove(NS_OWNED, id)
                VL.own.remove(NS_DOORS, id)
            end
        end
    end
    log("unloaded (" .. tostring(reason) .. ")")
    flush_log(14)
end)
