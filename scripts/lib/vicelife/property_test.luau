-- Vice Life Property 0.5.2: the self-test (lib\vicelife\property_test.luau). Run by
-- vicelife_property.luau on "vicelife_property:selftest" (vicelife_demo.luau sends it), inside the
-- module's test tick (it waits there; the module keeps running beside it; presses of the buy prompt
-- are ignored meanwhile). It gets the module's inner parts (I) and uses the door natives of
-- lib\vicelife\property_doors.luau.
-- Lines: "vicelife: property selftest START", "... PASS <what>" / "FAIL <what>" / "INFO <what>",
-- "... END pass=<n> fail=<n>".
--
--   1 the rules, without the game: the doorway grace and inside-by-interior decide as specified
--     (0.3: only listed interior ids count); the restore formula gives the expected (mask, values,
--     release) for Kingpin's door (layer 8 1/1), Manatee's (00101dc1/1), a door without a layer 8
--     and one the game holds unlocked through layer 8; and the layer arithmetic shows that an
--     owner's open followed by the formula leaves layer 8 as surveyed; (0.3.2) a door the game props
--     open (layer 0 01200000): not stuck, then lock + stuck, then free, then the formula's release
--     leave it unlocked and stuck by the game with layer 8 empty; (0.3.3) the give-back's ratio drive
--     decides 10 samples as specified (wait, flip once, back, open, late); (0.4.0) the gate's decision
--     (9 looks: inside / outside / suspended / owned / off / no spot / blocked / cooling) and its inside
--     test (interior and area gates, 10 spots; 0.4.1: room key 0 = outside) with its data check;
--     (0.4.3) the gate's put-back spot from the trail (4 trails) and its heading (3 cases); (0.4.4)
--     the fade failsafe's timing (5 ages, 3 tick rates, a tick without dt); (0.4.5) the door path's
--     jump rule (9 looks: settle time, inside / outside / unread, the coordinate fall-back) and its
--     inside reading (5 readings); (0.5.0) ACCESS: the data's places as the module computed them (14
--     open, 6 locked, by name (0.5.9: flip_flop a store; 0.5.10: hotel_sapphire open by its own access); open ones without
--     a gate in use, the 7 without doors with a buy spot at their anchor, the 2 gated ones with their gate), and the pure rule (6 places: by kind, own access
--     wins, unknown kind locked; 4 buy spots; 5 reach points);
--   2 SEEDED (the survey's way): a test place whose data lists the porch door (key below, placed
--     2.8 m from the player: inside the prompt's 3 m, outside the 2.5 m doorway grace). The door is
--     locked and stuck with no scan asked, nothing is learned by scan, the prompt stands at the
--     player (0.3.1: within 1 m of him) for that door; then the purchase (refund 1000 first):
--     ownership, door unlocked, map mark, total back;
--   3 SCAN (0.1's way): a test place without a list learns the door by scan, locks it, stores the
--     key and shows the prompt at the player; then the release a player inside gets: the place
--     suspended -> the door unlocks; resumed -> it locks again; (Property 0.5.6, run 1173) nothing
--     learned and the control scan sees no door within the scan radius of the start: "SKIP scan way"
--     (a save that starts away from doors), not FAIL; a door there but not learned is still FAIL;
--   4 OPEN (0.5.0): a test place of kind "bar" (open by the kind table) listing the porch door 2.8 m
--     from the player: after 3 s nothing of ours on the door (its lock and stuck as read before the
--     place came), not suspended, no scan asked; the prompt at the player for that door; refund 1000;
--     THE CONFIRM through the module's own press handler (I.press, the press gate open only for that
--     call): a first press charges nothing, the prompt reads "Confirm: buy Test Bar for $1,000", no
--     second press: after 5 s its own words again, nothing bought; then bought by two presses (the second
--     1 s after the first): recorded, map mark, total back; no longer owned: nothing of ours on the door
--     again, no mark; not enough money (its price raised above the total for a moment): said at the
--     first press, no confirm asked; then a test place of kind "club" without doors, its `buy` spot 3 m
--     from the player (its anchor 20 m off): the prompt shows for it (the buy-spot way); both removed.
--     The rules also check the confirm's press decision (8 presses: busy, ask, poor, unknown money, too
--     soon, the confirm, too late, another place's); 0.5.1: the door roles (4 roles, 5 front decisions) and
--     every listed door's role in the data ("front" or "back"); 0.5.2: the data's roles (exactly the 5
--     front doors of WANT_FRONT below, in property_places.luau and in the module's doors; every other
--     door no role or "back"; the game-held doors at open places 5 front, 12 back) and an unknown role
--     value read as back (5 values in the rule; a made-up door with role "side" in a test place 5 km
--     away: back in the module's doors, not front; the place removed again, no door native touched);
--   5 ROLES (0.5.1): the game's lock made by hand on the porch door's layer 8 (request 1, 1, 0: as the
--     game's scripts hold Kingpin's door), then a test place of kind "bar" (open) listing it with g = true,
--     l8 = 1/1 and a test-only role "front": open for all while not owned (the owner's key's write held);
--     role "back": the game's lock back by the restore formula, nothing of ours, still so 1.5 s later;
--     "front" again and open, the switch off: locked again with nothing of ours, on again: open again; the
--     place removed (the lock back with it), the hand-made lock taken away (request 0, 0, 1): the door
--     free as before. The switch is turned on again at the end in any case.
-- Every test place carries interiors = {} (no interior counts as inside for them), so the player's
-- interior at the test spot cannot release them; the seeded and scan places carry access = "locked"
-- (kind "test" is not in the kind table). The porch door is closed first when it stands open (an open
-- door with the player at it would be left open by the doorway grace). Each test place goes at the end
-- with its ownership entry and door keys; every bit is given back. 44 checks (42 before 0.5.2, 38 before 0.5.1, 26 before 0.5.0).

local TEST_KEY = "0xA6609124A31E7AE0" -- vise-validate: ignore (a door key, not a native hash)
local SEEDED_ID = "test_seeded"
local SCAN_ID = "test_porch"
local OPEN_ID = "test_open" -- 0.5.0
local SPOT_ID = "test_open_spot" -- 0.5.0
local ROLE_ID = "test_roles" -- 0.5.1
local ODD_ID = "test_odd_role" -- 0.5.2
local SEED_OFFSET = 2.8
local SPOT_OFFSET = 3.0 -- 0.5.0: the buy spot this far from the player (the prompt shows within 4 m)

-- 0.5.0: the data's places as the owner's rule wants them (Property 0.5.0)
local WANT_OPEN = { "flip_flop", "hotel_sapphire", "delights", "shore_club", "capri_cc", "jacobs_tavern", "lolas_cantina", "mount_hailes",
    "worn_out_wh", "keep_safe", "brians_marina", "steamy_studios", "kingpin_bowling", "janjaks_garage" }
local WANT_LOCKED = { "sunrise_motel", "velvet_palm", "manatee_motel", "kingfishers", -- 0.5.10: hotel_sapphire open (a public bar inside)
    "bayside_lofts", "jia_condos" }
-- 0.5.2: the front doors the door look (run 1135) chose, with their places; every other listed door is back
local WANT_FRONT = {
    ["0xAB29B2A4BD4C61E2"] = "mount_hailes", -- vise-validate: ignore (a door key: porch)
    ["0xD3937820E230AEFF"] = "mount_hailes", -- vise-validate: ignore (porch)
    ["0xA7F7549D6FB823A3"] = "mount_hailes", -- vise-validate: ignore (porch)
    ["0x4F1BDADEF908509E"] = "janjaks_garage", -- vise-validate: ignore (workshop shutter)
    ["0xD8E849DC6A4292DE"] = "janjaks_garage", -- vise-validate: ignore (workshop shutter)
}
local N_FRONT, N_BACK = 5, 12 -- the doors the game locks at open places: front, back
local ODD_KEY = "0x00000000000052A1" -- vise-validate: ignore (made up: no door has it)

local F = require("vicelife/kit")

local finite = F.finite
local num = F.num

local function where(x, y, z) return F.where(x, y, z, 1) end

return function(I)
    local VL, D = I.VL, I.D

    local function say(text)
        I.log("selftest " .. text)
    end

    local T = F.tally(say)
    local check = T.check

    local function wait_for(cond, seconds) return F.wait_for(cond, seconds, I.clock) end

    local function door_state(key)
        return "locked=" .. tostring(D.is_locked(key)) .. " stuck=" .. tostring(D.is_stuck(key))
    end

    -- The prompt's distance from the player (it stands at him), or nil.
    local function from_player(p)
        local px, py, pz = VL.world.position()
        if px == nil or p == nil then
            return nil
        end
        return math.sqrt((p.x - px) * (p.x - px) + (p.y - py) * (p.y - py) + (p.z - pz) * (p.z - pz))
    end

    local hex = F.hex8

    -- Pure arithmetic: the restore formula, and layer 8 after an assertion and the formula.
    local function formula_checks()
        local cases = { -- what, T, surveyed m, v, expected mask, values, release
            { "Kingpin open", 0x05300001, 0x1, 0x1, 0x1, 0x1, 0x05300000 },
            { "Kingpin lock+stuck", 0x200001, 0x1, 0x1, 0x1, 0x1, 0x200000 },
            { "Manatee open", 0x05300001, 0x00101dc1, 0x1, 0x00100001, 0x1, 0x05200000 },
            { "no l8 lock+stuck", 0x200001, 0, 0, 0, 0, 0x200001 },
            { "no l8 open", 0x05300001, 0, 0, 0, 0, 0x05300001 },
            { "game-unlocked l8 1/0 lock+stuck", 0x200001, 0x1, 0x0, 0x1, 0x0, 0x200000 },
            { "nothing held", 0, 0x00101dc1, 0x1, 0, 0, 0 },
        }
        local bad = {}
        for i = 1, #cases do
            local c = cases[i]
            local m, v, r = D.restore_args(c[2], c[3], c[4])
            if m ~= c[5] or v ~= c[6] or r ~= c[7] then
                bad[#bad + 1] = c[1] .. " gave " .. hex(m) .. "/" .. hex(v) .. "/" .. hex(r)
            end
        end
        local km, kv, kr = D.restore_args(0x05300001, 0x1, 0x1)
        local mm, mv, mr = D.restore_args(0x05300001, 0x00101dc1, 0x1)
        check(#bad == 0, "rules: the restore formula, " .. #cases .. " cases: "
            .. (#bad == 0 and ("Kingpin open -> request(" .. hex(km) .. ", " .. hex(kv) .. ", " .. hex(kr) .. "), Manatee open -> request("
            .. hex(mm) .. ", " .. hex(mv) .. ", " .. hex(mr) .. ")") or table.concat(bad, "; ")))

        -- layer 8 (m0, v0) -> assert (t, tv, 0) -> the formula: back to (m0, v0)?
        local function round_trip(m0, v0, t, tv)
            local m1, v1 = D.layer_after(m0, v0, t, tv, 0)
            local a, b, c = D.restore_args(t, m0, v0)
            local m2, v2 = D.layer_after(m1, v1, a, b, c)
            return m2 == m0 and v2 == bit32.band(v0, m0), hex(m1) .. "/" .. hex(v1) .. " -> " .. hex(m2) .. "/" .. hex(v2)
        end
        local ok1, t1 = round_trip(0x1, 0x1, 0x05300001, 0)
        local ok2, t2 = round_trip(0x00101dc1, 0x1, 0x05300001, 0)
        local ok3, t3 = round_trip(0, 0, 0x200001, 0x200001)
        -- Manatee's merged flags with layer 8 restored: L0 01070000 under 00101dc1/1 -> 01070001 (the survey's)
        local merged = bit32.bor(bit32.band(0x01070000, bit32.bnot(0x00101dc1)), bit32.band(0x1, 0x00101dc1))
        check(ok1 and ok2 and ok3 and merged == 0x01070001, "rules: layer 8 back as surveyed after an assertion and the"
            .. " formula: Kingpin " .. t1 .. ", Manatee " .. t2 .. ", empty layer with lock+stuck " .. t3
            .. "; Manatee merged " .. hex(merged))

        -- 0.3.2: a door the game props open (Jacob's Tavern: layer 0 01200000 = stuck, unlocked; no layer 8)
        local L0 = 0x01200000
        local lm, lv = 0, 0
        local function after(req)
            lm, lv = D.layer_after(lm, lv, req[1], req[2], req[3])
            local f = D.merge(L0, lm, lv)
            return bit32.band(f, 0x1) ~= 0, bit32.band(f, 0x200000) ~= 0, f
        end
        local l1, s1, f1 = after(D.UNSTICK)
        local l2, s2, f2 = after(D.LOCK_STUCK)
        local l3, s3, f3 = after(D.FREE)
        local rel = { D.restore_args(bit32.bor(D.UNSTICK[1], D.LOCK_STUCK[1], D.FREE[1]), 0, 0) }
        local l4, s4, f4 = after(rel)
        check(not l1 and not s1 and l2 and s2 and not l3 and not s3 and not l4 and s4 and f4 == L0 and lm == 0 and lv == 0,
            "rules: a door the game props open (L0 " .. hex(L0) .. "): not stuck -> " .. hex(f1) .. ", lock+stuck -> " .. hex(f2)
            .. ", free -> " .. hex(f3) .. ", the formula (" .. hex(rel[1]) .. ", " .. hex(rel[2]) .. ", " .. hex(rel[3]) .. ") -> "
            .. hex(f4) .. ", layer 8 " .. hex(lm) .. "/" .. hex(lv))

        -- 0.3.3: the give-back's ratio drive, one sample: { first, e, r, prev, flipped, expected }
        local steps = {
            { 1.0, 0.75, -0.8, -0.4, false, "wait" }, -- the other way, but before 1.0 s
            { 1.0, 1.0, -0.8, -0.6, false, "flip" }, -- the other way beyond 0.5 (run 1116)
            { 1.0, 1.25, -0.3, -0.1, false, "flip" }, -- heading away
            { 1.0, 1.0, 0.3, 0.1, false, "wait" }, -- coming
            { 1.0, 1.5, -0.9, -0.7, true, "wait" }, -- flipped once already
            { 1.0, 2.0, 0.95, 0.6, true, "back" }, -- within 0.1
            { -0.8, 1.0, 0.7, 0.4, false, "flip" }, -- a negative first ratio, the door at +0.7
            { 1.0, 3.0, -1.0, -1.0, true, "open" }, -- 3 s over, open the other way: done, not an error
            { 1.0, 3.0, 0.4, 0.4, true, "late" }, -- 3 s over, neither
            { 1.0, 0.25, nil, nil, false, "wait" }, -- no reading
        }
        local wrong = {}
        for i = 1, #steps do
            local c = steps[i]
            local got = D.return_step(c[1], c[2], c[3], c[4], c[5])
            if got ~= c[6] then
                wrong[#wrong + 1] = "#" .. i .. " " .. tostring(got) .. " (not " .. c[6] .. ")"
            end
        end
        check(#wrong == 0, "rules: the give-back's ratio drive, " .. #steps .. " samples: "
            .. (#wrong == 0 and "wait before 1 s, flip the other way (|r| > 0.5) or heading away, once; back within 0.1; at 3 s"
            .. " open (|r| >= 0.9) or late" or table.concat(wrong, "; ")))
    end

    -- 0.4.0: the gate's pure parts (lib\vicelife\property_gate.luau): its decision and its inside test
    local function gate_checks()
        local G = I.G
        local looks = { -- owned, on, suspended, inside, blocked, spot, cooling, expected
            { false, true, false, true, false, true, false, "bounce" }, -- inside, a spot: put back
            { false, true, false, false, false, true, false, "outside" }, -- outside: remember
            { false, true, true, true, false, true, false, "suspended" }, -- suspended inside: nothing
            { false, true, true, false, false, false, false, "leaving" }, -- suspended outside: on again after 1 s
            { true, true, false, true, false, true, false, "idle" }, -- owned: no gate
            { false, false, false, true, false, true, false, "idle" }, -- switched off
            { false, true, false, true, false, false, false, "no_spot" }, -- inside, nothing remembered: not moved
            { false, true, false, true, true, true, false, "blocked" }, -- a test or a purchase: not moved
            { false, true, false, true, false, true, true, "cooling" }, -- just moved
        }
        local bad = {}
        for i = 1, #looks do
            local c = looks[i]
            local got = G.decide({ owned = c[1], on = c[2], suspended = c[3], inside = c[4], blocked = c[5], spot = c[6],
                cooling = c[7] })
            if got ~= c[8] then
                bad[#bad + 1] = "#" .. i .. " " .. tostring(got) .. " (not " .. c[8] .. ")"
            end
        end
        check(#bad == 0, "rules: the gate's decision, " .. #looks .. " looks: " .. (#bad == 0
            and "inside -> put back; outside -> remember; suspended -> nothing, on again outside; owned / off -> idle;"
            .. " no spot, a test or a purchase -> not moved" or table.concat(bad, "; ")))

        -- the inside test: an interior gate (ids 100, 200; zone 25 m: counts within 65 m) and an area gate
        local gi = G.parse({ interiors = { 100, 200 } })
        local ga = G.parse({ radius = 20, height = 6 })
        local none = G.parse({})
        local spots = { -- gate, x, y, z, interior, room key (nil: not read), expected (anchor 0, 0, 10)
            { gi, 5, 0, 10, 100, nil, true }, -- a listed interior near the anchor
            { gi, 5, 0, 10, 300, nil, false }, -- another interior
            { gi, 5, 0, 10, 0, nil, false }, -- outside (interior 0)
            { gi, 70, 0, 10, 200, nil, false }, -- a listed interior beyond the zone + 40 m
            { gi, 5, 0, 10, nil, nil, nil }, -- no reading: no answer
            { gi, 5, 0, 10, 100, 77, true }, -- 0.4.1: a listed interior, in a room
            { gi, 5, 0, 10, 100, 0, false }, -- 0.4.1: a listed interior, in no room (its street)
            { ga, 15, 10, 12, nil, nil, true }, -- 18 m flat, 2 m up
            { ga, 15, 15, 10, nil, nil, false }, -- 21 m flat
            { ga, 5, 0, 17, nil, nil, false }, -- 7 m up
        }
        local wrong = {}
        for i = 1, #spots do
            local c = spots[i]
            local got = c[1] and G.inside_of(c[1], 0, 0, 10, 25, c[2], c[3], c[4], c[5], c[6])
            if got ~= c[7] then
                wrong[#wrong + 1] = "#" .. i .. " " .. tostring(got)
            end
        end
        check(gi ~= nil and ga ~= nil and none == nil and #wrong == 0, "rules: the gate's inside test, " .. #spots
            .. " spots and the data check: " .. (#wrong == 0 and ("interior gate (" .. tostring(gi and gi.text) .. "), area gate ("
            .. tostring(ga and ga.text) .. "), a gate without either left out: " .. tostring(none == nil))
            or table.concat(wrong, "; ")))

        -- 0.4.3: the put-back spot (G.pick: the newest outside sample 2 m or more from the entry point, else
        -- the farthest) and the heading (G.face: the way he came in; under 0.5 m: away from the anchor)
        local function trail(...)
            local t, pts = {}, { ... }
            for i = 1, #pts, 2 do
                t[#t + 1] = { x = pts[i], y = pts[i + 1], z = 0, n = #t + 1 }
            end
            return t
        end
        local picks = { -- trail (oldest first; entry point 0, 0), expected sample (nil: none), expected farthest
            { trail(0, -6, 0, -4, 0, -2.5, 0, -1), 3, false }, -- walked in: the newest 2 m or more away
            { trail(0, -1.5, 0, -1, 0, -0.5), 1, true }, -- crept in: none 2 m away: the farthest
            { trail(0.5, 28.8, 0.5, 28.8, 0.5, 28.8), 3, false }, -- the gate test's hop: the newest (its outside spot)
            { trail(), nil, nil }, -- nothing remembered
        }
        local bad_put = {}
        for i = 1, #picks do
            local c = picks[i]
            local s, _, far = G.pick(c[1], 0, 0)
            local n = s and s.n
            if n ~= c[2] or (s ~= nil and far ~= c[3]) then
                bad_put[#bad_put + 1] = "trail #" .. i .. " " .. tostring(n) .. "/" .. tostring(far)
            end
        end
        local faces = { -- entry x, y; spot x, y; anchor x, y; expected forward (-sin h, cos h) x, y; how
            { 0, 0, 0, -3, 0, 10, 0, -1, "way in" }, -- came in going +y: faces -y, out again
            { 0, 0, 3, 3, 0, -20, 0.70710678, 0.70710678, "way in" }, -- a diagonal
            { 0, 0, 0.3, 0, 10, 0, -1, 0, "anchor" }, -- 0.3 m apart: away from the anchor
        }
        for i = 1, #faces do
            local c = faces[i]
            local h, how = G.face(c[1], c[2], { x = c[3], y = c[4] }, c[5], c[6])
            if how ~= c[9] or math.abs(-math.sin(h) - c[7]) > 1e-4 or math.abs(math.cos(h) - c[8]) > 1e-4 then
                bad_put[#bad_put + 1] = "heading #" .. i .. " " .. string.format("%.2f", h) .. " " .. tostring(how)
            end
        end
        check(#bad_put == 0, "rules: the gate's put-back spot and heading, " .. #picks .. " trails and " .. #faces .. " headings: "
            .. (#bad_put == 0 and "the newest sample 2 m or more from the entry point, else the farthest; facing the way he"
            .. " came in, under 0.5 m away from the anchor" or table.concat(bad_put, "; ")))

        -- 0.4.4: the fade failsafe's timing (G.failsafe_due / G.failsafe_age): due at 2.0 s and not before;
        -- at 60, 30 and 10 ticks a second it fires between 2.0 and 2.5 s; a tick without a usable dt counts
        -- 0.05 s (40 or 41 ticks)
        local bad_fs = {}
        local ages = { { nil, false }, { 0, false }, { 1.99, false }, { 2.0, true }, { 3.0, true } }
        for i = 1, #ages do
            if G.failsafe_due(ages[i][1]) ~= ages[i][2] then
                bad_fs[#bad_fs + 1] = "age #" .. i
            end
        end
        local rates = { 1 / 60, 1 / 30, 0.1 }
        for i = 1, #rates do
            local age, real, ticks = 0.0, 0.0, 0
            while not G.failsafe_due(age) and ticks < 1000 do
                age = G.failsafe_age(age, rates[i])
                real = real + rates[i]
                ticks = ticks + 1
            end
            if real < 2.0 - 1e-9 or real > 2.5 then
                bad_fs[#bad_fs + 1] = "rate #" .. i .. " fired at " .. string.format("%.2f", real) .. " s"
            end
        end
        local nd_age, nd_ticks = 0.0, 0
        while not G.failsafe_due(nd_age) and nd_ticks < 1000 do
            nd_age = G.failsafe_age(nd_age, nil)
            nd_ticks = nd_ticks + 1
        end
        if nd_ticks < 40 or nd_ticks > 41 then
            bad_fs[#bad_fs + 1] = "no dt: " .. nd_ticks .. " ticks"
        end
        check(#bad_fs == 0, "rules: the gate's fade failsafe, " .. #ages .. " ages and " .. #rates .. " tick rates: "
            .. (#bad_fs == 0 and ("due at " .. G.FADE_FAILSAFE .. " s, not before; fires by 2.5 s at 60, 30 and 10 ticks a"
            .. " second; a tick without dt counts 0.05 s (" .. nd_ticks .. " ticks)") or table.concat(bad_fs, "; ")))

        -- 0.4.5: the door path's jump rule (I.landing_decide / I.building_inside): nothing decided before
        -- the settle time; then inside -> suspend, outside -> lock; unread -> wait, suspend at the watch end;
        -- "coords": a 0 waits until the watch end (the old rule's way), then locks
        local S, W = I.LANDING_SETTLE, I.LANDING_WATCH
        local jumps = { -- waited, inside, by, expected
            { 1.0, true, "entity", "wait" }, -- inside, too early
            { S - 0.1, false, "entity", "wait" }, -- outside, too early
            { S, true, "entity", "suspend" },
            { S, false, "entity", "lock" },
            { S, nil, "entity", "wait" }, -- not read yet
            { W, nil, "entity", "suspend" }, -- never read
            { S, false, "coords", "wait" },
            { W, false, "coords", "lock" },
            { S + 1.0, true, "coords", "suspend" },
        }
        local bad_j = {}
        for i = 1, #jumps do
            local c = jumps[i]
            local got = I.landing_decide(c[1], c[2], c[3])
            if got ~= c[4] then
                bad_j[#bad_j + 1] = "#" .. i .. " " .. tostring(got) .. " (not " .. c[4] .. ")"
            end
        end
        local reads = { -- ped interior, room key, expected (run 1121's readings first)
            { 482817, 1331891362, true }, -- Jacob's Tavern inside
            { 0, 0, false }, -- outdoors
            { 508929, 0, false }, -- an interior's id, no room: its yard
            { 508929, nil, true }, -- room key not readable: the interior alone
            { nil, 5, nil }, -- not read
        }
        for i = 1, #reads do
            local c = reads[i]
            if I.building_inside(c[1], c[2]) ~= c[3] then
                bad_j[#bad_j + 1] = "reading #" .. i .. " " .. tostring(I.building_inside(c[1], c[2]))
            end
        end
        check(S == G.SETTLE and #bad_j == 0, "rules: the door path's jump rule, " .. #jumps .. " looks and " .. #reads
            .. " readings: " .. (#bad_j == 0 and ("nothing before " .. S .. " s; inside -> suspend, outside -> lock,"
            .. " unread -> suspend at " .. W .. " s; coords: 0 waits to " .. W .. " s; inside = ped interior, room key"
            .. " not 0") or table.concat(bad_j, "; ")))
    end

    -- 0.5.0: access (lib\vicelife\property_access.luau): the data's places as the module computed them,
    -- then the pure rule
    local function access_checks()
        local A = I.A
        local want = {}
        for i = 1, #WANT_OPEN do
            want[WANT_OPEN[i]] = "open"
        end
        for i = 1, #WANT_LOCKED do
            want[WANT_LOCKED[i]] = "locked"
        end
        local bad, open_ids, locked_ids, n_spot, n_gate = {}, {}, {}, 0, 0
        local all = I.places()
        for i = 1, #all do
            local p = all[i]
            if p.enabled and string.sub(p.id, 1, 5) ~= "test_" then
                local got = p.access_data
                if got == "open" then
                    open_ids[#open_ids + 1] = p.id
                else
                    locked_ids[#locked_ids + 1] = p.id
                end
                if want[p.id] ~= got or p.access ~= got or p.open ~= (got == "open") then
                    bad[#bad + 1] = p.id .. " " .. tostring(got) .. "/" .. tostring(p.access) .. " (not " .. tostring(want[p.id]) .. ")"
                end
                if p.open and p.gate ~= nil then
                    bad[#bad + 1] = p.id .. " open with a gate in use"
                end
                for key in pairs(p.door_pos) do
                    local role = (D.info[key] or {}).role
                    if role ~= "front" and role ~= "back" then
                        bad[#bad + 1] = p.id .. " door " .. key .. " role " .. tostring(role) -- 0.5.1
                    end
                end
                if next(p.door_pos) == nil then
                    if p.open then
                        local b = p.buy
                        if b == nil or b.from ~= "anchor" or b.x ~= p.x or b.y ~= p.y or b.z ~= p.z then
                            bad[#bad + 1] = p.id .. " no buy spot at its anchor"
                        else
                            n_spot = n_spot + 1
                        end
                    elseif p.gate ~= nil and p.buy == nil then
                        n_gate = n_gate + 1
                    else
                        bad[#bad + 1] = p.id .. " locked without doors: gate " .. tostring(p.gate ~= nil) .. ", buy " .. tostring(p.buy ~= nil)
                    end
                end
            end
        end
        say("INFO access: open (" .. #open_ids .. "): " .. table.concat(open_ids, " "))
        say("INFO access: locked (" .. #locked_ids .. "): " .. table.concat(locked_ids, " "))
        check(#bad == 0 and #open_ids == #WANT_OPEN and #locked_ids == #WANT_LOCKED and n_spot == 7 and n_gate == 2, -- 0.5.9: flip_flop a store; 0.5.10: hotel_sapphire open (each its buy spot at the anchor)
            "rules: access of the data's places: " .. #open_ids .. " open, " .. #locked_ids .. " locked; without doors: " .. n_spot
            .. " open with a buy spot at the anchor, " .. n_gate .. " locked by their gate" .. (#bad > 0 and ("; WRONG: "
            .. table.concat(bad, "; ")) or "; as the owner's rule wants"))

        local K = I.KINDS
        local wrong = {}
        local cases = { -- source, expected access, a reason expected
            { { kind = "bar" }, "open", false },
            { { kind = "motel" }, "locked", false },
            { { kind = "bar", access = "locked" }, "locked", false }, -- its own access wins
            { { kind = "home", access = "open" }, "open", false },
            { { kind = "spaceport" }, "locked", true }, -- an unknown kind: locked, said
            { { kind = "club", access = "maybe" }, "open", true }, -- a bad access: left out, said; the kind's
        }
        for i = 1, #cases do
            local c = cases[i]
            local got, why = A.of(c[1], K)
            if got ~= c[2] or (why ~= nil) ~= c[3] then
                wrong[#wrong + 1] = "case #" .. i .. " " .. tostring(got) .. " (" .. tostring(why) .. ")"
            end
        end
        local spots = { -- source, expected x, from, a reason expected
            { { x = 1, y = 2, z = 3 }, 1, "anchor", false },
            { { x = 1, y = 2, z = 3, buy = { 4, 5, 6 } }, 4, "buy", false },
            { { x = 1, y = 2, z = 3, buy = { x = 7, y = 8, z = 9 } }, 7, "buy", false },
            { { x = 1, y = 2, z = 3, buy = { 4, 5 } }, 1, "anchor", true },
        }
        for i = 1, #spots do
            local c = spots[i]
            local s, why = A.spot(c[1])
            if s.x ~= c[2] or s.from ~= c[3] or (why ~= nil) ~= c[4] then
                wrong[#wrong + 1] = "spot #" .. i .. " " .. tostring(s.x) .. " " .. tostring(s.from)
            end
        end
        local o = { x = 0, y = 0, z = 0 }
        local reach = { { 3.9, 0, 0, true }, { 4.1, 0, 0, false }, { 2, 2, 3.9, true }, { 3, 3, 0, false }, { 0, 0, -4.1, false } }
        for i = 1, #reach do
            local c = reach[i]
            if A.reach(o, c[1], c[2], c[3], A.BUY_NEAR) ~= c[4] then
                wrong[#wrong + 1] = "reach #" .. i
            end
        end
        -- the confirm's press decision (I.R.press): confirm, place, now, total, busy -> expected
        local P, Q = { price = 1000 }, { price = 1000 }
        local W, GAP = I.BUY_CONFIRM_S, I.CONFIRM_GAP
        local presses = {
            { nil, P, 10, 5000, true, "busy" }, -- a payment in flight
            { nil, P, 10, 5000, false, "ask" }, -- the first press
            { nil, P, 10, 999, false, "poor" }, -- not enough money: said at the first press
            { nil, P, 10, nil, false, "ask" }, -- money not known: the charge will tell
            { { place = P, t = 10 - GAP / 2 }, P, 10, 5000, false, "bounce" }, -- too soon after the first
            { { place = P, t = 8 }, P, 10, 5000, false, "buy" }, -- the confirm
            { { place = P, t = 10 - W - 1 }, P, 10, 5000, false, "ask" }, -- too late: a first press again
            { { place = Q, t = 9 }, P, 10, 5000, false, "ask" }, -- another place's confirm
        }
        for i = 1, #presses do
            local c = presses[i]
            local got = I.R.press(c[1], c[2], c[3], c[4], c[5], W, GAP)
            if got ~= c[6] then
                wrong[#wrong + 1] = "press #" .. i .. " " .. tostring(got) .. " (not " .. c[6] .. ")"
            end
        end
        -- 0.5.1: the door roles and the front decision (place open, its door's info, the master switch)
        local roles = { { nil, "back", false }, { "front", "front", false }, { "back", "back", false }, { "side", "back", true } }
        for i = 1, #roles do
            local c = roles[i]
            local got, why = A.role(c[1])
            if got ~= c[2] or (why ~= nil) ~= c[3] then
                wrong[#wrong + 1] = "role #" .. i .. " " .. tostring(got)
            end
        end
        local fronts = { { true, "front", false, true }, { true, "back", false, false }, { false, "front", false, false },
            { true, "back", true, true }, { true, nil, false, false } }
        for i = 1, #fronts do
            local c = fronts[i]
            if A.front({ open = c[1] }, c[2] and { role = c[2] } or nil, c[3]) ~= c[4] then
                wrong[#wrong + 1] = "front #" .. i
            end
        end
        local f, b = A.game_doors(all, D.info, I.OPEN_UNLOCKS_GAME_DOORS)
        check(K ~= nil and #wrong == 0 and A.BUY_NEAR == 4.0 and W == 5, "rules: access, " .. #cases .. " places, " .. #spots
            .. " buy spots, " .. #reach .. " reach points, " .. #presses .. " presses, " .. #roles .. " roles, " .. #fronts
            .. " front decisions: " .. (#wrong == 0 and ("by kind, its own access wins, unknown / bad said; buy spot = its buy,"
            .. " else the anchor, within " .. A.BUY_NEAR .. " m; the confirm within " .. W .. " s, " .. GAP .. " s or more after"
            .. " the first press; no role = back; game-held doors at open places: " .. f .. " front, " .. b .. " back")
            or table.concat(wrong, "; ")))
    end

    -- 0.5.2: the data's roles: property_places.luau as written and the module's doors (D.info) give the
    -- front role to exactly the doors of WANT_FRONT; then an unknown role value is read as back
    local function roles_data_checks(x, y, z)
        local A = I.A
        local data = require("vicelife/property_places")
        local bad, seen, n_data, n_listed, n_info = {}, {}, 0, 0, 0
        for i = 1, #data do
            local p = data[i]
            local doors = type(p) == "table" and type(p.doors) == "table" and p.doors or {}
            for j = 1, #doors do
                local d = doors[j]
                local k = type(d) == "table" and d.k or nil
                n_listed = n_listed + 1
                if k ~= nil and WANT_FRONT[k] ~= nil then
                    if d.role == "front" and p.id == WANT_FRONT[k] and not seen[k] then
                        seen[k] = true
                        n_data = n_data + 1
                    else
                        bad[#bad + 1] = "data " .. tostring(p.id) .. " " .. k .. " role " .. tostring(d.role)
                    end
                elseif type(d) == "table" and d.role ~= nil and d.role ~= "back" then
                    bad[#bad + 1] = "data " .. tostring(p.id) .. " " .. tostring(k) .. " role " .. tostring(d.role)
                end
            end
        end
        for k, info in pairs(D.info) do
            if string.sub(tostring(info.place), 1, 5) ~= "test_" then
                local want = WANT_FRONT[k] ~= nil and "front" or "back"
                if info.role ~= want then
                    bad[#bad + 1] = "module " .. tostring(info.place) .. " " .. k .. " role " .. tostring(info.role)
                elseif want == "front" then
                    n_info = n_info + 1
                end
            end
        end
        local f, b = A.game_doors(I.places(), D.info, false)
        check(#bad == 0 and n_data == N_FRONT and n_info == N_FRONT and f == N_FRONT and b == N_BACK, "rules: roles in the"
            .. " data (0.5.2): front " .. n_data .. " in the data, " .. n_info .. " in the module, of " .. n_listed .. " listed"
            .. " doors; game-held at open places " .. f .. " front, " .. b .. " back" .. (#bad > 0 and ("; WRONG: "
            .. table.concat(bad, "; ")) or " (Mount Hailes 3, Janjak's 2; every other door back)"))

        local odd = { "side", "FRONT", "front ", 1, true }
        local wrong = {}
        for i = 1, #odd do
            local r, why = A.role(odd[i])
            if r ~= "back" or why == nil or A.front({ open = true }, { role = r }, false) then
                wrong[#wrong + 1] = "value #" .. i .. " " .. tostring(r)
            end
        end
        local fx, fy = x + 5000, y + 5000 -- far from the player: the module looks at no door of it
        local far = I.add_place({ id = ODD_ID, name = "Test Odd Role", price = 1000, x = fx, y = fy, z = z, radius = 15,
            kind = "bar", enabled = true, interiors = {}, doors = { { k = ODD_KEY, x = fx, y = fy, z = z, g = true, role = "side" } } })
        local got = (D.info[ODD_KEY] or {}).role
        local front = I.front(far, ODD_KEY)
        I.remove_place(ODD_ID)
        check(#wrong == 0 and far.open and got == "back" and not front and D.info[ODD_KEY] == nil and I.by_id(ODD_ID) == nil,
            "rules: an unknown role is back: " .. #odd .. " values in the rule (said, never front); a door with role side in a"
            .. " test place's data: role " .. tostring(got) .. " in the module, front " .. tostring(front) .. "; place removed"
            .. (#wrong > 0 and ("; WRONG: " .. table.concat(wrong, "; ")) or ""))
    end

    local function close_test_door(label)
        local r = D.ratio(TEST_KEY)
        if r ~= nil and math.abs(r) > 0.05 then
            D.close(TEST_KEY)
            local closed = wait_for(function() return D.is_closed(TEST_KEY) == true end, 3)
            say("INFO the test door stood open (ratio " .. string.format("%.2f", r) .. ") " .. label .. "; closed now: "
                .. tostring(closed))
        end
    end

    local function scan_text(r, req)
        req = req or {}
        local asked = "asked at " .. where(req.x, req.y, req.z) .. " r " .. num(req.r) .. " (" .. tostring(req.place)
            .. (req.in_zone and ", in its zone" or ", NOT in its zone") .. ")"
        if type(r) ~= "table" then
            return asked .. " -> no answer table"
        end
        if not r.ok then
            return asked .. " -> " .. tostring(r.code) .. " " .. tostring(r.detail or "")
        end
        local n_doors = type(r.doors) == "table" and #r.doors or 0
        return asked .. " -> returned " .. num(r.returned) .. ", size " .. num(r.size) .. ", items " .. num(r.items)
            .. ", things " .. num(r.things) .. " (first tick " .. num(r.first_tick) .. "), objects " .. num(r.objects)
            .. ", doors " .. n_doors .. ", " .. num(r.ticks) .. " ticks"
    end

    -- Spike 3's scan (run 1107), run here in one go, as a control when the core's scan finds nothing.
    local function control_scan(x, y, z)
        local okc, set = D.call("ITEMSETS::CREATE_ITEMSET", "b->u64", true)
        if not okc or type(set) ~= "string" or string.match(set, "^0[xX]0*$") then
            return "CREATE_ITEMSET gave " .. tostring(set), nil
        end
        local text, ndoors = nil, nil -- 0.5.6: the doors it saw (nil: the fill failed)
        D.call("ITEMSETS::_CLEAR_ITEMSET", "u64->", set)
        local okn, returned = D.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", x, y, z, I.SCAN_RADIUS, set, 3)
        local oks, size = D.call("ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
        if not okn or not oks or not finite(size) then
            text = "the fill failed: " .. tostring(returned) .. " / " .. tostring(size)
        else
            local things, objects = 0, 0
            local keys = {}
            local count = math.max(0, math.min(size, 96))
            for i = 0, count - 1 do
                local oki, item = D.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, set)
                if oki and type(item) == "string" and not string.match(item, "^0[xX]0*$") then
                    local oke, ent = D.call("MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
                    if oke and vise.native.handle_valid(ent) then
                        things = things + 1
                        local oko, is_object = D.call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
                        if oko and is_object == true then
                            objects = objects + 1
                            local okd, is_door = D.call("OBJECT::_IS_PROP_A_DOOR", "h->b", ent)
                            if okd and is_door == true then
                                local okg, door = D.call("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", ent)
                                if okg and type(door) == "string" then
                                    keys[#keys + 1] = door
                                end
                            end
                        end
                    end
                end
                if D.halted then
                    break
                end
            end
            text = "returned " .. num(returned) .. ", size " .. num(size) .. ", things " .. things .. ", objects " .. objects
                .. ", doors " .. #keys .. (#keys > 0 and (": " .. table.concat(keys, " ")) or "")
            if not D.halted then
                ndoors = #keys
            end
        end
        D.call("ITEMSETS::DESTROY_ITEMSET", "u64->", set)
        return text, ndoors
    end

    local function purchase_part(place, start_total)
        local r1 = nil
        VL.refund(1000, "property selftest", function(r)
            r1 = r
        end)
        wait_for(function() return r1 ~= nil end, 30)
        check(r1 ~= nil and r1.ok == true, "refund 1000: " .. tostring(r1 and r1.code) .. " (total " .. num(r1 and r1.total) .. ")")

        local result = nil
        local began, why = I.purchase(place, function(ok, code)
            result = { ok = ok, code = code }
        end, "self-test")
        if not began then
            result = { ok = false, code = why }
        end
        wait_for(function() return result ~= nil end, 45)
        check(result ~= nil and result.ok == true, "seeded: purchase: " .. tostring(result and result.code))

        local rec, rcode = VL.own.get(I.NS_OWNED, place.id)
        check(type(rec) == "table" and rec.p == 1000, "seeded: ownership recorded: "
            .. (type(rec) == "table" and ("p=" .. tostring(rec.p)) or tostring(rcode)))
        local open = wait_for(function() return D.is_locked(TEST_KEY) == false and D.is_stuck(TEST_KEY) == false end, 3)
        check(open, "seeded: door after the purchase: " .. door_state(TEST_KEY))
        local marked = wait_for(function() return VL.map.state(place.id) == "shown" end, 3)
        check(marked, "seeded: map mark: " .. tostring(VL.map.state(place.id)))
        local b1 = VL.balance()
        check(b1 ~= nil and finite(start_total) and b1.total == start_total, "seeded: total back where it started: "
            .. num(b1 and b1.total) .. " (started at " .. num(start_total) .. ")")
    end

    local function seeded_part(x, y, z, start_total)
        close_test_door("before the seeded part")
        local sx, sy, sz = x + SEED_OFFSET, y, z
        local scans0 = I.scans_asked()
        local place = I.add_place({ id = SEEDED_ID, name = "Test Porch", price = 1000, x = x, y = y, z = z, radius = 15,
            kind = "test", access = "locked", enabled = true, interiors = {}, doors = { { k = TEST_KEY, x = sx, y = sy, z = sz } } })
        say("INFO seeded test place: door " .. TEST_KEY .. " listed at " .. where(sx, sy, sz) .. " (" .. num(SEED_OFFSET)
            .. " m from the player), adopt " .. tostring(place.adopt))

        local locked = wait_for(function()
            return D.is_locked(TEST_KEY) == true and D.is_stuck(TEST_KEY) == true
        end, 10)
        check(locked, "seeded: the listed door is locked and stuck without a scan: " .. door_state(TEST_KEY)
            .. " (suspended " .. tostring(place.suspended) .. ", inside " .. tostring(place.inside) .. ")")

        -- 0.3.1: the prompt stands at the PLAYER (within the 1 m it follows him by) for the listed door
        local expected = I.prompt_text(place)
        local shown = wait_for(function()
            local p = I.prompt()
            local d = from_player(p)
            return p ~= nil and p.place == place and p.key == TEST_KEY and p.text == expected and d ~= nil
                and d <= I.PROMPT_FOLLOW and VL.prompt.state(I.PROMPT_ID) == "shown"
        end, 5)
        local p = I.prompt()
        check(shown, "seeded: the prompt stands at the player for the listed door: \"" .. tostring(p and p.text) .. "\" at "
            .. (p ~= nil and where(p.x, p.y, p.z) or "none") .. " (" .. num(from_player(p)) .. " m from the player), door "
            .. tostring(p and p.key) .. " " .. num(SEED_OFFSET) .. " m off, state " .. tostring(VL.prompt.state(I.PROMPT_ID)))

        vise.wait(1500) -- more door passes and position reads
        local stored = VL.own.get(I.NS_DOORS, SEEDED_ID)
        local scans = I.scans_asked() - scans0
        check(#place.doors == 1 and stored == nil and scans == 0, "seeded: nothing learned by scan: " .. num(#place.doors)
            .. " door, store entry " .. tostring(stored) .. ", " .. num(scans) .. " scans asked")

        purchase_part(place, start_total)
        vise.wait(2500) -- the purchase toast goes out 2 s after the charge (core 0.2.3)
        I.remove_place(SEEDED_ID)
        check(I.by_id(SEEDED_ID) == nil and VL.own.get(I.NS_OWNED, SEEDED_ID) == nil
            and VL.own.get(I.NS_DOORS, SEEDED_ID) == nil, "seeded: test place, ownership and door keys removed")
    end

    local function scan_part(x, y, z)
        close_test_door("before the scan part")
        local logged = 0
        I.set_scan_watch(function(r, req)
            if logged < 3 then
                logged = logged + 1
                say("scan " .. logged .. ": " .. scan_text(r, req))
            end
        end)
        local place = I.add_place({ id = SCAN_ID, name = "Test Porch", price = 1000, x = x, y = y, z = z, radius = 15,
            kind = "test", access = "locked", enabled = true, interiors = {} })
        local door = nil
        local found = wait_for(function()
            for i = 1, #place.doors do
                local key = place.doors[i]
                if D.is_locked(key) == true and D.is_stuck(key) == true then
                    door = key
                    return true
                end
            end
            return false
        end, 30)
        local ctl, ndoors = nil, nil
        if not found then
            ctl, ndoors = control_scan(x, y, z)
            say("INFO control scan (spike 3's calls, at the test spot): " .. ctl)
        end
        if not found and ndoors == 0 then -- 0.5.6 (run 1173): no door to learn here: not a failure of the scan way
            say("SKIP scan way: no door within " .. num(I.SCAN_RADIUS) .. " m of the start (the control scan at "
                .. where(x, y, z) .. ": " .. ctl .. ")")
        else
            check(found, "scan way: a door learned by scan, locked and stuck: " .. tostring(door) .. " (" .. num(#place.doors)
                .. " doors learned)")
            local stored = VL.own.get(I.NS_DOORS, SCAN_ID)
            check(door ~= nil and type(stored) == "string" and string.find(stored, string.sub(door, 3), 1, true) ~= nil,
                "scan way: the learned key is in the store: " .. tostring(stored))
            local shown = wait_for(function()
                local p = I.prompt()
                return p ~= nil and p.place == place and p.key == nil and VL.prompt.state(I.PROMPT_ID) == "shown"
            end, 5)
            check(shown, "scan way: the prompt stands at the player while a scan sees the door (state "
                .. tostring(VL.prompt.state(I.PROMPT_ID)) .. ")")
        end

        if door ~= nil then
            I.suspend(place, "self-test: as if the player had arrived by a jump")
            local open = wait_for(function() return D.is_locked(door) == false and D.is_stuck(door) == false end, 3)
            check(open, "release: a suspended place gives its door back: " .. door_state(door))
            I.resume(place, "self-test: as if the player had left")
            local relocked = wait_for(function() return D.is_locked(door) == true and D.is_stuck(door) == true end, 4)
            check(relocked, "release: resumed, the door is locked and stuck again: " .. door_state(door))
        end
        I.set_scan_watch(nil)
        I.remove_place(SCAN_ID)
        check(I.by_id(SCAN_ID) == nil and VL.own.get(I.NS_OWNED, SCAN_ID) == nil and VL.own.get(I.NS_DOORS, SCAN_ID) == nil,
            "scan way: test place and its door keys removed")
    end

    -- 4 (0.5.0) OPEN: nothing of ours on its door while not owned; the prompt; bought; unowned again:
    -- nothing of ours; a place without doors: the prompt at its buy spot.
    local function open_part(x, y, z, start_total)
        close_test_door("before the open part")
        local function nothing_ours()
            local pr = D.prop[TEST_KEY]
            return D.held[TEST_KEY] == nil and (pr == nil or pr.state == nil or pr.state == "given_up")
        end
        local l0, s0 = D.is_locked(TEST_KEY), D.is_stuck(TEST_KEY)
        local function as_before()
            return D.is_locked(TEST_KEY) == l0 and D.is_stuck(TEST_KEY) == s0
        end
        local before = "locked=" .. tostring(l0) .. " stuck=" .. tostring(s0)
        local sx, sy, sz = x + SEED_OFFSET, y, z
        local scans0 = I.scans_asked()
        local place = I.add_place({ id = OPEN_ID, name = "Test Bar", price = 1000, x = x, y = y, z = z, radius = 15,
            kind = "bar", enabled = true, interiors = {}, doors = { { k = TEST_KEY, x = sx, y = sy, z = sz } } })
        say("INFO open test place (kind bar): access " .. tostring(place.access) .. ", door " .. TEST_KEY .. " listed at "
            .. where(sx, sy, sz) .. "; the door before it: " .. before)
        vise.wait(3000) -- three looks at the door (once a second)
        check(place.open and nothing_ours() and as_before() and not place.suspended and I.scans_asked() == scans0,
            "open: nothing of ours on its door while not owned: module holds " .. D.hold_text(TEST_KEY) .. ", " .. door_state(TEST_KEY)
            .. " (before: " .. before .. "), suspended " .. tostring(place.suspended) .. ", " .. num(I.scans_asked() - scans0)
            .. " scans asked")

        local expected = I.prompt_text(place)
        local shown = wait_for(function()
            local p = I.prompt()
            local d = from_player(p)
            return p ~= nil and p.place == place and p.key == TEST_KEY and p.text == expected and d ~= nil
                and d <= I.PROMPT_FOLLOW and VL.prompt.state(I.PROMPT_ID) == "shown"
        end, 5)
        local q = I.prompt()
        check(shown, "open: the prompt stands at the player for its listed door: \"" .. tostring(q and q.text) .. "\" ("
            .. num(from_player(q)) .. " m from the player), door " .. tostring(q and q.key) .. ", state "
            .. tostring(VL.prompt.state(I.PROMPT_ID)))

        local r1 = nil
        VL.refund(1000, "property selftest open", function(r)
            r1 = r
        end)
        wait_for(function() return r1 ~= nil end, 30)
        check(r1 ~= nil and r1.ok == true, "open: refund 1000: " .. tostring(r1 and r1.code) .. " (total " .. num(r1 and r1.total) .. ")")

        -- the confirm (0.5.0), through the module's own press handler (the press gate open only for the
        -- call itself, so a real press meanwhile is ignored): a first press charges nothing and asks; no
        -- second press within BUY_CONFIRM_S s: the prompt's own words again, nothing bought
        local function press()
            I.press_gate(true)
            I.press("buy")
            I.press_gate(false)
        end
        local t0 = VL.balance()
        press()
        local c, q1 = I.confirm(), I.prompt()
        local asked = c ~= nil and c.place == place and q1 ~= nil and q1.text == I.confirm_text(place) and I.purchasing() == nil
        local q1_text = tostring(q1 and q1.text)
        local t1 = VL.balance()
        local ended = wait_for(function()
            local qq = I.prompt()
            return I.confirm() == nil and qq ~= nil and qq.text == expected
        end, I.BUY_CONFIRM_S + 2)
        local t2 = VL.balance()
        check(asked and ended and t0 ~= nil and t1 ~= nil and t2 ~= nil and t1.total == t0.total and t2.total == t0.total
            and I.purchasing() == nil and not I.owned(OPEN_ID), "open: the confirm: a first press charges nothing and the prompt"
            .. " reads \"" .. q1_text .. "\"; no second press in " .. num(I.BUY_CONFIRM_S) .. " s: \"" .. tostring(I.prompt()
            and I.prompt().text) .. "\" again, nothing bought (total " .. num(t0 and t0.total) .. ", " .. num(t1 and t1.total)
            .. ", " .. num(t2 and t2.total) .. ")")

        -- bought by two presses, the second 1 s after the first
        local lp0 = I.last_purchase()
        press()
        vise.wait(1000)
        press()
        local done = wait_for(function()
            local lp = I.last_purchase()
            return lp ~= nil and lp ~= lp0 and lp.id == OPEN_ID
        end, 45)
        local lp = I.last_purchase()
        check(done and lp.ok == true, "open: purchase by two presses (the confirm 1 s after the first): " .. tostring(done
            and lp.code or "no result in 45 s") .. (done and (" via " .. tostring(lp.via)) or ""))
        local rec = VL.own.get(I.NS_OWNED, OPEN_ID)
        local marked = wait_for(function() return VL.map.state(OPEN_ID) == "shown" end, 3)
        local b1 = VL.balance()
        check(type(rec) == "table" and rec.p == 1000 and I.owned(OPEN_ID) and marked and b1 ~= nil and finite(start_total)
            and b1.total == start_total, "open: bought: recorded " .. (type(rec) == "table" and ("p=" .. tostring(rec.p)) or "no")
            .. ", map mark " .. tostring(VL.map.state(OPEN_ID)) .. ", total " .. num(b1 and b1.total) .. " (started at "
            .. num(start_total) .. "); the door: module holds " .. D.hold_text(TEST_KEY) .. ", " .. door_state(TEST_KEY))
        vise.wait(2500) -- the purchase toast goes out 2 s after the charge (core 0.2.3)

        local uok, ucode = I.unown(OPEN_ID)
        local free = wait_for(function() return nothing_ours() and as_before() end, 3)
        check(uok == true and not I.owned(OPEN_ID) and VL.own.get(I.NS_OWNED, OPEN_ID) == nil and VL.map.state(OPEN_ID) ~= "shown"
            and free, "open: no longer owned (" .. tostring(ucode or "ok") .. "): nothing of ours on its door again: module holds "
            .. D.hold_text(TEST_KEY) .. ", " .. door_state(TEST_KEY) .. " (before: " .. before .. "); map mark "
            .. tostring(VL.map.state(OPEN_ID)))

        -- not enough money: said at the first press, no confirm asked (its price above the total for a moment)
        local again = wait_for(function()
            local qq = I.prompt()
            return qq ~= nil and qq.place == place and VL.prompt.state(I.PROMPT_ID) == "shown"
        end, 5)
        local b2 = VL.balance()
        local price0 = place.price
        place.price = (b2 and finite(b2.total) and b2.total or 0) + 1000000
        press()
        local poor = again and b2 ~= nil and finite(b2.total) and I.confirm() == nil and I.purchasing() == nil
        local asked_price = place.price
        place.price = price0
        local b3 = VL.balance()
        check(poor and b3 ~= nil and b3.total == b2.total, "open: not enough money ($" .. num(asked_price) .. " asked, total "
            .. num(b2 and b2.total) .. "): said at the first press, no confirm asked, nothing charged (total now "
            .. num(b3 and b3.total) .. ")")
        I.remove_place(OPEN_ID)

        -- an open place without doors: the prompt within 4 m of its buy spot (3 m away; its anchor 20 m off)
        local spot = I.add_place({ id = SPOT_ID, name = "Test Club", price = 1000, x = x + 20, y = y, z = z, radius = 25,
            kind = "club", enabled = true, interiors = {}, buy = { x + SPOT_OFFSET, y, z } })
        local spot_shown = wait_for(function()
            local p = I.prompt()
            return p ~= nil and p.place == spot and p.spot ~= nil and p.key == nil and VL.prompt.state(I.PROMPT_ID) == "shown"
        end, 5)
        q = I.prompt()
        check(spot.open and spot.gate == nil and spot.buy ~= nil and spot.buy.from == "buy" and spot_shown, "open, no doors: the"
            .. " prompt for its buy spot " .. num(SPOT_OFFSET) .. " m from the player (anchor 20 m off): \"" .. tostring(q and q.text)
            .. "\" (" .. tostring(q and q.place and q.place.id) .. ", " .. num(from_player(q)) .. " m from the player), state "
            .. tostring(VL.prompt.state(I.PROMPT_ID)))
        I.remove_place(SPOT_ID)
        check(I.by_id(OPEN_ID) == nil and I.by_id(SPOT_ID) == nil and VL.own.get(I.NS_OWNED, OPEN_ID) == nil
            and VL.own.get(I.NS_DOORS, OPEN_ID) == nil and VL.own.get(I.NS_OWNED, SPOT_ID) == nil, "open: both test places,"
            .. " ownership and door keys removed")
    end

    -- 5 (0.5.1) ROLES: front open for all, back the game's, the switch-off gives the game's lock back.
    local roles_lock, roles_switched = false, false
    local function roles_part(x, y, z)
        close_test_door("before the roles part")
        local sx, sy, sz = x + SEED_OFFSET, y, z
        local first0 = D.first[TEST_KEY]
        local function opened()
            local h = D.held[TEST_KEY]
            return D.is_locked(TEST_KEY) == false and h ~= nil and h.open ~= 0
        end
        local function game_lock()
            return D.is_locked(TEST_KEY) == true and D.held[TEST_KEY] == nil
        end
        local function hold()
            return D.hold_text(TEST_KEY)
        end
        D.first[TEST_KEY] = nil -- read again: locked from here on, as its test data's g says
        roles_lock = D.flags(TEST_KEY, 1, 1, 0) == true -- the game's lock, made by hand on layer 8
        local locked0 = wait_for(game_lock, 2)
        local place = I.add_place({ id = ROLE_ID, name = "Test Bar", price = 1000, x = x, y = y, z = z, radius = 15,
            kind = "bar", enabled = true, interiors = {}, doors = { { k = TEST_KEY, x = sx, y = sy, z = sz, g = true,
            l8 = { m = 1, v = 1 }, role = "front" } } })
        say("INFO roles: test place (kind bar: " .. tostring(place.access) .. "), door " .. TEST_KEY .. " role "
            .. tostring((D.info[TEST_KEY] or {}).role) .. "; the game's lock made by hand (layer 8 1/1): " .. tostring(roles_lock)
            .. ", it read " .. (locked0 and "locked, nothing of ours" or "NOT locked"))
        local front = wait_for(opened, 4)
        check(locked0 and place.open and not I.owned(ROLE_ID) and I.front(place, TEST_KEY) and front, "roles: a FRONT door the"
            .. " game locks at an open place, not owned: open for all: " .. door_state(TEST_KEY) .. ", module holds " .. hold())

        D.info[TEST_KEY].role = "back"
        local shut = wait_for(game_lock, 4)
        vise.wait(1500) -- more looks at the door
        shut = shut and game_lock()
        check(shut and not I.front(place, TEST_KEY) and not I.owned(ROLE_ID), "roles: a BACK door the game locks, not owned:"
            .. " the game's (its lock back by the restore formula, nothing of ours): " .. door_state(TEST_KEY) .. ", module holds "
            .. hold())

        D.info[TEST_KEY].role = "front"
        local again = wait_for(opened, 4)
        I.switch(false)
        roles_switched = true
        local off = wait_for(function() return not I.enabled() end, 5)
        local relocked = wait_for(game_lock, 3)
        local off_text = door_state(TEST_KEY) .. ", module holds " .. hold()
        I.switch(true)
        local on = wait_for(function() return I.enabled() end, 5)
        roles_switched = not on
        local reopened = wait_for(opened, 4)
        check(again and off and relocked and on and reopened, "roles: the switch off gives the game's lock back: front open"
            .. " again " .. tostring(again) .. "; off " .. tostring(off) .. " -> " .. off_text .. "; on again " .. tostring(on)
            .. " -> open for all again " .. tostring(reopened))

        I.remove_place(ROLE_ID)
        local back = wait_for(game_lock, 3)
        if roles_lock and D.flags(TEST_KEY, 0, 0, 1) then -- the hand-made lock taken away
            roles_lock = false
        end
        D.first[TEST_KEY] = first0
        local free = wait_for(function() return D.is_locked(TEST_KEY) == false and D.held[TEST_KEY] == nil end, 3)
        check(back and free and not roles_lock and I.by_id(ROLE_ID) == nil and D.info[TEST_KEY] == nil, "roles: test place"
            .. " removed (the game's lock back with it: " .. tostring(back) .. "), the hand-made lock taken away: the door free"
            .. " as before: " .. door_state(TEST_KEY) .. ", module holds " .. hold())
    end

    local function body()
        if not wait_for(function() return I.loaded() or D.halted end, 30) or D.halted then
            check(false, "the module is not running (core ready " .. tostring(VL.ready()) .. ", stopped "
                .. tostring(D.halted) .. ")")
            return
        end
        if not I.enabled() then
            check(false, "property is switched off")
            return
        end
        local x, y, z = VL.world.position()
        if x == nil then
            check(false, "no player position: " .. tostring(y))
            return
        end
        local b0 = VL.balance()
        local start_total = b0 and b0.total
        say("INFO test spot " .. where(x, y, z) .. "; total " .. num(start_total))

        -- 1 the rules
        local g, inside = I.grace_applies, I.inside_by_interior
        local five = { interiors = { [5] = true } }
        local rules = g(true, 0.3) and g(true, -0.3) and not g(true, 0.02) and not g(false, 0.9) and not g(true, nil)
            and not inside({}, 7) and not inside({}, 0) and inside(five, 5) and not inside(five, 7)
            and not inside(five, 0) and not inside({ interiors = {} }, 7)
        check(rules, "rules: doorway grace (open either way, player at the door) and inside by interior (only listed"
            .. " ids; no list: never)")
        formula_checks()
        gate_checks()
        access_checks()
        roles_data_checks(x, y, z) -- 0.5.2
        local iid, icode = VL.world.interior_at_player()
        say("INFO interior at the test spot: " .. tostring(iid) .. (icode and (" " .. tostring(icode)) or ""))

        -- 2 seeded, 3 scan, 4 open
        seeded_part(x, y, z, start_total)
        if D.halted then
            return
        end
        scan_part(x, y, z)
        if D.halted then
            return
        end
        open_part(x, y, z, start_total)
        if D.halted then
            return
        end
        roles_part(x, y, z)
    end

    say("START")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    I.set_scan_watch(nil)
    if I.by_id(SEEDED_ID) ~= nil then
        pcall(I.remove_place, SEEDED_ID)
    end
    if I.by_id(SCAN_ID) ~= nil then
        pcall(I.remove_place, SCAN_ID)
    end
    if I.by_id(OPEN_ID) ~= nil then
        pcall(I.remove_place, OPEN_ID)
    end
    if I.by_id(SPOT_ID) ~= nil then
        pcall(I.remove_place, SPOT_ID)
    end
    if I.by_id(ROLE_ID) ~= nil then
        pcall(I.remove_place, ROLE_ID)
    end
    if I.by_id(ODD_ID) ~= nil then
        pcall(I.remove_place, ODD_ID) -- 0.5.2
    end
    if roles_lock then
        pcall(D.flags, TEST_KEY, 0, 0, 1) -- 0.5.1: the hand-made lock taken away
    end
    if roles_switched then
        I.switch(true) -- 0.5.1: never left off by the roles part
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end
