-- Vice Life business places (scripts\lib\vicelife\biz_places.luau), 2026-12-11. The owned-place data
-- scripts\vicelife_business.luau needs beyond Property's (ids = Property's place ids = the store keys).
-- Two sources, merged at load:
--   1. Generated data files (libs under lib\vicelife\, each under 64 KiB), made by a tool from the game's
--      own shop table (research\shops\shops.tsv): compact rows
--        { id, kind, name, price, cx, cy, cz, { counter x, y, z, x, y, z, ... } }
--      each returned as { v = 1, rows = { ... } }, and the generated manifest lib\vicelife\biz_data.luau
--      that requires each of them by its literal name (VISE's require wants literal names):
--        return { require("vicelife/biz_data_1"), require("vicelife/biz_data_2") } Rows of a kind biz_kinds does not know, or whose id a hand
--      entry has, are skipped (counted in one line). The generator leaves out the shops the mod's own places
--      already are (its in_mod rows: Lola's Cantina is a deli in the game's table, a "bar" here).
--   2. Hand entries (P.HAND, below): surveyed places and overrides. They load first; a generated row with
--      the same id is skipped, so a hand entry overrides it whole.
-- A place: kind (lib\vicelife\biz_kinds.luau), name, price (used when Property's store has none), anchor
-- (the center), counters (the game's own interaction points: its shop key is the same F / pad Y as ours),
-- and the optional surveyed spots: iid (the interior it is inside), out (where thrown-out people walk),
-- safe (the safe spot), stand (where the real test puts the owner), spot (inside, the real test's and the
-- survey's arrival), mark (the word in "MARK inside <mark> <moment>"), games (spots of the game's own
-- interactions that took the pad's Y: the safe stays R.GAME_GAP from them), staff (groups that override the
-- kind's), look (spots the real test reads; look_on = false keeps it out), sweep (0.4.2: the real test's stand
-- sweep, { shop, doors, stands }, as R.STANDS), quiet (0.4.2: nobody inside in the survey; the real test waits
-- less), walk_in (0.4.2: the survey walks in from outside, { x, y, z, door, past }). A place is DRIVEN only when its
-- kind is active and it has iid and spot (and out when its kind throws out); the safe is optional (none:
-- no list, so no collecting and no closing). The others are read by the survey only.
-- OWNER-ONLY AREAS (Bar 0.3.3, windows 1140, 1141): behind a counter or in a back room the game's staff
-- object ("you're not allowed over here"), a wanted star follows and the police take the player away. No
-- spot of ours (safe, stand, test look) goes there until research says how the game marks those areas
-- (Property's owner-only back doors too).
-- Default spot rules for places with no survey (not driven yet; the rules the next step implements):
--   * our prompts (buy, safe, throw-out) only P.COUNTER_GAP (4 m) or more from every counter point
--     (R.clear_of), as the tavern's safe keeps R.GAME_GAP from the arcade and the pinball;
--   * iid: the interior at the counter points (VL.world.interior_at, once a session);
--   * the safe: on the customer side only (never behind a counter), where the owner stood when buying
--     (Property's buy spot, if Property stores it), else the first spot he stands at inside, clear of the
--     counters, saved in the ledger;
--   * the outside point: R.out_through, 5 m beyond the door nearest the inside spot, away from it, and only
--     where the interior reads 0 (window 1143: Property's anchors are outdoor buy spots, so R.out_point's
--     "away from the anchor" pointed INTO Delights); else the owner's last outdoor read before entering
--     (the module sees him walk in), else none (no throw-out).
--
-- Readings: Jacob's Tavern and Lola's Cantina as in Bar 0.3.3 (lib\vicelife\bar_rules.luau, runs 1136-1141).
-- The clubs: Property's anchor (lib\vicelife\property_places.luau, read at load; window 1143: all four are
-- OUTDOORS, Property's buy spots), the interiors its gate lists, and what window 1143 read (below); their
-- spots come from the club survey (lib\vicelife\biz_survey.luau, survey 2: it finds the inside).
-- Club staff (window 1143, Delights): 0x6B0618A6 (bar staff, as at the bars) and 0x8C74960F (5 peds of one
-- model, pop 5, all in scenarios: most likely the dancers): never thrown out; biz_kinds' club kind lists
-- both (0.4.1), so the clubs here list none of their own (a place's staff would override its kind's).
-- 0.4.6 (job 16): the first generated file, lib\vicelife\biz_data_shops.luau (tools\stores_to_bizdata.py: the 17
-- stores of research\shops\notes.md's first batch). A generated row may carry a 9th field { unsurveyed, batch,
-- type, gas, points }; EVERY generated row is UNSURVEYED unless it says unsurveyed = false, and an unsurveyed
-- place is never driven (P.driven), whatever its kind and spots: in play nothing changes until a store is
-- surveyed (a hand entry here with its iid, spot and out, overriding its row) and its kind switched on. The data
-- files' batches (the survey's lists) are kept in P.FILES for the self-test.
-- 0.4.8 (job 18, the shop survey's runs 1157, 1158, 1160: research\shops\surveyed.tsv): a SURVEYED row
-- (unsurveyed = false) adds run, iid, room, stand (the spot too), seen (where the survey stood), out (none
-- found: nil), till (where the till's clerk stood: the game's own buy prompt shows there) and moved (why the
-- stand is not the seen point: 4 m from the till). Still not driven while the shop kinds are off.
-- 0.4.8b (job 20, runs 1168-1170): a surveyed row adds checked (the run whose frames showed its stand good); a row
-- may be of a kind with no price yet (electronics: jewelry_dn_20, by the frames); a place without a price is never
-- driven.

local P = {}

P.COUNTER_GAP = 4.0

P.HAND = {
    jacobs_tavern = {
        kind = "bar", name = "Jacob's Tavern", iid = 482817, price = 650000, mark = "tavern",
        out = { x = -1095.37, y = 6481.65, z = 29.61 },
        -- 0.4.12 (job 30): the safe is the game's own in the office upstairs (runs 1180-1185: 4 objects with the link
        -- "safe" at -1100.65, 6479.55, 35.25, room_office; the game draws "BREAK OPEN" there on the same button, pad Y):
        -- the reach (R.SAFE_R 1.5 m flat, R.SAFE_DZ 2 m: the office floor, not the bar below) is round the game's safe
        -- itself; the stand (the check's teleport) is run 1182's, 1 m from it (REACHED room_office), where the owner's
        -- cover keeps him clear; game_safe: our prompt stays up within its reach (biz_owner). 0.4.11: the bar's
        -- customer side (-1104.0, 6479.0, 30.6).
        safe = { x = -1100.65, y = 6479.55, z = 35.25 },
        stand = { x = -1101.3, y = 6480.3, z = 35.0 },
        game_safe = true,
        spot = { x = -1103.99, y = 6479.08, z = 30.61 },
        games = { { what = "the arcade cabinet (run 1138)", x = -1106.6, y = 6492.2, z = 30.6 },
            { what = "the pinball at the counter's front-door end (frame run1141 bar_e)", x = -1102.4, y = 6485.9, z = 30.6 } },
        -- upstairs behind the RESTRICTED AREA doorway: an owner-only area (the real test does not go there:
        -- look_on = false; research first). Guesses around the scout's staff spot and the door.
        look_on = false,
        look = {
            { mark = "look1", why = "1.2 m north of the scout's upstairs staff spot", x = -1103.8, y = 6479.9, z = 35.0 },
            { mark = "look2", why = "1.4 m east of that staff spot", x = -1102.4, y = 6478.7, z = 35.0 },
            { mark = "look3", why = "1 m west of the upstairs door 0x96CD83E5", x = -1102.6, y = 6483.8, z = 35.0 },
            { mark = "look4", why = "1 m east of that door", x = -1100.6, y = 6483.8, z = 35.0 },
        },
    },
    lolas_cantina = {
        kind = "bar", name = "Lola's Cantina", iid = 534529, price = 480000, mark = "lola",
        out = { x = -3199.1, y = 4278.6, z = 28.4 },
        -- safe OFF (Bar 0.3.3): the only reading was staff p1's spot (-3194.8, 4269.1, 28.3), likely behind
        -- a counter; no reading puts one on the customer side yet (no safe: no list, no closing, income
        -- stops at the cap)
        spot = { x = -3195.0, y = 4273.6, z = 29.5 },
    },
    -- clubs (prices and anchors as in property_places; the anchors are outdoor buy spots, window 1143). Driven
    -- since 0.4.2 (job 12) where window 1147 (survey 2) read the inside: Delights, Shore Club, Capri.
    -- Delights: window 1143, all 16 peds read interior 343553 (room keys non-zero) at x -6362..-6371,
    -- y 3579..3591; the game's two bar counters (research\shops\shops.tsv bar_tw10_04); the survey also tries
    -- 6 m short of their centre toward the peds. Window 1147: the spot = inside point 1 (the player's entity
    -- read 343553, room 0x6F045260; the census from there: 15 of 16 peds inside, 6 customers by the rule); the
    -- counter try was inside too; out = outside point 1, 5 m beyond the entrance door (entity read 0, the
    -- frame: the daylight street at the entrance). The safe: the real test's stand sweep picks one of the
    -- stands below (sweep: the test's data only); until then the counter try (3.9 m from the nearest staff,
    -- the walking bartender; the other candidates stand 1.0-2.2 m from staff: the tavern's lesson, windows
    -- 1140-1141, is that a spot by staff may be staff-only).
    delights = { kind = "club", name = "Delights Cabaret", price = 2500000, mark = "delights", iid = 343553,
        anchor = { x = -6361.2, y = 3588.4, z = 7.8 },
        counters = { { x = -6380.25, y = 3590.61, z = 8.24 }, { x = -6378.24, y = 3578.58, z = 8.60 } },
        counter_try = 6.0,
        spot = { x = -6363.7, y = 3585.9, z = 7.7 },
        out = { x = -6357.8, y = 3591.1, z = 7.6 },
        -- 0.4.12 (job 30; design: our button at a fixed spot, the manager's office, no visible safe): the centre
        -- of room_manager_office 0xC169EF32 (runs 1181-1182: REACHED there, 23 objects; where its doorway is, the check
        -- window's frames show). 0.4.11: the counter try (the sweep's first stand).
        safe = { x = -6383.7, y = 3589.4, z = 7.7 },
        stand = { x = -6383.7, y = 3589.4, z = 7.7 },
        -- the stand sweep (lib\vicelife\biz_rules.luau R.stand_list): staff = the nearest bar staff or dancer of
        -- window 1147's census (1.5 m or more where the readings allow), counters = the game's counter points,
        -- doors = the entrance door (1147's door 1) and the one beside it
        sweep = {
            shop = { x = -6379.2, y = 3584.6, z = 8.4, what = "the centre of the game's two bar counter points" },
            doors = { { x = -6361.5, y = 3587.8, z = 6.7, what = "the entrance door" },
                { x = -6361.6, y = 3589.8, z = 6.7, what = "the door beside it" } },
            stands = {
                { x = -6373.3, y = 3585.4, z = 7.7, why = "the counter try (1147: inside; staff 3.9 m, counters 8.4 m, entrance 12.0 m)" },
                { x = -6365.3, y = 3581.5, z = 7.7, why = "where customer p7 sat (1147: staff 2.2 m, counters 13.3 m, entrance 7.4 m)" },
                { x = -6363.7, y = 3585.9, z = 7.7, why = "the inside point (1147: staff 1.1 m, counters 16.3 m, entrance 2.9 m)" },
            },
        } },
    -- Shore Club, Capri: no doors listed, nobody inside in window 1147 (quiet: the real test waits less for
    -- customers and while closed); the inside point is the spot, the stand and the safe; the anchor (entity
    -- read 0: outdoors) is the outside point.
    shore_club = { kind = "club", name = "Shore Club", price = 3200000, mark = "shore", iid = 463361,
        anchor = { x = -386.1, y = 1044.6, z = 3.3 }, quiet = true,
        spot = { x = -393.6, y = 1052.1, z = 3.2 }, -- 1147: entity read 463361, room 0x78FDEC94
        safe = { x = -393.6, y = 1052.1, z = 3.2 },
        stand = { x = -393.6, y = 1052.1, z = 3.2 },
        out = { x = -386.1, y = 1044.6, z = 3.3 } },
    capri_cc = { kind = "club", name = "Capri Country Club", price = 6000000, mark = "capri", iid = 628225,
        anchor = { x = -7228.5, y = 165.6, z = 6.8 }, quiet = true,
        spot = { x = -7233.4, y = 160.4, z = 5.7 }, -- 1147: entity read 628225, room 0x8747BB64
        safe = { x = -7233.4, y = 160.4, z = 5.7 },
        stand = { x = -7233.4, y = 160.4, z = 5.7 },
        out = { x = -7228.5, y = 165.6, z = 6.8 } },
    -- Mount Hailes: window 1143, the point 5 m beyond its front door (Property's first door) away from the anchor read
    -- interior 418049 (the club is on that side; 4 m the other way fell under the map). Window 1147: grid points 1
    -- and 2 had no floor (fell to z -33), point 3 stood outdoors at the glass front door: a teleport does not
    -- reach the inside. Not driven (no spot, no outside point) until the survey's WALK-IN (walk_in: from this
    -- point outside, the player walks through Property's door `door` to `past` m beyond it) has read it inside.
    mount_hailes = { kind = "club", name = "Mount Hailes Club", price = 1900000, mark = "hailes", iid = 418049,
        anchor = { x = -1147.3, y = 5338.4, z = 35.5 },
        walk_in = { x = -1152.4, y = 5330.0, z = 34.3, door = 1, past = 6.0 } },
}
P.HAND_ORDER = { "jacobs_tavern", "lolas_cantina", "delights", "shore_club", "capri_cc", "mount_hailes" }
P.CLUBS = { "delights", "shore_club", "capri_cc", "mount_hailes" }

local F = require("vicelife/kit")
local finite, flat = F.finite, F.flat

-- A row's { x, y, z } as a point, or nil.
local function row_pt(a)
    if type(a) == "table" and finite(a[1]) and finite(a[2]) and finite(a[3]) then
        return { x = a[1], y = a[2], z = a[3] }
    end
    return nil
end

-- One generated row as a place table, or nil and why.
function P.from_row(row, K)
    if type(row) ~= "table" or type(row[1]) ~= "string" or type(row[2]) ~= "string" then
        return nil, "bad row"
    end
    if K.KINDS[row[2]] == nil then
        return nil, "kind " .. row[2] .. " unknown"
    end
    local c = { x = row[5], y = row[6], z = row[7] }
    if not (finite(c.x) and finite(c.y) and finite(c.z)) then
        return nil, "no center"
    end
    local counters = {}
    local pts = type(row[8]) == "table" and row[8] or {}
    for i = 1, #pts - 2, 3 do
        if finite(pts[i]) and finite(pts[i + 1]) and finite(pts[i + 2]) then
            counters[#counters + 1] = { x = pts[i], y = pts[i + 1], z = pts[i + 2] }
        end
    end
    local o = type(row[9]) == "table" and row[9] or {}
    local stand = row_pt(o.stand)
    return { kind = row[2], name = type(row[3]) == "string" and row[3] or row[1], price = (finite(row[4]) and row[4] > 0) and row[4] or nil,
        anchor = c, counters = counters, generated = true, unsurveyed = o.unsurveyed ~= false, batch = o.batch, type = o.type,
        gas = o.gas, points = type(o.points) == "table" and o.points or nil,
        -- 0.4.8: the survey's results (a surveyed row)
        run = finite(o.run) and o.run or nil, iid = finite(o.iid) and o.iid or nil, room = finite(o.room) and o.room or nil,
        checked = finite(o.checked) and o.checked or nil,
        stand = stand, spot = stand, seen = row_pt(o.seen), out = row_pt(o.out), till = row_pt(o.till),
        moved = type(o.moved) == "string" and o.moved or nil }
end

-- Merge generated rows (a list) into places / order; ids already there are kept. Returns added, skipped.
function P.add_rows(places, order, rows, K)
    local added, skipped = 0, 0
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local p = P.from_row(row, K)
        if p == nil or places[row[1]] ~= nil then
            skipped += 1
        else
            places[row[1]] = p
            order[#order + 1] = row[1]
            added += 1
        end
    end
    return added, skipped
end

-- The places at load: the hand entries, then every generated file's rows (files: the data tables; nil:
-- the manifest lib\vicelife\biz_data.luau). Returns places, order, notes.
function P.build(K, files)
    local places, order, notes = {}, {}, {}
    for _, id in ipairs(P.HAND_ORDER) do
        places[id] = P.HAND[id]
        order[#order + 1] = id
    end
    if files == nil then
        local ok, list = pcall(require, "vicelife/biz_data")
        files = (ok and type(list) == "table") and list or {}
        if not ok then
            notes[#notes + 1] = "the manifest biz_data did not load: " .. tostring(list)
        end
    end
    P.FILES = files
    for i, data in ipairs(files) do
        if type(data) == "table" and data.v == 1 then
            local a, s = P.add_rows(places, order, data.rows, K)
            notes[#notes + 1] = "file " .. i .. ": " .. a .. " places, " .. s .. " skipped"
        else
            notes[#notes + 1] = "file " .. i .. ": not a v1 data file"
        end
    end
    return places, order, notes
end

-- Property's data for any place id (anchor, doors, gate interiors, kind, price), read once; nil if absent.
local prop = nil
function P.property(id)
    if prop == nil then
        prop = {}
        local ok, list = pcall(require, "vicelife/property_places")
        if ok and type(list) == "table" then
            for _, p in ipairs(list) do
                if type(p) == "table" and type(p.id) == "string" then
                    prop[p.id] = p
                end
            end
        end
    end
    return prop[id]
end

-- A place is driven when its kind is active and it has the spots the features need; an unsurveyed one never
-- (0.4.6); one without a price never (0.4.8b).
function P.driven(p, K)
    local kd = p and K.KINDS[p.kind]
    if p == nil or kd == nil or not kd.active or p.unsurveyed or not finite(p.price) then
        return false
    end
    return type(p.iid) == "number" and type(p.spot) == "table" and (p.safe == nil or type(p.safe) == "table")
        and (not kd.throw_out or type(p.out) == "table")
end

-- Fills P.PLACES / P.ORDER (every place, its id and staff set) and returns the driven ids, in order.
function P.load(K, files)
    local places, order, notes = P.build(K, files)
    P.PLACES, P.ORDER, P.NOTES = places, order, notes
    local out = {}
    for _, id in ipairs(order) do
        local p = places[id]
        p.id = id
        p.staff_set = K.staff_set(p)
        if P.driven(p, K) then
            out[#out + 1] = id
        end
    end
    return out
end

function P.selftest(check, K, R)
    local places, order = {}, {}
    places.lolas_cantina = { kind = "bar" }
    local a, s = P.add_rows(places, order, {
        { "jewelry_dn_20", "jewelry", "Jewelry store (dn 20)", 600000, -682.07, -99.72, 3.33, { -682.07, -99.72, 3.33 } },
        { "deli_x", "deli", "Deli", 0, 1, 2, 3, {} },
        { "lolas_cantina", "bar", "Lola's", 0, 1, 2, 3, {} },
        { "gas_y", "gas", "Gas", 200000, 0 / 0, 2, 3, {} },
        { "gas_s", "gas", "Gas S", 200000, 1, 2, 3, { 1, 2, 3 }, { unsurveyed = false, run = 1157, checked = 1170, iid = 5, stand = { 4, 5, 6 },
            seen = { 4, 6, 6 }, till = { 1, 1, 1 }, moved = "m" } },
    }, K)
    local j, gs = places.jewelry_dn_20, places.gas_s
    check(a == 2 and s == 3 and j ~= nil and j.kind == "jewelry" and j.price == 600000 and #j.counters == 1
        and j.counters[1].x == -682.07 and order[1] == "jewelry_dn_20" and places.lolas_cantina.kind == "bar" and j.iid == nil
        and j.spot == nil and gs ~= nil and not gs.unsurveyed and gs.iid == 5 and gs.spot == gs.stand and gs.stand.z == 6
        and gs.till.x == 1 and gs.out == nil and gs.moved == "m" and gs.run == 1157 and gs.checked == 1170 and j.checked == nil,
        "generated rows: two added (one surveyed: iid, stand = spot, till, no outside point); an unknown kind, a hand id and a bad center skipped")
    local ids = {}
    for _, id in ipairs(P.ORDER or {}) do
        if P.driven(P.PLACES[id], K) then
            ids[#ids + 1] = id
        end
    end
    check(#ids == 5 and ids[1] == "jacobs_tavern" and ids[2] == "lolas_cantina" and ids[3] == "delights" and ids[4] == "shore_club"
        and ids[5] == "capri_cc" and P.PLACES.mount_hailes ~= nil and not P.driven(P.PLACES.mount_hailes, K),
        "driven: the two bars and three clubs (0.4.2); Mount Hailes declared, not driven (no inside read yet)")
    local clubs_ok = true
    for _, id in ipairs({ "delights", "shore_club", "capri_cc" }) do
        local p = P.PLACES[id]
        local sw = p.sweep and p.sweep.stands or { p.stand }
        clubs_ok = clubs_ok and p.safe ~= nil and p.stand ~= nil and #sw >= 1 and flat(p.out, p.spot) >= 5.0
        for _, st in ipairs(sw) do
            clubs_ok = clubs_ok and finite(st.x) and finite(st.y) and finite(st.z) and flat(st, p.out) >= 5.0
        end
    end
    local wi = P.PLACES.mount_hailes.walk_in
    check(clubs_ok and #P.PLACES.delights.sweep.stands == 3 and P.PLACES.delights.safe.x == -6383.7 and P.PLACES.jacobs_tavern.game_safe == true
        and P.PLACES.jacobs_tavern.safe.z == 35.25 and P.PLACES.jacobs_tavern.stand.z == 35.0 and wi ~= nil and wi.door == 1 and wi.past > 0, "the clubs: a safe, stands 5 m or more from the "
        .. "outside point, which is 5 m or more from the spot; Delights' safe in its manager's office, the tavern's by the game's own (0.4.12); "
        .. "Mount Hailes has a walk-in")
    local ok_spots = true
    for _, id in ipairs(ids) do
        local p = P.PLACES[id]
        for _, k in ipairs({ "out", "safe", "spot" }) do
            local q = p[k]
            if (q ~= nil or k ~= "safe") and (type(q) ~= "table" or not finite(q.x) or not finite(q.y) or not finite(q.z)) then
                ok_spots = false
            end
        end
        if not finite(p.iid) or not finite(p.price) then
            ok_spots = false
        end
    end
    check(ok_spots and P.PLACES.jacobs_tavern.safe ~= nil and P.PLACES.lolas_cantina.safe == nil,
        "every driven place has an interior, a price, an outside point and a spot; the tavern a safe, Lola's none (0.3.3)")
    check(R.clear_of({ { x = 0, y = 0, z = 0 } }, 4.5, 0, 0, P.COUNTER_GAP) and not R.clear_of({ { x = 0, y = 0, z = 0 } }, 3, 0, 0,
        P.COUNTER_GAP) and R.clear_of(nil, 0, 0, 0, P.COUNTER_GAP), "prompts 4 m or more from every counter point")
    -- 0.4.6 (job 16): the generated stores: of a shop kind, with counters; never driven while the shop kinds are
    -- off; every id of the data files' batches is a generated store. 0.4.8 (job 18): an unsurveyed one is never
    -- driven, not even with its kind switched on; a surveyed one has an interior and a stand (= its spot) about 4
    -- m or more from its till (3.5 m: the generator's rounding and its 1.5 m from the counter point) and is driven
    -- with its kind on when it has an outside point or its kind throws nobody out; batch W4 lists unsurveyed
    -- stores, W5 surveyed ones whose stand moved. 0.4.8b (job 20): checked not before its run; a store of a kind
    -- with no price yet (electronics) has none and is never driven; W5 only stands not yet checked; W6 (the
    -- re-check) only unsurveyed stores, stores without an outside point or not yet checked
    local gen, bad, sv, un, nop = 0, 0, 0, 0, 0
    for _, id in ipairs(P.ORDER or {}) do
        local p = P.PLACES[id]
        if p.generated then
            gen += 1
            local kd = K.KINDS[p.kind]
            local on = { KINDS = { [p.kind] = { active = true, throw_out = kd and kd.throw_out } } }
            local priced = finite(p.price) or (kd ~= nil and kd.price == nil and p.price == nil)
            nop += (kd ~= nil and kd.price == nil) and 1 or 0
            if P.driven(p, K) or not (kd and kd.shop) or #p.counters < 1 or not priced then
                bad += 1
            elseif p.unsurveyed then
                un += 1
                bad += P.driven(p, on) and 1 or 0
            else
                sv += 1
                local st = p.stand
                local ok = finite(p.iid) and st ~= nil and p.spot == st and (p.till == nil or flat(st, p.till) >= 3.5)
                    and P.driven(p, on) == (finite(p.price) and (p.out ~= nil or not (kd and kd.throw_out)))
                    and (p.checked == nil or (finite(p.run) and p.checked >= p.run))
                bad += ok and 0 or 1
            end
        end
    end
    local listed, unknown = 0, 0
    for _, f in ipairs(P.FILES or {}) do
        for name, list in pairs(type(f) == "table" and type(f.batches) == "table" and f.batches or {}) do
            for _, id in ipairs(list) do
                listed += 1
                local p = P.PLACES[id]
                unknown += (p and p.generated) and 0 or 1
                if p ~= nil and ((name == "W4" and not p.unsurveyed) or (name == "W5" and (p.unsurveyed or p.moved == nil or p.checked ~= nil))
                    or (name == "W6" and not (p.unsurveyed or p.out == nil or p.checked == nil))) then
                    bad += 1
                end
            end
        end
    end
    local on = { KINDS = { gas = { active = true, throw_out = true } } }
    local fake = { kind = "gas", iid = 1, spot = { x = 0, y = 0, z = 0 }, out = { x = 6, y = 0, z = 0 }, unsurveyed = true }
    local d_un = P.driven(fake, on)
    fake.unsurveyed = nil
    fake.price = 1
    local d_on = P.driven(fake, on)
    fake.price = nil
    check(gen >= 17 and bad == 0 and sv >= 16 and sv + un == gen and listed >= 17 and unknown == 0 and j.unsurveyed == true and not d_un
        and d_on and not P.driven(fake, on), "the generated stores (" .. gen .. ": " .. sv .. " surveyed, " .. un .. " not, " .. nop
        .. " of a kind with no price; " .. listed .. " in the batches): none driven with the shop kinds off; unsurveyed or with no price: never, "
        .. "even with the kind on; surveyed: an interior, a stand 4 m from the till, checked not before its run")
end

return P
