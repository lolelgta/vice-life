-- Vice Life Property 0.5.1, a TEST PART (TEST COPY ONLY): the door look (lib\vicelife\property_doorlook.luau).
-- Run by property_runner.luau INSTEAD OF EVERY OTHER PART, the property self-test too (DOORLOOK at the top of
-- vicelife_demo.luau: payload doorlook = true; or "vicelife_property:doorlook" alone). Lines start with
-- "vicelife: property doorlook ". READ-ONLY: it writes nothing on any door; it teleports the player. For the
-- roles (front for all, back owner-only): which doors the game keeps locked at the OPEN places lead from
-- outdoors in, and which stay inside a building (a back room, a staff door).
--
-- Property is held off the way the menu row "Property locks" works it (I.switch(false): every bit the
-- module held is given back, as at any switch-off; the switch is saved) and on again at the end when it
-- was on, so nothing of the module's is on any door while they are read.
--
-- The doors, in a FIXED order: door1..door17 are the doors the survey saw locked (g) at the open places,
-- in the data's order of places and of their listed doors (delights 6, jacobs_tavern 2, mount_hailes 3,
-- keep_safe 1, kingpin_bowling 1, janjaks_garage 4). Each place is read LIVE at its first stop (every
-- listed door: locked, nothing of the module's on it = held by the game): a numbered door that does not
-- read so now is not looked at (said, no check); a listed door the survey saw unlocked that reads locked
-- now is looked at too, numbered 18 on in the order found. An open place whose survey had none locked
-- (brians_marina) is read live last, only when the time allows.
-- The facing: no native with a checked signature gives a door's heading (door objects read 0, 0, 0 for
-- their position, run 1105; OBJECT::_GET_SUB_ENTITY_OF_DOOR is an estimate in the VISE docs), so it is the
-- line from the place's anchor through the door: side A 2 m beyond the door (away from the anchor), side B
-- 2 m towards the anchor; z = the door's z + 1 (the tour's height).
-- At each side: the core's teleport (it waits for collision), 3 s, then "door<n> side A|B: ..." (the
-- position, his ped's own interior, its room key, the interior at his coordinates) and
-- "MARK inside door<n> a|b: ..." (MARK lines 4 s apart at least; he stays 3.3 s after each: the frame
-- grabber takes frames 1 s and 3 s after it). No position 3 s after the teleport (Janjak's in the lock
-- tour): once more at z + 1.0 more, said; when that gives one, the rest of that place's spots are taken
-- 1.0 m higher from the start (said once). Then "summary door<n>: <place> <key> at x, y, z: side A
-- <interior>/<room>, side B <interior>/<room>; facing ...; guess <g>": exterior = one side outdoors
-- (interior 0 or room key 0), the other indoors; interior = both indoors; unclear = neither side read,
-- both outdoors, or one side not read; and the door's check (both sides read; side B skipped for the time
-- counts as read).
-- Time: under LIMIT (240) s in all. A side costs about 7 s (teleport, 3 s, 3.3 s); when the doors left
-- would not fit, side B is dropped for a door whose side A reads outdoors (said); a door that cannot start
-- in time is not looked at (its check FAILs).
-- Checks: Property off; each door looked at; the doors unchanged (read again before leaving each place:
-- still locked, nothing of the module's on them); the state restored (back at the start, the switch as it
-- was). "END pass=<n> fail=<m>": pass=20 fail=0 when the 17 read as the survey saw them.

local SIDE_OFF = 2.0 -- m from the door, each side
local RAISE = 1.0 -- m above the door's z
local RETRY_RAISE = 1.0 -- m more when a teleport left him without a position
local WAIT = 3.0 -- s after the teleport before a side is read
local MARK_GAP = 4.0 -- s at least between two MARK lines
local MARK_HOLD = 3.3 -- s he stays after a MARK (frames at 1 s and 3 s)
local LIMIT = 240.0 -- s for the whole part
local RETURN_COST = 8.0 -- s kept for the teleport back and the switch
local SIDE_COST0 = 7.0 -- s a side is taken to cost before one is measured
local ANCHOR_MIN = 1.5 -- m: a door this close to its anchor: the line runs along x
local LINES_PER_TICK = 6 -- the module writes 8 log lines a tick

local F = require("vicelife/kit")

local finite = F.finite

local function na(v)
    if not finite(v) then
        return "n/a"
    end
    if v == math.floor(v) then
        return string.format("%.0f", v)
    end
    return string.format("%.2f", v)
end

local f1 = F.f1

local function where(x, y, z) return F.where(x, y, z, 2) end

-- One side's reading: "in" (his ped's interior and room key not 0), "out" (either is 0), "none" (not read).
local function kind_of(s)
    if s == nil or (s.entity == nil and s.room == nil) then
        return "none"
    end
    if s.entity == 0 or s.room == 0 then
        return "out"
    end
    return "in"
end

local function guess(a, b, b_skipped)
    if b_skipped then
        return "unclear (side B skipped for the time; side A " .. (a == "out" and "outdoors" or (a == "in" and "indoors"
            or "not read")) .. ")"
    end
    if (a == "out" and b == "in") or (a == "in" and b == "out") then
        return "exterior"
    end
    if a == "in" and b == "in" then
        return "interior"
    end
    if a == "none" and b == "none" then
        return "unclear (neither side read)"
    end
    if a == "out" and b == "out" then
        return "unclear (both outdoors)"
    end
    return "unclear (one side not read)"
end

local function side_text(s)
    if s == nil then
        return "n/a"
    end
    return na(s.entity) .. "/" .. na(s.room)
end

local function look(I)
    local VL, D, G = I.VL, I.D, I.G
    local lines = 0
    local t0 = nil
    local cur = nil -- { spot = the spot he was teleported to, dz = how much higher, t = when he arrived }
    local lift = {} -- place id -> m its spots are taken higher (a teleport there left him without a position)
    local sx, sy, sz = nil, nil, nil
    local was_on, switched = nil, false
    local tp_n, tp_t = 0, 0.0 -- sides that needed a teleport, and their time
    local queue_left = 0 -- numbered doors not begun yet
    local next_extra = 0
    local same_n, same_bad = 0, {}

    local function say(text)
        I.log("doorlook " .. text)
        lines = lines + 1
        if lines >= LINES_PER_TICK then
            lines = 0
            vise.wait(0)
        end
    end

    local T = F.tally(say)
    local check = T.check

    local function wait_for(cond, seconds)
        local v = F.wait_for(cond, seconds, I.clock)
        lines = 0
        return v
    end

    local function hold_until(t)
        local left = t - I.clock()
        if left > 0 then
            wait_for(function() return false end, left)
        end
    end

    local function elapsed()
        return I.clock() - t0
    end

    local function avg()
        if tp_n == 0 then
            return SIDE_COST0
        end
        return math.max(tp_t / tp_n, WAIT + MARK_HOLD)
    end

    local function left()
        return LIMIT - RETURN_COST - elapsed()
    end

    local function teleport(x, y, z) return F.teleport(VL, x, y, z, wait_for, 20) end

    local tp_text = F.tp_text

    -- To a spot, dz m higher (the same spot he stands at: no teleport); returns WAIT s after the arrival:
    -- ok, text, whether it teleported.
    local function go(spot, dz)
        if cur ~= nil and cur.spot == spot and cur.dz == dz then
            hold_until(cur.t + WAIT)
            return true, "already there", false
        end
        local r = teleport(spot.x, spot.y, spot.z + dz)
        if r == nil or r.ok ~= true then
            cur = nil
            return false, tp_text(r), true
        end
        cur = { spot = spot, dz = dz, t = I.clock() }
        hold_until(cur.t + WAIT)
        return true, tp_text(r), true
    end

    local mark, mst = F.marker(MARK_GAP, I.clock, hold_until, function(t) say("MARK inside " .. t) end, -100.0)

    -- Side a or b of door n at spot: its line and its MARK; returns the reading (G.sample: ped, x, y, z,
    -- coords, entity, room) or nil.
    local function side(n, p, key, spot, ab)
        local t_start = I.clock()
        local label = "door" .. n .. " side " .. string.upper(ab)
        local dz = lift[p.id] or 0
        local ok, text, moved = go(spot, dz)
        if not ok then
            say(label .. ": the teleport to " .. where(spot.x, spot.y, spot.z + dz) .. " failed: " .. text .. "; not read")
            return nil
        end
        local s = G.sample()
        local px = VL.world.position()
        local raised = dz > 0 and (" (z + " .. na(dz) .. " more, as this place's spots)") or ""
        if s == nil or px == nil then
            local dz2 = dz + RETRY_RAISE
            say("INFO " .. label .. ": no player position " .. na(WAIT) .. " s after the teleport (" .. text .. "): once more at"
                .. " z + " .. na(dz2) .. " more (" .. where(spot.x, spot.y, spot.z + dz2) .. ")")
            local ok2, text2 = go(spot, dz2)
            s, px = nil, nil
            if ok2 then
                s = G.sample()
                px = VL.world.position()
            end
            raised = " (at z + " .. na(dz2) .. " more: " .. (ok2 and "teleport ok" or text2) .. ")"
            if px == nil then
                s = nil
            elseif lift[p.id] == nil then
                lift[p.id] = dz2
                say("INFO " .. p.id .. ": its next spots are taken " .. na(dz2) .. " m higher from the start")
            end
        end
        if s ~= nil then
            say(label .. ": player at " .. where(s.x, s.y, s.z) .. ", own interior " .. na(s.entity) .. ", room key "
                .. na(s.room) .. ", interior at coords " .. na(s.coords) .. raised)
        else
            say(label .. ": not read: no player position" .. raised)
        end
        mark("door" .. n .. " " .. ab .. ": " .. p.id .. " " .. key .. "; side " .. string.upper(ab) .. " " .. side_text(s)
            .. " (" .. kind_of(s) .. ")")
        hold_until(mst.last + MARK_HOLD)
        if moved then
            tp_n = tp_n + 1
            tp_t = tp_t + (I.clock() - t_start)
        end
        return s
    end

    -- The two spots of a door (cached: a stop is the same table each time).
    local spots = {}
    local function spots_of(p, key)
        local sp = spots[key]
        if sp ~= nil then
            return sp
        end
        local dp = p.door_pos[key]
        local dx, dy = dp.x - p.x, dp.y - p.y
        local d = math.sqrt(dx * dx + dy * dy)
        local ux, uy, how = 1.0, 0.0, "along x (the anchor is " .. f1(d) .. " m from the door)"
        if d >= ANCHOR_MIN then
            ux, uy, how = dx / d, dy / d, "anchor line (" .. f1(d) .. " m)"
        end
        local z = dp.z + RAISE
        sp = { a = { x = dp.x + SIDE_OFF * ux, y = dp.y + SIDE_OFF * uy, z = z },
            b = { x = dp.x - SIDE_OFF * ux, y = dp.y - SIDE_OFF * uy, z = z }, how = how }
        spots[key] = sp
        return sp
    end

    local function game_held(key)
        return D.is_locked(key) == true and D.held[key] == nil
    end

    local function one_door(p, e)
        local key = e.key
        local dp = p.door_pos[key]
        if left() < avg() then
            check(false, "door" .. e.n .. " " .. p.id .. " " .. key .. ": not looked at: the time limit is near ("
                .. string.format("%.0f", elapsed()) .. " s of " .. na(LIMIT) .. ")")
            return
        end
        local sp = spots_of(p, key)
        local sa = side(e.n, p, key, sp.a, "a")
        local ka = kind_of(sa)
        local need = (1 + 2 * queue_left) * avg()
        local skip_b = (ka == "out" and need > left()) or avg() > left()
        if skip_b then
            say("INFO door" .. e.n .. ": side A reads " .. (ka == "out" and "outdoors" or ka) .. " and the time is short ("
                .. string.format("%.0f", left()) .. " s left, about " .. string.format("%.0f", need) .. " s wanted): side B skipped")
        end
        local sb = nil
        if not skip_b then
            sb = side(e.n, p, key, sp.b, "b")
        end
        say("summary door" .. e.n .. ": " .. p.id .. " " .. key .. " at " .. where(dp.x, dp.y, dp.z) .. ": side A "
            .. side_text(sa) .. ", side B " .. (skip_b and "skipped" or side_text(sb)) .. "; facing " .. sp.how .. "; guess "
            .. guess(ka, kind_of(sb), skip_b))
        check(sa ~= nil and (skip_b or sb ~= nil), "door" .. e.n .. " " .. p.id .. " " .. key .. " looked at: side A "
            .. (sa ~= nil and "read" or "NOT read") .. ", side B " .. (skip_b and "skipped (time)" or (sb ~= nil and "read"
            or "NOT read")))
    end

    -- One place: its first stop, the live read, its doors, the doors read again before leaving.
    local function visit(p, list)
        local first = list[1] and list[1].key or nil
        local stop
        if first ~= nil then
            stop = spots_of(p, first).a
        else
            for i = 1, #p.doors do
                if p.door_pos[p.doors[i]] ~= nil then
                    first = p.doors[i]
                    break
                end
            end
            local sp = spots_of(p, first)
            stop = sp.b -- 2 m from its first door towards the anchor: the lock tour's spot
        end
        local ok, text = go(stop, 0)
        if not ok then
            for i = 1, #list do
                queue_left = queue_left - 1
                check(false, "door" .. list[i].n .. " " .. p.id .. " " .. list[i].key .. ": not looked at: the teleport to the"
                    .. " place's first stop " .. where(stop.x, stop.y, stop.z) .. " failed: " .. text)
            end
            return
        end
        local live, n_listed = {}, 0
        for i = 1, #p.doors do
            local key = p.doors[i]
            if p.door_pos[key] ~= nil then
                n_listed = n_listed + 1
                if game_held(key) then
                    live[key] = true
                end
            end
        end
        local todo, gone, numbered = {}, {}, {}
        for i = 1, #list do
            numbered[list[i].key] = true
            if live[list[i].key] then
                todo[#todo + 1] = list[i]
            else
                queue_left = queue_left - 1
                gone[#gone + 1] = "door" .. list[i].n .. " " .. list[i].key .. " (locked=" .. tostring(D.is_locked(list[i].key))
                    .. ", holds " .. D.hold_text(list[i].key) .. ")"
            end
        end
        local extras = {}
        for i = 1, #p.doors do
            local key = p.doors[i]
            if live[key] and not numbered[key] then
                next_extra = next_extra + 1
                extras[#extras + 1] = "door" .. next_extra .. " " .. key
                todo[#todo + 1] = { n = next_extra, key = key, extra = true }
            end
        end
        local n_live = 0
        for _ in pairs(live) do
            n_live = n_live + 1
        end
        say("INFO " .. p.id .. " live: " .. n_live .. " of " .. n_listed .. " listed doors locked by the game now ("
            .. #list .. " by the survey)" .. (#gone > 0 and ("; not locked by the game now, not looked at: "
            .. table.concat(gone, ", ")) or "") .. (#extras > 0 and ("; locked now, not by the survey: " .. table.concat(extras,
            ", ")) or ""))
        for i = 1, #todo do
            if D.halted then
                return
            end
            if not todo[i].extra then
                queue_left = queue_left - 1
            end
            one_door(p, todo[i])
        end
        for i = 1, #todo do
            local key = todo[i].key
            same_n = same_n + 1
            if not game_held(key) then
                same_bad[#same_bad + 1] = "door" .. todo[i].n .. " (locked=" .. tostring(D.is_locked(key)) .. ", holds "
                    .. D.hold_text(key) .. ")"
            end
        end
    end

    local function body()
        if not wait_for(function() return I.loaded() or D.halted end, 30) or D.halted then
            check(false, "the module is not running (stopped " .. tostring(D.halted) .. ")")
            return
        end
        sx, sy, sz = VL.world.position()
        if sx == nil then
            check(false, "no player position: " .. tostring(sy))
            sx = nil
            return
        end
        t0 = I.clock()
        was_on = I.enabled()
        if was_on then
            switched = true
            I.switch(false)
            local off = wait_for(function() return not I.enabled() end, 5)
            check(off, "Property off for the look (menu row \"Property locks\"; on again at the end): " .. (off and "off"
                or "STILL ON after 5 s"))
        else
            check(true, "Property off for the look: it was off already; it stays off")
        end
        -- the plan: the open places with listed doors, in the data's order; their survey-locked doors numbered
        local plan, later = {}, {}
        local all = I.places()
        local n = 0
        for i = 1, #all do
            local p = all[i]
            if p.enabled and p.open and string.sub(p.id, 1, 5) ~= "test_" then
                local list, has = {}, false
                for j = 1, #p.doors do
                    local key = p.doors[j]
                    if p.door_pos[key] ~= nil then
                        has = true
                        if (D.info[key] or {}).g == true then
                            n = n + 1
                            list[#list + 1] = { n = n, key = key }
                        end
                    end
                end
                if #list > 0 then
                    plan[#plan + 1] = { p = p, list = list }
                elseif has then
                    later[#later + 1] = p
                end
            end
        end
        queue_left = n
        next_extra = n
        local names = {}
        for i = 1, #plan do
            names[#names + 1] = plan[i].p.id .. " " .. #plan[i].list
        end
        say("INFO start at " .. where(sx, sy, sz) .. "; " .. n .. " doors the survey saw locked at open places ("
            .. table.concat(names, ", ") .. "); read live last: " .. (#later > 0 and #later or "none") .. "; limit "
            .. na(LIMIT) .. " s; facing: the line from the anchor through the door (side A beyond it), " .. na(SIDE_OFF)
            .. " m, z + " .. na(RAISE))
        for i = 1, #plan do
            if D.halted then
                say("INFO the module stopped its game calls (a crash VISE caught); the look ends here")
                return
            end
            visit(plan[i].p, plan[i].list)
        end
        for i = 1, #later do
            if D.halted or left() < avg() + WAIT then
                say("INFO " .. later[i].id .. ": not read live (time: " .. string.format("%.0f", elapsed()) .. " s)")
            else
                visit(later[i], {})
            end
        end
        check(#same_bad == 0, "doors unchanged: " .. (same_n - #same_bad) .. " of " .. same_n .. " still locked by the game,"
            .. " nothing of the module's on them, when read again before leaving their place" .. (#same_bad > 0
            and (": " .. table.concat(same_bad, ", ")) or ""))
    end

    say("START (TEST COPY ONLY: the doors the game keeps locked at the open places, 2 m on each side; teleports;"
        .. " nothing written; under " .. na(LIMIT) .. " s)")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    local back = "not tried"
    local back_ok = sx == nil
    if sx ~= nil then
        local r = teleport(sx, sy, sz)
        local x, y = VL.world.position()
        local d = x and math.sqrt((x - sx) * (x - sx) + (y - sy) * (y - sy))
        back_ok = r ~= nil and r.ok == true and d ~= nil and d <= 3.0
        back = tp_text(r) .. ", " .. (d and string.format("%.1f", d) or "?") .. " m from it"
    end
    local switch_text = "not touched"
    local switch_ok = true
    if switched then
        I.switch(true)
        switch_ok = wait_for(function() return I.enabled() end, 5)
        switch_text = switch_ok and "on again" or ("STILL OFF (saved; turn it on in the menu)" .. (D.halted
            and ": the module stopped its calls" or ""))
    elseif was_on == false then
        switch_text = "off as it was"
        switch_ok = not I.enabled()
    end
    check(switch_ok and back_ok, "state restored: switch " .. switch_text .. "; back at the start (" .. back .. ")")
    if t0 ~= nil then
        say("INFO took " .. string.format("%.0f", I.clock() - t0) .. " s")
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end

-- part "doorlook" (the only one).
return function(I, _part)
    return look(I)
end
