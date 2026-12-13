-- Vice Life business shop survey (scripts\lib\vicelife\biz_survey_shop.luau), job 16, Business 0.4.6. Loaded by
-- lib\vicelife\biz_survey.luau (survey 2), which hands it its reads: the settled read after a teleport (ground,
-- then the player's entity read, then the box read; the fall rule), the census, the grid finder. A place of a
-- shop kind (biz_kinds shop = true: the generated stores of lib\vicelife\biz_data_shops.luau, UNSURVEYED: never
-- driven in play) named in biz_config SURVEY is read here, one store after another (research\shops\notes.md
-- section 6, what a shop needs; its changes 3-6):
--   1 THE ARRIVAL at the main counter (the game's shop point, the anchor), a settled read (fell: once more,
--     then the store is skipped); one ped scan there with every ped's details (the clerk's scenario).
--   2 THE SHORT CUT (change 3): an arrival inside by the player's entity read (an interior, room key not 0) is
--     the inside point (MARK counter: the frame shows which side of the counter he landed on). Else survey 2's
--     finder (the 30 m grid around the counter; the target interior from the peds near it, else the grid; up
--     to 3 inside points 4 m from every counter point near the guests, each a teleport and a settled read;
--     fell: back to the counter). None inside: THE INSIDE NOT FOUND (the census at the counter; the outside
--     point is still looked for).
--   3 THE STAND (watch-out 1: behind a counter is staff-only, windows 1140-1141): after the short cut he stands
--     at the counter, maybe on the clerk's side. The stand: 4 m or more from every counter point, 2 m or more
--     from every clerk (a ped inside, in a scenario, within 3 m of a counter point) and script ped, on the
--     customer side (beyond the counter from the clerk; no clerk read: toward the guests; neither: a guess,
--     said so): a ring 4.5 / 6 m around the counter (16 ways, box read = the interior, 0.8 m from any ped),
--     within 3 m of a guest first; up to 2 teleports, inside by the entity read. Found by the finder: its
--     inside point is the stand (4 m from the counters, near the guests).
--   4 MARK arrived, THE CENSUS (change 4: 10 s, not 20) at the stand (else the inside point, else the
--     counter), MARK census.
--   5 THE READINGS: each counter point (its type, box read, distance from the inside point and the stand, the
--     clerk there, the peds near it); the counter side of the inside point and the stand (the staff-only area:
--     the clerk's side); one business? (several points: the box read and the rooms at each); ROOMS (change 6:
--     the inside point's, the stand's, the clerks', rooms only staff stood in, the stand's room aside); the staff
--     groups for the kind's list (the census's staff candidates and the clerks' groups); the safe / buy stand
--     candidates.
--   6 THE DOORS: the core's door scan (VL.world.find_doors; keys only, no positions) 8 m around the stand (full:
--     again at 4 m) and 15 m around the outside point; keys in both: the front door candidates.
--   7 THE OUTSIDE POINT (change 5): a ring 12 / 16 / 20 m around the counter (16 ways, the floor's height + 0.5
--     m); only points whose box read is 0 (outside the interior's bounds), the customer side's way first (30
--     degree steps), nearer first; a teleport and a settled read OUTDOORS by the entity read (up to 2; fell:
--     back to the counter); then he is turned to face the counter (ENTITY::SET_ENTITY_HEADING in radians, as
--     Property's real test) and the camera put behind him (CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH, run
--     1153): MARK forecourt at a gas station (the pumps settle the gas column), MARK outside elsewhere.
--   8 one SUMMARY line per store (with the seconds it took); at the END the stores that share an interior.
-- Natives: only those survey 2 and the real test called without a fault (runs 1146-1156), through the module's
-- guarded caller; the door scan and the box reads through the core. It writes nothing (no store, no data).
-- 0.4.8 (job 18, after runs 1157, 1158, 1160: research\shops\survey_1157-1160.md):
--   * THE INTERIOR: the data's (a surveyed store), else the arrival's entity read, else THE BOX READ AT THE ROW'S
--     OWN COUNTER POINT (side by side, dn_25 and sb_15: the peds' vote took the neighbour's interior); the vote
--     only when that read is 0, and a vote that differs is logged, not taken.
--   * THE TILLS: the game's own buy prompt shows at the till (EMPANADA, SLINGER APPAREL, NOLA FINERY in the
--     frames), where a clerk of group K.STAFF_BAR (0x6B0618A6, not a script ped) stands, about 6 m from the shop
--     point (which stands on the entrance side). A till's clerk is no guest (the finder's centre was the till);
--     every stand keeps TILL_GAP (4 m) from the tills: the ring (step 3) drops nearer points; the finder asks
--     for more points and tries those 4 m from a till first; an inside point nearer a till that no ring point
--     replaces is MOVED OFF THE TILL as tools\stores_to_bizdata.py moves the surveyed stands (toward the counter
--     point, to 4 m from the clerk and 1.5 m or more from the counter point, when the counter point's box read is
--     the interior; else straight away from the clerk), a box read and a teleport; inside by the entity read: the
--     stand; else the inside point stays the stand, said AT THE TILL. No guest: the tills' floor guides the
--     finder (no till either: the cells, as before); no clerk at the counter and no guest: the customer side is
--     toward the till (into the store).
--   * BESIDE THE PEDS (jewelry_ds_23: the finder's points had no floor; every ped inside a script ped): no inside
--     point from the finder: spots BESIDE_D m from a ped inside toward the counter point, 4 m from every counter
--     point, the box read the interior, nearest the counter point first; up to PED_TRIES teleports.
--   * A SURVEYED STORE (its stand in the data; batch W5): the data's stand first (its till and counter distances
--     said); inside by the entity read: the stand (the census and the frame there); else the survey's own way.
--   * THE COUNTER POINT OUTSIDE (the arrival's entity read 0, all 17 stores of runs 1157-1160): the ring after the
--     finder takes the customer side from the guests, the tills, else toward the clerk (into the store), not
--     "away from the clerk" (out of the store); the readings say the counter sides are a guess there.
--   * the readings say the tills from the census and each stand candidate's distance from them; SUMMARY 2 the
--     stand's kind, its till distance, the interior and where it came from, the counter's box read.
-- 0.4.8b (job 20, after runs 1168-1170: research\shops\survey_1168-1170.md):
--   * RULE 1, THE OUTSIDE POINT: taken only with the entity read 0 AND the player's box read 0, and the box read 0
--     also OUT_UP m above him (run 1169: dn_25's forecourt point read entity 0 but box 555265: it stood inside the
--     gold shop next door; run 1158 read the same spot box 0 at a lower height). None in the first ring: a second
--     ring 25 / 30 / 35 m (nb_tpk_05: all 48 points read the interior's box; clothing_dn_25: both box-0 points fell).
--   * RULE 2, THE TILLS: a stand under TILL_OK from a till's clerk is REJECTED (no stand), never kept "AT THE
--     TILL"; the peds are scanned again from every inside point reached (jewelry_sb_15: the back room's till clerk
--     was not in the arrival's scan) and the tills, clerks and guests read again; a ped within WITH_TILL m of a
--     till's clerk stands with it and is no guest (the suits by the back room's till drew the finder there); the
--     till's customer side (from the nearest till's clerk toward the counter point, the entrance side) first: the
--     finder's points on it first, the ring's points not behind a till, moved off the till toward the counter point
--     (or straight away from the clerk only from its customer side); a stand behind a till that nothing replaces is
--     said ON THE TILL'S STAFF SIDE; after the census a stand under TILL_OK from a till read there is REJECTED too.
--   * CAMERA ROOM (run 1170, ss_63: both frames the back of his head): lib\vicelife\biz_survey_cam.luau at the stand
--     (else the inside point), before MARK arrived (its word there: cam=room / turned / blocked / unread).
--   * the data's stand line says the run whose frames showed it good (frames N, the data's checked).

local SHOP_CENSUS_S = 10.0
local ARRIVE_DETAILS = 16 -- the arrival's ped scan reads every ped's details (the clerk's scenario)
local CLERK_R, CLERK_DZ = 3.0, 2.0 -- a clerk: inside, in a scenario, this near a counter point (flat; height)
local STAFF_GAP = 2.0
local STAND_D = { 4.5, 6.0 }
local STAND_TRIES = 2
local OUT_R = { 12.0, 16.0, 20.0 }
local OUT_TRIES = 2
local WAYS = 16
local DOOR_IN_R, DOOR_SMALL_R, DOOR_OUT_R = 8.0, 4.0, 15.0
local DOOR_WAIT = 5.0
local DOOR_KEYS_SHOWN = 6
local CAM_RESET = "CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH"
local TILL_GAP = 4.0 -- job 18: every stand this far (flat) from a till's clerk (the game's own buy prompt)
local TILL_OK = TILL_GAP - 0.05 -- ... a distance this or more counts (the data's stands: 2 decimals)
local TILL_C_MIN = 1.5 -- ... moved off the till toward the counter point: this far from it at least
local EXTRA_POINTS = 2 -- the finder asks for this many more inside points (those near a till go last)
local BESIDE_D, PED_TRIES = 1.2, 2 -- beside the peds: this far from a ped inside, toward the counter point; teleports
local WITH_TILL, WITH_TILL_DZ = 2.5, 2.0 -- job 20: a ped this near a till's clerk (flat; height) stands with it: no guest
local TILL_SIDE, TILL_SIDE_R = 0.0, 6.0 -- job 20: the till's customer side: cos above this toward the counter point,
-- from the nearest till's clerk within TILL_SIDE_R m (farther: no side)
local OUT_R2, OUT_TRIES2 = { 25.0, 30.0, 35.0 }, 2 -- job 20: a second, wider outside ring when the first gives none
local OUT_UP = 1.0 -- job 20: the box read this far above the outside point too (a shop's box above his feet, run 1158)

local F = require("vicelife/kit")

return function(X)
    local M, VL, R, P, K, S = X.M, X.VL, X.R, X.P, X.K, X.S
    local say, go, in_target, outdoors, pxyz = X.say, X.go, X.in_target, X.outdoors, X.pxyz
    local f0, f1, hx = M.f0, M.f1, M.hx
    local fin, flat = R.finite, F.flat
    local cam_room = require("vicelife/biz_survey_cam")(X) -- job 20: camera room (its own lib: this one is near 64 KiB)
    local SH = {}

    local function inside_of(r, target)
        return target ~= nil and r.ie == target and r.rk ~= nil and r.rk ~= 0 and fin(r.x) and fin(r.y) and fin(r.z)
    end

    -- The clerks: peds inside the target, in a scenario (or of a staff-candidate group), within CLERK_R of a
    -- counter point: { r, ci = the counter's index, d }, the main counter's (point 1) first, each nearest first.
    local function clerks_of(list, target, counters, groups)
        local out = {}
        for _, r in ipairs(list) do
            if inside_of(r, target) and (r.scen == true or (groups ~= nil and r.rel ~= nil and groups[r.rel])) then
                local best, bd = nil, CLERK_R
                for ci, cp in ipairs(counters) do
                    local d = flat(r, cp)
                    if d <= bd and math.abs(r.z - cp.z) <= CLERK_DZ then
                        best, bd = ci, d
                    end
                end
                if best ~= nil then
                    out[#out + 1] = { r = r, ci = best, d = bd }
                end
            end
        end
        table.sort(out, function(a, b)
            if a.ci ~= b.ci then
                return a.ci < b.ci
            end
            return a.d < b.d
        end)
        return out
    end

    -- job 18: the tills' clerks: peds inside the target of the bar staff group (K.STAFF_BAR), not script peds
    -- (population under R.SCRIPT_POP): the game's own buy prompt shows where they stand (runs 1157-1160).
    local function tills_of(list, target)
        local out = {}
        for _, r in ipairs(list) do
            if inside_of(r, target) and r.rel == K.STAFF_BAR and fin(r.pop) and r.pop < R.SCRIPT_POP then
                out[#out + 1] = r
            end
        end
        return out
    end

    -- The way from a counter point away from a clerk (the customer side), or nil.
    local function away(cp, r)
        local dx, dy = cp.x - r.x, cp.y - r.y
        local l = math.sqrt(dx * dx + dy * dy)
        if l < 0.2 then
            return nil
        end
        return { x = dx / l, y = dy / l }
    end

    -- How far a point lies on a side's way from a counter point: the cosine of the angle (-1..1).
    local function side_cos(sd, cp, p)
        local dx, dy = p.x - cp.x, p.y - cp.y
        local l = math.sqrt(dx * dx + dy * dy)
        if l < 0.01 then
            return 0
        end
        return (dx * sd.x + dy * sd.y) / l
    end

    -- job 20: the till's customer side at p: the cosine from the nearest till's clerk (within TILL_SIDE_R m) toward
    -- the counter point c (1: on that way; below TILL_SIDE: behind the till), and that clerk; nil when none.
    local function till_side(tills, c, p)
        local k, d = nil, TILL_SIDE_R
        for _, t in ipairs(tills or {}) do
            local dd = flat(t, p)
            if dd <= d then
                k, d = t, dd
            end
        end
        local sd = k and away(c, k)
        if sd == nil then
            return nil, nil
        end
        return side_cos(sd, k, p), k
    end

    -- job 20: a ped standing with a till's clerk (within WITH_TILL m, flat; WITH_TILL_DZ in height): no guest.
    local function with_till(r, tills)
        for _, t in ipairs(tills) do
            if t ~= r and flat(t, r) <= WITH_TILL and math.abs(t.z - r.z) <= WITH_TILL_DZ then
                return true
            end
        end
        return false
    end

    -- The customer side's way from the main counter (point 1): away from its clerk, else toward the guests, else
    -- (job 18) toward a till's clerk farther than CLERK_R from it (the shop point on the entrance side: into the
    -- store); nil. Job 18: c_out (the counter point read outside the interior by the arrival's entity read, as in
    -- all 17 stores of runs 1157-1160): "away from its clerk" would point out of the store, so the guests, the
    -- tills, then toward that clerk (into the store).
    local function side_of(c, clerks, guests, tills, c_out)
        for _, k in ipairs(c_out and {} or clerks) do
            local sd = k.ci == 1 and away(c, k.r) or nil
            if sd ~= nil then
                sd.how = "away from the clerk at " .. pxyz(k.r) .. " (" .. f1(k.d) .. " m from the main counter)"
                return sd
            end
        end
        if #guests > 0 then
            local gx, gy = 0.0, 0.0
            for _, g in ipairs(guests) do
                gx += g.x / #guests
                gy += g.y / #guests
            end
            local dx, dy = gx - c.x, gy - c.y
            local l = math.sqrt(dx * dx + dy * dy)
            if l >= 0.2 then
                return { x = dx / l, y = dy / l, how = "toward the " .. #guests .. " guests' centre (no clerk read)" }
            end
        end
        for _, t in ipairs(tills or {}) do
            local l = flat(t, c)
            if l > CLERK_R then
                return { x = (t.x - c.x) / l, y = (t.y - c.y) / l, how = "toward the till's clerk p" .. t.n .. " (" .. f1(l) .. " m from the main counter: into the store)" }
            end
        end
        for _, k in ipairs(c_out and clerks or {}) do
            local l = flat(k.r, c)
            if l >= 0.2 then
                return { x = (k.r.x - c.x) / l, y = (k.r.y - c.y) / l, how = "toward the clerk p" .. k.r.n .. " (the counter point reads outside: into the store)" }
            end
        end
        return nil
    end

    local function nearest(list, p)
        local d = math.huge
        for _, q in ipairs(list or {}) do
            if fin(q.x) and fin(q.y) then
                d = math.min(d, flat(q, p))
            end
        end
        return d
    end

    -- 3 THE STAND (see the header): the stand, or nil and whether he was moved. The ring's points 4 m+ from every
    -- counter point, 2 m+ from clerks and script peds, 0.8 m+ from any ped (no teleport onto one), on the
    -- customer side, in the interior's box; within 3 m of a guest first (a floor customers stand on). Job 18: and
    -- TILL_GAP m from every till's clerk. Job 20: and not behind a till (its customer side's cosine above
    -- TILL_SIDE; on it first).
    local function stand_check(id, c, counters, target, avoid, guests, peds, side, inside, tills)
        local cands = {}
        for di, d in ipairs(STAND_D) do
            for w = 0, WAYS - 1 do
                local a = w * 2 * math.pi / WAYS
                local p = { x = c.x + d * math.cos(a), y = c.y + d * math.sin(a), z = inside.z, what = f1(d) .. " m from the counter (way " .. w .. ")" }
                local ts = till_side(tills, c, p)
                if R.clear_of(counters, p.x, p.y, p.z, P.COUNTER_GAP) and nearest(avoid, p) >= STAFF_GAP and nearest(peds, p) >= 0.8
                    and nearest(tills, p) >= TILL_OK and (side == nil or side_cos(side, c, p) > 0.2) and (ts == nil or ts > TILL_SIDE) then
                    p.ia = X.interior_at(p.x, p.y, p.z)
                    if p.ia ~= nil and p.ia == target then
                        p.score = (side and side_cos(side, c, p) or 0) - (di - 1) * 0.1 + ((nearest(guests, p) <= 3.0) and 1 or 0) + (ts or 0) * 0.5
                        p.k = #cands
                        cands[#cands + 1] = p
                    end
                end
            end
            X.pause()
        end
        table.sort(cands, function(a, b)
            if a.score ~= b.score then
                return a.score > b.score
            end
            return a.k < b.k
        end)
        say(id .. " stand: the customer side " .. (side and side.how or "NOT read (no clerk, no guest: a guess; check the frames)") .. "; " .. #cands
            .. (#tills > 0 and " candidates (4 m+ from counters and tills, 2 m+ from clerks" or " candidates (4 m+ from every counter point, 2 m+ from clerks")
            .. (side and ", on that side" or "") .. (#tills > 0 and ", not behind a till)" or ", in the interior's box)"))
        local n = math.min(STAND_TRIES, #cands)
        for t = 1, n do
            local p = cands[t]
            say(id .. " stand try " .. t .. ": " .. p.what .. " " .. pxyz(p) .. (side and (", side " .. f1(side_cos(side, c, p))) or "")
                .. ", counter " .. f1(nearest(counters, p)) .. " m, clerk " .. (#avoid > 0 and (f1(nearest(avoid, p)) .. " m") or "none read")
                .. (#tills > 0 and (", till " .. f1(nearest(tills, p)) .. " m") or ""))
            local rd = go(p, id .. " stand try " .. t)
            if rd ~= nil and rd.fell then
                say(id .. " stand try " .. t .. ": fell; back to the inside point")
                go(inside, id .. " back at the inside point")
            elseif rd ~= nil and in_target(rd, target) then
                say(id .. " stand try " .. t .. ": INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. "): the stand")
                return { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = p.what }, true
            else
                say(id .. " stand try " .. t .. ": not inside (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")")
            end
        end
        say(id .. " stand: none inside in " .. n .. " tries")
        return nil, n > 0
    end

    -- job 18: an inside point p nearer than TILL_GAP to a till's clerk MOVED OFF THE TILL (see the header): the
    -- stand, or nil (said why; the player back at p when a teleport went elsewhere). Job 20: behind the till (its
    -- staff side) only toward the counter point (its customer side), never farther away from the clerk; the moved
    -- point TILL_OK m from every till.
    local function off_till(id, c, cbox, p, target, tills)
        local k, d = nil, math.huge
        for _, t in ipairs(tills) do
            local dd = flat(t, p)
            if dd < d then
                k, d = t, dd
            end
        end
        if k == nil or d >= TILL_OK then
            return nil
        end
        local ck = flat(c, k)
        local sd = away(c, k)
        local cs = sd and side_cos(sd, k, p) or 1
        local behind = cs <= TILL_SIDE
        local q, how = nil, nil
        if ck >= TILL_GAP + 1.0 and (cbox == target or behind) then
            local dd = math.min(TILL_GAP, ck - TILL_C_MIN)
            q = { x = k.x + dd * (c.x - k.x) / ck, y = k.y + dd * (c.y - k.y) / ck, z = p.z }
            how = "toward the counter point, " .. f1(dd) .. " m from the clerk" .. (cbox ~= target
                and " (behind the till: its customer side first; the counter point's box read is not the interior)" or "")
        elseif d >= 0.5 and not behind then
            q = { x = k.x + TILL_GAP * (p.x - k.x) / d, y = k.y + TILL_GAP * (p.y - k.y) / d, z = p.z }
            how = "away from the clerk to " .. f1(TILL_GAP) .. " m" .. (cbox ~= target and " (the counter point's box read is not the interior)" or "")
        else
            say(id .. " off the till: the inside point " .. pxyz(p) .. " is " .. f1(d) .. " m from the till's clerk p" .. k.n .. (behind
                and (": behind it (its staff side, cos " .. f1(cs) .. "): not moved farther from it") or ": too near to move"))
            return nil
        end
        q.ia = X.interior_at(q.x, q.y, q.z)
        say(id .. " off the till: the inside point " .. pxyz(p) .. " is " .. f1(d) .. " m from the till's clerk p" .. k.n .. " at " .. pxyz(k)
            .. (behind and (", behind it (cos " .. f1(cs) .. ")") or ""))
        say(id .. " off the till: " .. how .. ": " .. pxyz(q) .. ", box read " .. f0(q.ia) .. ", counter " .. f1(flat(q, c)) .. " m")
        local dq = nearest(tills, q)
        if dq < TILL_OK then
            say(id .. " off the till: that point is " .. f1(dq) .. " m from a till's clerk: not tried")
            return nil
        end
        if q.ia ~= target then
            say(id .. " off the till: that point's box read is not interior " .. f0(target) .. ": not tried")
            return nil
        end
        local rd = go(q, id .. " off the till")
        if rd ~= nil and not rd.fell and in_target(rd, target) then
            say(id .. " off the till: INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. "): the stand, "
                .. f1(flat(rd, k)) .. " m from the till's clerk")
            return { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "moved off the till" }
        end
        say(id .. " off the till: " .. ((rd ~= nil and rd.fell) and "fell" or ("not inside (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")"))
            .. "; back to the inside point")
        go(p, id .. " back at the inside point")
        return nil
    end

    -- job 18: BESIDE THE PEDS (see the header): the inside point { x, y, z, rd, what } or nil.
    local function beside_peds(id, c, target, counters, tills, list)
        local cands = {}
        for _, r in ipairs(list) do
            if inside_of(r, target) then
                local l = flat(r, c)
                if l > BESIDE_D + 0.2 then
                    local p = { x = r.x + BESIDE_D * (c.x - r.x) / l, y = r.y + BESIDE_D * (c.y - r.y) / l, z = r.z, r = r, dc = l - BESIDE_D }
                    local np = math.huge
                    for _, q in ipairs(list) do
                        if q ~= r and fin(q.x) and fin(q.y) then
                            np = math.min(np, flat(q, p))
                        end
                    end
                    if np >= 0.8 and R.clear_of(counters, p.x, p.y, p.z, P.COUNTER_GAP) then
                        p.ia = X.interior_at(p.x, p.y, p.z)
                        if p.ia == target then
                            cands[#cands + 1] = p
                        end
                    end
                end
            end
        end
        table.sort(cands, function(a, b)
            if a.dc ~= b.dc then
                return a.dc < b.dc
            end
            return a.r.n < b.r.n
        end)
        say(id .. " beside the peds: " .. #cands .. " spot(s) " .. f1(BESIDE_D) .. " m from a ped inside toward the counter point (4 m+ from every counter point, "
            .. "0.8 m+ from the other peds, box read " .. f0(target) .. ")")
        for t = 1, math.min(PED_TRIES, #cands) do
            local p = cands[t]
            local r = p.r
            say(id .. " beside try " .. t .. ": " .. f1(BESIDE_D) .. " m from p" .. r.n .. " (rel " .. hx(r.rel) .. ", pop " .. f0(r.pop) .. ") " .. pxyz(p)
                .. ", counter " .. f1(nearest(counters, p)) .. " m" .. (#tills > 0 and (", till " .. f1(nearest(tills, p)) .. " m") or ""))
            local rd = go(p, id .. " beside try " .. t)
            if rd ~= nil and rd.fell then
                say(id .. " beside try " .. t .. ": fell; back to the counter")
                go(c, id .. " back at the counter")
            elseif rd ~= nil and in_target(rd, target) then
                say(id .. " beside try " .. t .. ": INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. ")")
                return { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "beside p" .. r.n }
            else
                say(id .. " beside try " .. t .. ": not inside (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")")
            end
        end
        return nil
    end

    -- job 18: A SURVEYED STORE's stand from the data, first: { x, y, z, rd, what } when inside by the entity read.
    local function stand_first(id, pl, c, counters, target, tills)
        local p = pl.stand
        local dt = nearest(tills, p)
        say(id .. " the data's stand " .. pxyz(p) .. " (run " .. f0(pl.run) .. (pl.moved and ", moved" or ", where the survey stood")
            .. (pl.checked and (", frames " .. f0(pl.checked)) or "") .. "): till "
            .. (dt < math.huge and (f1(dt) .. " m" .. (dt < TILL_OK and " (UNDER 4 m)" or "")) or "none read") .. (pl.till and (", the data's till "
            .. f1(flat(p, pl.till)) .. " m") or "") .. ", counter " .. f1(nearest(counters, p)) .. " m")
        if pl.moved then
            say(id .. " the data's stand moved " .. pl.moved)
        end
        local rd = go(p, id .. " the data's stand")
        if rd ~= nil and not rd.fell and in_target(rd, target) then
            say(id .. " the data's stand: INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. (pl.room and rd.rk ~= pl.room
                and ("; the data's room " .. hx(pl.room)) or "") .. "): the stand")
            return { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "the data's stand" }
        end
        say(id .. " the data's stand: " .. ((rd ~= nil and rd.fell) and "fell" or ("not inside (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")"))
            .. "; back to the counter, the survey's own way")
        go(c, id .. " back at the counter")
        return nil
    end

    -- 6 a door scan through the core: the set of keys, full; nil when it gave none.
    local function doors_at(id, p, rad, what)
        local ans = F.await(function(cb)
            VL.world.find_doors(p.x, p.y, p.z, rad, cb)
        end, DOOR_WAIT, M.wait_cond)
        if type(ans) ~= "table" then
            say(id .. " doors " .. what .. ": no answer in " .. f0(DOOR_WAIT) .. " s")
            return nil, false
        end
        if not ans.ok then
            say(id .. " doors " .. what .. ": the scan failed (" .. tostring(ans.code) .. ")")
            return nil, false
        end
        local keys, set = {}, {}
        for _, k in ipairs(type(ans.doors) == "table" and ans.doors or {}) do
            local s = string.lower(tostring(k))
            if not set[s] then
                set[s] = true
                keys[#keys + 1] = s
            end
        end
        table.sort(keys)
        say(id .. " doors " .. what .. " (the core's scan, " .. f0(rad) .. " m around " .. pxyz(p) .. "): " .. #keys .. " keys" .. (#keys > 0
            and (": " .. table.concat(keys, " ", 1, math.min(DOOR_KEYS_SHOWN, #keys)) .. (#keys > DOOR_KEYS_SHOWN and " ..." or "")) or "")
            .. "; things " .. f0(ans.things) .. (ans.full and "; FULL (256 things at most: doors may be missing)" or ""))
        return set, ans.full == true
    end

    -- 7 THE OUTSIDE POINT (see the header): { x, y, z, rd } or nil. Job 20: RULE 1, the entity read 0 AND the box read
    -- 0 (and 0 OUT_UP m above him); none in the first ring: a second, wider one.
    local function outside_ring(id, pl, c, floor_z, side)
        local function ring(radii, ntry, word, t0)
            local cands, n = {}, 0
            for _, rr in ipairs(radii) do
                for w = 0, WAYS - 1 do
                    local a = w * 2 * math.pi / WAYS
                    local p = { x = c.x + rr * math.cos(a), y = c.y + rr * math.sin(a), z = floor_z + 0.5, rr = rr, k = n, off = 0 }
                    n += 1
                    p.ia = X.interior_at(p.x, p.y, p.z)
                    if p.ia == 0 then
                        if side ~= nil then
                            local cs = math.cos(a) * side.x + math.sin(a) * side.y
                            p.off = math.deg(math.acos(math.max(-1, math.min(1, cs))))
                        end
                        cands[#cands + 1] = p
                    end
                end
                X.pause()
            end
            table.sort(cands, function(a, b)
                local ka, kb = math.floor(a.off / 30), math.floor(b.off / 30)
                if ka ~= kb then
                    return ka < kb
                end
                if a.rr ~= b.rr then
                    return a.rr < b.rr
                end
                return a.k < b.k
            end)
            say(id .. " outside " .. word .. ": " .. n .. " points " .. f0(radii[1]) .. "-" .. f0(radii[#radii]) .. " m from the main counter at height "
                .. f1(floor_z + 0.5) .. ", " .. #cands .. " read box 0 (outside the interior's bounds); first " .. (side and "the customer side's way"
                or "the nearest (no side read)"))
            local tries = math.min(ntry, #cands)
            for i = 1, tries do
                local t = t0 + i
                local p = cands[i]
                say(id .. " outside try " .. t .. ": " .. f0(p.rr) .. " m from the counter, " .. f0(p.off) .. " deg off the customer side's way, " .. pxyz(p))
                local rd = go(p, id .. " outside try " .. t)
                local up = (rd ~= nil and not rd.fell and outdoors(rd)) and X.interior_at(rd.x, rd.y, rd.z + OUT_UP) or nil
                if rd ~= nil and rd.fell then
                    say(id .. " outside try " .. t .. ": fell; back to the counter")
                    go(c, id .. " back at the counter")
                elseif rd ~= nil and outdoors(rd) and rd.ie == 0 and rd.ic == 0 and up == 0 then
                    say(id .. " outside try " .. t .. ": the entity read 0, the box read 0 at his feet and 0 at " .. f1(OUT_UP) .. " m above him (rule 1)")
                    local me = M.me
                    local hd = math.atan2(-(c.x - rd.x), c.y - rd.y)
                    local okh = me ~= nil and M.pc(me.p, "ENTITY::SET_ENTITY_HEADING", "h,f32->", hd)
                    local okr = M.call(CAM_RESET, "->")
                    X.wait_s(1.0)
                    say(id .. " outside point " .. pxyz(rd) .. ": OUTDOORS by the entity read; turned to face the counter " .. f1(flat(rd, c)) .. " m away (heading "
                        .. M.okt(okh) .. ", camera reset " .. M.okt(okr) .. ")")
                    M.mark_line(pl.mark or id, pl.kind == "gas" and "forecourt" or "outside", "ie=" .. f0(rd.ie) .. " ic=" .. f0(rd.ic) .. " up=" .. f0(up)
                        .. " to_counter=" .. f1(flat(rd, c)))
                    return { x = rd.x, y = rd.y, z = rd.z, rd = rd }, tries
                elseif rd ~= nil and outdoors(rd) then
                    say(id .. " outside try " .. t .. ": the entity read says outdoors, but " .. (rd.ie ~= 0 and ("its interior is " .. f0(rd.ie) .. " (room 0)")
                        or (rd.ic ~= 0 and ("the box read is " .. f0(rd.ic)) or ("the box read " .. f1(OUT_UP) .. " m above him is " .. f0(up))))
                        .. ": NOT an outside point (rule 1: the entity read 0 AND the box read 0)")
                else
                    say(id .. " outside try " .. t .. ": not outdoors by the entity read (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")")
                end
            end
            say(id .. " outside point: none outdoors in " .. tries .. " tries" .. (#cands == 0 and " (no ring point outside the interior's box)" or "")
                .. (word ~= "ring" and " (ring 2)" or ""))
            return nil, tries
        end
        local out, n1 = ring(OUT_R, OUT_TRIES, "ring", 0)
        if out == nil then
            out = ring(OUT_R2, OUT_TRIES2, "ring 2 (wider, job 20)", n1)
        end
        return out
    end

    -- 5 THE READINGS after the census (see the header).
    local function readings(id, pl, counters, target, inside, stand, list, cand, c_out)
        local clerks = clerks_of(list, target, counters, cand)
        local is_clerk, staff, customers = {}, {}, {}
        for _, k in ipairs(clerks) do
            is_clerk[k.r] = true
        end
        local staff_set = K.staff_set(pl)
        local probe = { iid = target, staff_set = staff_set }
        local function staffish(r)
            return is_clerk[r] or (r.rel ~= nil and (staff_set[r.rel] or cand[r.rel])) or false
        end
        for _, r in ipairs(list) do
            if r.scans > 0 and r.inside * 2 >= r.scans then
                if staffish(r) then
                    staff[#staff + 1] = r
                elseif target ~= nil and R.customer(probe, r.ie, r.rk, r.rel, M.my_rel, { pop = r.pop, lead = r.lead }) then
                    customers[#customers + 1] = r
                end
            end
        end
        local parts = {}
        for ci, cp in ipairs(counters) do
            local ia = X.interior_at(cp.x, cp.y, cp.z)
            local kc = nil
            for _, k in ipairs(clerks) do
                if k.ci == ci then
                    kc = k
                    break
                end
            end
            local near, rooms = 0, {}
            for _, r in ipairs(list) do
                if fin(r.x) and fin(r.y) and flat(r, cp) <= CLERK_R then
                    near += 1
                    rooms[#rooms + 1] = hx(r.rk)
                end
            end
            local ds = stand and flat(stand, cp) or nil
            say(id .. " counter " .. ci .. " (" .. tostring(pl.points and pl.points[ci] or "?") .. ") " .. pxyz(cp) .. ": box read " .. f0(ia) .. "; the inside point "
                .. (inside and (f1(flat(inside, cp)) .. " m") or "-") .. ", the stand " .. (ds and (f1(ds) .. " m" .. (ds < P.COUNTER_GAP and " (UNDER 4 m)" or "")) or "-")
                .. "; " .. (kc and ("clerk p" .. kc.r.n .. " " .. f1(kc.d) .. " m (rel " .. hx(kc.r.rel) .. ", room " .. hx(kc.r.rk) .. ")") or "no clerk within 3 m")
                .. "; peds within 3 m " .. near)
            parts[#parts + 1] = "point " .. ci .. " box " .. f0(ia) .. " rooms " .. (#rooms > 0 and table.concat(rooms, "/") or "-")
        end
        if #counters > 1 then
            say(id .. " one business? " .. table.concat(parts, "; ") .. "; the inside point's room " .. hx(inside and inside.rd.rk))
        end
        -- the counter side: the inside point and the stand against the main counter's clerk (else the first one)
        local k1 = clerks[1]
        if k1 == nil then
            say(id .. " counter side: no clerk read (inside, in a scenario, within 3 m of a counter point): the side only from the frames")
        else
            local cp = counters[k1.ci]
            local sd = away(cp, k1.r)
            say(id .. " staff-only area: the clerk p" .. k1.r.n .. " at " .. pxyz(k1.r) .. ", " .. f1(k1.d) .. " m from counter point " .. k1.ci
                .. ": its side of the counter (room " .. hx(k1.r.rk) .. "); nothing of ours within 2 m of it or on that side")
            if c_out then -- job 18
                say(id .. " counter side: the counter point read outside the interior (the arrival's entity read): the sides below are a guess (the shop "
                    .. "point may stand at the entrance, runs 1157-1160)")
            end
            for _, q in ipairs({ { "the inside point", inside }, { "the stand", stand } }) do
                local p = q[2]
                if p ~= nil and sd ~= nil then
                    local cs = side_cos(sd, cp, p)
                    say(id .. " counter side: " .. q[1] .. " " .. pxyz(p) .. ", " .. f1(flat(p, k1.r)) .. " m from the clerk: " .. (cs > 0.2
                        and "on the customer side" or (cs < -0.2 and "ON THE CLERK'S SIDE (staff-only?)" or "beside the counter (neither side)"))
                        .. " (cos " .. f1(cs) .. ")")
                end
            end
        end
        -- rooms (change 6)
        local rs, rorder = {}, {}
        for _, r in ipairs(list) do
            if inside_of(r, target) then
                local e = rs[r.rk]
                if e == nil then
                    e = { staff = 0, other = 0 }
                    rs[r.rk] = e
                    rorder[#rorder + 1] = r.rk
                end
                if staffish(r) then
                    e.staff += 1
                else
                    e.other += 1
                end
            end
        end
        table.sort(rorder)
        local only, others, crooms = {}, {}, {}
        local srk = stand and stand.rd.rk or nil
        for _, rk in ipairs(rorder) do
            local e = rs[rk]
            if e.other == 0 and rk ~= srk then -- the stand's room is the customer side (step 3), not staff-only
                only[#only + 1] = hx(rk) .. " (" .. e.staff .. ")"
            else
                others[#others + 1] = hx(rk) .. " (" .. e.staff .. " staff, " .. e.other .. " others)"
            end
        end
        for _, k in ipairs(clerks) do
            crooms[#crooms + 1] = hx(k.r.rk)
        end
        say(id .. " rooms: the inside point " .. hx(inside and inside.rd.rk) .. ", the stand " .. hx(srk) .. ", the clerks' "
            .. (#crooms > 0 and table.concat(crooms, "/") or "-") .. "; only staff stood in: " .. (#only > 0 and table.concat(only, ", ") or "none")
            .. "; with others: " .. (#others > 0 and table.concat(others, ", ") or "none"))
        -- the staff groups for the kind's list
        local gl, gs = {}, {}
        for g in pairs(cand) do
            if not gs[g] then
                gs[g] = true
                gl[#gl + 1] = g
            end
        end
        for _, k in ipairs(clerks) do
            if k.r.rel ~= nil and not gs[k.r.rel] then
                gs[k.r.rel] = true
                gl[#gl + 1] = k.r.rel
            end
        end
        table.sort(gl)
        local gw = {}
        for i, g in ipairs(gl) do
            gw[i] = hx(g)
        end
        say(id .. " staff groups for the kind's list: " .. (#gw > 0 and table.concat(gw, ", ") or "none read") .. " (the census's staff candidates and the clerks'"
            .. " groups; the kind lists none yet: until it does a clerk would count as a customer)")
        -- job 18: the tills (the game's own buy prompt shows there)
        local tills = tills_of(list, target)
        if #tills == 0 then
            say(id .. " tills: none read (group " .. hx(K.STAFF_BAR) .. ", not a script ped, inside)")
        end
        for i = 1, math.min(4, #tills) do
            local t = tills[i]
            say(id .. " till p" .. t.n .. " at " .. pxyz(t) .. " (group " .. hx(K.STAFF_BAR) .. ", pop " .. f0(t.pop) .. ": the game's buy prompt): the stand "
                .. (stand and (f1(flat(stand, t)) .. " m" .. (flat(stand, t) < TILL_OK and " (UNDER 4 m)" or "")) or "-") .. ", the counter point "
                .. f1(nearest(counters, t)) .. " m")
        end
        -- the safe / buy stand candidates
        local cl = {}
        if stand ~= nil then
            cl[#cl + 1] = { what = "the stand", p = stand }
        end
        if inside ~= nil and (stand == nil or flat(stand, inside) > 0.5) then
            cl[#cl + 1] = { what = "the inside point", p = inside }
        end
        for i = 1, math.min(3, #customers) do
            cl[#cl + 1] = { what = "where customer p" .. customers[i].n .. " stood", p = customers[i] }
        end
        for _, q in ipairs(cl) do
            local ds, dc, dt = nearest(staff, q.p), nearest(counters, q.p), nearest(tills, q.p)
            say(id .. " safe / buy stand candidate " .. q.what .. " " .. pxyz(q.p) .. ": staff " .. (ds < math.huge and (f1(ds) .. " m") or "none seen")
                .. ", counter " .. f1(dc) .. " m" .. ((ds < STAFF_GAP) and "; WITHIN 2 m OF STAFF (staff-only?)" or "")
                .. ((dc < P.COUNTER_GAP) and "; within 4 m of a counter (the game's prompt)" or "")
                .. (dt < math.huge and ("; till " .. f1(dt) .. " m" .. (dt < TILL_OK and " (WITHIN 4 m OF THE TILL: the game's buy prompt)" or "")) or ""))
        end
        return #customers, #staff, stand and nearest(tills, stand) or nil
    end

    function SH.visit(id, pl, c)
        local t0 = M.clock
        S.shops += 1
        local counters = (type(pl.counters) == "table" and #pl.counters > 0) and pl.counters or { c }
        local res = { id = id }
        S.shop_list[#S.shop_list + 1] = res
        local names = {}
        for i = 1, #counters do
            names[i] = tostring(pl.points and pl.points[i] or "?")
        end
        say(id .. " (" .. tostring(pl.name) .. ", a " .. tostring(pl.kind) .. (pl.type and (", the game's " .. tostring(pl.type)) or "") .. "): the shop survey"
            .. (pl.unsurveyed and "; UNSURVEYED (never driven in play)" or "") .. "; price " .. R.money(pl.price))
        say(id .. " the main counter (anchor) " .. pxyz(c) .. "; " .. #counters .. " shop points: " .. table.concat(names, ", ")
            .. (pl.kind == "gas" and ("; gas " .. tostring(pl.gas)) or ""))
        -- 1 the arrival
        local rd0 = go(c, id .. " arrival at the counter")
        if rd0 ~= nil and rd0.fell then
            say(id .. " arrival: fell (" .. (rd0.steady and (f1(rd0.z - c.z) .. " m under the counter") or "no ground") .. "); to the counter again")
            rd0 = go(c, id .. " arrival at the counter again")
        end
        if rd0 == nil or rd0.fell then
            res.why = rd0 and "the arrival fell twice" or "the counter not reached"
            say(id .. " " .. res.why .. ": the store skipped")
            return
        end
        S.arrived += 1
        -- job 18: the box read at the row's own counter point decides the interior (after the data's and the
        -- arrival's entity read)
        local cbox = X.interior_at(c.x, c.y, c.z)
        local target, tsrc = pl.iid, pl.iid and "the data's" or nil
        if target == nil and rd0.ie ~= nil and rd0.ie ~= 0 and rd0.rk ~= nil and rd0.rk ~= 0 then
            target, tsrc = rd0.ie, "the arrival's entity read"
        end
        if target == nil and cbox ~= nil and cbox ~= 0 then
            target, tsrc = cbox, "the box read at the row's own counter point"
        end
        say(id .. " the counter point's box read: " .. f0(cbox) .. (target == nil and " (no interior there: the peds' vote, else the grid)"
            or (cbox == target and (" = the interior (" .. tostring(tsrc) .. ")") or (": NOT the interior " .. f0(target) .. " (" .. tostring(tsrc) .. ")"))))
        -- 2 the short cut
        local inside = nil
        if in_target(rd0, target) then
            inside = { x = rd0.x, y = rd0.y, z = rd0.z, rd = rd0, what = "the short cut" }
            say(id .. " the short cut: the arrival reads INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd0.rk) .. "): the inside point; no grid")
            M.mark_line(pl.mark or id, "counter", "ie=" .. f0(rd0.ie) .. " rk=" .. hx(rd0.rk))
        end
        local C0 = { peds = {}, list = {}, scans = 0, unread = 0 }
        X.scan(C0, target, ARRIVE_DETAILS)
        local votes, best = {}, nil
        for _, r in ipairs(C0.list) do
            if r.ie ~= nil and r.ie ~= 0 and r.rk ~= nil and r.rk ~= 0 then
                votes[r.ie] = (votes[r.ie] or 0) + 1
                if best == nil or votes[r.ie] > votes[best] then
                    best = r.ie
                end
            end
        end
        if target == nil and best ~= nil then
            target, tsrc = best, "the one most peds near the counter stand in (" .. votes[best] .. " of " .. #C0.list .. ")"
        elseif best ~= nil and best ~= target then
            say(id .. " the peds' vote: interior " .. f0(best) .. " (" .. votes[best] .. " of " .. #C0.list .. " peds): NOT taken (" .. tostring(tsrc) .. " decides)")
        end
        -- job 20: the peds sorted (again after each scan from an inside point): the clerks, the tills' clerks, the
        -- peds to keep away from, the guests (not a till's clerk, not standing with one: WITH_TILL m)
        local clerks0, tills, avoid, guests, withs = {}, {}, {}, {}, 0
        local function sort_peds()
            clerks0 = clerks_of(C0.list, target, counters, nil)
            tills = tills_of(C0.list, target)
            avoid, guests, withs = {}, {}, 0
            local is_c = {}
            for _, k in ipairs(clerks0) do
                is_c[k.r] = true
                avoid[#avoid + 1] = k.r
            end
            for _, t in ipairs(tills) do
                is_c[t] = true -- job 18: a till's clerk is no guest
            end
            for _, r in ipairs(C0.list) do
                if inside_of(r, target) and not is_c[r] then
                    local why = R.excluded({ staff_set = {} }, r.rel, M.my_rel, { pop = r.pop, lead = r.lead })
                    if why == nil and with_till(r, tills) then
                        withs += 1 -- job 20: with a till's clerk (jewelry_sb_15's suits): no guest
                    elseif why == nil then
                        guests[#guests + 1] = r
                    elseif fin(r.pop) and r.pop >= R.SCRIPT_POP then
                        avoid[#avoid + 1] = r -- a script ped (a guard): keep away as from a clerk
                    end
                end
            end
        end
        local told = {}
        local function tell_tills(from)
            for _, t in ipairs(tills) do
                if not told[t] then
                    told[t] = true
                    say(id .. " till clerk p" .. t.n .. " at " .. pxyz(t) .. " (group " .. hx(t.rel) .. ", pop " .. f0(t.pop) .. "), " .. f1(flat(t, c))
                        .. " m from the counter point" .. (from and (", read from " .. tostring(from.what) .. " " .. f1(flat(t, from)) .. " m away") or "")
                        .. ": the game's buy prompt; our stand " .. f0(TILL_GAP) .. " m or more from it")
                end
            end
        end
        sort_peds()
        say(id .. " peds at the counter: " .. #C0.list .. "; interior " .. f0(target) .. " (" .. tostring(tsrc) .. "): " .. #clerks0 .. " clerk(s) (inside, in a"
            .. " scenario, within 3 m of a counter point), " .. #guests .. " guest(s), " .. #tills .. " till clerk(s)")
        if withs > 0 then
            say(id .. " " .. withs .. " ped(s) with a till's clerk (within " .. f1(WITH_TILL) .. " m): no guests")
        end
        tell_tills(nil)
        -- job 20: the peds again from an inside point reached (the back room's till clerk was not in the arrival's
        -- scan at jewelry_sb_15, run 1169): new peds read, the tills, clerks and guests sorted again
        local function rescan(p)
            local n0 = #C0.list
            X.scan(C0, target, ARRIVE_DETAILS)
            sort_peds()
            say(id .. " the peds again from " .. p.what .. ": " .. (#C0.list - n0) .. " new, " .. #C0.list .. " in all; " .. #tills .. " till clerk(s), "
                .. #guests .. " guest(s)" .. (withs > 0 and (", " .. withs .. " with a till's clerk") or "") .. "; the nearest till "
                .. (#tills > 0 and (f1(nearest(tills, p)) .. " m") or "none"))
            tell_tills(p)
        end
        -- job 18: a surveyed store's stand from the data first (batch W5); job 20: under 4 m from a till read from
        -- there it is REJECTED (the point stays the inside point)
        local stand, moved = nil, false
        if type(pl.stand) == "table" and fin(pl.stand.x) and fin(pl.stand.y) and fin(pl.stand.z) and target ~= nil then
            moved = true
            local got = stand_first(id, pl, c, counters, target, tills)
            if got ~= nil then
                rescan(got)
                local dt = nearest(tills, got)
                if dt < TILL_OK then
                    say(id .. " the data's stand REJECTED: " .. f1(dt) .. " m from a till's clerk (under 4 m is no stand); it is the inside point, the stand "
                        .. "the survey's own way")
                else
                    stand = got
                end
                if inside == nil then
                    inside = { x = got.x, y = got.y, z = got.z, rd = got.rd, what = "the data's stand" }
                end
            end
        end
        if inside == nil then
            local cells, counts, _, words = X.find(c, R.FIND_R, R.FIND_STEP, R.FIND_DZ)
            if target == nil then
                local bc = 0
                for key, cnt in pairs(counts) do
                    if key ~= -1 and key ~= 0 and (cnt > bc or (cnt == bc and target ~= nil and key < target)) then
                        target, bc = key, cnt
                    end
                end
                tsrc = target and ("the one most grid points read (" .. bc .. ")") or nil
            end
            say(id .. " not inside at the counter (entity " .. f0(rd0.ie) .. ", room " .. hx(rd0.rk) .. "): the finder, " .. #cells .. " points within "
                .. f0(R.FIND_R) .. " m; target " .. f0(target) .. " (" .. tostring(tsrc) .. "): " .. (target and counts[target] or 0) .. " match; read: " .. words)
            if target ~= nil then
                -- job 18: the guests' centre (the tills' clerks are none); no guest: the tills' floor; points 4 m from
                -- a till first
                local by = (#guests > 0 and guests) or tills
                local got = R.inside_points(cells, target, by, counters, P.COUNTER_GAP, X.tries + EXTRA_POINTS, X.pause)
                local pts, back, near = {}, {}, {}
                for _, p in ipairs(got) do
                    local ts = till_side(tills, c, p)
                    if nearest(tills, p) < TILL_OK then
                        near[#near + 1] = p
                    elseif ts ~= nil and ts <= TILL_SIDE then
                        back[#back + 1] = p -- job 20: behind a till (its staff side): after the others
                    else
                        pts[#pts + 1] = p
                    end
                end
                local nf = #pts + #back
                for _, p in ipairs(back) do
                    pts[#pts + 1] = p
                end
                for _, p in ipairs(near) do
                    pts[#pts + 1] = p
                end
                while #pts > X.tries do
                    table.remove(pts)
                end
                say(id .. " the finder's inside points: " .. #got .. " by " .. (#guests > 0 and ("the " .. #guests .. " guests") or (#tills > 0 and "the tills' floor (no guest)"
                    or "the cells (no guest, no till)")) .. "; " .. nf .. " of them 4 m+ from every till" .. (#back > 0 and (" (" .. #back
                    .. " behind a till: after the others)") or "") .. "; trying " .. #pts)
                for k, p in ipairs(pts) do
                    moved = true
                    local rd = go(p, id .. " inside point " .. k)
                    if rd ~= nil and rd.fell then
                        say(id .. " inside point " .. k .. ": fell; back to the counter, the next one")
                        go(c, id .. " back at the counter")
                    elseif rd ~= nil and in_target(rd, target) then
                        inside = { x = rd.x, y = rd.y, z = rd.z, rd = rd, what = "inside point " .. k }
                        say(id .. " inside point " .. k .. ": INSIDE interior " .. f0(target) .. " (entity read, room " .. hx(rd.rk) .. ")")
                        rescan(inside)
                        break
                    else
                        say(id .. " inside point " .. k .. ": not inside (entity " .. f0(rd and rd.ie) .. ", room " .. hx(rd and rd.rk) .. ")")
                    end
                end
            end
            if inside == nil and target ~= nil then -- job 18: beside the peds
                moved = true
                inside = beside_peds(id, c, target, counters, tills, C0.list)
                if inside ~= nil then
                    rescan(inside)
                end
            end
            if inside == nil then
                say(id .. " the inside NOT FOUND (" .. (target and ("no try read inside " .. f0(target)) or "no interior read near the counter")
                    .. "): the census at the counter; the outside point still")
            end
        end
        if inside ~= nil then
            S.inside += 1
        end
        -- 3 the stand
        local side = side_of(c, clerks0, guests, tills, false) -- the short cut's ring and the outside ring (step 7)
        local side_in = in_target(rd0, target) and side or side_of(c, clerks0, guests, tills, true) -- job 18: the counter point outside
        local here = nil
        if stand ~= nil then
            say(id .. " stand: the data's stand")
        elseif inside ~= nil and inside.rd == rd0 then
            local tried = false
            stand, tried = stand_check(id, c, counters, target, avoid, guests, C0.list, side, inside, tills)
            if stand == nil and tried then
                go(inside, id .. " the census at the inside point")
            end
        elseif inside ~= nil then
            -- job 18: the finder's (or beside the peds') inside point is the stand when it keeps 4 m from the tills
            -- (and, beside a ped, 2 m from clerks and script peds); else the ring, else moved off the till. Job 20: and
            -- not behind a till; under 4 m from a till with nothing better: REJECTED (no stand)
            local dt = nearest(tills, inside)
            local iw: string = tostring(inside.what)
            local ds = string.sub(iw, 1, 6) == "beside" and nearest(avoid, inside) or math.huge
            local ts, tk = till_side(tills, c, inside)
            local behind = ts ~= nil and ts <= TILL_SIDE
            if dt >= TILL_OK and ds >= STAFF_GAP and not behind then
                stand = { x = inside.x, y = inside.y, z = inside.z, rd = inside.rd, what = "the finder's inside point" }
                say(id .. " stand: the finder's inside point (" .. inside.what .. "; 4 m from the counter points, near the guests"
                    .. (dt < math.huge and (", " .. f1(dt) .. " m from the till") or "") .. ")")
            else
                say(id .. " stand: the inside point " .. pxyz(inside) .. " (" .. inside.what .. ") is " .. (dt < TILL_OK and (f1(dt) .. " m from a till's clerk")
                    or ((behind and tk) and ("behind the till's clerk p" .. tk.n .. " (its staff side, cos " .. f1(ts) .. ")"))
                    or (f1(ds) .. " m from a clerk or script ped")) .. ": the ring around the counter")
                local tried = false
                stand, tried = stand_check(id, c, counters, target, avoid, guests, C0.list, side_in, inside, tills)
                if stand == nil then
                    if tried then
                        go(inside, id .. " back at the inside point")
                    end
                    stand = off_till(id, c, cbox, inside, target, tills)
                end
                if stand == nil and dt < TILL_OK then
                    res.rejected = f1(dt) .. " m from a till's clerk"
                    say(id .. " stand: REJECTED: the inside point " .. pxyz(inside) .. " is " .. f1(dt) .. " m from a till's clerk (the game's buy prompt; "
                        .. "under 4 m is no stand) and no spot replaced it: no stand; the census at the inside point")
                elseif stand == nil then
                    local w = (behind and tk) and "ON THE TILL'S STAFF SIDE" or "NEAR STAFF"
                    stand = { x = inside.x, y = inside.y, z = inside.z, rd = inside.rd, what = "the inside point (" .. w .. ")" }
                    say(id .. " stand: the inside point " .. pxyz(inside) .. ", " .. w .. " (" .. ((behind and tk) and ("cos " .. f1(ts)
                        .. " from the till's clerk p" .. tk.n .. " toward the counter point") or (f1(ds) .. " m from a clerk or script ped"))
                        .. "); no better spot read: check the frames")
                end
            end
        elseif moved then
            here = go(c, id .. " the census at the counter")
        end
        if stand ~= nil then
            S.stands += 1
        end
        local rdh = (stand and stand.rd) or (inside and inside.rd) or here or rd0
        -- job 20: camera room at the stand (else the inside point)
        local cam = (stand or inside) and cam_room(id, stand or inside, c, tills) or nil
        -- 4 the census
        M.mark_line(pl.mark or id, "arrived", "inside=" .. (inside and "1" or "0") .. " stand=" .. (stand and "1" or "0") .. " ie=" .. f0(rdh.ie)
            .. " rk=" .. hx(rdh.rk) .. (cam and (" cam=" .. cam) or ""))
        local _, _, _, list, cand = X.census(id, pl, target, SHOP_CENSUS_S)
        -- 5 the readings
        local nc, ns, dtill = readings(id, pl, counters, target, inside, stand, list or {}, cand or {}, not in_target(rd0, target))
        if stand ~= nil and dtill ~= nil and dtill < TILL_OK then -- job 20: a till read in the census under 4 m: REJECTED
            res.rejected = f1(dtill) .. " m from a till's clerk (the census)"
            say(id .. " stand REJECTED after the census: " .. f1(dtill) .. " m from a till's clerk read there (under 4 m is no stand): no stand for this store")
            stand = nil
            S.stands -= 1
        end
        -- 6 the doors inside
        local at = stand or inside or rd0
        local din, full = doors_at(id, at, DOOR_IN_R, "inside")
        if full then
            din = doors_at(id, at, DOOR_SMALL_R, "inside (small)") or din
        end
        -- 7 the outside point
        local out = outside_ring(id, pl, c, (inside and inside.z) or rd0.z or c.z, side)
        local front = {}
        if out ~= nil then
            S.outside += 1
            local dout = doors_at(id, out, DOOR_OUT_R, "outside")
            for key in pairs(din or {}) do
                if dout ~= nil and dout[key] then
                    front[#front + 1] = key
                end
            end
            table.sort(front)
            say(id .. " front door candidates (keys in both scans): " .. (#front > 0 and table.concat(front, " ") or "none")
                .. (din == nil and " (no inside scan)" or "") .. (dout == nil and " (no outside scan)" or ""))
        end
        -- 8 the summary
        res.inside, res.stand, res.out, res.target, res.room = inside, stand, out, target, inside and inside.rd.rk or nil
        res.till = (stand ~= nil and dtill ~= nil and dtill < math.huge) and dtill or nil
        say(id .. " SUMMARY after " .. f0(M.clock - t0) .. " s: inside " .. (inside and (inside.what .. " " .. pxyz(inside) .. " (interior " .. f0(target)
            .. ", room " .. hx(inside.rd.rk) .. ")") or "NOT found") .. "; stand " .. (stand and pxyz(stand) or "none") .. "; outside "
            .. (out and pxyz(out) or "none") .. "; customers " .. nc .. ", staff " .. ns .. "; front doors " .. #front)
        say(id .. " SUMMARY 2: the stand " .. (stand and stand.what or (res.rejected and ("none (REJECTED: " .. res.rejected .. ")") or "none")) .. "; till "
            .. (res.till and (f1(res.till) .. " m from the stand" .. (res.till < TILL_OK and " (UNDER 4 m)" or "")) or "none read") .. "; the interior "
            .. f0(target) .. " (" .. tostring(tsrc) .. "); the counter's box read " .. f0(cbox) .. "; camera " .. tostring(cam or "not read (no inside)"))
    end

    -- At the END: the stores that share an interior (inside needs the room key there), and the counts.
    function SH.finish()
        local by, order, miss = {}, {}, {}
        local n_in, n_st, n_out = 0, 0, 0
        for _, r in ipairs(S.shop_list) do
            n_in += r.inside and 1 or 0
            n_st += r.stand and 1 or 0
            n_out += r.out and 1 or 0
            if r.inside ~= nil and r.target ~= nil then
                if by[r.target] == nil then
                    by[r.target] = {}
                    order[#order + 1] = r.target
                end
                table.insert(by[r.target], r.id .. " (room " .. hx(r.room) .. ")")
            else
                miss[#miss + 1] = r.id .. (r.why and (" (" .. r.why .. ")") or "")
            end
        end
        for _, t in ipairs(order) do
            if #by[t] > 1 then
                say("shops sharing interior " .. f0(t) .. ": " .. table.concat(by[t], ", ") .. " (inside needs the room key there)")
            end
        end
        say("shops: " .. #S.shop_list .. " visited; inside found " .. n_in .. ", a stand " .. n_st .. ", an outside point " .. n_out .. "; inside not found: "
            .. (#miss > 0 and table.concat(miss, ", ") or "none"))
        local at, rj = {}, {}
        for _, r in ipairs(S.shop_list) do
            if r.stand ~= nil and r.till ~= nil and r.till < TILL_OK then
                at[#at + 1] = r.id .. " (" .. f1(r.till) .. " m)"
            end
            if r.rejected ~= nil then
                rj[#rj + 1] = r.id .. " (" .. r.rejected .. ")"
            end
        end
        say("shops: stands under 4 m from a till: " .. (#at > 0 and table.concat(at, ", ") or "none") .. "; REJECTED (under 4 m, job 20): "
            .. (#rj > 0 and table.concat(rj, ", ") or "none"))
    end

    return SH
end
