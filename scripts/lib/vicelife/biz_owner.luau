-- Vice Life business owner (scripts\lib\vicelife\biz_owner.luau), 2026-12-11: the owner in his places, from
-- Bar 0.3.3, for every kind (lib\vicelife\biz_kinds.luau). An installer, called once at load after
-- lib\vicelife\biz_base.luau: require("vicelife/biz_owner")(M, VL, R, P, K). Sets M.expect_jump, M.look,
-- M.goods, M.prompt_upkeep, M.press, M.went_away, M.busy.
--   * Where he is (every 0.5 s): inside an owned place = his interior is the place's (iid) and his room key
--     is not 0. The greeting: the kind's toast once per entry (none: no toast).
--   * Away (window 1138: the game's arcade took the player off the map, the wallet read $0): a jump no
--     teleport of ours explains, or a spot off the map, closes the list and pauses everything but the
--     position reads until he is back on the map for 3 s. The player unreadable: no free goods; 3 s of it
--     counts as not inside.
--   * The player's own group (never thrown out): read per player ped; unread: retried every 5 s and nobody
--     is a customer meanwhile.
--   * Free goods (kinds with free_goods): while the owner is inside and readable, a drop of the wallet this
--     module did not cause, seen in two reads, is refunded up to the kind's cap a drop (more: logged only).
--   * The prompt: "Open the safe" within its reach (0.4.11: or "Throw out" with a customer in front; 0.4.12: the
--     throw-out is lib\vicelife\biz_look.luau's own prompt). A press of it (F / pad Y) opens the list.
-- 0.4.1: inside also needs the owner within the place's reach of its spot (R.within: 40 m, place.inside_r);
-- free goods refund at most R.REFUNDS_PER_MIN drops in 60 s (more: logged only).
-- 0.4.3 (job 13, window 1150: at the player's own position the prompt was not seen in the frames and 1 pad press
-- of about 25 reached it): the prompt stands F.AHEAD (0.8 m) in front of the player, at his height (the kit's
-- F.prompt_ahead), placed again when he moved PROMPT_FOLLOW from where he stood or turned more than 35 degrees;
-- his forward vector not read: no prompt (never at his feet). M.test_feet (set only by the real test's A/B
-- sweep, lib\vicelife\biz_sweep.luau) puts it at his feet as 0.4.2 did. The safe's reach (R.at_safe) is his.
-- 0.4.4 (job 14, window 1152: ahead of him it was not drawn with the camera in front of him; drawn, and pressed,
-- wherever its point was in the camera's view): the prompt stands where the CAMERA looks (the kit's
-- F.prompt_in_view): the screen centre at his depth, at most 1.0 m from him. At each look (0.5 s) it is placed
-- again when it is more than 12 degrees off the camera's forward or more than 1.5 m from him, at most once a
-- second and not while he walks (moved more than 0.3 m since the last look: the walk-up no longer leaves it
-- behind). The camera not read: at his feet (it worked at the tavern and at Delights in 1152); the player not
-- read: no prompt. The "shown" lines name its distance from him, its angle off the camera and its screen x/y.
-- New words (safe / throw out) or a new placement (view / feet) are a new prompt: placed afresh at once.
-- 0.4.10 (job 21, review S1): M.busy also holds while a deposit is pending and young (M.pend_hold): free goods wait.
-- 0.4.12 (job 30): the prompt here is "Open the safe" only; the throw-out has its own prompt on the person looked at
-- (lib\vicelife\biz_look.luau). At a place whose safe is the game's own (place.game_safe: the Tavern, run 1185: the
-- game's "BREAK OPEN" there is on the same button, pad Y) the prompt stays up within the safe's reach even in the
-- pause after the list closes (a press then is ignored, said so), so a Y press there is always ours. A press that
-- opens the safe kneels first (M.kneel; the user's pick: only when opening).

local F = require("vicelife/kit") -- 0.4.4: the prompt in the camera's view

return function(M, VL, R, P, K)
    local log, once = M.log, M.once
    local fin, money, f0, f1, xyz, hx = R.finite, R.money, M.f0, M.f1, M.xyz, M.hx
    local WORDS = { throw = "Throw out", safe = "Open the safe" }
    local PROMPT_FOLLOW = 1.0
    local place_log = 0.0 -- 0.4.3: a prompt placed again is logged at most every 5 s
    local greet = { armed = true }
    local fw = {} -- the free-goods watch (R.watch)
    local refunds = {} -- 0.4.1: the clocks of the last free goods refunds (R.refund_room)
    local aw = {} -- the away rule's state (R.away)
    M.WORDS = WORDS

    -- A teleport we make (the real test, the survey): its jump is not "away". Kept 30 s.
    function M.expect_jump(x, y, z)
        M.expect = { x = x, y = y, z = z, till = M.clock + 30 }
        log("teleport announced to " .. xyz(x, y, z))
    end

    -- The player not readable (a save load): no free goods; 3 s of it counts as not inside (the list closes).
    local function unread()
        M.me = nil
        fw.base, fw.low, fw.cand = nil, nil, nil
        if M.inside ~= nil and M.clock - (M.me_t or 0) > R.BACK_S then
            log("the player has not been readable for " .. f0(R.BACK_S) .. " s: not counted inside " .. P.PLACES[M.inside].name)
            M.inside, M.target = nil, nil
            M.pk, M.n_pk = {}, 0
        end
        return nil
    end

    -- Returns "away" / "back" when the away state just changed.
    function M.look()
        local ok, p = M.call("PLAYER::PLAYER_PED_ID", "->h")
        if not ok or not vise.native.handle_valid(p) then
            return unread()
        end
        local okc, x, y, z = M.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
        if not okc or not fin(x) or not fin(y) or not fin(z) then
            return unread()
        end
        M.me_t = M.clock
        local okf, fx, fy = M.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", p)
        local ie = M.num(M.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", p))
        local rk = M.num(M.call("INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32", p))
        M.me = { p = p, x = x, y = y, z = z, fx = (okf and fin(fx)) and fx or nil, fy = (okf and fin(fy)) and fy or nil,
            ie = ie, rk = rk }
        local exp = M.expect
        if exp ~= nil and M.clock > exp.till then
            log("the announced teleport to " .. xyz(exp.x, exp.y, exp.z) .. " was not seen in 30 s: forgotten")
            M.expect, exp = nil, nil
        end
        local word, used = R.away(aw, x, y, M.clock, exp)
        if used then
            log("the jump to " .. xyz(x, y, z) .. " is our announced teleport: not away")
            M.expect = nil
        elseif exp ~= nil and (x - exp.x) ^ 2 + (y - exp.y) ^ 2 <= R.EXPECT_M * R.EXPECT_M then
            M.expect = nil -- a short teleport of ours (no jump): done
        end
        if word == "away" then
            M.away, M.away_t = aw.away, M.clock
            M.stats.aways += 1
            log("AWAY: " .. aw.away .. " (now at " .. xyz(x, y, z) .. ", interior " .. f0(ie) .. "): the game has the player; "
                .. "our list and prompt go, nothing runs until he is back on the map for " .. f0(R.BACK_S) .. " s")
        elseif word == "back" then
            log("back in normal play at " .. xyz(x, y, z) .. " (interior " .. f0(ie) .. ", room " .. hx(rk) .. ") after "
                .. f1(M.clock - (M.away_t or M.clock)) .. " s away (" .. tostring(M.away) .. ")")
            M.away, M.away_t = nil, nil
        end
        local inside = nil
        if M.away == nil and ie ~= nil and ie ~= 0 and rk ~= nil and rk ~= 0 then
            for _, id in ipairs(M.ids) do
                if M.owned[id] ~= nil then
                    local pl = P.PLACES[id]
                    if pl.iid == ie and R.within(pl, x, y) then
                        inside = id
                    elseif pl.iid == ie then
                        once("far:" .. id, "interior " .. f0(ie) .. " is " .. pl.name .. "'s, but the owner is " .. f0(math.sqrt((x
                            - (pl.spot or pl.anchor).x) ^ 2 + (y - (pl.spot or pl.anchor).y) ^ 2)) .. " m from its spot: not counted as inside")
                    elseif (x - pl.spot.x) ^ 2 + (y - pl.spot.y) ^ 2 < 400 then
                        once("iid:" .. id .. ":" .. f0(ie), "inside interior " .. f0(ie) .. " within 20 m of " .. pl.name
                            .. " (its data says " .. pl.iid .. "): not counted as inside")
                    end
                end
            end
        end
        if M.away == nil and (p ~= M.my_p or (M.my_rel == nil and M.clock >= M.my_t)) then -- per player ped; unread: every 5 s
            M.my_p, M.my_t = p, M.clock + 5.0
            M.my_rel = R.u32(M.num(M.pc(p, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32")))
            if M.my_rel ~= nil then
                log("the player's own group " .. hx(M.my_rel) .. ": never thrown out")
            else
                once("myrel", "the player's own group was not read: nobody is thrown out until it is (tried every 5 s)")
            end
        end
        if inside ~= M.inside then
            if inside ~= nil then
                log("the owner is inside " .. P.PLACES[inside].name .. " at " .. xyz(x, y, z) .. " (interior " .. f0(ie) .. ", room "
                    .. hx(rk) .. ")")
            else
                log("the owner left " .. P.PLACES[M.inside].name .. " (at " .. xyz(x, y, z) .. ", interior " .. f0(ie) .. ")")
                M.pk, M.n_pk = {}, 0
                M.target = nil
            end
            M.inside = inside
            fw.base, fw.low, fw.cand = nil, nil, nil
        end
        if M.away == nil then -- the greeting waits while the game has him (back from a game: no new greeting)
            local g = R.entry(greet, inside, M.clock)
            if g ~= nil then
                local text = K.KINDS[P.PLACES[g].kind].greeting
                M.stats.greets += 1
                M.last_greet = { id = g, text = text, t = M.clock } -- 0.4.2: the real test's check 3 (a summary toast may follow)
                log("greeting the owner at " .. P.PLACES[g].name .. (text and "" or " (the kind has no greeting)"))
                if text then
                    M.toast(text, 5)
                end
            end
        end
        return word
    end

    function M.busy()
        -- 0.4.10 (review S1): a young pending deposit too (M.pend_hold, biz_safe): its charge may land late
        return M.op ~= nil or M.late ~= nil or M.test_busy or M.clock < M.hold_until or (M.pend_hold ~= nil and M.pend_hold())
    end

    function M.goods()
        local id = M.inside
        local kd = id and K.KINDS[P.PLACES[id].kind]
        if id == nil or not M.enabled or M.away ~= nil or M.me == nil or not (kd and kd.free_goods) then
            fw.base, fw.low, fw.cand = nil, nil, nil
            return
        end
        local pl = P.PLACES[id]
        local bal = M.balance()
        local base = fw.base
        local d, word = R.watch(fw, bal and bal.total or nil, M.busy())
        if word == "unread" and bal ~= nil then
            once("zero", "the wallet reads $0 inside " .. pl.name .. ": taken as not readable (run 1138 read $0 while the "
                .. "game's arcade had the player); free goods wait for a real reading")
        elseif word == "wait" then
            log("free goods: the wallet fell from " .. money(base) .. " to " .. money(fw.low) .. "; refunded if the next read shows it again")
        elseif word == "dip" then
            log("free goods: the wallet is back at " .. money(fw.base) .. " at the next read: a one-read dip, nothing refunded")
        end
        if d == nil or d < 1 then
            return
        end
        local cap = K.refund_cap(pl.kind)
        if d > cap then
            log("free goods at " .. pl.name .. ": the wallet fell by " .. money(d) .. ": not refunded: above the " .. pl.kind
                .. "'s cap of " .. money(cap))
            return
        end
        if not R.refund_room(refunds, M.clock) then
            log("free goods at " .. pl.name .. ": the wallet fell by " .. money(d) .. ": not refunded: " .. R.REFUNDS_PER_MIN
                .. " refunds in the last 60 s already")
            return
        end
        refunds[#refunds + 1] = M.clock
        log("free goods at " .. pl.name .. ": the wallet fell by " .. money(d) .. " (total now " .. money(bal and bal.total)
            .. "); refunding it")
        local queued, code = VL.refund(d, pl.kind .. " free goods " .. id, function(r)
            if type(r) == "table" and r.ok == true then
                M.stats.refunds += 1
                M.stats.refunded += d
                log("free goods refund " .. money(d) .. ": ok; total " .. money(r.total))
            else
                log("free goods refund " .. money(d) .. " FAILED: " .. tostring(type(r) == "table" and r.code or r))
            end
        end)
        if not queued then
            log("free goods refund " .. money(d) .. " not queued: " .. tostring(code))
        end
    end

    local function want_mode()
        local me = M.me
        if M.block or M.away ~= nil or M.list ~= nil or M.inside == nil or me == nil then
            return nil
        end
        local place = P.PLACES[M.inside]
        if R.at_safe(place, me.x, me.y, me.z) then
            if M.clock < M.reopen_at and not place.game_safe then
                return nil
            end
            return "safe"
        end
        return nil
    end

    -- At his feet (0.4.2's placement): the real test's A/B (M.test_feet) and 0.4.4's fallback without a camera read.
    local function feet_place(Q, me)
        local pt = { x = me.x, y = me.y, z = me.z, px = me.x, py = me.y, pz = me.z }
        if Q == nil or Q.how ~= "feet" then
            return "new", pt
        end
        local q = Q.pt
        if (me.x - q.px) ^ 2 + (me.y - q.py) ^ 2 + (me.z - q.pz) ^ 2 > PROMPT_FOLLOW * PROMPT_FOLLOW then
            return "moved", pt
        end
        return "keep", q
    end

    -- 0.4.4: the words of a placement for the log: "in view: 0.92 m from him, 3.1 deg off the camera, screen 0.50,0.61"
    function M.place_words(pt, cam, me)
        local sx, sy, on = F.screen_xy(M.call, pt.x, pt.y, pt.z)
        local off = cam and F.view_off(cam, pt.x, pt.y, pt.z)
        local d = me and math.sqrt((pt.x - me.x) ^ 2 + (pt.y - me.y) ^ 2 + (pt.z - me.z) ^ 2)
        return M.f2(d) .. " m from him, " .. (off and (f1(off) .. " deg off the camera") or "no camera angle") .. ", screen "
            .. (sx and (M.f2(sx) .. "," .. M.f2(sy) .. (on and "" or " (off screen)")) or "not read")
    end

    local prev = nil -- 0.4.4: where he stood at the last look (the walk rule)
    function M.prompt_upkeep()
        local mode = want_mode()
        local Q = M.prompt
        local me = M.me
        local moved = (prev ~= nil and me ~= nil) and math.sqrt((me.x - prev.x) ^ 2 + (me.y - prev.y) ^ 2 + (me.z - prev.z) ^ 2) or nil
        prev = me and { x = me.x, y = me.y, z = me.z } or nil
        if mode == nil then
            if Q ~= nil then
                VL.prompt.hide(M.PROMPT_ID)
                M.prompt = nil
                log("prompt \"" .. WORDS[Q.mode] .. "\" hidden")
            end
            return
        end
        local how, cam, feet_why = "view", nil, nil
        if M.test_feet then
            how, feet_why = "feet", "the real test's A/B"
        else
            local cwhy
            cam, cwhy = F.camera(M.call)
            if cam == nil then
                how, feet_why = "feet", "the camera not read"
                once("nocam:" .. tostring(cwhy), "the camera was not read (" .. tostring(cwhy) .. "): the prompt at his feet while it is not")
            end
        end
        -- new words or a new placement: a new prompt, placed afresh (the walk rule is for moving the same one)
        local first = Q == nil or Q.mode ~= mode or Q.how ~= how
        local what, pt
        if how == "feet" then
            what, pt = feet_place((not first) and Q or nil, me)
        else
            what, pt = F.prompt_in_view((not first) and Q.pt or nil, cam, me, M.clock, moved)
        end
        if what == "none" or what == "keep" or what == "wait" then
            return -- "none": the player not read (want_mode said no prompt already)
        end
        local ok, code = VL.prompt.show(M.PROMPT_ID, pt.x, pt.y, pt.z, WORDS[mode])
        if ok then
            M.stats.placed += 1
            if first or M.clock >= place_log then
                local where = xyz(pt.x, pt.y, pt.z) .. " (" .. (how == "feet" and ("at his feet: " .. feet_why .. "; ") or "in view: ")
                    .. M.place_words(pt, cam, me) .. "; the player at " .. xyz(me.x, me.y, me.z) .. ")"
                if first then
                    log("prompt \"" .. WORDS[mode] .. "\" shown at " .. where)
                else
                    place_log = M.clock + 5.0
                    log("prompt placed again (" .. what .. ") at " .. where)
                end
            end
            M.prompt = { mode = mode, how = how, x = pt.x, y = pt.y, z = pt.z, pt = pt }
        else
            once("prompt:" .. tostring(code), "the prompt was refused: " .. tostring(code))
            M.prompt = nil
        end
    end

    -- A press of our prompt (the core passes F / pad Y on); how = "Y" or the real test's word.
    function M.press(mode, how)
        M.stats.presses += 1
        M.last_press = { mode = mode, how = how, t = M.clock } -- 0.4.12: the check reads it
        log("press (" .. tostring(how) .. ") on the prompt " .. tostring(mode and WORDS[mode]))
        if M.halted() then
            return false
        end
        if M.away ~= nil then
            M.stats.ignored += 1
            log("press ignored: the game has the player (" .. M.away .. ")")
            return false
        end
        if M.block and how == "Y" then
            log("press ignored: the real test holds the prompt")
            return false
        end
        if M.probe and how == "Y" then
            M.stats.probe += 1
            M.probe_last = M.clock
            local me = M.me
            log("press reached us (the real test's probe, press " .. M.stats.probe .. ", prompt " .. tostring(mode and WORDS[mode])
                .. ", owner at " .. (me and xyz(me.x, me.y, me.z) or "?") .. "): counted, not acted on")
            return true
        end
        if mode == "safe" then
            if M.clock < M.reopen_at then
                log("press ignored: the safe's list just closed (" .. f1(M.reopen_at - M.clock) .. " s more); the prompt stays up")
                return false
            end
            if how == "Y" then
                M.kneel()
            end
            return M.open_safe(how)
        elseif mode == "throw" then
            return M.look_press(how) -- (0.4.12: the real test's word only; the throw-out prompt is biz_look's)
        end
        log("press ignored: no prompt of ours is up")
        return false
    end

    -- The game just took the player: our list and prompt go at once.
    function M.went_away()
        if M.list ~= nil then
            M.close_safe("the game took the player away")
        end
        if M.prompt ~= nil then
            VL.prompt.hide(M.PROMPT_ID)
            log("prompt \"" .. WORDS[M.prompt.mode] .. "\" hidden (away)")
            M.prompt = nil
        end
        M.target = nil
        M.press_at = nil
        M.look_off("the game took the player away")
    end

    VL.prompt.on_press(M.PROMPT_ID, function(_id)
        M.press_at = M.clock
    end)
end
