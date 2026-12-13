-- Vice Life Business 0.4.12b: the OWNER'S COVER (scripts\lib\vicelife\biz_cover.luau), jobs 30-31, 2026-12-12. An
-- installer, called once at load after lib\vicelife\biz_peds.luau: require("vicelife/biz_cover")(M, VL, R, P, K).
-- Sets M.cover_tick (every module tick), M.cover_off(why, pause, now) and M.cover_on().
-- While the owner is inside a place he owns (M.inside: only an owned place), Business is on, the game does not have
-- him and the module runs:
--   R1, every tick: LAW::SUPPRESS_CRIME_THIS_FRAME on the player for trespassing 0xAEDE8E35 and loitering 0x6629D2F4
--     (spikes 4-10, runs 1176-1185: no star behind the Tavern's counter or in its office with it), in a tick whose
--     interior read of him (one a tick) is the place's; R1_MISS reads in a row that are not: the cover goes off at once
--     (one such read: no R1 in that tick, the cover kept). It comes on only with that read inside too.
--   THE CALM (runs 1182 and 1185: a staff ped calmed at entry stood 0.6-0.8 m from the owner in the office for 30 s
--     with no speech, no shove and no subtitles; uncalmed in 1182 it walked up, confronted and shoved him): every
--     staff ped of the interior (the ped scan and the nearby read, biz_peds M.peds_near; staff = its group in the
--     kind's staff set, R.customer's "staff") gets PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS true and
--     AUDIO::_SET_SPEECH_DISABLED_FOR_PED true: a pass at entry and again every CALM_EVERY s for new staff,
--     CALM_PER_TICK peds read a tick (the module's ped budget); one whose speech reads disabled already is skipped.
--     0.4.12b (review SHOULD-1): never a script ped (population type R.SCRIPT_POP or more: a mission's) or one of
--     the leads, even in a staff group, nor one whose population type is not read; only the flags we set are put back.
-- Off: he left (his interior read, or M.inside no longer the place), sold it, Business switched off, the game took
-- him, the module stopped, unloaded or hit a script error (M.cover_off). R1 stops at once; the calm is undone from
-- then (for a leave he is out by then), each calmed ped's flags back to false. 0.4.12b (review SHOULD-3): the undo
-- is a queue, UNDO_PER_TICK peds a tick within the module's ped budget, each ped taken off it once its flags are
-- back (an interrupted tick goes on from there, never from the start); the unload undoes the rest at once; back in
-- the same place before it is done, the peds still calmed are kept. Never for a place he does not own.
-- After a script error the cover waits ERROR_PAUSE s before it may come on again (an error in every tick would turn
-- it on and off in every tick). One line at on and one at off, with the counts.

local R1_MISS = 2
local ERROR_PAUSE = 10.0 -- the main script passes it with a script error's off
local CALM_EVERY, CALM_PER_TICK, CALM_R, CALM_MAX = 4.0, 4, 25.0, 48
local UNDO_PER_TICK = 16 -- 0.4.12b: peds put back a tick (within the module's ped budget)
local CRIME_TRESPASS, CRIME_LOITER = 0xAEDE8E35, 0x6629D2F4

return function(M, VL, R, P, K)
    local log = M.log
    local f0, hexh, okt = M.f0, M.hexh, M.okt
    local C = { id = nil } -- the cover: { id, t, r1, miss, calmed = { [h] = { b, s } (what we set) }, n_calmed, pass, next_pass }
    local U = { id = nil, list = {}, n = 0, done = 0, bad = 0 } -- 0.4.12b: the undo queue: { id = the place, list = { { h, b, s } } }
    local hold_until = -1e9 -- no cover before this module clock (after a script error)

    local function off_words()
        if not M.enabled then
            return "Business switched off"
        elseif M.away ~= nil then
            return "the game has the player: " .. tostring(M.away)
        elseif M.inside == nil then
            return "he left"
        elseif M.inside ~= C.id then
            return "he is in another place now"
        elseif M.clock < hold_until then
            return "a pause after a script error"
        end
        return "he no longer owns it"
    end

    -- 0.4.12b (SHOULD-3): up to max peds of the undo queue put back (the flags we set to false), each taken off the
    -- queue once done; within the module's ped budget unless all (the unload). The line when the queue is empty.
    local function undo_step(max, all)
        local k = 0
        while U.n > 0 and k < max and (all or M.ped_left > 0) do
            local e = U.list[U.n]
            k += 1
            if not all then
                M.ped_left -= 1
            end
            if M.stop == nil and M.exists(e.h) then
                local ok1 = (not e.b) or M.pc(e.h, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", false)
                local ok2 = (not e.s) or M.pc(e.h, "AUDIO::_SET_SPEECH_DISABLED_FOR_PED", "h,b->", false)
                U.bad += (ok1 and ok2) and 0 or 1
            end
            U.list[U.n] = nil -- off the queue only once its flags are back (an interrupt above: this ped again, no other)
            U.n -= 1
            U.done += 1
        end
        if k > 0 and U.n == 0 then
            log("cover: the calm undone on " .. U.done .. " staff at " .. P.PLACES[U.id].name .. (U.bad > 0 and (" (" .. U.bad .. " not)") or "")
                .. (M.stop ~= nil and " (NOT: the module stopped, no game call)" or ""))
            U.done, U.bad = 0, 0
        end
    end

    -- THE COVER OFF (see the header); pause: s before it may come on again (a script error: ERROR_PAUSE); now: the
    -- calm undone at once (the unload: no tick after it).
    function M.cover_off(why, pause, now)
        if type(pause) == "number" and pause > 0 then
            hold_until = math.max(hold_until, M.clock + math.min(pause, ERROR_PAUSE))
        end
        if C.id ~= nil then
            local old = C
            C = { id = nil } -- R1 stops here, before anything else
            local n = 0
            if U.id ~= old.id then
                U.done, U.bad = 0, 0
            end
            U.id = old.id
            for h, e in pairs(old.calmed) do
                n += 1
                U.n += 1
                U.list[U.n] = { h = h, b = e.b, s = e.s }
            end
            log("cover OFF at " .. P.PLACES[old.id].name .. " (" .. tostring(why) .. "): R1 in " .. old.r1 .. " ticks over " .. f0(M.clock - old.t)
                .. " s; the calm to be undone on " .. n .. " staff" .. (M.stop ~= nil and " (NOT: the module stopped, no game call)" or "")
                .. (M.clock < hold_until and ("; not on again for " .. f0(hold_until - M.clock) .. " s") or ""))
        end
        if M.stop ~= nil then
            U.list, U.n = {}, 0 -- no game call after a stop: the flags stay
        elseif now and U.n > 0 then
            undo_step(U.n, true)
        end
    end

    local function on(id)
        C = { id = id, t = M.clock, r1 = 0, miss = 0, calmed = {}, n_calmed = 0, pass = nil, next_pass = M.clock }
        local kept = 0
        if U.id == id and U.n > 0 then -- 0.4.12b: back before the undo was done: those still calmed stay calmed
            for i = 1, U.n do
                local e = U.list[i]
                C.calmed[e.h] = { b = e.b, s = e.s }
                kept += 1
            end
            C.n_calmed = kept
            U.list, U.n, U.done, U.bad = {}, 0, 0, 0
        end
        log("cover ON at " .. P.PLACES[id].name .. ": R1 every tick (trespassing, loitering); the calm on its staff, a pass at entry and every "
            .. f0(CALM_EVERY) .. " s" .. (kept > 0 and ("; " .. kept .. " staff still calmed kept") or ""))
    end

    -- One step of the calm's pass (CALM_PER_TICK peds); a new pass every CALM_EVERY s.
    local function calm_step(place)
        local me = M.me
        if me == nil then
            return
        end
        if C.pass == nil then
            if M.clock < C.next_pass then
                return
            end
            C.next_pass = M.clock + CALM_EVERY
            local hs = M.peds_near(me, CALM_R, true)
            if hs == nil then
                return
            end
            C.pass = { hs = hs, i = 1, staff = 0, inside = 0, new = 0, first = C.n_calmed == 0 and C.r1 < 3 * 60, at = {}, script = 0 }
            return
        end
        local A = C.pass
        local n = 0
        while A.i <= #A.hs and n < CALM_PER_TICK and M.ped_left > 0 do
            local h = A.hs[A.i]
            A.i += 1
            n += 1
            local r = M.read_ped(h, place, nil)
            local key = r and string.format("%d,%d,%d", math.floor(r.x / 0.3), math.floor(r.y / 0.3), math.floor(r.z / 0.3)) or nil
            if r ~= nil and r.ie == place.iid and not A.at[key] then -- one ped from both reads (two handles): once
                A.at[key] = true
                A.inside += 1
                local ambient = not r.lead and R.finite(r.pop) and r.pop < R.SCRIPT_POP -- 0.4.12b (SHOULD-1): never a mission's ped or a lead
                if r.who == "staff" and not ambient then
                    A.script += 1
                end
                if r.who == "staff" and ambient and C.calmed[h] == nil and C.n_calmed < CALM_MAX then
                    A.staff += 1
                    local okr, dis = M.pc(h, "AUDIO::IS_AMBIENT_SPEECH_DISABLED", "h->b")
                    if not (okr and dis == true) then
                        local okb = M.pc(h, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", true)
                        local oks = M.pc(h, "AUDIO::_SET_SPEECH_DISABLED_FOR_PED", "h,b->", true)
                        C.calmed[h] = { b = okb == true, s = oks == true } -- what we set, and only that is put back
                        C.n_calmed += 1
                        A.new += 1
                        log("cover calm: staff " .. hexh(h) .. " (group " .. M.hx(r.rel) .. ") events blocked " .. okt(okb) .. ", speech off " .. okt(oks))
                    end
                end
            end
        end
        if A.i > #A.hs then
            if A.new > 0 or A.first then
                log("cover at " .. place.name .. ": a calm pass read " .. #A.hs .. " peds, " .. A.inside .. " inside, " .. A.staff .. " staff, " .. A.new
                    .. " newly calmed (" .. C.n_calmed .. " in all)" .. (A.script > 0 and ("; " .. A.script .. " staff left alone (a script ped or a lead)") or ""))
            end
            C.pass = nil
        end
    end

    -- Every module tick (see the header).
    function M.cover_tick()
        if U.n > 0 then
            undo_step(UNDO_PER_TICK, false) -- 0.4.12b: the queue first, whatever the cover does now
        end
        local id = M.inside
        local want = M.enabled and id ~= nil and M.away == nil and M.stop == nil and M.owned[id] ~= nil and M.clock >= hold_until
        if C.id ~= nil and (not want or id ~= C.id) then
            M.cover_off(off_words())
        end
        if not want then
            return
        end
        local place = P.PLACES[id]
        local me = M.me
        local h = me and me.p or nil
        if h == nil or not M.exists(h) then
            return
        end
        local ie = M.num(M.pc(h, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32"))
        local inside = ie ~= nil and ie == place.iid
        if C.id == nil then
            if not inside then
                return -- on only with his own read inside too (after an off for the read, M.inside follows within 0.5 s)
            end
            on(id)
        end
        C.miss = inside and 0 or (C.miss + 1)
        if C.miss >= R1_MISS then
            M.cover_off("his interior read is not the place's (" .. R1_MISS .. " reads)")
            return
        end
        if not inside then
            return -- one read off (a blink): no R1 this tick, the cover kept
        end
        local oka = M.pc(h, "LAW::SUPPRESS_CRIME_THIS_FRAME", "h,u32,i32,i32,i32->", CRIME_TRESPASS, 0, 0, -1)
        local okb = M.pc(h, "LAW::SUPPRESS_CRIME_THIS_FRAME", "h,u32,i32,i32,i32->", CRIME_LOITER, 0, 0, -1)
        if oka and okb then
            C.r1 += 1
        end
        calm_step(place)
    end

    function M.cover_on()
        return C.id
    end
end
