--@ui_kit
-- Vice Life Furniture: the module script (vicelife_furniture.luau) loaded as VISE would, talking the real vicelife_api
-- protocol to a fake core over vise.events; and the places (furn_places) from Property's real data.

-- ---- a fake core: answers "vicelife:req" inside the emit, as the real one does -------------------------------------------
local CORE = { own = {}, rows = {}, toasts = {}, charges = {}, ready = true, money_total = 1000 }
local function reply(p, ok, code, value)
    vise.events.emit("vicelife:to:" .. p.from, { kind = "reply", rid = p.rid, ok = ok, code = code or (ok and "ok" or "refused"),
        value = value })
end
vise.events.on("vicelife:req", function(p)
    local a = p.a or {}
    if p.op == "status" then
        reply(p, true, "ok", { ready = CORE.ready, money = true, version = "0.3.7" })
    elseif not CORE.ready then
        reply(p, false, "not_ready")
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
        reply(p, true, "ok", { available = true, cash = CORE.money_total, bank = 0, total = CORE.money_total, clock_ms = 1000 })
    elseif p.op == "wallet_outcome" then
        reply(p, true, "ok", { outcome = "still_pending", session = 1, journal = 1 })
    elseif p.op == "menu_row" then
        CORE.rows[a.row] = { label = a.label, kind = a.kind, value = a.value }
        reply(p, true)
    elseif p.op == "menu_remove" then
        CORE.rows[a.row] = nil
        reply(p, true)
    elseif p.op == "toast" then
        table.insert(CORE.toasts, a.text)
        reply(p, true)
    elseif p.op == "charge" then
        table.insert(CORE.charges, { rid = p.rid, amount = a.amount })
        vise.events.emit("vicelife:to:" .. p.from, { kind = "reply", rid = p.rid, ok = true, code = "queued", pending = true })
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

GROUP("the places from Property's data")
do
    local PL = require("vicelife/furn_places")
    local fakeVL = { own = { all = function(ns)
        return FAKE.copy(CORE.own[ns] or {})
    end } }
    CORE.own.property = { delights = { p = 2500000 }, kingpin_bowling = { p = 950000 }, nowhere_x = { p = 1 } }
    local logs = {}
    PL.reset()
    PL.setup(fakeVL, require("vicelife/furn_config"), function(t)
        table.insert(logs, t)
    end)
    local n = PL.refresh()
    CHECK(n == 2, "two owned places with data (" .. tostring(n) .. ")")
    local d = PL.get("delights")
    CHECK(d ~= nil and d.name == "Delights Cabaret" and NEAR(d.x, -6361.2, 1e-6) and d.r == 25, "Delights from property_places")
    CHECK(PL.at(-6361.2 + 24, 3588.4) == d and PL.at(-6361.2 + 26, 3588.4) == nil, "the zone is 25 m flat")
    CHECK(PL.in_zone(d, -6361.2, 3588.4 + 24.9) and not PL.in_zone(d, -6361.2, 3588.4 + 25.1), "in_zone")
    local said = false
    for _, l in ipairs(logs) do
        if string.find(l, "nowhere_x", 1, true) then
            said = true
        end
    end
    CHECK(said, "an owned id in no list is said once in the log")
    CHECK(PL.others_paying() == nil, "no other payment in flight")
    CORE.own.property_pending = { delights = { s = "pending" } }
    CHECK(PL.others_paying() == nil, "a waiting (not in flight) Property record does not block")
    CORE.own.biz_pending = { jacobs_tavern = { s = "asked" } }
    CHECK(PL.others_paying() ~= nil and string.find(PL.others_paying(), "Another Vice Life payment", 1, true) == 1,
        "a Business move in flight blocks, in plain words")
    CORE.own.biz_pending = nil
    CORE.own.property_pending = nil
    PL.add_test({ id = "test_furn", name = "Test", x = 0, y = 0, z = 0 })
    CHECK(PL.at(1, 1) ~= nil and PL.at(1, 1).id == "test_furn" and PL.get("test_furn").r == 25, "a test place, default radius")
    PL.remove_test("test_furn")
    CHECK(PL.at(1, 1) == nil, "removed")
    -- a store Property does not list: the business rows
    local rows = require("vicelife/biz_data")
    local shop = rows[1] and rows[1].rows and rows[1].rows[1]
    if shop ~= nil then
        CORE.own.property = { [shop[1]] = { p = 1 } }
        PL.reset()
        PL.setup(fakeVL, require("vicelife/furn_config"), function() end)
        PL.refresh()
        local s = PL.get(shop[1])
        CHECK(s ~= nil and s.x == shop[5] and s.r == 25, "a store only Business lists: its anchor from the business rows")
    end
end

GROUP("the module script: loads, gets ready, its menu row")
do
    CORE.own = { property = { delights = { p = 2500000 } } }
    FAKE.storage = {}
    local mainok, err = pcall(require, "__main")
    CHECK(mainok, "the module script loads (" .. tostring(err) .. ")")
    CHECK(#FAKE.ticks >= 2 and #FAKE.unloads >= 1, "its tick and unload handlers are registered")
    ticks(3)
    CHECK(CORE.rows.furn_on ~= nil and CORE.rows.furn_on.label == "Furniture: on" and CORE.rows.furn_on.value == true,
        "the F4 row 'Furniture: on'")
    CHECK(LOG_HAS("Vice Life Furniture 1.1.0 ready"), "the ready line")
    -- H while the game is not there: no notice (it may have been meant for something else), a log line
    FAKE.keys_pressed.H = true
    ticks(1)
    FAKE.keys_pressed.H = nil
    ticks(20)
    CHECK(#CORE.toasts == 0 and LOG_HAS("editor not opened (notready)"), "H while the game is not ready: silent, logged")
    -- the game there: the player in Delights' zone, wanted -> said once; again within 5 s -> not again
    FAKE.native_available = true
    local wanted, in_car, px = 2, false, -6361.2
    local N = FAKE.natives
    N["PLAYER::PLAYER_PED_ID"] = function() return "PEDPEDPEDPEDPED1" end
    N["ENTITY::GET_ENTITY_COORDS"] = function() return px, 3588.4, 7.8 end
    N["ENTITY::GET_ENTITY_HEADING"] = function() return 0.0 end
    N["CAMERA::IS_SCREEN_FADED_IN"] = function() return true end
    N["ANIMSCENE::_IS_CUTSCENE_PLAYING"] = function() return false end
    N["STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS"] = function() return false end
    N["PED::IS_PED_DEAD_OR_DYING"] = function() return false end
    N["PED::IS_PED_IN_ANY_VEHICLE"] = function() return in_car end
    N["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() return wanted end
    N["PED::IS_PED_RAGDOLL"] = function() return false end
    N["PED::IS_PED_FALLING"] = function() return false end
    local function press()
        FAKE.keys_pressed.H = true
        ticks(1)
        FAKE.keys_pressed.H = nil
        ticks(2)
    end
    press()
    CHECK(#CORE.toasts == 1 and CORE.toasts[1] == "Not while the police are after you.", "in the zone, wanted: said ("
        .. tostring(CORE.toasts[1]) .. ")")
    press()
    CHECK(#CORE.toasts == 1, "pressed again within 5 s: not said again")
    ticks(330)
    press()
    CHECK(#CORE.toasts == 2, "5 s later: said again")
    wanted, in_car = 0, true
    ticks(330)
    press()
    CHECK(#CORE.toasts == 2, "in a car (H = the headlights): silent")
    in_car, px = false, -6361.2 + 40
    ticks(330)
    press()
    CHECK(#CORE.toasts == 2, "outside every owned zone: silent")
    FAKE.native_available = false
    FAKE.natives = {}
    -- the switch: off is saved and shown
    local fn = nil
    for _, f in ipairs(FAKE.events["vicelife:to:furniture"] or {}) do
        fn = f
    end
    vise.events.emit("vicelife:to:furniture", { kind = "menu", row = "furn_on", value = false })
    ticks(2)
    CHECK(FAKE.storage.enabled == false and CORE.rows.furn_on.label == "Furniture: off", "switched off: saved, the row says off")
    FAKE.keys_pressed.H = true
    local nt = #CORE.toasts
    ticks(1)
    FAKE.keys_pressed.H = nil
    CHECK(#CORE.toasts == nt, "off: H does nothing")
    vise.events.emit("vicelife:to:furniture", { kind = "menu", row = "furn_on", value = true })
    ticks(2)
    CHECK(FAKE.storage.enabled == true and CORE.rows.furn_on.label == "Furniture: on", "on again")
    -- the unload handler runs without errors (natives unavailable here: nothing to delete)
    local ok2 = true
    for _, u in ipairs(FAKE.unloads) do
        ok2 = pcall(u, "reload") and ok2
    end
    CHECK(ok2, "the unload handlers run")
end

GROUP("the STOP RULE in the module: a fault stops every later call")
do
    FAKE.native_available = true
    FAKE.natives = {}
    FAKE.natives["PLAYER::PLAYER_PED_ID"] = function()
        error("native PLAYER::PLAYER_PED_ID: internal fault inside the game (test)")
    end
    FAKE.keys_pressed.H = true
    ticks(1)
    FAKE.keys_pressed.H = nil
    ticks(3)
    CHECK(LOG_HAS("STOPPED after a fault"), "the stop is said in the log")
    local n = #FAKE.native_calls
    FAKE.keys_pressed.H = true
    ticks(30)
    FAKE.keys_pressed.H = nil
    CHECK(#FAKE.native_calls == n, "no native is called after it (" .. (#FAKE.native_calls - n) .. ")")
    FAKE.native_available = false
end
