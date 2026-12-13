-- Vice Life Property 0.5.9, the FLIP FLOP HOUSE CHECK (scripts\lib\vicelife\property_flipcheck.luau), job 45, 2026-12-13. A TEST
-- PART ONLY: run once by lib\vicelife\property_runner.luau when lib\vicelife\property_config.luau says TESTS = true and
-- FLIP_CHECK = true (a test copy); it waits for the module to be ready. ONE window of at most 4 minutes; no pad press. Lines
-- "vicelife: property flipcheck ..."; checks "flipcheck PASS|FAIL <n> ..."; END line "flipcheck END pass=N fail=M". MARK lines
-- "MARK inside flipcheck <moment>" (flipflop_out, flipflop_in, hotelbar), each held MARK_HOLD s before the next teleport.
-- Game calls: the core's teleport (frozen until collision, then its hold) and position, the core's prompt state, and the
-- gate's readings (lib\vicelife\property_gate.luau G.sample: the player's position, the interior at his coordinates, his
-- ped's interior and room key), all used in play before (runs 1120-1121). No new native.
--   1 flip_flop as the data now has it: access open, no gate in use (its gate kept in the data), a buy spot at its anchor.
--   2 at OUT (where the player stood, outside, 1.3 m from the anchor), 3 s: Property's buy prompt is up there for
--     flip_flop (the core reads it shown); its words logged. MARK flipflop_out.
--   3 an inside spot: points round the anchor (8 directions at 3, 5, 7 and 9 m), each teleported to and read; every
--     probe logged (position, the interior at his coordinates, his ped's interior and room key); the first one whose
--     ped interior is 410369 with a room key not 0: 12 s there (MARK flipflop_in at +6 s); at the end still inside,
--     within 2 m, no put-back and no notice from the gate: the spot logged as a verified inside spot. None: FAIL.
--   (info) the hotel bar (the game's bar point bar_nb_23_sg101386, 43.8 m from hotel_sapphire's anchor), 3 s: the three
--     interior readings there and whether any is hotel_sapphire's gate id 626945; MARK hotelbar; then 8 s: did the
--     gate put him back (a put-back logged, or a jump over 3 m)? Reads only: the hotel is not changed.
-- Then back to the start place.

local F = require("vicelife/kit")

local ID, IID = "flip_flop", 410369
local OUT = { x = -2425.5, y = -5885.3, z = 3.1 } -- where the player stood (2026-12-12), outside the door
local RADII = { 3.0, 5.0, 7.0, 9.0 }
local STAY_S, MARK_HOLD = 12.0, 5.0
local HOTEL_BAR = { x = 1671.15, y = 1855.72, z = 5.24 } -- research\shops\shops.tsv bar_nb_23_2 (bar_nb_23_sg101386)
local HOTEL_ID, HOTEL_GATE = "hotel_sapphire", 626945

return function(I, _part)
    local VL, G = I.VL, I.G
    local function say(t) I.log("flipcheck " .. t) end
    local T = F.tally(say)
    local n = 0
    local function check(ok, text)
        n += 1
        return T.check(ok, n .. " " .. text)
    end
    local function wait_for(cond, seconds) return F.wait_for(cond, seconds, I.clock) end
    local function hold(seconds) wait_for(function() return false end, seconds) end
    local function where(x, y, z) return F.where(x, y, z, 1) end
    local function f1s(v) return string.format("%.1f", v) end
    local function tp(p, what)
        local r = F.teleport(VL, p.x, p.y, p.z, wait_for, 20)
        local ok = type(r) == "table" and r.ok == true
        say(what .. " " .. where(p.x, p.y, p.z) .. ": " .. F.tp_text(r))
        return ok
    end
    local function sample()
        local s = G.sample()
        if s == nil then
            return nil, "the player not read"
        end
        return s, "at " .. where(s.x, s.y, s.z) .. ", interior at his coordinates " .. tostring(s.coords) .. ", his ped's interior "
            .. tostring(s.entity) .. ", room key " .. (s.room and string.format("0x%08X", s.room) or "?")
    end
    local function mark(moment)
        I.log("MARK inside flipcheck " .. moment)
        hold(MARK_HOLD)
    end

    local ok_wait = wait_for(function() return I.loaded() and VL.ready() end, 120)
    local sx, sy, sz = VL.world.position()
    say("START (Property flip flop check); the module ready " .. tostring(ok_wait) .. "; start " .. (sx and where(sx, sy, sz) or "?"))

    -- 1
    local p = I.by_id(ID)
    check(p ~= nil and p.access == "open" and p.open == true and p.gate == nil and p.gate_def ~= nil and p.buy ~= nil and p.buy.from == "anchor"
        and p.kind == "shop" and p.price == 300000, "flip_flop: kind " .. tostring(p and p.kind) .. ", access " .. tostring(p and p.access)
        .. ", gate in use " .. tostring(p and p.gate ~= nil) .. " (kept in the data " .. tostring(p and p.gate_def ~= nil) .. "), buy spot "
        .. tostring(p and p.buy and p.buy.from) .. ", price " .. tostring(p and p.price))

    -- 2
    local okt = tp(OUT, "the outside spot (where the user stood)")
    hold(3.0)
    local pr = I.prompt()
    local st = VL.prompt.state(I.PROMPT_ID)
    check(okt and pr ~= nil and pr.place ~= nil and pr.place.id == ID and st == "shown", "the buy prompt at the outside spot: "
        .. (pr and ("\"" .. tostring(pr.text) .. "\" for " .. tostring(pr.place and pr.place.id)) or "none") .. ", the core reads it " .. tostring(st))
    mark("flipflop_out")

    -- 3
    local found = nil
    if p ~= nil then
        for _, r in ipairs(RADII) do
            for dir = 0, 7 do
                local a = math.rad(dir * 45)
                local pt = { x = p.x + r * math.cos(a), y = p.y + r * math.sin(a), z = p.z }
                tp(pt, "probe " .. f1s(r) .. " m, " .. (dir * 45) .. " deg")
                hold(0.5)
                local s, words = sample()
                say("probe " .. f1s(r) .. " m, " .. (dir * 45) .. " deg: " .. words)
                if s ~= nil and s.entity == IID and s.room ~= nil and s.room ~= 0 then
                    found = { x = s.x, y = s.y, z = s.z }
                    break
                end
            end
            if found then
                break
            end
        end
    end
    if found == nil then
        check(false, "no probe landed inside interior " .. IID .. " with a room key (32 probes round the anchor)")
    else
        local b0, n0 = G.last_bounce, G.last_notice
        hold(STAY_S / 2)
        mark("flipflop_in")
        hold(math.max(0, STAY_S / 2 - MARK_HOLD))
        local s, words = sample()
        local d = s and math.sqrt((s.x - found.x) ^ 2 + (s.y - found.y) ^ 2) or 99
        local still = s ~= nil and s.entity == IID and s.room ~= nil and s.room ~= 0 and d <= 2.0 and G.last_bounce == b0 and G.last_notice == n0
        check(still, "inside " .. STAY_S .. " s at " .. where(found.x, found.y, found.z) .. ": " .. words .. "; " .. f1s(d) .. " m from where he landed; "
            .. "put back " .. tostring(G.last_bounce ~= b0) .. ", a notice " .. tostring(G.last_notice ~= n0))
        if still then
            say("VERIFIED INSIDE SPOT flip_flop: " .. where(found.x, found.y, found.z) .. " (interior " .. IID .. ")")
        end
    end

    -- (info) the hotel bar
    local hb0 = G.last_bounce
    tp(HOTEL_BAR, "the hotel bar (bar_nb_23_sg101386)")
    hold(3.0)
    local s, words = sample()
    local hit = s ~= nil and (s.coords == HOTEL_GATE or s.entity == HOTEL_GATE)
    say("INFO the hotel bar: " .. words .. "; any reading equal to " .. HOTEL_ID .. "'s gate id " .. HOTEL_GATE .. ": " .. tostring(hit))
    I.log("MARK inside flipcheck hotelbar")
    local x0, y0 = s and s.x, s and s.y
    local moved = wait_for(function()
        local q = G.sample()
        return G.last_bounce ~= hb0 or (q ~= nil and x0 ~= nil and math.sqrt((q.x - x0) ^ 2 + (q.y - y0) ^ 2) > 3.0)
    end, 8.0)
    say("INFO the hotel bar, 8 s: the gate put him back " .. tostring(G.last_bounce ~= hb0) .. (G.last_bounce ~= hb0 and G.last_bounce ~= nil
        and (" (" .. tostring(G.last_bounce.id) .. ")") or "") .. "; moved over 3 m " .. tostring(moved == true))

    -- back
    if sx ~= nil then
        hold(MARK_HOLD)
        tp({ x = sx, y = sy, z = sz }, "back to the start")
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end
