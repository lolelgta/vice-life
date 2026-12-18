--@ui_kit
-- Vice Life Furniture 1.1.0: the room's own furniture in the module script (vicelife_furniture.luau), loaded as VISE
-- would over a fake core: the saved hides applied near the place (once), our copies asked for, the F4 row "Put the
-- room's own furniture back", and every hide taken back beyond FAR, at "Furniture: off", when the place is no longer
-- owned and at unload.

local CORE = { own = {}, rows = {}, toasts = {}, ready = true }
local function reply(p, ok, code, value)
    vise.events.emit("vicelife:to:" .. p.from, { kind = "reply", rid = p.rid, ok = ok, code = code or (ok and "ok" or "refused"),
        value = value })
end
vise.events.on("vicelife:req", function(p)
    local a = p.a or {}
    if p.op == "status" then
        reply(p, true, "ok", { ready = CORE.ready, money = true, version = "0.3.7" })
    elseif p.op == "own_all" then
        reply(p, true, "ok", FAKE.copy(CORE.own[a.ns] or {}))
    elseif p.op == "own_get" then
        reply(p, true, "ok", FAKE.copy((CORE.own[a.ns] or {})[a.key]))
    elseif p.op == "own_set" then
        CORE.own[a.ns] = CORE.own[a.ns] or {}
        CORE.own[a.ns][a.key] = FAKE.copy(a.value)
        reply(p, true)
    elseif p.op == "own_remove" then
        if CORE.own[a.ns] then
            CORE.own[a.ns][a.key] = nil
        end
        reply(p, true)
    elseif p.op == "balance" then
        reply(p, true, "ok", { available = true, cash = 1000, bank = 0, total = 1000, clock_ms = 1000 })
    elseif p.op == "wallet_outcome" then
        reply(p, true, "ok", { outcome = "still_pending", session = 1, journal = 1 })
    elseif p.op == "menu_row" then
        CORE.rows[a.row] = { label = a.label, kind = a.kind, value = a.value, desc = a.desc }
        reply(p, true)
    elseif p.op == "menu_remove" then
        CORE.rows[a.row] = nil
        reply(p, true)
    elseif p.op == "toast" then
        table.insert(CORE.toasts, a.text)
        reply(p, true)
    else
        reply(p, false, "unknown_op")
    end
end)

local function ticks(n, dt)
    for _ = 1, (n or 1) do
        FAKE.clock += dt or (1 / 60)
        for _, fn in ipairs(FAKE.ticks) do
            fn(dt or (1 / 60))
        end
    end
end

local BED = "7BF6DAB9B603A6C1"
local DRAWERS = "A13E3E83D49492B8"

-- the saved file: at Delights a removed bed and moved drawers; at the bowling alley a removed bed
FAKE.storage = {
    ["pl:delights"] = { f = 1, p = { "R:" .. BED .. ",-636000,358850,780,300",
        "R:" .. DRAWERS .. ",-636100,358800,780,0,-636150,358820,780,900,0" } },
    ["pl:kingpin_bowling"] = { f = 1, p = { "R:" .. BED .. ",10000,20000,500,0" } },
}
CORE.own = { property = { delights = { p = 2500000 }, kingpin_bowling = { p = 950000 } } }

-- the game: the player, the model hides, object requests (never found: the copy stays asked for)
local W = { px = -6361.2, py = 3588.4, pz = 7.8, hides = {}, hide_calls = 0, unhides = {}, creates = {}, unhide_fail = false }
local N = FAKE.natives
N["PLAYER::PLAYER_PED_ID"] = function() return "PEDPEDPEDPEDPED1" end
N["ENTITY::GET_ENTITY_COORDS"] = function() return W.px, W.py, W.pz end
N["ENTITY::GET_ENTITY_HEADING"] = function() return 0.0 end
N["ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"] = function(_s, x, y, z, r, k, flag)
    W.hide_calls += 1
    table.insert(W.hides, { x = x, y = y, z = z, r = r, k = k, flag = flag })
end
N["ENTITY::REMOVE_MODEL_HIDE"] = function(_s, x, y, z, r, k, flag)
    table.insert(W.unhides, { x = x, y = y, z = z, r = r, k = k, flag = flag })
    if W.unhide_fail then
        error("native ENTITY::REMOVE_MODEL_HIDE: refused (test)")
    end
    for i, h in ipairs(W.hides) do
        if h.x == x and h.y == y and h.z == z and h.r == r and h.k == k then
            table.remove(W.hides, i)
            return
        end
    end
end
N["STREAMING::IS_MODEL_VALID"] = function() return true end
N["VISE::_CREATE_OBJECT"] = function(_s, model, x, y, z, dyn)
    table.insert(W.creates, { model = model, x = x, y = y, z = z })
    return 1
end
N["OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"] = function() return string.rep("\0", 16) end
FAKE.native_available = true

local function hides_of(k)
    local n = 0
    for _, h in ipairs(W.hides) do
        if h.k == "0x" .. k then
            n += 1
        end
    end
    return n
end

GROUP("near the place: its saved hides applied once, our copy asked for aside, the F4 row")
do
    local ok, err = pcall(require, "__main")
    CHECK(ok, "the module script loads (" .. tostring(err) .. ")")
    ticks(90)
    CHECK(LOG_HAS("Vice Life Furniture 1.1.0 ready") and LOG_HAS("3 pieces in 2 places"), "ready: the room records read as pieces")
    CHECK(#W.hides == 2 and W.hide_calls == 2, "Delights' two originals hidden (" .. #W.hides .. "), the bowling alley's not")
    local bedh = nil
    for _, h in ipairs(W.hides) do
        if h.k == "0x" .. BED then
            bedh = h
        end
    end
    CHECK(bedh ~= nil and NEAR(bedh.x, -6360.0, 1e-9) and NEAR(bedh.y, 3588.5, 1e-9) and NEAR(bedh.z, 7.8, 1e-9)
        and bedh.r == 0.1 and bedh.flag == true, "the bed's hide: at the saved original, radius 0.1, last BOOL true")
    local made_bed, made_drawers = false, nil
    for _, c in ipairs(W.creates) do
        if c.model == "0x" .. BED then
            made_bed = true
        elseif c.model == "0x" .. DRAWERS then
            made_drawers = c
        end
    end
    CHECK(not made_bed, "the removed bed: no copy")
    CHECK(made_drawers ~= nil and NEAR(made_drawers.x, -6361.5 + 0.8, 1e-6) and NEAR(made_drawers.y, 3588.2, 1e-6),
        "the moved drawers: a copy asked for 0.8 m aside of its saved pose")
    ticks(200)
    CHECK(W.hide_calls == 2, "4 s on: never hidden twice")
    local row = CORE.rows.furn_back
    CHECK(row ~= nil and row.kind == "line" and row.label == "Put the room's own furniture back: Delights Cabaret (2)",
        "the F4 row: " .. tostring(row and row.label))
    CHECK(row ~= nil and row.desc == "Brings back every piece of this place's own furniture you moved or removed, where it stood. Free.",
        "its description")
    CHECK(CORE.rows.furn_on ~= nil and CORE.rows.furn_on.label == "Furniture: on", "the switch row is still there")
end

GROUP("the F4 row puts the place's own furniture back")
do
    local u0 = #W.unhides
    vise.events.emit("vicelife:to:furniture", { kind = "menu", row = "furn_back", action = true })
    ticks(70)
    CHECK(#W.unhides - u0 == 2 and #W.hides == 0, "both hides taken back")
    local u = W.unhides[u0 + 1]
    CHECK(u.r == 0.1 and u.flag == false, "each as it was set, last BOOL false")
    CHECK(FAKE.storage["pl:delights"] == nil, "no room record left in the file")
    CHECK(FAKE.storage["pl:kingpin_bowling"] ~= nil, "the other place's record is untouched")
    CHECK(CORE.toasts[#CORE.toasts] == "The room's own furniture of Delights Cabaret is back where it was.", "the notice: "
        .. tostring(CORE.toasts[#CORE.toasts]))
    CHECK(CORE.rows.furn_back == nil, "nothing left to put back here: the row goes")
    CHECK(LOG_HAS("put back the room's own furniture of delights: 2 record(s), 2 hide(s) taken back"), "logged")
    ticks(120)
    CHECK(W.hide_calls == 2, "not hidden again")
end

GROUP("another place: applied near, taken back far, at 'Furniture: off', when no longer owned, at unload")
do
    local PL = require("vicelife/furn_places")
    local kb = PL.get("kingpin_bowling")
    CHECK(kb ~= nil, "the bowling alley is an owned place")
    W.px, W.py, W.pz = kb.x, kb.y, kb.z
    ticks(70)
    CHECK(#W.hides == 1 and hides_of(BED) == 1 and NEAR(W.hides[1].x, 100, 1e-9), "near the bowling alley: its bed hidden")
    CHECK(CORE.rows.furn_back ~= nil and CORE.rows.furn_back.label == "Put the room's own furniture back: " .. kb.name .. " (1)",
        "the row names it: " .. tostring(CORE.rows.furn_back and CORE.rows.furn_back.label))
    -- far
    W.px = kb.x + 200
    ticks(70)
    CHECK(#W.hides == 0 and LOG_HAS("1 room hide(s) taken back"), "200 m away: taken back")
    CHECK(CORE.rows.furn_back == nil, "and the row goes (no place with records within reach)")
    W.px = kb.x
    ticks(70)
    CHECK(#W.hides == 1, "back near: applied again")
    -- off, on
    vise.events.emit("vicelife:to:furniture", { kind = "menu", row = "furn_on", value = false })
    ticks(70)
    CHECK(#W.hides == 0 and CORE.rows.furn_on.label == "Furniture: off", "'Furniture: off': every hide taken back")
    local calls = W.hide_calls
    ticks(70)
    CHECK(W.hide_calls == calls, "off: nothing applied")
    vise.events.emit("vicelife:to:furniture", { kind = "menu", row = "furn_on", value = true })
    ticks(70)
    CHECK(#W.hides == 1, "on again: applied again")
    -- a take-back that fails is tried again each second
    W.unhide_fail = true
    W.px = kb.x + 200
    ticks(70)
    CHECK(#W.hides == 1 and LOG_HAS("FAILED (try 1)"), "far, but the take-back fails: reported, kept")
    W.unhide_fail = false
    ticks(70)
    CHECK(#W.hides == 0, "taken back at the next try")
    -- no longer owned
    W.px = kb.x
    ticks(70)
    CHECK(#W.hides == 1, "near again: applied")
    CORE.own.property.kingpin_bowling = nil
    vise.events.emit("vicelife:own_changed", { ns = "property", key = "kingpin_bowling", removed = true })
    ticks(140)
    CHECK(#W.hides == 0 and LOG_HAS("taken away (no longer owned); 1 room hide(s) taken back"), "no longer owned: taken back")
    CORE.own.property.kingpin_bowling = { p = 950000 }
    vise.events.emit("vicelife:own_changed", { ns = "property", key = "kingpin_bowling" })
    ticks(140)
    CHECK(#W.hides == 1, "owned again: applied again")
    -- unload
    local u0 = #W.unhides
    for _, fn in ipairs(FAKE.unloads) do
        pcall(fn, "reload")
    end
    CHECK(#W.hides == 0 and #W.unhides == u0 + 1 and LOG_HAS("unload: 1 room hide(s) taken back"), "unload: taken back")
end
FAKE.native_available = false
