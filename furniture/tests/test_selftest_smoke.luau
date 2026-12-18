-- Vice Life Furniture: the self-test part (lib\vicelife\furn_test.luau) offline. Arming (no key: one line and no
-- handler; armed: one tick handler and one unload handler), its settings, the choice of the three pieces against the real
-- catalogue, the typed names against the catalogue's own search, and the footprint maths it shares with the editor.
-- The in-game run itself needs the game (a test stage). 1.1.0: the room steps' list and their clean-up
-- (furn_test_room) over the real furn_room registry and a real store: only the test place's hides and room records go.

local FT = require("vicelife/furn_test")
local CAT = require("vicelife/furn_catalog")
local ED = require("vicelife/furn_editor")
local CFG = require("vicelife/furn_config")
CAT.load()

local PREFIX = "vicelife: furn test: "

local function fake_ctx()
    return {
        VL = { ready = function() return false end, status = function() return nil end },
        M = { started = false, enabled = true, input0 = {}, use_input = function() end, clock = 0 },
        E = { is_open = function() return false end, state = function() return nil end },
        S = {}, PAY = {}, O = {}, V = {}, G = require("vicelife/furn_game"), PL = {}, CAT = CAT, UIF = {}, Kit = {},
        INPUT = require("vicelife/furn_input"), CFG = CFG, log = function() end, clock = function() return 0 end,
        store_mod = require("vicelife/furn_store"), stream = function() end,
    }
end

GROUP("not armed")
do
    FAKE.storage = {}
    FAKE.logs = {}
    local nt, nu = #FAKE.ticks, #FAKE.unloads
    local r = FT.attach(fake_ctx())
    CHECK(r == false and #FAKE.ticks == nt and #FAKE.unloads == nu, "no selftest key: no handler registered")
    CHECK(#FAKE.logs == 1 and FAKE.logs[1] == PREFIX .. "not armed (no selftest key)", "one line: " .. tostring(FAKE.logs[1]))
    FAKE.storage = { selftest = "yes" }
    FAKE.logs = {}
    r = FT.attach(fake_ctx())
    CHECK(r == false and #FAKE.ticks == nt and #FAKE.logs == 1, "a key that is not a table: not armed either")
end

GROUP("armed")
do
    FAKE.storage = { selftest = { delay = 25 } }
    FAKE.logs = {}
    local nt, nu = #FAKE.ticks, #FAKE.unloads
    local r = FT.attach(fake_ctx())
    CHECK(r == true and #FAKE.ticks == nt + 1 and #FAKE.unloads == nu + 1, "armed: one tick handler and one unload handler")
    CHECK(string.find(FAKE.logs[1] or "", PREFIX .. "armed: delay 25 s", 1, true) == 1, "the armed line: " .. tostring(FAKE.logs[1]))
    CHECK(#FAKE.logs == 1, "one line at load")
    -- an unload before the run started: nothing
    FAKE.logs = {}
    FAKE.unloads[#FAKE.unloads]("reload")
    CHECK(#FAKE.logs == 0, "an unload before the run: nothing done")
    -- the handler on a host without natives: says so and ends
    FAKE.native_available = false
    local h = FAKE.ticks[#FAKE.ticks]
    h(1 / 60)
    CHECK(LOG_HAS("natives unavailable on this host: not run") and LOG_HAS("END pass=0 fail=0 skipped=16 (not run)"),
        "no natives: END at once, counting the 5 room steps and the clean-up (16)")
    CHECK(not LOG_HAS("the room steps did not load"), "the room steps (furn_test_room) loaded")
    local n = #FAKE.logs
    h(1 / 60)
    CHECK(#FAKE.logs == n, "after END the handler does nothing")
    local form = true
    for _, l in ipairs(FAKE.logs) do
        if #l >= 240 or string.sub(l, 1, #PREFIX) ~= PREFIX then
            form = false
        end
    end
    CHECK(form, "every line starts with the prefix and is under 240 bytes")
    -- a bad spot and bad keys are noted at load
    FAKE.storage = { selftest = { spot = { x = 1 }, keys = { "nope" } } }
    FAKE.logs = {}
    FT.attach(fake_ctx())
    CHECK(#FAKE.logs == 2 and string.find(FAKE.logs[2], "armed with notes", 1, true) ~= nil, "notes at load: " .. tostring(FAKE.logs[2]))
end

GROUP("the room steps and their clean-up (furn_test_room)")
do
    local TR = require("vicelife/furn_test_room")
    local G = require("vicelife/furn_game")
    local RM = require("vicelife/furn_room")
    local STORE = require("vicelife/furn_store")
    local H = { PLACE_ID = "test_furn", log = function() end, now = function()
        return FAKE.clock
    end }
    -- without furn_room: nothing to do
    local g0, f0 = TR.new(fake_ctx(), H).cleanup(false)
    CHECK(g0 == true and f0 == "room: no furn_room", "no furn_room: the clean-up has nothing to do")
    FAKE.storage = {}
    local unhides, fail_next = 0, 0
    FAKE.natives["ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"] = function() end
    FAKE.natives["ENTITY::REMOVE_MODEL_HIDE"] = function()
        if fail_next > 0 then
            fail_next -= 1
            error("busy (test)")
        end
        unhides += 1
    end
    RM.reset()
    RM.setup(G, CFG, function() end)
    local S = STORE.new(vise.storage, CFG)
    local BED, CHAIR = "7BF6DAB9B603A6C1", "EDF0F24D868DB247"
    local function piece(key, x, y, room, removed)
        return { key = key, x = x, y = y, z = 3, h = 40, lift = 0, tint = 0, room = if room then { x = x, y = y, z = 3, h = 40 } else nil,
            removed = removed }
    end
    local moved, removed, bought = piece(BED, 1, 2, true, false), piece(CHAIR, 4, 5, true, true), piece(CHAIR, 6, 6, false)
    local home = piece(BED, 9, 9, true, true)
    CHECK(S.add("test_furn", moved) and S.add("test_furn", removed) and S.add("test_furn", bought) and S.add("home", home),
        "two room records and a bought piece at the test place, a room record at another place")
    RM.hide("test_furn", BED, 1, 2, 3)
    RM.hide("test_furn", CHAIR, 4, 5, 3)
    RM.hide("home", BED, 9, 9, 3)
    local dropped = {}
    local ctx = fake_ctx()
    ctx.RM, ctx.S = RM, S
    ctx.O = { drop = function(p)
        dropped[p] = true
    end }
    local R = TR.new(ctx, H)
    local names = {}
    for _, s in ipairs(R.steps) do
        table.insert(names, s[1])
    end
    CHECK(table.concat(names, ",") == "room_pick,room_move,room_put_back,room_remove,room_f4", "five room steps: " .. table.concat(names, ","))
    fail_next = 1 -- the first take-back fails: tried again while the clean-up may wait
    local good, facts = R.cleanup(true)
    CHECK(good == true and RM.count("test_furn") == 0 and RM.count("home") == 1 and unhides == 2,
        "every hide of the test place taken back (one on a second try), the other place's kept: " .. tostring(facts))
    CHECK(string.find(facts, "room_records_removed=2 room_hides=2 taken_back=2 left=0", 1, true) ~= nil, "facts: " .. facts)
    CHECK(#S.pieces("test_furn") == 1 and S.pieces("test_furn")[1] == bought and #S.pieces("home") == 1,
        "the room records of the test place removed, the bought piece and the other place's record kept")
    CHECK(dropped[moved] and dropped[removed] and not dropped[bought] and not dropped[home], "only the room records' copies dropped")
    local rec = FAKE.storage["pl:test_furn"]
    CHECK(type(rec) == "table" and #rec.p == 1 and string.sub(rec.p[1], 1, 2) ~= "R:" and FAKE.storage["pl:home"] ~= nil,
        "the file: no R: string left at the test place")
    -- from vise.on_unload (no waits): a take-back that fails stays counted
    RM.hide("test_furn", BED, 1, 2, 3)
    fail_next = 1
    local good2, facts2 = R.cleanup(false)
    CHECK(good2 == false and string.find(facts2, "left=1", 1, true) ~= nil, "no waits: a failed take-back is reported: " .. facts2)
    RM.reset()
end

GROUP("settings")
do
    local c = FT.parse({ delay = 25 })
    CHECK(c.delay == 25 and c.hold == 5 and c.keep == false and #c.keys == 0, "defaults")
    CHECK(c.spot.x == -866.0 and c.spot.y == 1648.7 and c.spot.z == 6.6 and c.spot.h == nil, "the default spot: the spike's bedroom")
    c = FT.parse({ delay = -3, hold = 1, spot = { 1, 2, 3 }, keep = true })
    CHECK(c.delay == 0 and c.hold == 4 and c.keep and c.spot.x == 1 and c.spot.z == 3 and c.spot.h == nil,
        "an array spot; hold at least 4; delay not below 0")
    c = FT.parse({ spot = { 1, 2, 3, 0.5 } })
    CHECK(c.spot.h == 0.5, "an array spot with a heading")
    c = FT.parse({ spot = { x = 10, y = 20, z = 30, h = 1.5 },
        keys = { "0xedf0f24d868db247", "EDF0F24D868DB247", "nope", 12, "1111111111111111", "2222222222222222" } })
    CHECK(c.spot.h == 1.5 and c.spot.y == 20 and not c.bad_spot, "an object spot with a heading")
    CHECK(#c.keys == 3 and c.keys[1] == "EDF0F24D868DB247" and c.keys[2] == "EDF0F24D868DB247" and #c.bad_keys == 2,
        "keys: 0x and lower case taken, bad ones noted, 3 at most")
    c = FT.parse({ spot = { x = 1 } })
    CHECK(c.bad_spot and c.spot.x == -866.0, "an incomplete spot: the default, noted")
    CHECK(FT.parse(nil) == nil and FT.parse("x") == nil, "not a table: nil")
end

GROUP("the pieces to buy")
local picks
do
    local function all_known()
        return true
    end
    local notes
    picks, notes = FT.choose(CAT, all_known, {}, {})
    CHECK(#picks == 3 and #notes == 0, "three pieces")
    local cats, sum = {}, 0
    for i, inf in ipairs(picks) do
        cats[i] = inf.cat_name
        sum += inf.price
        print(string.format("  piece %d: %s (%s) $%d, %.2f x %.2f x %.2f m, key %s", i, inf.name, inf.cat_name, inf.price, inf.w, inf.d, inf.h,
            inf.key))
    end
    print("  in all $" .. sum)
    CHECK(cats[1] == "Seating" and cats[2] == "Tables" and cats[3] == "Decor", "Seating, Tables, Decor: " .. table.concat(cats, ", "))
    for _, inf in ipairs(picks) do
        CHECK(inf.verified and inf.sized and inf.price >= 1, inf.name .. ": verified, with a size and a price")
        local cheapest = true
        for _, i in ipairs(CAT.list(inf.cat)) do
            local r = CAT.row(i)
            if r[6] and r[7] ~= nil and math.max(r[7], r[8]) <= 2.0 and math.max(r[7], r[8], r[9]) >= 0.3 and r[5] < inf.price then
                cheapest = false
            end
        end
        CHECK(cheapest, inf.name .. " is the cheapest such piece of " .. inf.cat_name)
    end
    local first = picks[1].key
    local p2 = FT.choose(CAT, function(k)
        return k ~= first
    end, {}, {})
    CHECK(p2[1].key ~= first and p2[1].cat_name == "Seating" and p2[1].price >= picks[1].price, "a piece the game does not know is passed over")
    local p3 = FT.choose(CAT, all_known, {}, { [first] = true })
    CHECK(p3[1].key ~= first, "a piece the editor gave up on is passed over")
    local CHAIR = "EDF0F24D868DB247" -- Folding chair 1A (Seating)
    local p4, n4 = FT.choose(CAT, all_known, { CHAIR, "0000000000000000" }, {})
    CHECK(#p4 == 3 and p4[1].key == CHAIR and p4[2].cat_name == "Tables" and p4[3].cat_name == "Decor",
        "a given key first; its category is passed over")
    CHECK(#n4 == 1 and string.find(n4[1], "not in the catalogue", 1, true) ~= nil, "a key not in the catalogue is noted")
    local p5 = FT.choose(CAT, all_known, { CHAIR, CHAIR, CHAIR }, {})
    CHECK(#p5 == 3 and p5[1].key == CHAIR and p5[2].key ~= CHAIR and p5[3].key ~= CHAIR, "a key given three times is bought once")
    local p6 = FT.choose(CAT, function()
        return false
    end, {}, {})
    CHECK(#p6 == 0, "the game knows none: nothing chosen")
end

GROUP("typed names find their piece")
do
    CHECK(FT.typed("Dining table, folded 6A") == "dining table folded 6a", "punctuation becomes a space")
    CHECK(FT.typed("  Folding   plastic table 1A ") == "folding plastic table 1a", "spaces squeezed")
    CHECK(#FT.typed("A very long name of a piece of furniture 1A") == 24, "at most 24 letters (the shop's limit)")
    for _, inf in ipairs(picks) do
        local job = CAT.search_new(FT.typed(inf.name), nil)
        local steps = 0
        while not CAT.search_step(job, 300) do
            steps += 1
        end
        local at = nil
        for j, i in ipairs(job.results) do
            if i == inf.i then
                at = j
            end
        end
        CHECK(at ~= nil, "'" .. FT.typed(inf.name) .. "' finds " .. inf.name .. " (result " .. tostring(at) .. " of " .. #job.results .. ")")
    end
end

GROUP("the footprint's middle, as the editor places it")
do
    local ok = true
    for _, inf in ipairs(picks) do
        for _, hd in ipairs({ 0, 37.5, 180, 300 }) do
            local hit = { x = 10, y = -4, z = 2, nx = 0, ny = 0, nz = 1 }
            local r = ED.place_at(CFG, hit, inf, nil, hd, 0, 0, CAT.WALL_CATS)
            local cx, cy = FT.centre({ x = r.x, y = r.y, z = r.z, h = r.h }, inf)
            if not (r.ok and NEAR(cx, 10, 1e-9) and NEAR(cy, -4, 1e-9)) then
                ok = false
                print("  off: " .. inf.name .. " heading " .. hd .. ": " .. cx .. ", " .. cy)
            end
        end
    end
    CHECK(ok, "FT.centre undoes ED.place_at's footprint offset at every heading")
    -- and with a box (the game's), as the editor places by it
    local gb = { xmin = -0.553, ymin = -0.949, zmin = 0, xmax = 0.556, ymax = 0.031, zmax = 0.991 }
    local okb = true
    for _, hd in ipairs({ 0, 90, 215 }) do
        local r = ED.place_at(CFG, { x = 3, y = 7, z = 0, nx = 0, ny = 0, nz = 1 }, picks[1], gb, hd, 0, 0, CAT.WALL_CATS)
        local cx, cy = FT.centre({ x = r.x, y = r.y, z = r.z, h = r.h }, gb)
        okb = okb and r.ok and NEAR(cx, 3, 1e-9) and NEAR(cy, 7, 1e-9)
    end
    CHECK(okb, "FT.centre with the game's box matches the editor's placement by that box")
    CHECK(NEAR(FT.radius(gb), 0.5 * math.sqrt(1.109 ^ 2 + 0.98 ^ 2), 1e-9), "radius from a box")
    CHECK(NEAR(FT.radius(picks[1]), 0.5 * math.sqrt(picks[1].w ^ 2 + picks[1].d ^ 2), 1e-12) and FT.radius(nil) == 0.4, "radius")
end
