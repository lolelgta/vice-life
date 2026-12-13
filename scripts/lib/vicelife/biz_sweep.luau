-- Vice Life Business 0.4.4, the real test's stand sweep (scripts\lib\vicelife\biz_sweep.luau), 2026-12-11 (job 13):
-- check 7, the one part of lib\vicelife\biz_test.luau that uses the pad's Y, moved here (biz_test was near
-- 64 KiB) and made an A/B of where the prompt stands. Window 1150: with the prompt at the player's own position
-- 1 pad press of about 25 reached it over 9 stand visits and frames 1-5 s after "prompt up" showed no prompt;
-- run 1148 at the tavern, the prompt 0.1 m off the player: 31 reached. Business 0.4.3 puts it 0.8 m ahead (the
-- kit's F.prompt_ahead, biz_owner); this sweep tells whether that is the cause.
--   local sweep = require("vicelife/biz_sweep")(M, VL, R, X); sweep(ids)
-- X, the real test's own parts: use(id) (the place in work; returns its data), S (S.own[id] = { sw, data_safe,
-- data_stand, ok }), T (T.step, T.press0, T.away_said), check(ok, text), say(text), mark(moment, extra),
-- tp_raw(x, y, z) -> ok, why, wait_for(secs, cond), back_wait(why), talk(where), MULTI, PAD_END, STOP_ERR,
-- AWAY_ERR, WALK_SAY.
--
-- The stands (R.stand_list: the place's sweep or R.STANDS, else its own; a list of places: all their stands in
-- ONE sweep) in rounds, R.STAND_SLOT (15 s) a visit, by our own teleport: round 1 with the prompt IN VIEW (the
-- module's own placement since 0.4.4; 0.4.3: ahead), round 2 with it at his FEET (0.4.2's placement: M.test_feet, never set in play),
-- then again in turn, until every usable stand had a visit each way and the module clock reached PAD_Y_END
-- (biz_config; biz_test's default 235 s), R.STAND_MAX (300 s) at most. The module in probe mode (a press is
-- counted, not acted on). Each press that reaches us is put to the stand the owner stands at then (a fresh
-- position read, within the safe's reach of it) and to the placement of the prompt that was up. A stand whose
-- interior is not the place's, or where the player does not land (R.stand_landed) at its first visit, is
-- skipped. Per visit one line "sweep stand <k> at x,y,z visit <v> <view|feet> module <t> s: presses <n> ..."
-- and a MARK inside <mark> 0.5 s after the core says the prompt is shown (not shown in 5 s: marked
-- anyway). Then one "sweep RESULT view ..." and one "sweep RESULT feet ..." line. Check 7: one PASS / FAIL
-- per usable stand: a press reached the prompt IN VIEW there; the feet numbers are info, never a FAIL. The stand
-- with the most presses IN VIEW is the safe for the rest of the test (in memory; none: the one farthest from the
-- shop point; the data's safe back at the end).
-- 0.4.4 (job 14, window 1152: ahead 0 / 6 / 0 / 0 presses, feet 3 / 4 / 5 / 0; the frames: drawn only where the
-- point was in the camera's view): the A/B is VIEW (the module's own: the kit's F.prompt_in_view) against FEET,
-- the same rounds and PASS rule (in view). Each visit: the camera reset behind him
-- (CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH "->", VISE docs\luau-cookbook.md line 448) after the
-- teleport, or at the start when he is there already; settled reads for up to LAND_WAIT s before a stand counts
-- as not landed (1152 read interior 0 at Shore right after the teleport, 1150 read 463361 there); one line
-- "sweep stand <k> prompt ..." with the camera read, the point's distance from him, its angle off the camera's
-- forward and its screen x/y; and a MARK label of its own ("stand1_view_v1", "stand1_feet_v2": the frame
-- watcher keeps one set of frames per label).
-- 0.4.5 (run 1153: at Delights stand 3, 2.9 m from its door, the presses went to Property's "Buy Delights"):
-- biz_test holds each place in Property's memory while it owns it; a press the core passes to Property
-- (M.prop_presses, counted by biz_test) is "reached Property's prompt": one line per visit that had any, and
-- the RESULT lines count them; never ours.

local F = require("vicelife/kit") -- 0.4.4: the camera read, the angle, the screen read (log lines only)

local HOWS = { "view", "feet" }
local MARK_AFTER = 0.5 -- the stand's MARK this long after the core says the prompt is shown
local LAND_WAIT = 5.0 -- 0.4.4: settled reads this long before a stand counts as not landed
local CAM_RESET = "CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH"

return function(M, VL, R, X)
    local f0, f1, f2, xyz = M.f0, M.f1, M.f2, M.xyz
    local MULTI = X.MULTI

    return function(ids)
        X.T.step = "the stand sweep (7)"
        local stands = {} -- { x, y, z, why, id, kl = its number at its place, st = the list's own, first }
        for _, id in ipairs(ids) do
            local bar = X.use(id)
            local list, sw = R.stand_list(id, bar)
            X.S.own[id] = { sw = sw, data_safe = bar.safe, data_stand = bar.stand }
            for kl, st in ipairs(list) do
                stands[#stands + 1] = { x = st.x, y = st.y, z = st.z, why = st.why, id = id, kl = kl, st = st, first = list[1] }
            end
        end
        -- usable[k]: true while stand k is in the sweep; tot / vis: its presses and visits per placement
        local usable, skipped, away_at = {}, {}, {}
        local prop0 = M.prop_presses or 0 -- 0.4.5: presses the core passed to Property (biz_test counts them)
        local tot, vis = { view = {}, feet = {} }, { view = {}, feet = {} }
        local n_use, p0 = 0, M.stats.probe
        local function sname(k) -- "3", in a list "3 shore_club"
            return k .. (MULTI and (" " .. stands[k].id) or "")
        end
        local function drop(k)
            usable[k], tot.view[k], tot.feet[k] = nil, nil, nil
        end
        -- Each press that reaches us: the stand the owner stands at then (within the safe's reach of it, by a
        -- fresh position read: the module's look is up to 0.5 s old), none = between stands; and the placement
        -- of the prompt that was up.
        local rec = {}
        local function stand_at()
            local x, y, z = VL.world.position()
            local me = x ~= nil and { x = x, y = y, z = z } or M.me
            if me == nil then
                return nil
            end
            for i, s in ipairs(stands) do
                if (me.x - s.x) ^ 2 + (me.y - s.y) ^ 2 <= R.SAFE_R * R.SAFE_R and math.abs(me.z - s.z) <= R.SAFE_DZ then
                    return i
                end
            end
            return nil
        end
        local press0 = M.press
        X.T.press0 = press0
        M.press = function(mode, how)
            local n0 = M.stats.probe
            local Q = M.prompt
            local r = press0(mode, how)
            if M.stats.probe > n0 then
                rec[#rec + 1] = { t = M.clock, k = stand_at(), how = Q and Q.how or "none" }
            end
            return r
        end
        for k, e in ipairs(stands) do
            local bar = X.use(e.id)
            local f = R.stand_fit(e.st, X.S.own[e.id].sw, bar.games, e.first)
            local iid, code = VL.world.interior_at(e.x, e.y, e.z)
            M.log("sweep stand " .. sname(k) .. " at " .. xyz(e.x, e.y, e.z) .. " (" .. tostring(e.why) .. "): interior "
                .. (iid ~= nil and f0(iid) or ("not read (" .. tostring(code) .. "), checked at its visit")) .. "; " .. R.stand_fit_text(f))
            if iid ~= nil and iid ~= bar.iid then
                skipped[k] = "the interior there is " .. f0(iid) .. ", not the place's " .. f0(bar.iid)
                M.log("sweep stand " .. sname(k) .. " skipped: " .. skipped[k])
            else
                usable[k] = true
                tot.view[k], tot.feet[k], vis.view[k], vis.feet[k] = 0, 0, 0, 0
                n_use += 1
            end
        end
        X.use(ids[1])
        local t_up = M.clock
        -- The two RESULT lines (the module's own press and placement back first).
        local function result_lines(how)
            M.press = press0
            X.T.press0 = nil
            M.test_feet = false
            local transit_n, other = 0, 0
            local prop_n = (M.prop_presses or 0) - prop0
            for k in pairs(usable) do
                tot.view[k], tot.feet[k] = 0, 0
            end
            for _, e in ipairs(rec) do
                if e.k == nil then
                    transit_n += 1
                elseif usable[e.k] and tot[e.how] ~= nil then
                    tot[e.how][e.k] += 1
                else
                    other += 1 -- at a stand out of the sweep, or no prompt of ours was up
                end
            end
            for _, h in ipairs(HOWS) do
                M.log("sweep RESULT " .. h .. " " .. R.stand_totals_text(stands, tot[h]) .. "; from " .. f0(t_up) .. " to " .. f0(M.clock)
                    .. " s (module clock), " .. how .. "; presses between stands " .. transit_n .. ", at no stand of the sweep " .. other
                    .. ", reached Property's prompt " .. prop_n)
            end
        end
        -- The game has the player, or a fault: the same FAIL as the old hold, then the test stops (a list: the
        -- loop below takes the stand out).
        local function guard(k)
            if M.stop ~= nil then
                M.probe = false
                result_lines("stopped by a fault")
                error(X.STOP_ERR, 0)
            end
            if M.away ~= nil then
                if MULTI then
                    error(X.AWAY_ERR, 0)
                end
                M.probe = false
                M.block = true
                X.T.away_said = true
                result_lines("stopped: the game took the player")
                X.check(false, "7 one pad press reaches us: the game took the player away (" .. M.away .. ") " .. f0(M.clock - t_up)
                    .. " s into the sweep, at stand " .. tostring(k) .. ", after " .. (M.stats.probe - p0) .. " presses reached us; the "
                    .. "test stops, no teleport while the game has him")
                error(X.AWAY_ERR, 0)
            end
        end
        local function hold(secs, k)
            local t = M.clock + secs
            local n = 0
            while M.clock < t and n < 20000 do
                n += 1
                guard(k)
                vise.wait(50)
            end
        end
        M.probe = true
        M.block = false
        X.say("PRESS hold starts at " .. f0(t_up) .. " s (module clock): " .. n_use .. " of " .. #stands .. " stands, " .. f0(R.STAND_SLOT)
            .. " s a visit; round 1 the prompt in the camera's view, round 2 at his feet, in turn until " .. f0(X.PAD_END) .. " s (each way once, "
            .. "at most " .. f0(R.STAND_MAX) .. " s); presses counted, not acted on")
        X.mark("press_hold")
        -- One visit with the prompt placed how: false when the stand was dropped at its first visit.
        local function visit(k, how)
            local e = stands[k]
            local bar = X.use(e.id)
            local v_all = vis.view[k] + vis.feet[k] + 1
            vis[how][k] += 1
            M.test_feet = how == "feet"
            local t_v = M.clock
            local r_v = #rec
            local pp0 = M.prop_presses or 0
            bar.safe = { x = e.x, y = e.y, z = e.z } -- in memory: the prompt's reach follows the stand
            bar.stand = bar.safe
            local tp = "already there"
            local me = M.me
            if me == nil or (me.x - e.x) ^ 2 + (me.y - e.y) ^ 2 > 0.25 or math.abs(me.z - e.z) > R.STAND_DZ then
                guard(k)
                local ok, why = X.tp_raw(e.x, e.y, e.z)
                tp = "teleport " .. (ok and why or ("failed: " .. why))
            end
            guard(k)
            -- 0.4.4: every visit starts with the camera behind him (after the teleport)
            local okr = M.call("CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH", "->")
            M.log("sweep stand " .. sname(k) .. " visit " .. v_all .. " " .. how .. ": the camera reset behind him (" .. CAM_RESET
                .. "): " .. M.okt(okr) .. " (" .. tp .. ")")
            hold(1.0, k) -- the module's look (every 0.5 s) reads him and the camera after the core's hold
            -- 0.4.4: settled reads (every 0.5 s, up to LAND_WAIT s) before he counts as not landed
            local landed, lwhy = R.stand_landed(e, M.me, M.inside == e.id)
            local t_s = M.clock
            while not landed and M.clock - t_s < LAND_WAIT do
                hold(0.5, k)
                landed, lwhy = R.stand_landed(e, M.me, M.inside == e.id)
            end
            if M.clock - t_s >= 0.5 then
                tp = tp .. ", settled " .. f1(M.clock - t_s) .. " s"
            end
            me = M.me
            local at = me and xyz(me.x, me.y, me.z) or "?"
            if not landed and v_all == 1 then
                skipped[k] = lwhy .. " (" .. tp .. ", the player at " .. at .. ", interior " .. f0(me and me.ie) .. ")"
                drop(k)
                M.log("sweep stand " .. sname(k) .. " skipped at its first visit (module " .. f0(t_v) .. " s): " .. skipped[k])
                return false
            end
            local up = X.wait_for(5, function()
                guard(k)
                local Q = M.prompt
                return Q ~= nil and Q.mode == "safe" and Q.how == how and VL.prompt.state(M.PROMPT_ID) == "shown"
            end)
            local t_p = M.clock
            local Q, m3 = M.prompt, M.me
            local off = (up and Q ~= nil and m3 ~= nil) and math.sqrt((Q.x - m3.x) ^ 2 + (Q.y - m3.y) ^ 2 + (Q.z - m3.z) ^ 2) or nil
            hold(MARK_AFTER, k)
            -- 0.4.4: the camera, the point's distance from him, its angle off the camera's forward, its screen x/y
            local cam, cwhy = F.camera(M.call)
            Q, m3 = M.prompt, M.me
            M.log("sweep stand " .. sname(k) .. " prompt " .. how .. ": camera " .. (cam and (xyz(cam.x, cam.y, cam.z) .. " pitch "
                .. f0(math.deg(cam.pitch)) .. " yaw " .. f0(math.deg(cam.yaw))) or ("not read (" .. tostring(cwhy) .. ")")) .. "; "
                .. (Q and ("the point " .. xyz(Q.x, Q.y, Q.z) .. ", " .. M.place_words(Q, cam, m3)) or "no prompt up"))
            X.mark("stand" .. e.kl .. "_" .. how .. "_v" .. v_all, "module=" .. f0(t_v) .. (up and "" or " prompt=not_shown"))
            local x0, y0 = me and me.x, me and me.y
            local walked = false
            local t_end = t_v + R.STAND_SLOT
            local n = 0
            while M.clock < t_end and n < 20000 do
                n += 1
                guard(k)
                local m2 = M.me
                if m2 ~= nil and x0 ~= nil and not walked then
                    local d = math.sqrt((m2.x - x0) ^ 2 + (m2.y - y0) ^ 2)
                    if d >= X.WALK_SAY then
                        walked = true
                        X.say("the owner walked " .. f1(d) .. " m from the stand by himself " .. f0(M.clock - t_v) .. " s into "
                            .. "visit " .. v_all .. " of stand " .. k .. " (no game activity): no fail, the sweep goes on")
                    end
                end
                vise.wait(50)
            end
            local got, other, tl = 0, 0, {}
            for i = r_v + 1, #rec do
                if rec[i].k == k then
                    got += 1
                    if got <= 5 then
                        tl[#tl + 1] = f1(rec[i].t)
                    end
                else
                    other += 1
                end
            end
            -- the key words first (a line is cut at 240 characters): the press times last
            M.log("sweep stand " .. sname(k) .. " at " .. xyz(e.x, e.y, e.z) .. " visit " .. v_all .. " " .. how .. " module " .. f0(t_v)
                .. " s: presses " .. got .. "; " .. tp .. ", " .. (landed and "landed" or ("landed off: " .. lwhy)) .. " at " .. at
                .. "; prompt " .. (up and ("shown at " .. f1(t_p) .. " s " .. f2(off) .. " m from him") or "NOT shown in 5 s") .. "; "
                .. other .. " elsewhere; ends " .. f0(M.clock) .. " s" .. (got > 0 and ("; at " .. table.concat(tl, ", ")
                .. (got > 5 and ", ..." or "") .. " s") or ""))
            local pp = (M.prop_presses or 0) - pp0
            if pp > 0 then
                M.log("sweep stand " .. sname(k) .. " visit " .. v_all .. " " .. how .. ": " .. pp .. " presses reached Property's prompt (not "
                    .. "ours: Property's own, e.g. its buy prompt by a door)")
            end
            X.talk("at stand " .. sname(k))
            return true
        end
        local function both_ways()
            for i in pairs(usable) do
                if vis.view[i] == 0 or vis.feet[i] == 0 then
                    return false
                end
            end
            return true
        end
        local round, stop = 0, false
        while n_use > 0 and not stop do
            round += 1
            local how = HOWS[(round - 1) % 2 + 1]
            M.log("sweep round " .. round .. " from module " .. f0(M.clock) .. " s: the prompt " .. (how == "view"
                and "in the camera's view (the module's own)" or "at the player's feet (0.4.2's: the A/B)") .. ", " .. n_use .. " stands")
            local any = false
            for i = 1, #stands do
                if usable[i] then
                    if (both_ways() and M.clock >= X.PAD_END) or M.clock - t_up + R.STAND_SLOT > R.STAND_MAX + 0.5 then
                        stop = true
                        break
                    end
                    any = true
                    local okv, res = pcall(visit, i, how)
                    if okv then
                        if not res then
                            n_use -= 1
                        end
                    elseif res == X.AWAY_ERR and MULTI and M.stop == nil then
                        -- 0.4.2: the game took the player at this stand: out of the sweep and of its place's pick
                        away_at[i] = tostring(M.away)
                        skipped[i] = "the game took the player away here (" .. away_at[i] .. ")"
                        drop(i)
                        n_use -= 1
                        M.probe = false
                        M.block = true
                        M.test_feet = false
                        M.log("sweep stand " .. sname(i) .. " out of the sweep: " .. skipped[i])
                        X.back_wait("at stand " .. sname(i))
                        M.probe = true
                        M.block = false
                    else
                        error(res, 0)
                    end
                end
            end
            if not any then
                break
            end
        end
        M.probe = false
        M.block = true
        result_lines(n_use > 0 and ("ended at PAD_Y_END " .. f0(X.PAD_END) .. " s or the sweep's limit") or "no stand was usable")
        -- each place: its stands' checks (the prompt in view), then its pick
        for _, id in ipairs(ids) do
            local bar = X.use(id)
            local own = X.S.own[id]
            local sub, subt, n_ok = {}, {}, 0
            for i, e in ipairs(stands) do
                if e.id == id then
                    sub[#sub + 1] = e
                    subt[#sub] = tot.view[i]
                    if usable[i] then
                        n_ok += 1
                        X.check(tot.view[i] > 0, "7 stand " .. e.kl .. " at " .. xyz(e.x, e.y, e.z) .. ": " .. tot.view[i] .. " presses reached "
                            .. "\"Open the safe\" in view over " .. vis.view[i] .. " visits of " .. f0(R.STAND_SLOT) .. " s; at his feet "
                            .. tot.feet[i] .. " over " .. vis.feet[i] .. " (info)")
                    elseif away_at[i] ~= nil then
                        X.check(false, "7 stand " .. e.kl .. " at " .. xyz(e.x, e.y, e.z) .. ": the game took the player away there ("
                            .. away_at[i] .. "): out of the pick")
                    else
                        X.say((MULTI and (id .. " ") or "") .. "7 stand " .. e.kl .. " not checked: skipped (" .. tostring(skipped[i]) .. ")")
                    end
                end
            end
            if n_ok == 0 and #sub > 0 then
                X.check(false, "7 the stand sweep: no stand was usable")
            elseif #sub == 0 then
                X.check(false, "7 the stand sweep: the place has no stand")
            end
            local kb, kwhy = R.stand_pick(sub, subt, own.sw and own.sw.shop)
            local pre = MULTI and (id .. ": ") or ""
            own.ok = kb ~= nil
            if kb ~= nil then
                local st = sub[kb]
                bar.safe = { x = st.x, y = st.y, z = st.z }
                bar.stand = bar.safe
                M.log("sweep: " .. pre .. "the safe for the rest of the test is stand " .. kb .. " at " .. xyz(st.x, st.y, st.z) .. " ("
                    .. kwhy .. "); in memory only, the place's data keeps " .. xyz(own.data_safe.x, own.data_safe.y, own.data_safe.z))
            else
                bar.safe, bar.stand = own.data_safe, own.data_stand
                M.log("sweep: " .. pre .. kwhy .. "; the safe stays at the place's data " .. xyz(bar.safe.x, bar.safe.y, bar.safe.z))
            end
        end
    end
end
