-- Vice Life business survey 2 (scripts\lib\vicelife\biz_survey.luau), job 10 after window 1143. Loaded by
-- scripts\vicelife_business.luau at load only when lib\vicelife\biz_config.luau says SURVEY = a list of place
-- ids (and REAL_TEST is off): ONE short window that visits each place, FINDS its inside and reads what a new
-- kind needs before it can be driven (the clubs: { "delights", "shore_club", "capri_cc", "mount_hailes" }). It
-- runs once, in a tick of its own; the module keeps running beside it (it drives only owned places of active
-- kinds). Game calls only through the module's guarded caller (its stop rule holds) and the core (announced
-- teleports, so not "away"; positions; GET_INTERIOR_AT_COORDS); the census reads are the bar scout's (windows
-- 1136-1141). No other native.
--
-- Window 1143 (survey 1): all four anchors are OUTDOORS (Property's buy spots); a blind 4 m step from a door
-- fell under the map (Mount Hailes, z -52.6); the player's GET_INTERIOR_FROM_ENTITY read 0 inside Delights
-- right after a teleport (the core's own note: it answered 0 for a player standing in an interior); the
-- outside point "away from the anchor" was inside. So, per place (lines "vicelife: biz survey ..."; MARK
-- lines "MARK inside <mark> <moment>"):
--   1 the arrival at the anchor, a SETTLED READ (below), one ped scan there (positions, interiors).
--   2 the target interior: the data's (iid, else Property's gate), else the one most peds near the anchor
--     stand in (room key not 0), else the one most grid points read.
--   3 THE FINDER: a grid around the anchor (R.FIND_R 30 m, step 2.5 m, at the anchor's height and +-3 m),
--     each point's interior from the core; none of the target there: a wider grid (60 m, 5 m, 10 more
--     heights). One line: the points asked, the interiors read and how often, the matches. Then the 3 best
--     inside points (R.inside_points: deep in the matched cells, a guest's floor, near the centre of the
--     guests in it (peds not in the place's staff list: where customers stand, never behind a counter; none
--     seen: the matched cells' centre), 4 m or more from the place's counter points, 4 m apart). A place with
--     counters and counter_try: also the point that far short of the counters' centre toward the guests'
--     centre (none seen: the matched cells' centre; Delights).
--   4 the tries, best first: a teleport, a settled read; fell (more than 3 m under the target, or no ground
--     after 3 s): "fell", back to the anchor, the next one; inside (the entity read: the target, a room): the
--     inside point, no more grid tries (the counter try still runs, then back to the inside point).
--   5 MARK arrived at the inside point (none found: at the anchor, back there if a try moved him), the census
--     there (20 s: as survey 1), MARK census.
--   6 only when a settled read said inside: safe-stand candidates (the inside point and up to 3 customer
--     spots: distances to staff peds, counter points, known games) and the outside point through the door
--     nearest the inside point (R.out_through, 5 m beyond it, away from the inside point): the 5 nearest
--     doors' points, box read 0 first, not game-locked first; a teleport to the first, a settled read,
--     MARK outside when the entity read says outdoors, else the next (2 teleports at most; fell: back to the
--     anchor). No doors listed: the anchor stands in when the arrival's entity read said outdoors.
-- SETTLED READ: after the core's teleport (it holds the player 2 s), the ground: two position reads 0.5 s
-- apart within 0.15 m in height (3 s at most); then, up to 3 s until it shows a room, the module's
-- GET_INTERIOR_FROM_ENTITY with the room key (its look every 0.5 s, counted once it is from where the player
-- stands), and the core's GET_INTERIOR_AT_COORDS 0.5 m above him (the "box read"); one line with both.
-- WINDOW 1146: GET_INTERIOR_AT_COORDS answers for an interior's whole bounding box (Delights: the street at
-- the anchor read 343553 while the entity read 0; 1,089 of the 1,323 grid points matched), so INSIDE is the
-- entity read only (interior = the target, room key not 0) and OUTDOORS is an entity read of 0; the box read
-- only finds the grid's cells. And the finder's ranking of those cells in one resume passed VISE's budget
-- (20,000 safepoints): the grid, its reads and the ranking pause (vise.wait(0)) every so many steps.
-- Then back to the start and "survey END places=N arrived=A census=C inside=I". The game taking the player
-- (away): up to 60 s for him to be back, else the survey ends there. A stop of the module ends it too.
-- 0.4.2 (job 12, window 1147: Mount Hailes' first two grid points had no floor, the third stood outdoors at
-- its glass front door; a teleport does not reach its inside): a place with walk_in (biz_places) is not
-- searched by the grid. THE WALK-IN: a teleport to its walk_in point outside, a settled read; Property's door
-- walk_in.door (its index in Property's doors: Property opens a game-locked front door for all when the
-- player is near) and the goal walk_in.past m beyond it on the line from the start; the player's own
-- TASK_GO_TO_COORD_ANY_MEANS to the goal (the throw-out's walk, proven on peds in runs 1136-1141; on the
-- player it is new), up to WALK_S for him to come within WALK_NEAR of it (a line every 3 s), CLEAR_PED_TASKS
-- on him (his controls back), a settled read. Inside by the entity read: census, safe-stand candidates and
-- the outside point = the walk's start (a teleport back there, MARK outside when its read says outdoors).
-- Not inside: the census where he stands, then back to the start.
-- 0.4.5 (job 15, window 1151: the walk ended outdoors in front of Mount Hailes' closed glass doors; the census
-- there saw one ped INSIDE 418049, 9 m west): a walk that does not end inside goes on with THE PED FINDER: back
-- to the outside point (the walk's start), the census there (it lists the peds inside the target by their own
-- entity read), then teleports to PED_D m from such a ped, nearest the start first (PED_PEDS peds at most):
-- in front of it first (its forward read again: a seated or standing ped faces into the room), then its left,
-- its right, behind it; points whose box read is 0 (outside the interior's bounds) last. Each try: a teleport,
-- the settled read (ground and entity reads, as above); fell: back to the start, the next one; inside by the
-- entity read: the inside point (MARK arrived, the census there, safe-stand candidates, then the outside
-- point again: the walk's start, MARK outside). Every try is one line.
-- 0.4.6 (job 16): a place of a SHOP kind (biz_kinds shop = true: the generated store rows of
-- lib\vicelife\biz_data_shops.luau, unsurveyed) is read by THE SHOP SURVEY (lib\vicelife\biz_survey_shop.luau:
-- the arrival at the counter is the inside point when its entity read is inside, a stand on the customer side,
-- a 10 s census, the counter points, the clerk's side, rooms and staff groups, door scans, an outside point
-- 12-20 m from the counter facing the store: the forecourt frame at a gas station). The census can be shorter
-- (its seconds) and returns the peds and the staff-candidate groups too; one scan can read more details. Run
-- 1156: the census's customer rule now gets the population type and the lead flag (the play rule's x), so a
-- script ped (pop 8, the back office's guard) is no longer counted as a customer.

local CENSUS_S = 20.0
local CENSUS_EVERY = 2.0
local PED_LINES = 24
local DETAILS_PER_SCAN = 6
local BACK_WAIT = 60.0
local GRID_PER_TICK = 40 -- grid points read between two pauses (window 1146: VISE's budget)
local TRIES = 3
local OUT_M = 5.0
local OUT_DOORS = 5
local OUT_TRIES = 2 -- teleports at most to find the outside point
local WALK_S = 15.0 -- 0.4.2: the walk-in: the longest wait for the player's walk ...
local WALK_NEAR = 1.5 -- ... to come within this (flat) of its goal
local PED_D = 1.25 -- 0.4.5: the ped finder: this far from a ped inside ...
local PED_PEDS = 2 -- ... around this many of them at most (4 sides each)
local ZERO16 = string.rep("\0", 16)
local STOP_ERR = "biz survey: stopped"

local F = require("vicelife/kit") -- the shared kit: flat, the position read, the ground wait

return function(M, VL, R, P, K, ids)
    local fin, f0, f1, xyz, hx, hexh = R.finite, M.f0, M.f1, M.xyz, M.hx, M.hexh
    local pc, num = M.pc, M.num
    local S = { launched = false, places = 0, arrived = 0, census = 0, inside = 0, machines_said = false, shops = 0, stands = 0,
        outside = 0, shop_list = {} }

    local function say(t) M.log("survey " .. t) end

    local function pxyz(p)
        return p and xyz(p.x, p.y, p.z) or "?"
    end

    local flat = F.flat

    -- The game has the player: wait up to BACK_WAIT; still away or stopped: raise.
    local function ok_to_go()
        if M.stop ~= nil then
            error(STOP_ERR, 0)
        end
        if M.away ~= nil then
            say("the game has the player (" .. M.away .. "): waiting up to " .. f0(BACK_WAIT) .. " s")
            local t0 = M.clock
            while M.away ~= nil and M.clock - t0 < BACK_WAIT and M.stop == nil do
                vise.wait(100)
            end
            if M.away ~= nil or M.stop ~= nil then
                error(STOP_ERR, 0)
            end
        end
    end

    -- One tick's pause inside long work (VISE's budget: 20,000 safepoints a resume; window 1146).
    local function pause()
        vise.wait(0)
        if M.stop ~= nil then
            error(STOP_ERR, 0)
        end
    end

    local function wait_s(sec)
        local t = M.clock + sec
        local n = 0
        while M.clock < t and n < 20000 do
            n += 1
            vise.wait(50)
        end
        ok_to_go()
    end

    local function model_text(v)
        if type(v) == "string" then
            local s = tostring(v)
            local d = string.match(s, "^0[xX]0*(%x*)$")
            return d and ("0x" .. (d == "" and "0" or d)) or s
        elseif fin(v) then
            return string.format("0x%X", v)
        end
        return "?"
    end

    -- The interior at a point from the core (GET_INTERIOR_AT_COORDS); nil when not read.
    local function interior_at(x, y, z)
        local id = VL.world.interior_at(x, y, z)
        return type(id) == "number" and id or nil
    end

    -- The settled read (see the header): { x, y, z, ic, ie, rk, steady, fell }.
    local function settled(target, what)
        ok_to_go()
        local t0 = M.clock
        -- the ground: position reads 0.5 s apart until two agree within 0.15 m in height (3 s at most)
        local x, y, z, steady = F.ground_wait(VL, wait_s, function() return M.clock end, 3.0, 0.5, 0.15)
        -- the entity read (the module's look, every 0.5 s; counted once it is from here) until it shows a room
        local t1 = M.clock
        local ic, code, n = nil, nil, 0
        local ie, rk, fresh = nil, nil, false
        repeat
            ic, code = VL.world.interior_at_player()
            n += 1
            local me = M.me
            fresh = me ~= nil and x ~= nil and (me.x - x) ^ 2 + (me.y - y) ^ 2 <= 4.0 and math.abs(me.z - z) <= 3.0
            ie, rk = nil, nil
            if fresh then
                ie, rk = me.ie, me.rk
            end
            if ie ~= nil and ie ~= 0 and rk ~= nil and rk ~= 0 then
                break
            end
            wait_s(0.5)
        until M.clock - t1 >= 3.0
        local rd = { x = x, y = y, z = z, ic = type(ic) == "number" and ic or nil, ie = ie, rk = rk, steady = steady,
            fresh = fresh }
        rd.fell = target ~= nil and R.fell(target.z, z, steady)
        say(what .. " settled after " .. f1(M.clock - t0) .. " s: at " .. (x and xyz(x, y, z) or "?") .. " (dz "
            .. ((z and target) and f1(z - target.z) or "?") .. "), ground " .. (steady and "found" or "NOT found") .. "; "
            .. "entity " .. f0(rd.ie) .. ", room " .. hx(rd.rk) .. (fresh and "" or " (no look from here yet)") .. " ("
            .. n .. " reads); box read " .. tostring(rd.ic or code))
        return rd
    end

    -- Inside the target by the player's own entity read (interior and room key); outdoors: it read 0.
    local function in_target(rd, target)
        return rd ~= nil and target ~= nil and rd.ie == target and rd.rk ~= nil and rd.rk ~= 0
    end

    local function outdoors(rd)
        return rd ~= nil and rd.fresh and (rd.ie == 0 or rd.rk == 0)
    end

    -- A teleport through the core, then the settled read; nil when the teleport failed.
    local function go(p, what)
        ok_to_go()
        local ok, why = M.tp(p.x, p.y, p.z)
        if not ok then
            say(what .. ": teleport to " .. pxyz(p) .. " FAILED: " .. why)
            return nil
        end
        return settled(p, what .. " (" .. pxyz(p) .. ")")
    end

    -- One census scan: every ped near the player read; new peds get their details (a few per scan; dmax:
    -- this many in this scan, 0.4.6).
    local function scan(C, iid, dmax)
        local me = M.me
        local hs = M.nearby()
        if me == nil or hs == nil then
            C.unread += 1
            return
        end
        C.scans += 1
        local details = 0
        for i, h in ipairs(hs) do
            if h ~= me.p and vise.native.handle_valid(h) then
                local r = C.peds[h]
                if r == nil then
                    local oka, isped = pc(h, "ENTITY::IS_ENTITY_A_PED", "h->b")
                    local okb, isplayer = pc(h, "PED::IS_PED_A_PLAYER", "h->b")
                    if oka and okb and isped == true and isplayer == false then
                        r = { h = h, n = #C.list + 1, scans = 0, inside = 0, moved = 0 }
                        C.peds[h] = r
                        C.list[#C.list + 1] = r
                    end
                end
                if r ~= nil then
                    local okd, dead = pc(h, "PED::IS_PED_DEAD_OR_DYING", "h,b->b", true)
                    local okc, x, y, z = pc(h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
                    if okd and dead == false and okc and fin(x) and fin(y) and fin(z) then
                        r.ie = num(pc(h, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32"))
                        r.rk = num(pc(h, "INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32"))
                        if r.x0 == nil then
                            r.x0, r.y0, r.z0 = x, y, z
                        end
                        r.x, r.y, r.z = x, y, z
                        r.moved = math.max(r.moved, math.sqrt((x - r.x0) ^ 2 + (y - r.y0) ^ 2))
                        r.scans += 1
                        if iid ~= nil and r.ie == iid and r.rk ~= nil and r.rk ~= 0 then
                            r.inside += 1
                        end
                        if not r.detailed and details < (dmax or DETAILS_PER_SCAN) then
                            details += 1
                            r.detailed = true
                            local okm, model = pc(h, "ENTITY::GET_ENTITY_MODEL", "h->u64")
                            r.model = okm and model_text(model) or "?"
                            local key = okm and R.model_key(model) or nil
                            r.lead = key ~= nil and R.LEADS[key] ~= nil
                            r.pop = num(pc(h, "ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32"))
                            local oks, sc = pc(h, "PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", false)
                            if oks then
                                r.scen = sc == true
                            end
                            r.rel = R.u32(num(pc(h, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32")))
                        end
                    end
                end
            end
            if i % 4 == 0 then
                vise.wait(0) -- spread the reads over ticks
            end
        end
    end

    local function group_word(g, staff_set, pl)
        if g == nil then
            return "no group read"
        end
        return (staff_set[g] and ("known staff (" .. (pl.staff and "the place's" or "its kind's") .. "; never thrown out)"))
            or R.NEVER[g] or (g == M.my_rel and "the player's own group") or "?"
    end

    -- The census (secs: CENSUS_S when nil): customers, known staff inside, the peds inside, every ped seen, and
    -- the staff-candidate groups { [group] = true } (0.4.6).
    local function census(id, pl, iid, secs)
        local C = { peds = {}, list = {}, scans = 0, unread = 0 }
        local t0 = M.clock
        while M.clock - t0 < (secs or CENSUS_S) do
            scan(C, iid)
            wait_s(CENSUS_EVERY)
        end
        S.census += 1
        local staff_set = K.staff_set(pl)
        local probe = { iid = iid, staff_set = staff_set }
        local inside_n, groups, gorder, customers, staff_spots, ins = 0, {}, {}, {}, {}, {}
        for _, r in ipairs(C.list) do
            local is_in = r.scans > 0 and r.inside * 2 >= r.scans
            if is_in then
                inside_n += 1
                ins[#ins + 1] = r
            end
            local g = r.rel or -1
            local G = groups[g]
            if G == nil then
                G = { n = 0, inside = 0, scen = 0, still = 0, pops = {} }
                groups[g] = G
                gorder[#gorder + 1] = g
            end
            G.n += 1
            G.inside += is_in and 1 or 0
            G.scen += r.scen and 1 or 0
            G.still += (r.moved < 1.0) and 1 or 0
            G.pops[f0(r.pop)] = true
            local cu = iid ~= nil and R.customer(probe, r.ie, r.rk, r.rel, M.my_rel, { pop = r.pop, lead = r.lead })
            if cu and is_in then
                customers[#customers + 1] = r
            elseif is_in and r.rel ~= nil and staff_set[r.rel] then
                staff_spots[#staff_spots + 1] = r
            end
        end
        say(id .. " census: " .. #C.list .. " peds seen in " .. C.scans .. " scans (" .. C.unread .. " unreadable), " .. inside_n
            .. " inside interior " .. f0(iid) .. "; the player's own group " .. hx(M.my_rel))
        for i, r in ipairs(C.list) do
            if i > PED_LINES then
                say(id .. " ... " .. (#C.list - PED_LINES) .. " more peds not listed")
                break
            end
            say(id .. " p" .. r.n .. " " .. hexh(r.h) .. " model=" .. tostring(r.model) .. " pop=" .. f0(r.pop) .. " scen="
                .. (r.scen == nil and "?" or (r.scen and "1" or "0")) .. " rel=" .. hx(r.rel) .. " at=" .. xyz(r.x, r.y, r.z)
                .. " ie=" .. f0(r.ie) .. " rk=" .. hx(r.rk) .. " inside=" .. r.inside .. "/" .. r.scans .. " moved=" .. f1(r.moved))
        end
        local cand = {}
        for _, g in ipairs(gorder) do
            local G = groups[g]
            local pops = {}
            for k in pairs(G.pops) do
                pops[#pops + 1] = k
            end
            table.sort(pops)
            local word = group_word(g >= 0 and g or nil, staff_set, pl)
            if word == "?" and G.inside > 0 and G.scen == G.n and G.still == G.n then
                word = "staff candidate (inside, all in a scenario, none moved 1 m; seated guests look the same: check the frames)"
                cand[g] = true
            end
            say(id .. " group " .. (g >= 0 and hx(g) or "unread") .. ": " .. G.n .. " peds, " .. G.inside .. " inside, " .. G.scen
                .. " in a scenario, " .. G.still .. " still, pop " .. table.concat(pops, "/") .. ": " .. word)
        end
        say(id .. " customers inside by the module's rule: " .. #customers .. (iid == nil and " (no interior known: none counted)" or ""))
        M.mark_line(pl.mark or id, "census", "peds=" .. #C.list .. " inside=" .. inside_n .. " customers=" .. #customers)
        return customers, staff_spots, ins, C.list, cand
    end

    -- 0.4.5: THE PED FINDER (see the header): the inside point by a ped inside the target, or nil.
    local function ped_find(id, target, ins, start)
        if target == nil or #ins == 0 then
            say(id .. " ped finder: no ped inside " .. f0(target) .. " in the census: no try")
            return nil
        end
        table.sort(ins, function(a, b)
            return flat(a, start) < flat(b, start)
        end)
        local n = 0
        for pi = 1, math.min(PED_PEDS, #ins) do
            local r = ins[pi]
            local x, y, z, fx, fy, fresh = r.x, r.y, r.z, nil, nil, false
            if M.exists(r.h) then -- where it is now and its forward
                local okc, cx, cy, cz = pc(r.h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
                if okc and fin(cx) and fin(cy) and fin(cz) then
                    x, y, z, fresh = cx, cy, cz, true
                end
                local okf, a, b = pc(r.h, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3")
                local l = (okf and fin(a) and fin(b)) and math.sqrt(a * a + b * b) or 0
                if l > 0.1 then
                    fx, fy = a / l, b / l
                end
            end
            local how = fx and "its forward" or "no forward read: away from the start first"
            if fx == nil then -- away from the start (deeper in), then the sides, then toward the start
                local dx, dy = x - start.x, y - start.y
                local l = math.sqrt(dx * dx + dy * dy)
                fx, fy = (l > 0.1) and dx / l or 0, (l > 0.1) and dy / l or 1
            end
            local sides = { { "in front of it", fx, fy }, { "left of it", -fy, fx }, { "right of it", fy, -fx }, { "behind it", -fx, -fy } }
            local cand = {}
            for pass = 1, 2 do
                for _, sd in ipairs(sides) do
                    local p = { x = x + sd[2] * PED_D, y = y + sd[3] * PED_D, z = z, side = sd[1] }
                    if pass == 1 then
                        p.ia = interior_at(p.x, p.y, p.z)
                        sd.p = p
                    end
                    local zero = sd.p.ia == 0
                    if (pass == 1 and not zero) or (pass == 2 and zero) then
                        cand[#cand + 1] = sd.p
                    end
                end
            end
            say(id .. " ped finder: ped p" .. r.n .. " " .. hexh(r.h) .. " at " .. xyz(x, y, z) .. (fresh and " (read again)" or " (the census's)")
                .. ", rel " .. hx(r.rel) .. ", room " .. hx(r.rk) .. "; " .. f1(flat({ x = x, y = y }, start)) .. " m from the start; sides by " .. how)
            for _, p in ipairs(cand) do
                n += 1
                say(id .. " ped finder try " .. n .. ": " .. f1(PED_D) .. " m " .. p.side .. " (p" .. r.n .. ") " .. pxyz(p) .. ", box read " .. f0(p.ia))
                local rd = go(p, id .. " ped finder try " .. n)
                if rd ~= nil and rd.fell then
                    say(id .. " ped finder try " .. n .. ": fell (" .. (rd.steady and (f1(rd.z - p.z) .. " m under it") or "no ground")
                        .. "); back to the start, the next one")
                    go(start, id .. " back at the walk's start")
                elseif rd ~= nil and in_target(rd, target) then
                    say(id .. " ped finder try " .. n .. ": INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. ") at " .. pxyz(rd))
                    return { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "the ped finder (try " .. n .. ")" }
                else
                    say(id .. " ped finder try " .. n .. ": not inside (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")")
                end
            end
        end
        say(id .. " ped finder: no try was inside (" .. n .. " tries); back to the start")
        go(start, id .. " back at the walk's start")
        return nil
    end

    local function nearest(list, c)
        local d = math.huge
        for _, r in ipairs(list or {}) do
            if fin(r.x) and fin(r.y) then
                d = math.min(d, flat(r, c))
            end
        end
        return d
    end

    local function safe_spots(id, pl, inside, customers, staff_spots)
        if not S.machines_said then
            S.machines_said = true
            say("no proven reading shows the game's machines (arcade, pinball, jukebox, ATM: the interaction target read "
                .. "failed in 1136): the frames must show them; the safe keeps 7 m from known ones, 4 m from counters")
        end
        local cands = { { what = "the inside point", x = inside.x, y = inside.y, z = inside.z } }
        for i = 1, math.min(3, #customers) do
            local r = customers[i]
            cands[#cands + 1] = { what = "where customer p" .. r.n .. " stood", x = r.x, y = r.y, z = r.z }
        end
        for _, c in ipairs(cands) do
            local ds, dc, dg = nearest(staff_spots, c), nearest(pl.counters, c), nearest(pl.games, c)
            local function m(d, none)
                return d < math.huge and (f1(d) .. " m") or none
            end
            say(id .. " safe-stand candidate " .. c.what .. " at " .. pxyz(c) .. ": staff " .. m(ds, "none seen") .. ", counter "
                .. m(dc, "none known") .. ", game " .. m(dg, "none known") .. ((ds < 2.0) and "; WITHIN 2 m OF STAFF (staff-only?)"
                or "") .. ((dc < P.COUNTER_GAP) and "; within 4 m of a counter" or ""))
        end
    end

    -- The outside point through the door nearest the inside point: the points 5 m beyond the OUT_DOORS
    -- nearest doors, those whose box read is 0 first, then the rest (window 1146: the box covers the street
    -- too), not game-locked before game-locked, each nearest first; a teleport to the first, OUTDOORS only
    -- by the entity read there; else the next (OUT_TRIES teleports at most). rd0: the arrival's settled read
    -- (no doors: the anchor stands in when it was outdoors by it).
    local function outside(id, pl, prop, inside, anchor, rd0)
        local doors = R.doors_near(pl.doors or (prop and prop.doors), inside)
        if #doors == 0 then
            say(id .. " outside point: no doors listed; the anchor " .. pxyz(anchor) .. " read entity " .. f0(rd0 and rd0.ie)
                .. " (box " .. f0(rd0 and rd0.ic) .. ")" .. (outdoors(rd0) and ": outdoors, it stands in (not through a door; no teleport)"
                or ": not outdoors by the entity read: none"))
            return
        end
        local order, ops = {}, {}
        for pass = 1, 4 do
            for i = 1, math.min(OUT_DOORS, #doors) do
                local d = doors[i]
                if pass == 1 then
                    local p = R.out_through(d, inside, OUT_M)
                    p.ia = interior_at(p.x, p.y, p.z)
                    say(id .. " outside point " .. i .. " " .. pxyz(p) .. ": " .. f0(OUT_M) .. " m beyond door " .. tostring(d.k) .. " at "
                        .. pxyz(d) .. (d.g and " (game-locked)" or "") .. ", " .. f1(flat(d, inside)) .. " m from the inside point; "
                        .. "box read " .. f0(p.ia))
                    ops[i] = p
                end
                local op = ops[i]
                local zero = op.ia == 0
                if (pass == 1 and zero and not d.g) or (pass == 2 and zero and d.g) or (pass == 3 and not zero and not d.g)
                    or (pass == 4 and not zero and d.g) then
                    order[#order + 1] = { p = op, i = i, g = d.g, zero = zero }
                end
            end
        end
        for t = 1, math.min(OUT_TRIES, #order) do
            local c = order[t]
            say(id .. " outside point try " .. t .. ": point " .. c.i .. " (box read " .. (c.zero and "0" or "not 0") .. ", "
                .. (c.g and "game-locked" or "not game-locked") .. ")")
            local rd = go(c.p, id .. " outside point " .. c.i)
            if rd ~= nil and rd.fell then
                say(id .. " outside point " .. c.i .. ": fell; back to the anchor")
                go(anchor, id .. " back at the anchor")
            elseif outdoors(rd) then
                M.mark_line(pl.mark or id, "outside", "ie=" .. f0(rd.ie) .. " ic=" .. f0(rd.ic))
                return
            else
                say(id .. " outside point " .. c.i .. ": not outdoors by the entity read (" .. f0(rd and rd.ie) .. ")")
            end
        end
        say(id .. " outside point: none found outdoors in " .. math.min(OUT_TRIES, #order) .. " tries")
    end

    -- The grid's interiors: each point's id (nil: not read); counts by id ("-1": not read), in first-seen order.
    local function find(anchor, r, s, dzs)
        local cells = R.grid(anchor, r, s, dzs, pause)
        local counts, order = {}, {}
        for i, c in ipairs(cells) do
            c.id = interior_at(c.x, c.y, c.z)
            local key = c.id or -1
            if counts[key] == nil then
                counts[key] = 0
                order[#order + 1] = key
            end
            counts[key] += 1
            if i % GRID_PER_TICK == 0 then
                pause()
            end
        end
        table.sort(order, function(a, b)
            if counts[a] ~= counts[b] then
                return counts[a] > counts[b]
            end
            return a < b
        end)
        local words = {}
        for i = 1, math.min(5, #order) do
            local key = order[i]
            words[i] = (key == -1 and "unread" or f0(key)) .. " x" .. counts[key]
        end
        return cells, counts, order, table.concat(words, ", ")
    end

    -- 0.4.2: the walk-in (see the header).
    local function walk(id, pl, prop)
        local wi, target = pl.walk_in, pl.iid
        local d = prop and prop.doors and prop.doors[wi.door or 1]
        local start = { x = wi.x, y = wi.y, z = wi.z }
        local l = d and fin(d.x) and fin(d.y) and fin(d.z) and flat(d, start) or 0
        if l < 0.5 then
            say(id .. " walk-in: Property's door " .. tostring(wi.door) .. " is not listed (or at the start): no walk")
            return
        end
        local past = wi.past or 6.0
        local goal = { x = d.x + past * (d.x - start.x) / l, y = d.y + past * (d.y - start.y) / l, z = d.z }
        say(id .. " walk-in: from " .. pxyz(start) .. " through Property's door " .. tostring(wi.door) .. " " .. tostring(d.k) .. " at "
            .. pxyz(d) .. (d.g and " (game-locked: Property opens it for all)" or "") .. " to " .. f1(past) .. " m past it " .. pxyz(goal))
        local rd0 = go(start, id .. " walk-in start")
        if rd0 ~= nil and rd0.fell then -- no floor yet under the first teleport there (window 1147's grid points)
            say(id .. " walk-in start: fell; to the start again")
            rd0 = go(start, id .. " walk-in start again")
        end
        if rd0 == nil or rd0.fell then
            say(id .. " walk-in: " .. (rd0 and "fell at the start twice" or "the start not reached") .. ": no walk")
            return
        end
        S.arrived += 1
        wait_s(2.0) -- Property's door write (its own tick) before the walk
        local me = M.me
        local okt = me ~= nil and pc(me.p, "TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,u64,u32,f32->", goal.x, goal.y, goal.z, 1.0,
            ZERO16, 0, 0, -1.0)
        say(id .. " walk-in: the player's walk to the goal: " .. (me and M.okt(okt) or "the player is not readable"))
        local t0, t_say = M.clock, M.clock
        local x, y, z, dist = nil, nil, nil, nil
        repeat
            wait_s(0.5)
            x, y, z = F.position(VL)
            dist = x and flat({ x = x, y = y }, goal) or nil
            if M.clock - t_say >= 3.0 then
                t_say = M.clock
                say(id .. " walk-in +" .. f0(M.clock - t0) .. " s: at " .. (x and xyz(x, y, z) or "?") .. ", " .. f1(dist) .. " m from the "
                    .. "goal; entity " .. f0(M.me and M.me.ie) .. ", room " .. hx(M.me and M.me.rk))
            end
        until (dist ~= nil and dist <= WALK_NEAR) or M.clock - t0 >= WALK_S
        local me2 = M.me
        local okc = me2 ~= nil and pc(me2.p, "TASK::CLEAR_PED_TASKS", "h,b,b->", false, false)
        say(id .. " walk-in: " .. ((dist ~= nil and dist <= WALK_NEAR) and "arrived" or "did NOT arrive") .. " after " .. f1(M.clock - t0)
            .. " s at " .. (x and xyz(x, y, z) or "?") .. " (" .. f1(dist) .. " m from the goal, " .. f1(x and flat({ x = x, y = y }, start))
            .. " m from the start); the player's tasks cleared: " .. M.okt(okc))
        local rd = settled(goal, id .. " walk-in end")
        local inside = nil
        if rd.fell then
            say(id .. " walk-in: fell (" .. (rd.steady and (f1(rd.z - goal.z) .. " m under the goal") or "no ground") .. "); back to the start")
            rd = go(start, id .. " back at the walk-in start") or rd
        elseif in_target(rd, target) then
            inside = { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "the walk-in" }
            S.inside += 1
            say(id .. " walk-in: INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. ") at " .. pxyz(inside))
        else
            say(id .. " walk-in: not inside " .. f0(target) .. " (entity " .. f0(rd.ie) .. ", room " .. hx(rd.rk) .. "; box read "
                .. f0(rd.ic) .. ")")
        end
        if inside == nil then -- 0.4.5: the ped finder from the outside point
            local rd1 = go(start, id .. " outside point: the walk's start")
            if rd1 ~= nil and outdoors(rd1) then
                M.mark_line(pl.mark or id, "outside", "ie=" .. f0(rd1.ie) .. " ic=" .. f0(rd1.ic))
            end
            local _, _, ins = census(id, pl, target)
            inside = ped_find(id, target, ins, start)
            if inside == nil then
                say(id .. " outside point: the walk's start " .. pxyz(start) .. (outdoors(rd1) and ": outdoors by the entity read" or
                    (": NOT outdoors by the entity read (" .. f0(rd1 and rd1.ie) .. ")")) .. "; neither the walk nor the ped finder reached the inside")
                return
            end
            S.inside += 1
            rd = inside.rd
        end
        M.mark_line(pl.mark or id, "arrived", "inside=" .. (inside and "1" or "0") .. " ic=" .. f0(rd.ic) .. " ie=" .. f0(rd.ie))
        local customers, staff_spots = census(id, pl, target)
        if inside ~= nil then
            safe_spots(id, pl, inside, customers, staff_spots)
        end
        local rd2 = go(start, id .. " outside point: the walk's start")
        if rd2 ~= nil and outdoors(rd2) then
            M.mark_line(pl.mark or id, "outside", "ie=" .. f0(rd2.ie) .. " ic=" .. f0(rd2.ic))
        end
        say(id .. " outside point: the walk's start " .. pxyz(start) .. (outdoors(rd2) and ": outdoors by the entity read" or
            (": NOT outdoors by the entity read (" .. f0(rd2 and rd2.ie) .. ")")) .. (inside and "" or "; the walk did not reach the inside"))
    end

    -- 0.4.6: the shop survey (lib\vicelife\biz_survey_shop.luau) with this survey's reads
    local SHOP = require("vicelife/biz_survey_shop")({ M = M, VL = VL, R = R, P = P, K = K, S = S, say = say, go = go,
        in_target = in_target, outdoors = outdoors, census = census, scan = scan, find = find, interior_at = interior_at,
        wait_s = wait_s, pause = pause, safe_spots = safe_spots, pxyz = pxyz, tries = TRIES })

    local function visit(id)
        local pl = P.PLACES[id]
        local prop = P.property(id)
        if pl == nil and prop == nil then
            say(id .. ": unknown place (not in biz_places nor property_places): skipped")
            return
        end
        pl = pl or { kind = prop.kind, name = prop.name, mark = id }
        S.places += 1
        local anchor = pl.anchor or (prop and { x = prop.x, y = prop.y, z = prop.z }) or pl.spot
        local kd = K.KINDS[pl.kind]
        if kd ~= nil and kd.shop and anchor ~= nil then -- 0.4.6: a store (job 16)
            SHOP.visit(id, pl, anchor)
            return
        end
        local gate = prop and prop.gate
        local target = pl.iid or (gate and gate.interiors and gate.interiors[1]) or nil
        local tsrc = target and (pl.iid and "the data's" or "Property's gate") or nil
        say(id .. " (" .. tostring(pl.name) .. ", a " .. tostring(pl.kind) .. "): anchor " .. pxyz(anchor) .. ", interior in the data "
            .. f0(target))
        if pl.walk_in ~= nil then
            walk(id, pl, prop)
            return
        end
        local rd0 = go(anchor, id .. " arrival at the anchor")
        if rd0 == nil then
            return
        end
        S.arrived += 1
        -- one ped scan at the anchor: floors and the peds' interiors
        local C0 = { peds = {}, list = {}, scans = 0, unread = 0 }
        scan(C0, target)
        local pin, votes, best_v = {}, {}, nil
        for _, r in ipairs(C0.list) do
            if r.ie ~= nil and r.ie ~= 0 and r.rk ~= nil and r.rk ~= 0 then
                votes[r.ie] = (votes[r.ie] or 0) + 1
                if best_v == nil or votes[r.ie] > votes[best_v] then
                    best_v = r.ie
                end
            end
        end
        if target == nil and best_v ~= nil then
            target, tsrc = best_v, "the one most peds near the anchor stand in (" .. votes[best_v] .. " of " .. #C0.list .. ")"
        end
        -- the guests in it (not the place's staff: dancers, bar staff behind a counter): where customers stand
        local staff_set = K.staff_set(pl)
        for _, r in ipairs(C0.list) do
            if target ~= nil and r.ie == target and r.rel ~= nil and not staff_set[r.rel] then
                pin[#pin + 1] = r
            end
        end
        local vw = {}
        for ie, nv in pairs(votes) do
            vw[#vw + 1] = f0(ie) .. " x" .. nv
        end
        table.sort(vw)
        say(id .. " peds at the anchor: " .. #C0.list .. ", " .. #pin .. " guests (not known staff) in interior " .. f0(target)
            .. "; interiors with a room key: " .. (#vw > 0 and table.concat(vw, ", ", 1, math.min(5, #vw)) or "none"))
        -- the finder
        local cells, counts, _, words = find(anchor, R.FIND_R, R.FIND_STEP, R.FIND_DZ)
        if target == nil then
            local bc = 0
            for key, n in pairs(counts) do
                if key ~= -1 and key ~= 0 and n > bc then
                    target, bc = key, n
                end
            end
            tsrc = target and ("the one most grid points read (" .. bc .. ")") or nil
        end
        say(id .. " finder: " .. #cells .. " points within " .. f0(R.FIND_R) .. " m, step " .. f1(R.FIND_STEP) .. " m, anchor height "
            .. "and +-3 m; target " .. f0(target) .. " (" .. tostring(tsrc) .. "): " .. (target and counts[target] or 0)
            .. " match; read: " .. words)
        if target ~= nil and (counts[target] or 0) == 0 then
            local c2, k2, _, w2 = find(anchor, R.FIND_R2, R.FIND_STEP2, R.FIND_DZ2)
            say(id .. " finder, wider: " .. #c2 .. " points within " .. f0(R.FIND_R2) .. " m, step " .. f1(R.FIND_STEP2) .. " m, "
                .. "+6 to +30 m and -6 m; target " .. f0(target) .. ": " .. (k2[target] or 0) .. " match; read: " .. w2)
            cells = c2
        end
        local pts, nm, ctr, cby = R.inside_points(cells, target, pin, pl.counters, P.COUNTER_GAP, TRIES, pause)
        say(id .. " inside points: " .. nm .. " cells of " .. f0(target) .. (ctr and ("; ranked by the distance to the "
            .. (cby == "peds" and (#pin .. " guests'") or "matched cells'") .. " centre " .. f1(ctr.x) .. "," .. f1(ctr.y)) or "")
            .. "; the " .. #pts .. " best (4 m from counter points, 4 m apart):")
        for k, p in ipairs(pts) do
            say(id .. " inside point " .. k .. " at " .. pxyz(p) .. ": depth " .. p.depth .. "/8, height " .. f1(p.dz) .. " m, "
                .. (p.floor and ("floor from ped p" .. p.floor.n .. " " .. f1(flat(p.floor, p)) .. " m off") or "no ped floor near")
                .. ", score " .. f1(p.score))
        end
        local ctry = nil
        if pl.counter_try and type(pl.counters) == "table" and #pl.counters > 0 and (#pin > 0 or ctr ~= nil) then
            local cc, pcn = { x = 0, y = 0, z = 0 }, { x = 0, y = 0 }
            for _, c in ipairs(pl.counters) do
                cc.x += c.x / #pl.counters
                cc.y += c.y / #pl.counters
                cc.z += c.z / #pl.counters
            end
            for _, r in ipairs(pin) do
                pcn.x += r.x / #pin
                pcn.y += r.y / #pin
            end
            local toward = #pin > 0 and "the guests' centre" or "the matched cells' centre (no guest in it seen)"
            if #pin == 0 then
                pcn.x, pcn.y = ctr.x, ctr.y
            end
            ctry = R.short_of(cc, pcn, pl.counter_try)
            if ctry ~= nil then
                local zp, zd = nil, math.huge
                for _, r in ipairs(pin) do
                    if flat(r, ctry) < zd then
                        zp, zd = r, flat(r, ctry)
                    end
                end
                ctry.z = zp and zp.z or ctry.z
                say(id .. " counter try " .. pxyz(ctry) .. ": " .. f1(pl.counter_try) .. " m short of the counters' centre " .. pxyz(cc)
                    .. " toward " .. toward .. " " .. xyz(pcn.x, pcn.y, ctry.z) .. " (height: " .. (zp and "the nearest ped's" or
                    "the counters'") .. "); interior there " .. f0(interior_at(ctry.x, ctry.y, ctry.z)))
            end
        end
        -- the tries
        local function try(p, what)
            local rd = go(p, id .. " " .. what)
            if rd == nil then
                return nil
            end
            if rd.fell then
                say(id .. " " .. what .. " fell: " .. (rd.steady and ("settled " .. f1(rd.z - p.z) .. " m under the target") or "no ground")
                    .. "; back to the anchor, the next one")
                go(anchor, id .. " back at the anchor")
                return nil
            end
            local ok_in = in_target(rd, target)
            say(id .. " " .. what .. ": " .. (ok_in and ("INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. ")")
                or ("not inside " .. f0(target) .. " (entity " .. f0(rd.ie) .. ", room " .. hx(rd.rk) .. "; box read " .. f0(rd.ic)
                .. ": the box alone says little)")))
            return ok_in and rd or nil
        end
        local inside = nil
        for k, p in ipairs(pts) do
            local rd = try(p, "inside point " .. k)
            if rd ~= nil then
                inside = { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "inside point " .. k }
                break
            end
        end
        local here = inside and inside.rd or nil
        if ctry ~= nil then
            local rd = try(ctry, "counter try")
            if rd ~= nil and inside == nil then
                inside = { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "the counter try" }
                here = rd
            elseif inside ~= nil then
                here = go(inside, id .. " back at " .. inside.what) or here
            end
        end
        if inside == nil then
            say(id .. " no settled read said inside " .. f0(target) .. ": the census at the anchor; no safe-stand candidates, no "
                .. "outside point")
            here = rd0
            if #pts > 0 or ctry ~= nil then
                here = go(anchor, id .. " census at the anchor") or rd0
            end
        else
            S.inside += 1
            say(id .. " the inside point: " .. inside.what .. " at " .. pxyz(inside))
        end
        M.mark_line(pl.mark or id, "arrived", "inside=" .. (inside and "1" or "0") .. " ic=" .. f0(here and here.ic) .. " ie="
            .. f0(here and here.ie))
        local customers, staff_spots = census(id, pl, target)
        if inside ~= nil then
            safe_spots(id, pl, inside, customers, staff_spots)
            outside(id, pl, prop, inside, anchor, rd0)
        end
    end

    local function run()
        local x, y, z = nil, nil, nil
        local n = 0
        repeat
            x, y, z = F.position(VL)
            if x == nil then
                vise.wait(1000)
            end
            n += 1
        until x ~= nil or n > 180
        if x == nil then
            say("START")
            say("FAIL the player has no position 180 s after the module's start")
            return
        end
        wait_s(10)
        x, y, z = F.position(VL)
        S.start = x and { x = x, y = y, z = z } or nil
        say("START at " .. f0(M.clock) .. " s (module clock); start " .. (x and xyz(x, y, z) or "?") .. "; places "
            .. table.concat(ids, ", ") .. " (survey 2: the finder)")
        M.block = true
        for _, id in ipairs(ids) do
            visit(id)
        end
    end

    vise.on_tick(function(_dt)
        if S.launched then
            return
        end
        if M.selftest == nil then -- the module has not started (the core not ready)
            if M.clock > 300 then
                S.launched = true
                say("START")
                say("END the module did not start in 300 s (stopped: " .. tostring(M.stop) .. ")")
            end
            return
        end
        S.launched = true
        local ok, err = pcall(run)
        if not ok then
            say("stops: " .. (err == STOP_ERR and ("the module stopped (" .. tostring(M.stop) .. ") or the game kept the player ("
                .. tostring(M.away) .. ")") or ("a script error: " .. tostring(err))))
        end
        if S.start ~= nil and M.away == nil and M.stop == nil then
            local okt, why = M.tp(S.start.x, S.start.y, S.start.z)
            say("back to the start: " .. (okt and why or ("failed: " .. why)))
        end
        M.block = false
        if S.shops > 0 then
            local okf, errf = pcall(SHOP.finish)
            if not okf then
                say("the shops' summary failed: " .. tostring(errf))
            end
        end
        say("END places=" .. S.places .. " arrived=" .. S.arrived .. " census=" .. S.census .. " inside=" .. S.inside
            .. (S.shops > 0 and (" shops=" .. S.shops .. " stands=" .. S.stands .. " outside=" .. S.outside) or ""))
    end)
end
