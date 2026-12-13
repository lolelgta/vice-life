-- Vice Life Business 0.4.12e, the IN-GAME CHECK (scripts\lib\vicelife\biz_check.luau), jobs 30-35, 2026-12-12. A TEST PART
-- ONLY: loaded by scripts\vicelife_business.luau only when lib\vicelife\biz_config.luau says CHECK = true (REAL_TEST and
-- SURVEY off): ONE window with a store copy. It runs once, in a tick of its own that waits; the module runs beside it
-- and does everything the check looks at by itself (the cover, the look's prompt, the safe's prompt, the presses):
-- the pad's Y is the player's press. Every check is one "vicelife: biz check PASS|FAIL <n> ..." line; the END line
-- "check END pass=N fail=M". MARK lines "MARK inside check <moment>" for the frames (MARK_HOLD apart).
--   1 owned: Delights and Jacob's Tavern in the store's "property" (written as { p = price, biz_test = true } when
--     missing, taken out at the end); Property holds them (no buy prompt) for the window.
--   2-6 DELIGHTS AT NIGHT: the clock to 22:00 (SET_CLOCK_TIME, 4 cells; unless night; set back after); its spot: the
--     cover on (2); a SEATED customer with no staff within STAFF_NEAR m (else the nearest, said so) (3); the owner
--     FRONT_D m in front of them, facing them, the camera put behind him and read back (4); the module's look prompt
--     on them within PROMPT_WAIT s (5); thrown out by the pad's Y within the Y window (DEL_Y_TO), the wave-off, the
--     walk-out watched WALK_S s, one notice (6). MARKs delights_on, delights_walkout.
--   7-14 JACOB'S TAVERN: the entrance (Property's door place inside the front door; it falls: the bar spot): the
--     cover on (7); the office stand by the game's safe, facing it: the module's "Open the safe" prompt up (8); the
--     pad's Y opens the list, the kneel first (9); Deposit $1,000: the stash and the wallet (10); Withdraw $1,000:
--     both back, the notice "Safe: $1,000 taken" (11); the list kept open until TAV_Y_TO (the pad's second Y at the
--     safe must not open it again), Close (12); out to Delights' way out: the cover off (13).
--     MARKs tavern_cover, tavern_prompt, tavern_list, tavern_moved.
--   14 A PLACE NOT OWNED (the first of Shore Club, Capri, Lola's Cantina not owned): STAY_S s at its spot: no cover,
--     no throw-out prompt. MARK notowned.
--   15 (0.4.12b, the review's SHOULD-2) no sign that a Y at the Tavern's safe reached the game's BREAK OPEN: the player
--     did not move more than MOVED_M while the list was open, and the game's safe objects (link "safe" within 1.5 m of
--     them: a near-point object scan, their places and the looted read, as spikes 7-10 read them) are the same after
--     the close as before the first Y. A TEST read only: the module never calls these.
-- 0.4.12b (run 1186: the look lost its customer after the pad's camera nudges, the camera pushed in over him): the
-- customer and the safe are faced only after DEL_FACE_AT / TAV_FACE_AT (module s: the pad's nudges end before them),
-- and while the throw-out waits for the pad's Y a prompt down REFACE_S s gets the facing again (REFACE_MAX times; the
-- look's own line says why it lost the pick). PASS 5 names the camera's distance from him and its pitch.
-- 0.4.12c (job 32, run 1190: no customer came in 60 s after the clock change, the check went on to the Tavern while the
-- pad still pressed Y there, and a Y opened the list before check 8 and took a bottle at the entrance): customers are
-- waited for up to CUST_WAIT s after the clock change, the whole interior read (the ped scan, 30 m) every COUNT_EVERY s
-- with the counts written; a seated customer free of staff anywhere inside is taken (at the end of the wait the best
-- there is, said so; none: FAIL 3). The pad's Y at Delights comes in BURSTS at the SLOTS (Y at S, S+3 .. S+BURST_S);
-- the check goes in front of the customer GO_BEFORE s before a slot (the pad's camera nudges end 23 s before it), and
-- tries again at the next slot when not thrown out. Whatever happens at Delights the Tavern waits until DEL_Y_TO (the
-- last burst over, said so in the log); the Tavern's Y come only after its safe is faced (TAV_FACE_AT).
--   16 (0.4.12e, job 35: the game's crouch at the safe, run 1193) the crouch held by the module while the list is open
--     and taken off after it closed: at the list +1, +5 and +10 s and 2 s after the close a line with the module's
--     crouch state and his heading against the way to the safe, each with a MARK (tavern_list, tavern_moved,
--     tavern_list_10s, tavern_closed; the first two 4 s apart). No read tells a crouch (PED::IS_PED_DUCKING's stub
--     writes 0): THE FRAMES DECIDE the pose (crouched, crouched, crouched, standing); the check passes on the calls:
--     held at the three, off (the crouch-off and the clear logged) 2 s after the close, facing the safe within 30 deg.
-- 0.4.12e: the Delights MARK delights_on comes 3.5 s BEFORE the slot's first Y (its frames, 3-5 s after the MARK, land
--   in the wave-off that the press plays: his arm up in a short dismissive wave, upper body only, the prompt gone, the
--   notice "Customer thrown out"); PASS 6 says whether the wave-off played and read playing 0.3 s after its start.
-- Then the clock back if still at night, the ownership written here taken out, Property let go, back to the start.

local F = require("vicelife/kit")

local MARK_HOLD = 5.0
local FRONT_D, STAFF_NEAR, CUST_WAIT, COUNT_EVERY, PROMPT_WAIT, WALK_S = 1.3, 1.5, 180.0, 5.0, 12.0, 12.0
local SLOTS, BURST_S, GO_BEFORE, GO_LATEST, SLOT_HOLD = { 60.0, 120.0, 180.0, 240.0 }, 12.0, 12.0, 4.0, 14.0 -- 0.4.12c (module s)
local DEL_Y_TO = 255.0 -- the pad's last Y burst at Delights ends at module 252 s (the pad's clock is about 40 s ahead)
local TAV_Y_TO = 310.0 -- the pad's two Y at the Tavern's safe: module 290 and 300 s
local STAY_S = 15.0
local NIGHT_H = 22
local FACE_PAUSE, FACE_OK, FACE_TRIES = 0.2, 25.0, 3
local ENTRANCE = { x = -1102.08, y = 6479.65, z = 30.61 } -- Property's door place for the Tavern (runs 1130, 1174, 1177)
local SAFE_PT = { x = -1100.65, y = 6479.55, z = 35.25 } -- the Tavern's game safe objects (runs 1180-1185)
local TAV_FACE_AT = 280.0 -- 0.4.12b: not before this (module s): the pad's camera nudges end first
local REFACE_S, REFACE_MAX = 2.0, 4
local SAFE_LINK, SAFE_SCAN_R, MOVED_M = 0xB383EF50, 1.5, 0.5
local NS_OWNED = "property"

return function(M, VL, R, P, K, _arg)
    local f0, f1, xyz, hexh, money = M.f0, M.f1, M.xyz, M.hexh, R.money
    local T = F.counter()
    local S = { added = {}, night = nil, clock0 = nil, start = nil }

    local function say(t) M.log("check " .. t) end
    local function check(ok, what)
        T.check(ok, what)
        M.log("check " .. (ok and "PASS " or "FAIL ") .. what)
        return ok
    end

    local function wait_s(sec)
        local t = M.clock + sec
        local n = 0
        while M.clock < t and n < 20000 do
            n += 1
            vise.wait(50)
        end
    end

    local function wait_for(sec, cond)
        local t = M.clock + sec
        local n = 0
        while M.clock < t and n < 20000 do
            local v = cond()
            if v then
                return v
            end
            n += 1
            vise.wait(50)
        end
        return nil
    end

    local function mark(moment, hold)
        local t = (M.mark_at or -1e9) + (hold or MARK_HOLD) -- 0.4.12d: hold, a shorter gap for the list's frames (4 s)
        if M.clock < t then
            wait_s(t - M.clock)
        end
        M.mark_line("check", moment) -- the queue flushed first; M.mark_at set (M.tp holds after it)
    end

    -- The core's teleport and the ground read after it: { x, y, z, ie, rk, fell } or nil.
    local function go(p, what)
        local ok, why = M.tp(p.x, p.y, p.z)
        if not ok then
            say(what .. ": the teleport FAILED: " .. tostring(why))
            return nil
        end
        local x, y, z, steady = F.ground_wait(VL, wait_s, function() return M.clock end, 3.0, 0.5, 0.15)
        wait_s(0.6)
        local me = M.me
        local rd = { x = x, y = y, z = z, ie = me and me.ie, rk = me and me.rk }
        rd.fell = R.fell(p.z, z, steady)
        say(what .. " " .. xyz(p.x, p.y, p.z) .. ": at " .. (x and xyz(x, y, z) or "?") .. ", interior " .. f0(rd.ie) .. (rd.fell and ", FELL" or ""))
        return rd
    end

    -- The player turned to pt, a pause, the camera put behind him and read back (job 29: in the turn's own tick the
    -- camera kept the old heading's view). Degrees off his heading (nil: not read).
    local function face(pt, what)
        local me = M.me
        if me == nil then
            return nil
        end
        local hd = math.atan2(-(pt.x - me.x), pt.y - me.y)
        M.pc(me.p, "ENTITY::SET_ENTITY_HEADING", "h,f32->", hd)
        local px, py = -math.sin(hd), math.cos(hd)
        local off, n = nil, 0
        repeat
            n += 1
            wait_s(FACE_PAUSE)
            M.call("CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH", "->")
            wait_s(FACE_PAUSE)
            local cam = F.camera(M.call)
            off = nil
            if cam ~= nil then
                local fl = math.sqrt(cam.fx * cam.fx + cam.fy * cam.fy)
                if fl > 0.1 then
                    off = math.deg(math.acos(math.clamp((cam.fx * px + cam.fy * py) / fl, -1, 1)))
                end
            end
        until (off ~= nil and off <= FACE_OK) or n >= FACE_TRIES
        say(what .. ": turned, the camera " .. (off and (f0(off) .. " deg off his heading") or "not read") .. " (" .. n .. " tries)")
        return off
    end

    -- 0.4.12b: the camera's flat distance from him and its pitch (run 1186: pushed in over him)
    local function cam_words()
        local cam = F.camera(M.call)
        local me = M.me
        if cam == nil or me == nil then
            return "the camera not read"
        end
        return "the camera " .. f1(F.flat(cam, me)) .. " m from him (flat), pitch " .. f0(cam.pitch)
    end

    -- 0.4.12b (SHOULD-2): the game's safe objects by the Tavern's safe: { n, looted, at = { {x, y, z} } } or nil.
    local function safes()
        local okc, set = M.call("ITEMSETS::CREATE_ITEMSET", "b->u64", true)
        if not okc or type(set) ~= "string" or string.match(set :: string, "^0[xX]0*$") ~= nil then
            return nil
        end
        local out = { n = 0, looted = 0, at = {} }
        if M.call("ITEMSETS::_CLEAR_ITEMSET", "u64->", set) then
            M.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", SAFE_PT.x, SAFE_PT.y, SAFE_PT.z, SAFE_SCAN_R, set, 3)
            local oks, n = M.call("ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
            for i = 0, ((oks and R.finite(n)) and math.min(n, 64) or 0) - 1 do
                local oki, item = M.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, set)
                local oke, h = false, nil
                if oki and type(item) == "string" and string.match(item :: string, "^0[xX]0*$") == nil then
                    oke, h = M.call("MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
                end
                if oke and vise.native.handle_valid(h) then
                    local oko, isobj = M.pc(h, "ENTITY::IS_ENTITY_AN_OBJECT", "h->b")
                    local okl, link = M.pc(h, "ENTITY::_GET_LINKED_INTERACTION_HASH_OF_ENTITY", "h->u32")
                    if oko and isobj == true and okl and link == SAFE_LINK then
                        local okp, x, y, z = M.pc(h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
                        local okt, lt = M.pc(h, "ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b")
                        out.n += 1
                        out.looted += (okt and lt == true) and 1 or 0
                        out.at[#out.at + 1] = okp and { x = x, y = y, z = z } or nil
                    end
                end
                if i % 8 == 7 then
                    vise.wait(0)
                end
            end
        end
        local okv, valid = M.call("ITEMSETS::IS_ITEMSET_VALID", "u64->b", set)
        if okv and valid == true then
            M.call("ITEMSETS::DESTROY_ITEMSET", "u64->", set)
        end
        return out
    end

    local function safes_words(sf)
        return sf and (sf.n .. " safe object(s), " .. sf.looted .. " looted") or "the safe objects not read"
    end

    local function clock_read()
        local okh, h = M.call("CLOCK::GET_CLOCK_HOURS", "->i32")
        local okm, m = M.call("CLOCK::GET_CLOCK_MINUTES", "->i32")
        local oks, sec = M.call("CLOCK::GET_CLOCK_SECONDS", "->i32")
        if okh and okm and oks and R.finite(h) and R.finite(m) and R.finite(sec) then
            return h, m, sec
        end
        return nil, nil, nil
    end

    local function clock_set(h, m, sec, why)
        local ok = M.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", h, m, sec, false)
        say("clock " .. why .. ": SET_CLOCK_TIME " .. string.format("%02d:%02d:%02d", h, m, sec) .. " " .. M.okt(ok))
        return ok
    end

    local function clock_back()
        if S.night == nil then
            return
        end
        local c0 = S.clock0
        S.night = nil
        local h, m, sec = clock_read()
        local el = h and math.max(0, (h - NIGHT_H) * 3600 + m * 60 + sec) or 0
        local t = math.min(86399, c0.h * 3600 + c0.m * 60 + c0.s + el)
        clock_set(t // 3600, (t % 3600) // 60, t % 60, "set back (" .. f0(el / 60) .. " game minutes passed)")
    end

    local function hold(on)
        for _, id in ipairs({ "delights", "jacobs_tavern" }) do
            pcall(vise.events.emit, "vicelife_property:test_hold", { id = id, on = on })
        end
    end

    -- Delights' customers anywhere inside (0.4.12c), a seated one with no staff within STAFF_NEAR first, then seated,
    -- then the nearest; and the counts { peds, inside, staff, customers, seated, free }.
    local function customers(pl)
        local me = M.me
        local hs = me and M.peds_near(me, 30.0, true) or nil
        if hs == nil then
            return nil
        end
        local out, staff, at = {}, {}, {}
        local k = { peds = #hs, inside = 0, staff = 0, customers = 0, seated = 0, free = 0 }
        for i, h in ipairs(hs) do
            local r = M.read_ped(h, pl, nil)
            local key = r and string.format("%d,%d,%d", math.floor(r.x / 0.3), math.floor(r.y / 0.3), math.floor(r.z / 0.3)) or nil
            if key ~= nil and at[key] then
                r = nil -- the same ped from the scan and the nearby read (two handles): once
            elseif key ~= nil then
                at[key] = true
            end
            if r ~= nil and r.ie == pl.iid then
                k.inside += 1
            end
            if r ~= nil and r.who == "staff" then
                staff[#staff + 1] = r
                k.staff += 1
            elseif r ~= nil and r.customer and M.sent[h] == nil then
                r.d = F.flat(r, me)
                local oks, sc = M.pc(h, "PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", false)
                r.seated = oks and sc == true
                out[#out + 1] = r
            end
            if i % 6 == 0 then
                vise.wait(0)
            end
        end
        for _, r in ipairs(out) do
            for _, t in ipairs(staff) do
                local d = F.flat(r, t)
                r.staff_d = (r.staff_d == nil or d < r.staff_d) and d or r.staff_d
            end
            r.free = r.seated and (r.staff_d == nil or r.staff_d > STAFF_NEAR)
            k.customers += 1
            k.seated += r.seated and 1 or 0
            k.free += r.free and 1 or 0
        end
        table.sort(out, function(a, b)
            if a.free ~= b.free then
                return a.free
            end
            if a.seated ~= b.seated then
                return a.seated
            end
            return a.d < b.d
        end)
        return out, k
    end

    local function front_of(r)
        local okf, fx, fy = M.pc(r.h, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3")
        local len = (okf and R.finite(fx) and R.finite(fy)) and math.sqrt(fx * fx + fy * fy) or 0
        if len < 0.1 then
            fx, fy, len = 0, 1, 1
        end
        return { x = r.x + fx / len * FRONT_D, y = r.y + fy / len * FRONT_D, z = r.z }
    end

    -- 1 OWNED
    local function own()
        local ok_all = true
        for _, id in ipairs({ "delights", "jacobs_tavern" }) do
            local v, code = VL.own.get(NS_OWNED, id)
            if v == nil and code == nil then
                local okw, c2 = VL.own.set(NS_OWNED, id, { p = P.PLACES[id].price, biz_test = true })
                if okw then
                    S.added[#S.added + 1] = id
                end
                say("owned: " .. id .. " written to the store copy: " .. M.okt(okw) .. (okw and "" or (" (" .. tostring(c2) .. ")")))
            end
        end
        M.own_dirty = true
        wait_for(15, function()
            return M.owned.delights ~= nil and M.owned.jacobs_tavern ~= nil and M.ledger_loaded
        end)
        ok_all = M.owned.delights ~= nil and M.owned.jacobs_tavern ~= nil
        hold(true)
        return check(ok_all, "1 owned: Delights " .. tostring(M.owned.delights ~= nil) .. ", the Tavern " .. tostring(M.owned.jacobs_tavern ~= nil)
            .. " (written here: " .. (#S.added > 0 and table.concat(S.added, ", ") or "none") .. "); the ledger loaded " .. tostring(M.ledger_loaded))
    end

    -- 2-6 DELIGHTS AT NIGHT (0.4.12c: the wait for customers, the slots; the Tavern never before DEL_Y_TO)
    local function delights_in(pl)
        local h, m, sec = clock_read()
        if h ~= nil then
            S.clock0 = { h = h, m = m, s = sec }
            if h < 21 and h >= 4 then
                if clock_set(NIGHT_H, 0, 0, "for Delights (was " .. string.format("%02d:%02d", h, m) .. ")") then
                    S.night = M.clock
                end
            else
                say("clock " .. string.format("%02d:%02d", h, m) .. ": night already")
            end
        end
        local t_night = S.night or M.clock
        local rd = go(pl.spot, "Delights' spot")
        if rd == nil or rd.fell then
            check(false, "2 Delights: the spot not reached")
            return
        end
        check(wait_for(5, function() return M.cover_on() == "delights" end) ~= nil, "2 Delights: the cover on (owner inside, R1 and the calm)")
        -- 3: up to CUST_WAIT s after the clock change, the whole interior every COUNT_EVERY s
        local c1, best, k = nil, nil, nil
        repeat
            local l
            l, k = customers(pl)
            say("Delights +" .. f0(M.clock - t_night) .. " s after the clock change: " .. (k and (k.peds .. " peds read, " .. k.inside .. " inside, "
                .. k.staff .. " staff, " .. k.customers .. " customers (" .. k.seated .. " seated, " .. k.free .. " seated and free of staff)") or "the peds not read"))
            if l ~= nil and #l > 0 then
                best = l[1]
                if best.free then
                    c1 = best
                end
            end
            if c1 == nil then
                wait_s(COUNT_EVERY)
            end
        until c1 ~= nil or M.clock - t_night >= CUST_WAIT
        c1 = c1 or best
        if c1 == nil then
            check(false, "3 Delights: no customer inside in " .. f0(M.clock - t_night) .. " s after the clock change")
            return
        end
        check(c1.seated == true, "3 Delights: the customer " .. hexh(c1.h) .. " " .. f1(c1.d) .. " m away: seated " .. tostring(c1.seated)
            .. ", the nearest staff " .. (c1.staff_d and (f1(c1.staff_d) .. " m") or "none") .. (c1.free and "" or " (none seated and free of staff: the best there was)")
            .. ", found " .. f0(M.clock - t_night) .. " s after the clock change")
        -- 4-6: in front of it before a slot of the pad's Y, thrown out by a Y of that burst; else the next slot
        local n0 = M.stats.thrown
        local function thrown_now()
            return M.stats.thrown > n0 and M.last_throw ~= nil and M.last_throw.how == "Y"
        end
        local thrown, tries, refaces = false, 0, 0
        for _, s0 in ipairs(SLOTS) do
            if thrown then
                break
            end
            if M.clock <= s0 - GO_LATEST then
                if M.clock < s0 - GO_BEFORE then
                    say("waiting until " .. f0(s0 - GO_BEFORE) .. " s to go in front of the customer (the pad's Y burst at " .. f0(s0) .. " s)")
                    thrown = wait_for(s0 - GO_BEFORE - M.clock, thrown_now) ~= nil
                end
                if not thrown and M.sent[c1.h] == nil then
                    tries += 1
                    local okc, x, y, z = M.pc(c1.h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
                    if okc and R.finite(x) then
                        c1.x, c1.y, c1.z = x, y, z
                    end
                    local rf = go(front_of(c1), FRONT_D .. " m in front of the customer (slot " .. f0(s0) .. " s)")
                    local off = rf and not rf.fell and face(c1, "facing the customer") or nil
                    local up = wait_for(PROMPT_WAIT / 2, function()
                        local tg = M.look_target()
                        return M.look_up() and tg ~= nil and F.flat(tg, c1) < 1.0
                    end)
                    local tg = M.look_target()
                    if tries == 1 then
                        check(rf ~= nil and not rf.fell and off ~= nil and off <= FACE_OK, "4 Delights: in front of the customer, facing them (the camera "
                            .. f0(off) .. " deg off his heading)")
                        check(up ~= nil, "5 Delights: the module's throw-out prompt (form " .. tostring(M.look_form) .. ") on the customer looked at: "
                            .. (tg and (hexh(tg.h) .. " " .. f1(tg.dme) .. " m, " .. f0(tg.ang) .. " deg") or "no pick") .. "; " .. cam_words())
                    else
                        say("slot " .. f0(s0) .. " s (try " .. tries .. "): facing " .. f0(off) .. " deg, the prompt " .. (up and "up" or "NOT up") .. "; " .. cam_words())
                    end
                    if M.clock < s0 - 3.5 then -- 0.4.12e: the MARK 3.5 s before the burst's first Y: its frames land in the wave-off
                        wait_s(s0 - 3.5 - M.clock)
                    end
                    mark(tries == 1 and "delights_on" or ("delights_on" .. tries))
                    local down_t = nil
                    thrown = wait_for(math.max(1, s0 + SLOT_HOLD - M.clock), function()
                        if thrown_now() then
                            return true
                        end
                        if M.look_up() then -- 0.4.12b: a prompt down REFACE_S s in the burst: faced again (the camera reset)
                            down_t = nil
                        elseif down_t == nil then
                            down_t = M.clock
                        elseif M.clock - down_t >= REFACE_S and refaces < REFACE_MAX and M.sent[c1.h] == nil then
                            refaces += 1
                            say("the throw-out prompt down " .. f1(M.clock - down_t) .. " s (" .. cam_words() .. "): facing the customer again (" .. refaces .. ")")
                            face(c1, "facing the customer again")
                            down_t = nil
                        end
                        return nil
                    end) ~= nil
                end
            end
        end
        local lt = thrown and M.last_throw or nil
        local d0, d1 = nil, nil
        if lt ~= nil then
            local function dout()
                local okc, x, y = M.pc(lt.h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
                return (okc and R.finite(x)) and F.flat({ x = x, y = y }, pl.out) or nil
            end
            d0 = dout()
            wait_s(3.0)
            mark("delights_walkout")
            wait_s(WALK_S - 3.0)
            d1 = dout()
        end
        check(lt ~= nil and d0 ~= nil and d1 ~= nil and d1 < d0 - 1.0 and M.last_toast == "Customer thrown out",
            "6 Delights: thrown out by the pad's Y (" .. (lt and (hexh(lt.h) .. ", the wave-off " .. (lt.wave and ("played, read playing "
                .. tostring(M.last_wave and M.last_wave.playing)) or "NOT played")) or "no press reached it")
            .. ", " .. tries .. " slot(s), faced again " .. refaces .. " time(s)"
            .. "); the walk-out " .. f1(d0) .. " -> " .. f1(d1) .. " m from the way out in " .. f0(WALK_S) .. " s; the notice " .. tostring(M.last_toast))
        if lt ~= nil and M.clock < DEL_Y_TO - 5.0 then -- 0.4.12c: the pad's later bursts at the spot (run 1190: Y there reached nothing), not by the tables
            go(pl.spot, "back to Delights' spot while the pad's later Y bursts go on")
        end
    end

    local function delights()
        local pl = P.PLACES.delights
        delights_in(pl)
        if M.clock < DEL_Y_TO then -- 0.4.12c: on EVERY way out of Delights (run 1190: an early FAIL 3 let the Tavern start in the Y window)
            say("Delights over at " .. f0(M.clock) .. " s: waiting until " .. f0(DEL_Y_TO) .. " s, the end of the pad's Y bursts at Delights, before the Tavern")
            wait_s(DEL_Y_TO - M.clock)
        end
        clock_back()
    end

    -- 7-13 JACOB'S TAVERN
    local function tavern()
        local pl = P.PLACES.jacobs_tavern
        local rd = go(ENTRANCE, "the Tavern's entrance (Property's door place)")
        if rd == nil or rd.fell then
            say("the entrance " .. (rd == nil and "not reached" or "FELL") .. ": the bar spot instead")
            rd = go(pl.spot, "the Tavern's bar spot")
        end
        local on = rd ~= nil and not rd.fell and wait_for(5, function() return M.cover_on() == "jacobs_tavern" end) ~= nil
        check(on, "7 the Tavern: the cover on at the entrance")
        mark("tavern_cover")
        local rs = go(pl.stand or pl.safe, "the office stand by the game's safe")
        if M.clock < TAV_FACE_AT then -- 0.4.12b: no pad camera nudge after the facing
            wait_s(TAV_FACE_AT - M.clock)
        end
        face(SAFE_PT, "facing the game's safe")
        local sf0 = safes()
        say("the game's safe before the first Y: " .. safes_words(sf0))
        local up = wait_for(5, function() return M.prompt ~= nil and M.prompt.mode == "safe" end)
        check(rs ~= nil and not rs.fell and up ~= nil, "8 the Tavern: \"Open the safe\" up at the game's safe (the module's prompt, in view)")
        mark("tavern_prompt")
        local p0 = M.stats.presses
        local opened = wait_for(math.max(1, TAV_Y_TO - M.clock), function()
            return M.list ~= nil and M.last_press ~= nil and M.last_press.how == "Y"
        end)
        check(opened ~= nil and M.last_kneel ~= nil and M.last_kneel.ok, "9 the Tavern: the list opened by the pad's Y (presses " .. (M.stats.presses - p0)
            .. "), the kneel " .. tostring(M.last_kneel and M.last_kneel.ok))
        if opened == nil then
            return
        end
        local me1 = M.me and { x = M.me.x, y = M.me.y } or nil -- 0.4.12b: where he was as the list opened
        local t_open = M.clock
        -- 0.4.12d (16): his animation state and heading at a moment of the list
        local function anim_state(word)
            local me = M.me
            local held = M.kneel_held()
            local out = { playing = held, off = nil }
            if me == nil or me.p == nil then
                say("crouch at " .. word .. ": the player not read")
                return out
            end
            local okf, fx, fy = M.pc(me.p, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3")
            local dx, dy = SAFE_PT.x - me.x, SAFE_PT.y - me.y
            local dl, fl = math.sqrt(dx * dx + dy * dy), (okf and R.finite(fx) and R.finite(fy)) and math.sqrt(fx * fx + fy * fy) or 0
            if dl > 0.1 and fl > 0.1 then
                out.off = math.deg(math.acos(math.clamp((dx * fx + dy * fy) / (dl * fl), -1, 1)))
            end
            say("crouch at " .. word .. ": the module " .. (held and "HOLDS the crouch" or "does not hold a crouch") .. " (no read of the pose: the frames"
                .. " decide), facing the safe " .. (out.off and (f0(out.off) .. " deg off") or "?") .. ", the list " .. (M.list ~= nil and "open" or "closed"))
            return out
        end
        local A = {}
        wait_s(math.max(0, t_open + 1.0 - M.clock))
        A[1] = anim_state("the list +1 s")
        mark("tavern_list", 4.0)
        local rows = M.rows_of("jacobs_tavern")
        local dep, wd, cl = R.row("deposit", 1000, rows), R.row("withdraw", 1000, rows), R.row("close", nil, rows)
        local function total()
            local b = M.balance()
            return b and b.total or nil
        end
        local function pick(row)
            M.list_event("picked", row)
            wait_for(20, function() return M.op == nil end)
            wait_s(0.5)
        end
        local e0 = M.ledger.jacobs_tavern
        local s0, w0 = e0 and e0.s or nil, total()
        pick(dep)
        local e1 = M.ledger.jacobs_tavern
        local w1 = total()
        check(s0 ~= nil and e1 ~= nil and e1.s == s0 + 1000 and w0 ~= nil and w1 ~= nil and math.abs(w0 - w1 - 1000) < 0.5,
            "10 the Tavern: Deposit $1,000: the stash " .. money(s0) .. " -> " .. money(e1 and e1.s) .. ", the wallet " .. money(w0) .. " -> " .. money(w1))
        pick(wd)
        local e2 = M.ledger.jacobs_tavern
        local w2 = total()
        check(e2 ~= nil and e2.s == s0 and w2 ~= nil and math.abs(w2 - w1 - 1000) < 0.5 and M.last_toast == "Safe: $1,000 taken",
            "11 the Tavern: Withdraw $1,000: the stash back to " .. money(e2 and e2.s) .. ", the wallet " .. money(w1) .. " -> " .. money(w2)
            .. ", the notice " .. tostring(M.last_toast))
        wait_s(math.max(0, t_open + 5.0 - M.clock))
        A[2] = anim_state("the list +5 s")
        mark("tavern_moved", 4.0)
        wait_s(math.max(0, t_open + 10.0 - M.clock))
        A[3] = anim_state("the list +10 s")
        mark("tavern_list_10s")
        if M.clock < TAV_Y_TO then -- the pad's second Y at the safe lands while the list is open, never on a closed one
            say("the list stays open until " .. f0(TAV_Y_TO) .. " s (the pad's last Y at the safe)")
            wait_s(TAV_Y_TO - M.clock)
        end
        pick(cl)
        check(M.list == nil, "12 the Tavern: the list closed")
        local me2 = M.me and { x = M.me.x, y = M.me.y } or nil
        local t_close = M.clock
        wait_s(math.max(0, t_close + 2.0 - M.clock))
        A[4] = anim_state("2 s after the close")
        mark("tavern_closed")
        local face_ok = true
        for _, a in ipairs(A) do
            face_ok = face_ok and a.off ~= nil and a.off <= 30
        end
        check(A[1].playing and A[2].playing and A[3].playing and not A[4].playing and face_ok, "16 the Tavern: the crouch held while the list was open (+1, +5, +10 s: "
            .. tostring(A[1].playing) .. ", " .. tostring(A[2].playing) .. ", " .. tostring(A[3].playing) .. "), off after the close (+2 s held: "
            .. tostring(A[4].playing) .. "), facing the safe (" .. (face_ok and "within 30 deg" or "NOT always") .. "); the frames decide the pose")
        local sf1 = safes()
        local moved = (me1 and me2) and F.flat(me1, me2) or nil
        local same = sf0 ~= nil and sf1 ~= nil and sf0.n == sf1.n and sf1.looted <= sf0.looted
        if same then
            for i, a in ipairs(sf0.at) do
                local b = sf1.at[i]
                if b == nil or F.dist3(a, b) > 0.2 then
                    same = false
                end
            end
        end
        check(moved ~= nil and moved <= MOVED_M and same, "15 the Tavern: no sign a Y reached the game's BREAK OPEN: the player moved " .. f1(moved)
            .. " m while the list was open; the game's safe before the first Y " .. safes_words(sf0) .. ", after the close " .. safes_words(sf1)
            .. (same and "" or " (CHANGED)"))
        local far = P.PLACES.delights.out
        go(far, "out, far from the Tavern (Delights' way out)")
        check(wait_for(5, function() return M.cover_on() == nil end) ~= nil, "13 the Tavern: the cover off once he left")
    end

    -- 14 A PLACE NOT OWNED
    local function not_owned()
        local id = nil
        for _, k in ipairs({ "shore_club", "capri_cc", "lolas_cantina" }) do
            if id == nil and M.owned[k] == nil and P.PLACES[k] ~= nil and P.PLACES[k].spot ~= nil then
                id = k
            end
        end
        if id == nil then
            check(false, "14 no place not owned among Shore Club, Capri, Lola's Cantina")
            return
        end
        local pl = P.PLACES[id]
        local rd = go(pl.spot, pl.name .. "'s spot (not owned)")
        local covered, prompted = false, false
        local t0 = M.clock
        mark("notowned")
        while M.clock - t0 < STAY_S do
            covered = covered or M.cover_on() ~= nil
            prompted = prompted or M.look_up()
            vise.wait(100)
        end
        check(rd ~= nil and not covered and not prompted, "14 " .. pl.name .. " (not owned): " .. f0(STAY_S) .. " s inside: the cover "
            .. (covered and "ON (wrong)" or "off") .. ", the throw-out prompt " .. (prompted and "UP (wrong)" or "none"))
    end

    local function run()
        local n = 0
        while M.selftest == nil and n < 3000 do
            n += 1
            vise.wait(100)
        end
        local x, y, z = F.position(VL)
        S.start = x and { x = x, y = y, z = z } or nil
        local sl = {}
        for _, s0 in ipairs(SLOTS) do
            sl[#sl + 1] = f0(s0)
        end
        say("START at " .. f0(M.clock) .. " s (module clock); Business " .. M.version .. ", throw-out form " .. tostring(M.look_form) .. "; start "
            .. (x and xyz(x, y, z) or "?") .. "; the pad's Y bursts at Delights at " .. table.concat(sl, ", ") .. " s (" .. f0(BURST_S)
            .. " s each), the Tavern from " .. f0(DEL_Y_TO) .. " s, its safe faced at " .. f0(TAV_FACE_AT) .. " s, its Y until " .. f0(TAV_Y_TO) .. " s")
        if not own() then
            return
        end
        delights()
        tavern()
        not_owned()
    end

    local launched = false
    vise.on_tick(function(_dt)
        if launched then
            return
        end
        launched = true
        local ok, err = pcall(run)
        if not ok then
            check(false, "the check stopped: " .. tostring(err))
        end
        pcall(clock_back)
        if M.list ~= nil then
            pcall(M.close_safe, "the check's end")
        end
        for _, id in ipairs(S.added) do
            local okr = VL.own.remove(NS_OWNED, id)
            say("the end: " .. id .. " taken out of the store copy: " .. M.okt(okr))
        end
        M.own_dirty = true
        hold(false)
        if S.start ~= nil and M.away == nil and M.stop == nil then
            local okt2, why = M.tp(S.start.x, S.start.y, S.start.z)
            say("back to the start: " .. (okt2 and why or ("failed: " .. tostring(why))))
        end
        M.log("check END pass=" .. T.pass .. " fail=" .. T.fail)
        for _, l in ipairs(T.lines) do
            M.log("check END FAIL " .. l)
        end
    end)
end
