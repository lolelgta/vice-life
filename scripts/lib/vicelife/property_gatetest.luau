-- Vice Life Property 0.5.0: the scout and the gate test (lib\vicelife\property_gatetest.luau). Run by
-- vicelife_property.luau, each instead of the other test parts (after the self-test): part "scout"
-- (SCOUT at the top of vicelife_demo.luau, payload scout = true, or "vicelife_property:scout") and part
-- "gate" (GATE there, payload gate = true, or "vicelife_property:gate"). TEST COPY ONLY: both teleport
-- the player; the gate test buys a place with the game's money, refunds the price and undoes it.
-- Presses of the buy prompt are ignored while they run (as in the other tests).
--
-- SCOUT ("vicelife: property scout " lines), for each enabled place without doors in the data:
--   teleport to its anchor + 1 m (the core's teleport: frozen until collision, then its 2 s hold);
--   at +2 s and +6 s a "sample <id> +2 s" / "+6 s" line: where the player stands, the interior at his
--   coordinates (0.5 m above them), the interior from his entity, the room key from his entity (each
--   n/a when its native fails; 0.4.1: run 1120 showed the coordinates answer for the interior's whole
--   bounds, street included); MARK scout <id> (the +6 s readings, the interior at the anchor at its z
--   and z + 1 m), 5 s; then, without moving, the interior at coordinates of 8 compass points (N = +y,
--   then clockwise) 10, 20, 30 and 45 m from the anchor, read at the anchor's z and at z + 1 m: one
--   "probe <id>" line, a character per point: 0 = no interior, P = the place's (at the player's
--   coordinates, else at the anchor), x = another, ? = not read. Then the REF_SPOTS below: the same
--   stop and lines (MARK scout ref <name>), no probes. At the end one line per place and spot: the
--   anchor's interiors, coords/entity/room at +2 s and +6 s, the player's z, for a place the nearest
--   outside point by coordinates (the first 0 at z + 1 m, nearest ring first). One check per stop (its
--   teleport): 9 places + 5 spots = 14. About 13 to 19 s a stop.
-- GATE ("vicelife: property gate " lines), for the place in the constants below (it needs a `gate` in
-- property_places.luau and must not be owned):
--   1 teleport to the outside spot (a far jump), 3 s: the module remembered an outside spot;
--   2 hop to the inside spot (under 60 m: no jump rule) while the gate may not move him and keeps the
--     remembered spot (0.4.1: G.keep_spots, so a lagging interior reading cannot store the inside spot);
--     once the teleport is done the test lets the gate move him: within 3 s he is back within 2 m of the
--     remembered spot (0.4.3: from a standing start 28.8 m away, the newest sample is that spot), the notice was sent, the buy prompt is registered and shown for the place; the
--     screen is not faded out (the fade is ON for this test: GATE_TEST_FADE): MARK gate bounced, 4 s;
--   3 the price refunded first, then bought through the module's own path; the total dropped;
--   4 hop inside again: after 3 s (up to 3 s more for the gate to read him inside) still inside (owned:
--     no gate): MARK gate owned inside, 4 s;
--   5 unown while he is inside: after 3 s the gate is suspended ("no longer owned while the player is
--     inside") and he was not moved; it gates again once he has been outside for 1 s;
--   6 back to the start; the total must be where it started; END pass=<n> fail=<n>.
-- 0.5.0: Steamy Studios is OPEN for business (kind studio: no gate in play). Neither of the two places
-- that stay gated (bayside_lofts, jia_condos; 0.5.9: flip_flop is a store, open; 0.5.10: hotel_sapphire open to everyone, a
-- public bar inside it) has a verified inside spot (scout run 1121 read their anchors outdoors: 0 / 0), so the test keeps Steamy Studios and its two
-- verified spots and LOCKS it for its run (the module's set_access, the tests' override: its data's gate
-- is used); at the clean-up it is given back to open, one more check: open again, no gate in use.
-- 17 checks (16 before 0.5.0).

-- The gate test's place and spots. The spots are where the player stands (his
-- coordinates, about 1 m above the floor), as the scout's lines give them; the hop between them must be
-- under 60 m. GATE_IN must read inside by the gate's own test (GATE_INSIDE_BY in property_gate.luau:
-- by default the interior from the entity, with a room key not 0), GATE_OUT outside by it.
-- 0.4.2 (scout run 1121): Steamy Studios. Out: where the player stood at steamy_out_n30 (a car park;
-- coords / entity / room all 0); in: the anchor (a bedroom; 508929 / 508929 / room key 181737938). The
-- hop is about 28.8 m.
local GATE_PLACE = "steamy_studios"
local GATE_OUT = { x = -865.5, y = 1677.5, z = 6.3 } -- outside the place, on the ground
local GATE_IN = { x = -866.0, y = 1648.7, z = 6.6 } -- inside it
local GATE_TEST_FADE = true -- the put-back in this test uses the screen fade (off in play: GATE_FADE in the module)

-- The scout's reference spots (player coordinates; teleported to as they are), after the places.
local REF_SPOTS = {
    { name = "tavern_inside", x = -1103.99, y = 6479.08, z = 30.61 }, -- indoors, seen in frames
    { name = "keep_safe_outside", x = -2115.4, y = 344.4, z = 3.6 }, -- outdoors at a wall, seen
    { name = "hailes_porch", x = -1148.8, y = 5336.0, z = 35.4 }, -- outdoor porch, seen
    { name = "capri_out_n20", x = -7228.5, y = 185.6, z = 7.8 }, -- candidate outside spot (gate test), not seen yet
    { name = "steamy_out_n30", x = -866.0, y = 1678.7, z = 6.6 }, -- candidate outside spot, not seen yet
}

local SCOUT_WAIT = 6.0
local SCOUT_HOLD = 5.0
local SCOUT_RINGS = { 10, 20, 30, 45 }
local SCOUT_DIRS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local MARK_HOLD = 4.0

local F = require("vicelife/kit")

local finite = F.finite
local num = F.num

local function where(x, y, z) return F.where(x, y, z, 1) end

local flat = F.dist2

-- The helpers both parts share (on the framework's kit F): say, check, wait_for, teleport, money, total; prefix: "scout " / "gate ".
local function kit(I, prefix)
    local VL = I.VL
    local k = { pass = 0, fail = 0 }

    function k.say(text)
        I.log(prefix .. text)
    end

    local T = F.tally(k.say)

    function k.check(ok, text)
        T.check(ok, text)
        k.pass, k.fail = T.pass, T.fail
        return ok
    end

    function k.wait_for(cond, seconds) return F.wait_for(cond, seconds, I.clock) end

    function k.hold(seconds)
        k.wait_for(function() return false end, seconds)
    end

    function k.total() return F.total(VL) end

    function k.money(kind, amount, reason) return F.money_op(VL, kind, amount, reason, k.wait_for, 30) end

    function k.teleport(x, y, z) return F.teleport(VL, x, y, z, k.wait_for, 20) end

    k.tp_text = F.tp_text

    return k
end

-- ---------------------------------------------------------------------------
-- The scout
-- ---------------------------------------------------------------------------

local function scout_part(I)
    local VL, G = I.VL, I.G
    local k = kit(I, "scout ")
    local say, check = k.say, k.check
    local sx, sy, sz = nil, nil, nil

    local function interior(x, y, z)
        local id = VL.world.interior_at(x, y, z)
        if type(id) == "number" then
            return id
        end
        return nil
    end

    local function code_of(id, own)
        if id == nil then
            return "?"
        elseif id == 0 then
            return "0"
        elseif own ~= nil and id == own then
            return "P"
        end
        return "x"
    end

    -- The interiors around the anchor: the probe line's rings, the other ids seen, the nearest outside point.
    local function probe(p, own)
        local rings, others, nearest = {}, {}, nil
        for r = 1, #SCOUT_RINGS do
            local dist = SCOUT_RINGS[r]
            local low, high = {}, {}
            for d = 1, #SCOUT_DIRS do
                local a = (d - 1) * math.pi / 4
                local x, y = p.x + dist * math.sin(a), p.y + dist * math.cos(a)
                local i0 = interior(x, y, p.z)
                local i1 = interior(x, y, p.z + 1.0)
                low[d] = code_of(i0, own)
                high[d] = code_of(i1, own)
                if i0 ~= nil and i0 ~= 0 and i0 ~= own then
                    others[num(i0)] = true
                end
                if i1 ~= nil and i1 ~= 0 and i1 ~= own then
                    others[num(i1)] = true
                end
                if nearest == nil and i1 == 0 then
                    nearest = SCOUT_DIRS[d] .. " " .. dist .. " m at " .. where(x, y, p.z + 1.0)
                end
            end
            rings[#rings + 1] = dist .. " m " .. table.concat(low) .. "/" .. table.concat(high)
        end
        local list = {}
        for id in pairs(others) do
            list[#list + 1] = id
        end
        table.sort(list)
        return table.concat(rings, ", "), (#list > 0 and table.concat(list, " ") or "none"), nearest
    end

    local na = F.na

    -- coords / entity / room of a sample, "?" when the player could not be read
    local function three(s)
        if s == nil then
            return "?"
        end
        return na(s.coords) .. "/" .. na(s.entity) .. "/" .. na(s.room)
    end

    local function sample_text(s)
        if s == nil then
            return "the player could not be read"
        end
        return "player at " .. where(s.x, s.y, s.z) .. "; interior at coords " .. na(s.coords) .. ", from entity "
            .. na(s.entity) .. ", room key from entity " .. na(s.room)
    end

    -- One stop: the teleport (its check), the readings at +2 s and +6 s. Returns the two samples, or nil.
    local function stop(label, x, y, z)
        local tr = k.teleport(x, y, z)
        local ok = tr ~= nil and tr.ok == true
        check(ok, "teleport " .. label .. " (" .. where(x, y, z) .. "): " .. k.tp_text(tr))
        if not ok then
            return nil, nil, tostring(tr and tr.code or "no answer")
        end
        k.hold(2.0)
        local s2 = G.sample()
        say("sample " .. label .. " +2 s: " .. sample_text(s2))
        k.hold(SCOUT_WAIT - 2.0)
        local s6 = G.sample()
        say("sample " .. label .. " +6 s: " .. sample_text(s6))
        return s2, s6, nil
    end

    local function dist_text(s, x, y)
        if s == nil then
            return "?"
        end
        return string.format("%.1f", flat(s.x, s.y, x, y))
    end

    local function one(p, summary)
        local t0 = I.clock()
        local s2, s6, err = stop(p.id, p.x, p.y, p.z + 1.0)
        if err ~= nil then
            summary[#summary + 1] = p.id .. ": not reached (" .. err .. ")"
            return
        end
        local a0 = interior(p.x, p.y, p.z)
        local a1 = interior(p.x, p.y, p.z + 1.0)
        say("MARK scout " .. p.id .. ": player at " .. (s6 and where(s6.x, s6.y, s6.z) or "?") .. " (" .. dist_text(s6, p.x, p.y)
            .. " m from the anchor flat); coords/entity/room " .. three(s6) .. "; anchor interior " .. num(a0) .. " at its z, "
            .. num(a1) .. " at z + 1 m")
        k.hold(SCOUT_HOLD)
        local pin = s6 and s6.coords
        local own = nil
        if pin ~= nil and pin ~= 0 then
            own = pin
        elseif a1 ~= nil and a1 ~= 0 then
            own = a1
        elseif a0 ~= nil and a0 ~= 0 then
            own = a0
        end
        local rings, others, nearest = probe(p, own)
        say("probe " .. p.id .. " (coords; P = " .. num(own) .. "; z/z+1): " .. rings .. "; other ids: " .. others)
        summary[#summary + 1] = p.id .. ": anchor " .. num(a0) .. " (+1 m " .. num(a1) .. "); player " .. three(s2)
            .. " at +2 s, " .. three(s6) .. " at +6 s (coords/entity/room); z " .. (s6 and string.format("%.1f", s6.z) or "?")
            .. "; nearest outside (coords) " .. (nearest or "none within 45 m")
        say("INFO " .. p.id .. " took " .. string.format("%.1f", I.clock() - t0) .. " s")
    end

    -- A reference spot: the same stop and lines, no probes.
    local function ref(r, summary)
        local label = "ref " .. r.name
        local s2, s6, err = stop(label, r.x, r.y, r.z)
        if err ~= nil then
            summary[#summary + 1] = label .. ": not reached (" .. err .. ")"
            return
        end
        say("MARK scout " .. label .. ": player at " .. (s6 and where(s6.x, s6.y, s6.z) or "?") .. " (" .. dist_text(s6, r.x, r.y)
            .. " m from the spot flat); coords/entity/room " .. three(s6))
        k.hold(SCOUT_HOLD)
        summary[#summary + 1] = label .. ": player " .. three(s2) .. " at +2 s, " .. three(s6) .. " at +6 s (coords/entity/"
            .. "room); z " .. (s6 and string.format("%.1f", s6.z) or "?") .. "; " .. dist_text(s6, r.x, r.y) .. " m from the spot"
    end

    local summary = {}
    local function body()
        if not k.wait_for(function() return I.loaded() or I.D.halted end, 30) or I.D.halted then
            check(false, "the module is not running")
            return
        end
        sx, sy, sz = VL.world.position()
        if sx == nil then
            check(false, "no player position: " .. tostring(sy))
            return
        end
        local list = {}
        local all = I.places()
        for i = 1, #all do
            local p = all[i]
            if p.enabled and not p.listed and string.sub(p.id, 1, 5) ~= "test_" then
                list[#list + 1] = p
            end
        end
        say("INFO start at " .. where(sx, sy, sz) .. "; " .. #list .. " enabled places without doors, " .. #REF_SPOTS
            .. " reference spots; probes (coords): 8 points a ring, N = +y, clockwise: 0 none, P the place's, x another, ?"
            .. " unread; at z / z + 1 m")
        for i = 1, #list do
            if I.D.halted then
                return
            end
            one(list[i], summary)
        end
        for i = 1, #REF_SPOTS do
            if I.D.halted then
                return
            end
            ref(REF_SPOTS[i], summary)
        end
    end

    say("START")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    if sx ~= nil then
        local tr = k.teleport(sx, sy, sz)
        say("INFO back at the start: " .. tostring(tr and tr.code))
    end
    for i = 1, #summary do
        say(summary[i])
    end
    say("END pass=" .. k.pass .. " fail=" .. k.fail)
end

-- ---------------------------------------------------------------------------
-- The gate test
-- ---------------------------------------------------------------------------

local function gate_part(I)
    local VL, D, G = I.VL, I.D, I.G
    local k = kit(I, "gate ")
    local say, check, wait_for = k.say, k.check, k.wait_for
    local p = nil
    local stage = nil -- "funded" / "bought" / "undone"
    local sx, sy, sz = nil, nil, nil
    local start_total = nil
    local locked_for_test = false -- 0.5.0: the test locked the (open) place for its run

    local function player_text()
        local x, y, z = VL.world.position()
        return where(x, y, z)
    end

    local function gate_text()
        local gs = G.state(p)
        return "inside=" .. tostring(gs.inside) .. ", suspended=" .. tostring(gs.susp ~= nil) .. ", spot "
            .. (gs.spot and where(gs.spot.x, gs.spot.y, gs.spot.z) or "none")
    end

    local function faded_out()
        local ok, out = D.call("CAMERA::IS_SCREEN_FADED_OUT", "->b")
        if ok then
            return out
        end
        return nil
    end

    local function body()
        if not wait_for(function() return I.loaded() or D.halted end, 30) or D.halted then
            check(false, "the module is not running")
            return
        end
        if not I.enabled() then
            check(false, "property is switched off")
            return
        end
        if GATE_PLACE == "" or type(GATE_OUT) ~= "table" or type(GATE_IN) ~= "table" then
            check(false, "set GATE_PLACE, GATE_OUT and GATE_IN at the top of lib\\vicelife\\property_gatetest.luau (after"
                .. " the scout)")
            return
        end
        p = I.by_id(GATE_PLACE)
        if p ~= nil and p.open and not I.owned(p.id) then
            -- 0.5.0: open for business: locked for this test's run (its data's gate used), open again at the end
            locked_for_test = I.set_access(p.id, "locked")
            say("INFO " .. p.id .. " is open for business: locked for this test's run (the tests' override): "
                .. tostring(locked_for_test))
        end
        local hop = math.sqrt((GATE_OUT.x - GATE_IN.x) ^ 2 + (GATE_OUT.y - GATE_IN.y) ^ 2 + (GATE_OUT.z - GATE_IN.z) ^ 2)
        local fit = p ~= nil and p.enabled and p.gate ~= nil and not I.owned(p.id) and hop < 60
        check(fit, "the place " .. GATE_PLACE .. ": " .. (p == nil and "not in the data" or ("gate " .. tostring(p.gate
            and p.gate.text or "none (add one in property_places.luau)") .. ", enabled " .. tostring(p.enabled) .. ", owned "
            .. tostring(I.owned(p.id)))) .. "; the hop from the outside to the inside spot: " .. string.format("%.1f", hop)
            .. " m (under 60)")
        if not fit then
            return
        end
        sx, sy, sz = VL.world.position()
        if sx == nil then
            check(false, "no player position: " .. tostring(sy))
            return
        end
        start_total = k.total()
        I.gate_fade(GATE_TEST_FADE)
        say("INFO start at " .. where(sx, sy, sz) .. "; total " .. num(start_total) .. "; fade " .. tostring(GATE_TEST_FADE))

        -- 1 outside (a far jump)
        local tr = k.teleport(GATE_OUT.x, GATE_OUT.y, GATE_OUT.z)
        if not check(tr ~= nil and tr.ok == true, "teleport to the outside spot " .. where(GATE_OUT.x, GATE_OUT.y, GATE_OUT.z)
            .. ": " .. k.tp_text(tr)) then
            return
        end
        k.hold(3)
        local spot = G.state(p).spot
        local off = spot and flat(spot.x, spot.y, GATE_OUT.x, GATE_OUT.y)
        if not check(spot ~= nil and off <= 3, "outside: an outside spot is remembered: " .. gate_text() .. (off and (" ("
            .. string.format("%.1f", off) .. " m from the outside spot)") or "")) then
            return
        end

        -- 2 the hop inside (the remembered spot kept); the gate may move him once the teleport is done
        G.keep_spots = true
        tr = k.teleport(GATE_IN.x, GATE_IN.y, GATE_IN.z)
        check(tr ~= nil and tr.ok == true, "hop to the inside spot " .. where(GATE_IN.x, GATE_IN.y, GATE_IN.z) .. ": "
            .. k.tp_text(tr) .. "; " .. gate_text())
        local want = G.state(p).spot
        local t_allow = I.clock()
        I.gate_allow(true)
        local function back_at()
            local x, y, z = VL.world.position()
            return x ~= nil and want ~= nil and flat(x, y, want.x, want.y) <= 2.0 and math.abs(z - want.z) <= 2.0
        end
        local function noticed()
            return G.last_notice ~= nil and G.last_notice.id == p.id and G.last_notice.t >= t_allow
        end
        local function prompted()
            local q = I.prompt()
            return q ~= nil and q.place == p and VL.prompt.state(I.PROMPT_ID) == "shown"
        end
        wait_for(function() return back_at() and noticed() and prompted() end, 3)
        wait_for(function() return faded_out() == false end, 2)
        local lb = G.last_bounce
        local mine = lb ~= nil and lb.id == p.id and lb.t >= t_allow
        say("MARK gate bounced: player at " .. player_text() .. "; " .. (mine and ("put back from " .. where(lb.x, lb.y, lb.z)
            .. (lb.veh and " with a vehicle" or " on foot") .. (lb.fade and ", faded" or "")) or "not put back") .. "; "
            .. gate_text())
        check(back_at(), "bounced: back within 2 m of the remembered spot " .. (want and where(want.x, want.y, want.z) or "?")
            .. ": the player at " .. player_text())
        check(noticed(), "bounced: the notice \"" .. tostring(G.last_notice and G.last_notice.text) .. "\"")
        local q = I.prompt()
        check(prompted(), "bounced: the buy prompt for this place, registered and shown: " .. (q and ("\"" .. tostring(q.text)
            .. "\" for " .. tostring(q.place and q.place.id)) or "none") .. " (" .. tostring(VL.prompt.state(I.PROMPT_ID)) .. ")")
        check(faded_out() == false, "bounced: the screen is not faded out (fade " .. (GATE_TEST_FADE and "on for this test"
            or "off") .. "): IS_SCREEN_FADED_OUT " .. tostring(faded_out()))
        G.keep_spots = false
        k.hold(MARK_HOLD)

        -- 3 bought through the module's own path (the price refunded first)
        local price = p.price
        local fr = k.money("refund", price, "property gate test: funds for " .. p.id)
        if not check(fr ~= nil and fr.ok == true, "funds first: refund $" .. num(price) .. ": " .. tostring(fr and fr.code)
            .. " (total " .. num(fr and fr.total) .. ")") then
            return
        end
        stage = "funded"
        local before = k.total()
        local result = nil
        local began, why = I.purchase(p, function(ok, code)
            result = { ok = ok, code = code }
        end, "gate test")
        if not began then
            result = { ok = false, code = why }
        end
        wait_for(function() return result ~= nil end, 45)
        local bought = result ~= nil and result.ok == true and I.owned(p.id)
        check(bought, "purchase through the module's own path: " .. tostring(result and result.code or "no result in 45 s"))
        if not bought then
            return
        end
        stage = "bought"
        local after = k.total()
        check(finite(before) and after == before - price, "the total dropped by $" .. num(price) .. ": " .. num(before)
            .. " -> " .. num(after))

        -- 4 inside again, owned
        tr = k.teleport(GATE_IN.x, GATE_IN.y, GATE_IN.z)
        check(tr ~= nil and tr.ok == true, "owned: hop inside again: " .. k.tp_text(tr))
        k.hold(3)
        wait_for(function() return G.state(p).inside == true end, 3)
        local x, y = VL.world.position()
        local d_in = x and flat(x, y, GATE_IN.x, GATE_IN.y)
        say("MARK gate owned inside: player at " .. player_text() .. "; " .. gate_text())
        check(d_in ~= nil and d_in <= 2.0 and G.state(p).inside == true, "owned: still inside after 3 s ("
            .. (d_in and string.format("%.1f", d_in) or "?") .. " m from the inside spot; " .. gate_text() .. ")")
        k.hold(MARK_HOLD)

        -- 5 no longer owned while he is inside
        local uok, ucode = I.unown(p.id)
        if uok then
            stage = "undone"
        end
        check(uok == true and not I.owned(p.id), "unown: " .. tostring(ucode or "ok"))
        k.hold(3)
        x, y = VL.world.position()
        d_in = x and flat(x, y, GATE_IN.x, GATE_IN.y)
        local gs = G.state(p)
        check(d_in ~= nil and d_in <= 2.0 and gs.susp ~= nil, "unown while inside: the module suspends the gate (\""
            .. tostring(gs.susp) .. "\"), does not move the player (" .. (d_in and string.format("%.1f", d_in) or "?")
            .. " m from the inside spot); it gates again after 1 s outside")
    end

    say("START")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    -- clean-up: the gate may not move him any more, the fade as in play, the money back, the ownership gone
    I.gate_allow(false)
    I.gate_fade(nil)
    G.keep_spots = false
    if G.busy() then
        G.stop("gate test end")
    end
    if faded_out() == true then
        G.unfade()
        say("INFO clean-up: the screen read faded out: the gate's fade request revoked")
    end
    if stage == "funded" and p ~= nil then
        local cr = k.money("charge", p.price, "property gate clean-up: the funds back")
        say("INFO clean-up: the funds taken back ($" .. num(p.price) .. "): " .. tostring(cr and cr.code))
    end
    if stage == "bought" and p ~= nil and I.owned(p.id) then
        local uok, ucode = I.unown(p.id)
        say("INFO clean-up: ownership removed: " .. tostring(uok) .. " " .. tostring(ucode or ""))
    end
    if locked_for_test and p ~= nil then
        I.set_access(p.id, nil)
        check(p.open and p.access == "open" and p.gate == nil and p.buy ~= nil, "open again after the test (its data's"
            .. " access): access " .. tostring(p.access) .. ", gate in use " .. tostring(p.gate ~= nil) .. ", buy spot "
            .. tostring(p.buy and p.buy.from))
    end
    if sx ~= nil then
        local tr = k.teleport(sx, sy, sz)
        local end_total = k.total()
        say("INFO back at the start: " .. tostring(tr and tr.code) .. "; total " .. num(end_total) .. " (started at "
            .. num(start_total) .. ")")
        check(finite(start_total) and end_total == start_total, "total back where it started: " .. num(end_total))
    end
    say("END pass=" .. k.pass .. " fail=" .. k.fail)
end

-- part "scout" or "gate".
return function(I, part)
    if part == "scout" then
        return scout_part(I)
    end
    return gate_part(I)
end
