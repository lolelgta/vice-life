-- Vice Life Property 0.5.10, the HOTEL SAPPHIRE CHECK (scripts\lib\vicelife\property_hotelcheck.luau), job 46, 2026-12-13. A
-- TEST PART ONLY: run once by lib\vicelife\property_runner.luau when lib\vicelife\property_config.luau says TESTS = true and
-- HOTEL_CHECK = true (a test copy); it waits for the module to be ready. ONE window of at most 4 minutes; no pad press. Lines
-- "vicelife: property hotelcheck ..."; checks "hotelcheck PASS|FAIL <n> ..."; END line "hotelcheck END pass=N fail=M". MARK
-- lines "MARK inside hotelcheck <moment>" (hotel_anchor, hotel_bar), each held MARK_HOLD s before the next teleport.
-- Game calls: the core's teleport (frozen until collision, then its hold) and position, the core's prompt state, and the
-- gate's readings (lib\vicelife\property_gate.luau G.sample: the player's position, the interior at his coordinates, his
-- ped's interior and room key), all used in play before (runs 1120-1121, 1210). No new native.
-- Why: run 1210 read the game's bar point bar_nb_23_sg101386 INSIDE hotel_sapphire's gated interior 626945 (a bar room
-- on the frame) and the gate suspended there; the owner chose to open the whole hotel to everyone, still buyable.
--   1 hotel_sapphire as the data now has it: kind hotel (the kind table still says hotel locked), its own access open,
--     no gate in use (its gate kept in the data), a buy spot at its anchor, $350,000.
--   2 at its anchor, 3 s: the three interior readings logged; Property's buy prompt is up there for hotel_sapphire (the
--     core reads it shown); its words logged. MARK hotel_anchor.
--   3 at the bar point, 12 s (MARK hotel_bar at +6 s): at the end still within 2 m of the bar point, no put-back and no
--     notice from the gate. Every gate line from the anchor's teleport to the end of this stay is caught on its way to
--     the log (the gate's G.log, wrapped for these steps only and given back).
--   4 no gate line named hotel_sapphire at the anchor or on the bar arrival (no "gate suspended").
--   5 flip_flop (regression, no teleport): access open, no gate in use (its gate kept in the data), buy spot at the anchor.
-- Then back to the start place. Expected: END pass=5 fail=0.

local F = require("vicelife/kit")

local ID, GATE_ID = "hotel_sapphire", 626945
local ANCHOR = { x = 1673.0, y = 1812.0, z = 6.5 } -- the data's anchor (used only if the place is missing)
local BAR = { x = 1671.2, y = 1855.7, z = 5.2 } -- research\shops\shops.tsv bar_nb_23_sg101386 (run 1210: inside 626945)
local FLIP_ID = "flip_flop"
local STAY_S, MARK_HOLD, NEAR_M = 12.0, 5.0, 2.0

return function(I, _part)
    local VL, G = I.VL, I.G
    local function say(t) I.log("hotelcheck " .. t) end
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
    local function in_gate(s) return s ~= nil and (s.coords == GATE_ID or s.entity == GATE_ID) end
    local function mark(moment)
        I.log("MARK inside hotelcheck " .. moment)
        hold(MARK_HOLD)
    end

    local ok_wait = wait_for(function() return I.loaded() and VL.ready() end, 120)
    local sx, sy, sz = VL.world.position()
    say("START (Property hotel check); the module ready " .. tostring(ok_wait) .. "; start " .. (sx and where(sx, sy, sz) or "?"))

    -- 1
    local p = I.by_id(ID)
    local K = I.KINDS
    check(p ~= nil and p.kind == "hotel" and type(K) == "table" and K.hotel == "locked" and p.access == "open" and p.access_data == "open"
        and p.open == true and p.gate == nil and p.gate_def ~= nil and p.buy ~= nil and p.buy.from == "anchor" and p.price == 350000,
        "hotel_sapphire: kind " .. tostring(p and p.kind) .. " (the kind table: hotel " .. tostring(type(K) == "table" and K.hotel) .. "), access "
        .. tostring(p and p.access) .. ", gate in use " .. tostring(p and p.gate ~= nil) .. " (kept in the data " .. tostring(p and p.gate_def ~= nil)
        .. "), buy spot " .. tostring(p and p.buy and p.buy.from) .. ", price " .. tostring(p and p.price))

    -- the gate's lines naming the hotel, from the anchor's teleport to the end of the bar stay
    local caught, step, watching = {}, "anchor", true
    local log0 = G.log
    local function wrapped(text)
        if watching and type(text) == "string" and string.find(text, ID, 1, true) then
            caught[#caught + 1] = { step = step, text = text }
        end
        return log0(text)
    end
    G.log = wrapped
    say("watching the gate's lines for " .. ID .. " (the anchor and the bar)")

    -- 2
    local a = p ~= nil and { x = p.x, y = p.y, z = p.z } or ANCHOR
    local oka = tp(a, "the anchor")
    hold(3.0)
    local sa, wa = sample()
    say("INFO at the anchor: " .. wa .. "; a reading equal to the gate id " .. GATE_ID .. ": " .. tostring(in_gate(sa)))
    local pr = I.prompt()
    local st = VL.prompt.state(I.PROMPT_ID)
    check(oka and pr ~= nil and pr.place ~= nil and pr.place.id == ID and st == "shown", "the buy prompt at the anchor: "
        .. (pr and ("\"" .. tostring(pr.text) .. "\" for " .. tostring(pr.place and pr.place.id)) or "none") .. ", the core reads it " .. tostring(st))
    mark("hotel_anchor")

    -- 3
    step = "bar"
    local b0, n0 = G.last_bounce, G.last_notice
    local okb = tp(BAR, "the hotel bar (bar_nb_23_sg101386)")
    hold(1.0)
    local s0, w0 = sample()
    say("INFO at the bar on arrival: " .. w0 .. "; a reading equal to the gate id " .. GATE_ID .. ": " .. tostring(in_gate(s0)))
    hold(STAY_S / 2 - 1.0)
    mark("hotel_bar")
    hold(math.max(0, STAY_S / 2 - MARK_HOLD))
    local s1, w1 = sample()
    say("INFO at the bar after " .. STAY_S .. " s: " .. w1 .. "; a reading equal to the gate id: " .. tostring(in_gate(s1)))
    watching = false
    if G.log == wrapped then
        G.log = log0
    end
    local d_bar = s1 and F.dist2(s1.x, s1.y, BAR.x, BAR.y) or 99
    local d_land = (s1 and s0) and F.dist2(s1.x, s1.y, s0.x, s0.y) or 99
    local bounced, noticed = G.last_bounce ~= b0, G.last_notice ~= n0
    check(okb and s1 ~= nil and d_bar <= NEAR_M and not bounced and not noticed, "still at the bar after " .. STAY_S .. " s: " .. f1s(d_bar)
        .. " m from the bar point, " .. f1s(d_land) .. " m from where he landed; put back " .. tostring(bounced) .. ", a gate notice " .. tostring(noticed))

    -- 4
    local n_anchor, n_bar = 0, 0
    for i = 1, #caught do
        local c = caught[i]
        if c.step == "anchor" then
            n_anchor += 1
        else
            n_bar += 1
        end
        say("INFO a gate line (" .. c.step .. "): " .. c.text)
    end
    check(#caught == 0, "no gate line for " .. ID .. ": " .. n_anchor .. " at the anchor, " .. n_bar .. " on the bar arrival and stay")

    -- 5
    local f = I.by_id(FLIP_ID)
    check(f ~= nil and f.access == "open" and f.open == true and f.gate == nil and f.gate_def ~= nil and f.buy ~= nil and f.buy.from == "anchor",
        "flip_flop (regression): kind " .. tostring(f and f.kind) .. ", access " .. tostring(f and f.access) .. ", gate in use "
        .. tostring(f and f.gate ~= nil) .. " (kept in the data " .. tostring(f and f.gate_def ~= nil) .. "), buy spot " .. tostring(f and f.buy and f.buy.from))

    -- back
    if sx ~= nil then
        tp({ x = sx, y = sy, z = sz }, "back to the start")
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end
