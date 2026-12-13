-- Vice Life business peds (scripts\lib\vicelife\biz_peds.luau), 2026-12-11: the peds in an owned place, from
-- Bar 0.3.3, for every kind with throw_out / close (lib\vicelife\biz_kinds.luau). An installer, called once at
-- load after lib\vicelife\biz_base.luau: require("vicelife/biz_peds")(M, VL, R, P, K). Sets M.nearby,
-- M.read_ped, M.peds_near (0.4.12), M.customers, M.forget, M.send_out, M.near_place, M.watch_sent,
-- M.sweep, M.close_tick, M.set_business, M.ped_tick, M.release_all.
--   * Throw out (0.4.12: WHO is lib\vicelife\biz_look.luau's pick; 0.4.11 took the customer within 3 m in front of
--     him here): a customer (R.customer: inside, not a player, alive, its group read and not the place's staff, a
--     cop, the player's group or his own group) sent out (M.send_out) gets CLEAR_PED_TASKS,
--     SET_BLOCKING_OF_NON_TEMPORARY_EVENTS, SET_PED_KEEP_TASK, TASK_GO_TO_COORD_ANY_MEANS to the place's
--     outside point, outside TASK_WANDER_STANDARD. Remembered 10 minutes (back inside: out again; still
--     inside 45 s after: the walk again, 3 at most), watched only while the owner is in that place or within
--     30 m of it; forgotten = the two flags back to false if the ped exists, wherever the owner is.
--   * Closed for business: every customer inside goes out; while closed, every 2 s near the place, customers
--     inside go out too. "Open for business" lets go of the peds sent out while closed.
-- Every call on a ped: DOES_ENTITY_EXIST right before it, in the same tick (M.pc).
-- 0.4.1: never a customer either: the other protagonist (by its model), a script ped (its population type,
-- R.SCRIPT_POP: story people, the player's companions) or a law group (R.NEVER). One budget of PED_BUDGET
-- peds a tick for the scan, the sweep and the watch together (each read or handled ped counts one); what is
-- left over runs in the next ticks. Before the wander a remembered ped is read again (it exists, is a ped,
-- not a player, not excluded), else forgotten. M.release_all: every remembered ped's two flags back (unload,
-- Business switched off; not after a stop: the STOP RULE makes no game call then).
-- 0.4.2 (review N1-N3, N6): more peds near than the budget: one pass of the sweep may take several ticks (the
-- peds read in it are not read again until it ends), the watch keeps WATCH_KEEP of a tick's budget, each look
-- of the scan goes on where the last one stopped (its target read first), the watch counts only the peds it
-- works on, and a close the budget did not finish goes on in the next ticks; its toast then counts it all.
-- 0.4.5: the scan notes when it last read each ped (M.pk[h].scan_t) for the real test's "why not" lines.

local ZERO16 = string.rep("\0", 16)
local MAX_PEDS = 32
local GO_LATE = 45.0
local GO_TRIES = 3
local MAX_SENT = 64
local MAX_PK = 256
local PED_BUDGET = 16 -- 0.4.1: peds read or handled a tick, the scan, the sweep and the watch together (one
-- ped read and sent out costs about 450 of VISE's 20,000 safepoints a resume, harness V32)
local WATCH_KEEP = 4 -- 0.4.2 (N1): the sweep leaves this much of a tick's budget to the watch (peds remembered)
local PASS_S = 10.0 -- 0.4.2 (N1): a sweep pass not finished in this long starts again
local PEDS_READ = 64 -- 0.4.12: items of a ped scan read in its fill's tick

return function(M, VL, R, P, K)
    local log, once = M.log, M.once
    local fin, f0, xyz, hexh, okt = R.finite, M.f0, M.xyz, M.hexh, M.okt
    local pc, num, exists = M.pc, M.num, M.exists
    M.pk, M.n_pk = {}, 0 -- handle -> { ok = a ped, not a player; rel; lead }
    M.n_sent, M.watch_round, M.ped_left = 0, 0, PED_BUDGET

    -- 0.4.12 (job 30; runs 1184-1185): THE PEDS NEAR a point by a ped scan: ENTITY::_GET_ENTITIES_NEAR_POINT with
    -- entity type 1 (the scan's own table at 0x06536C30 maps 1, 2, 3 to 0x1, 0x10, 0x2; type 1 read 34-49 peds at
    -- Delights where GET_PED_NEARBY_PEDS's array holds 16), its items read in the fill's tick (at most PEDS_READ), the
    -- set destroyed; with nearby, the nearby read's added (a handle twice only once). No game call on the peds here (the
    -- module's ped budget is read_ped's): the same ped from the two reads may come twice under two handles, so a caller
    -- that must count each once merges by place (biz_cover does, to 0.3 m). The handles (peds or not: read_ped tells),
    -- or nil when the scan could not be made.
    function M.peds_near(at, r, nearby)
        local okc, set = M.call("ITEMSETS::CREATE_ITEMSET", "b->u64", true)
        if not okc or type(set) ~= "string" or string.match(set :: string, "^0[xX]0*$") ~= nil then
            return nil
        end
        local hs = {}
        if M.call("ITEMSETS::_CLEAR_ITEMSET", "u64->", set) then
            local okn = M.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", at.x, at.y, at.z, r, set, 1)
            local oks, n = M.call("ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
            if okn and oks and fin(n) then
                for i = 0, math.min(n, PEDS_READ) - 1 do
                    local oki, item = M.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, set)
                    if oki and type(item) == "string" and string.match(item :: string, "^0[xX]0*$") == nil then
                        local oke, h = M.call("MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
                        if oke and vise.native.handle_valid(h) then
                            hs[#hs + 1] = h
                        end
                    end
                end
            end
        end
        local okv, valid = M.call("ITEMSETS::IS_ITEMSET_VALID", "u64->b", set)
        if okv and valid == true then
            M.call("ITEMSETS::DESTROY_ITEMSET", "u64->", set)
        end
        if nearby then
            for _, h in ipairs(M.nearby() or {}) do
                hs[#hs + 1] = h
            end
        end
        local out, seen = {}, {}
        for _, h in ipairs(hs) do
            if not seen[h] then
                seen[h] = true
                out[#out + 1] = h
            end
        end
        return out
    end

    -- Called at the start of every module tick: the budget is full again.
    function M.ped_tick()
        M.ped_left = PED_BUDGET
    end

    -- What does not change for a handle: { ok = a ped, not a player; rel = its group (u32); lead = one of
    -- the two leads by its model }, or nil when not read.
    local function ped_kind(h)
        local oka, isped = pc(h, "ENTITY::IS_ENTITY_A_PED", "h->b")
        local okb, isplayer = pc(h, "PED::IS_PED_A_PLAYER", "h->b")
        if not oka or not okb then
            return nil
        end
        local k = { ok = isped == true and isplayer == false }
        if k.ok then
            k.rel = R.u32(num(pc(h, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32")))
            local okm, model = pc(h, "ENTITY::GET_ENTITY_MODEL", "h->u64")
            local key = okm and R.model_key(model) or nil
            k.lead = key ~= nil and R.LEADS[key] ~= nil
        end
        return k
    end

    -- Its population type now (a script may take an ambient ped over), as R.excluded's x.
    local function ped_x(h, k)
        return { pop = num(pc(h, "ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32")), lead = k.lead }
    end

    -- GET_PED_NEARBY_PEDS writes a pointer to a managed array into the buffer's first cell: count at +0x10,
    -- 16-byte handles from +0x28 (run 1136: count 16, every handle existed). nil when it cannot be read.
    function M.nearby()
        local me = M.me
        if me == nil then
            return nil
        end
        local b = buffer.create(64)
        local ok = pc(me.p, "PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", b, -1) -- the player's handle is up to 0.5 s old
        if not ok then
            return nil
        end
        local hi, lo = buffer.readu32(b, 4), buffer.readu32(b, 0)
        local addr = hi * 4294967296 + lo
        if addr < 65536 then
            once("array0", "the nearby-peds array pointer reads 0x" .. string.format("%08X%08X", hi, lo) .. ": no peds this time")
            return {}
        end
        local okh, hdr = pcall(vise.memory.read, addr, 0x28)
        if not okh or hdr == nil or buffer.readu32(hdr, 0x14) ~= 0 or buffer.readu32(hdr, 0x10) > 512 then
            once("array", "the nearby-peds array is not readable: no throw-out prompt while it is not")
            return nil
        end
        local n = math.min(buffer.readu32(hdr, 0x10), MAX_PEDS)
        if n == 0 then
            return {}
        end
        local okb, body = pcall(vise.memory.read, addr + 0x28, n * 16)
        if not okb or body == nil then
            return nil
        end
        local out = {}
        for i = 0, n - 1 do
            out[#out + 1] = buffer.readstring(body, i * 16, 16)
        end
        return out
    end

    -- One ped: nil, or { h, x, y, z, ie, rk, rel, customer, who, pop, lead } (0.4.12b: its population type and
    -- whether it is one of the leads, for the cover's calm). maxd: only within this (flat) of the owner.
    function M.read_ped(h, place, maxd)
        local me = M.me
        if me == nil or h == me.p or not vise.native.handle_valid(h) then
            return nil
        end
        M.ped_left -= 1
        local okc, x, y, z = pc(h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
        if not okc or not fin(x) or not fin(y) or not fin(z) then
            return nil
        end
        if maxd ~= nil and ((x - me.x) ^ 2 + (y - me.y) ^ 2 > maxd * maxd or math.abs(z - me.z) > R.FACE_DZ) then
            return nil
        end
        local k = M.pk[h]
        if k == nil then
            k = ped_kind(h)
            if k == nil then
                return nil
            end
            if M.n_pk >= MAX_PK then
                M.pk, M.n_pk = {}, 0
            end
            M.pk[h] = k
            M.n_pk += 1
        end
        if not k.ok then
            return nil
        end
        local okd, dead = pc(h, "PED::IS_PED_DEAD_OR_DYING", "h,b->b", true)
        if not okd or dead ~= false then
            return nil
        end
        local ie = num(pc(h, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32"))
        local rk = num(pc(h, "INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32"))
        local px = ped_x(h, k)
        local cu, who = R.customer(place, ie, rk, k.rel, M.my_rel, px)
        return { h = h, x = x, y = y, z = z, ie = ie, rk = rk, rel = k.rel, customer = cu, who = who, pop = px.pop, lead = px.lead }
    end

    -- (0.4.12: M.scan, the customer in front of the owner, is gone: the throw-out is lib\vicelife\biz_look.luau's.)

    -- Every customer inside the place the owner is in (the real test picks one); nil when not readable.
    function M.customers()
        if M.inside == nil then
            return nil
        end
        local hs = M.nearby()
        if hs == nil then
            return nil
        end
        local out = {}
        for _, h in ipairs(hs) do
            local r = M.read_ped(h, P.PLACES[M.inside], nil)
            if r ~= nil and r.customer and M.sent[h] == nil then
                out[#out + 1] = r
            end
        end
        return out
    end

    -- Forget a remembered ped: its two flags back to false first if it still exists, wherever the owner is
    -- (gone = known not to exist). After a stop no game call is made (M.call refuses), so they stay.
    function M.forget(h, why, gone)
        if M.sent[h] == nil then
            return
        end
        M.sent[h] = nil
        M.n_sent -= 1
        if not gone and exists(h) then
            local ok1 = pc(h, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", false)
            local ok2 = pc(h, "PED::SET_PED_KEEP_TASK", "h,b->", false)
            why = why .. "; flags back: block=" .. okt(ok1) .. " keep=" .. okt(ok2)
        end
        log("ped " .. hexh(h) .. " forgotten: " .. why)
    end

    -- closed: sent out at closing or while closed ("Open for business" lets these go).
    function M.send_out(h, id, why, closed)
        local o = P.PLACES[id].out
        local ok1 = pc(h, "TASK::CLEAR_PED_TASKS", "h,b,b->", false, false)
        local ok2 = pc(h, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", true)
        local ok3 = pc(h, "PED::SET_PED_KEEP_TASK", "h,b->", true)
        local ok4 = pc(h, "TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,u64,u32,f32->", o.x, o.y, o.z, 1.0, ZERO16, 0, 0, -1.0)
        local s = M.sent[h]
        if s == nil then
            if M.n_sent >= MAX_SENT then -- 0.4.1: the list is walked only when it is full
                local oldest, oldest_t = nil, math.huge
                for k, v in pairs(M.sent) do
                    if v.t < oldest_t then
                        oldest, oldest_t = k, v.t
                    end
                end
                if oldest ~= nil then
                    M.forget(oldest, "the list is full")
                end
            end
            s = { t = M.clock, place = id, tries = 0, closed = closed }
            M.sent[h] = s
            M.n_sent += 1
        end
        s.state = "going"
        s.t_go = M.clock
        s.tries += 1
        log("sent out (" .. why .. "): ped " .. hexh(h) .. " to " .. xyz(o.x, o.y, o.z) .. " clear=" .. okt(ok1) .. " block=" .. okt(ok2)
            .. " keep=" .. okt(ok3) .. " go=" .. okt(ok4) .. " try " .. s.tries)
        return ok4
    end

    -- The owned place the owner is inside or within R.SWEEP_R of (closed_only: a closed one), or nil.
    function M.near_place(closed_only)
        local me = M.me
        if me == nil then
            return nil
        end
        for _, id in ipairs(M.ids) do
            local e = M.ledger[id]
            if M.owned[id] ~= nil and (not closed_only or (e ~= nil and e.c == true)) then
                local sp = P.PLACES[id].spot
                if M.inside == id or (me.x - sp.x) ^ 2 + (me.y - sp.y) ^ 2 <= R.SWEEP_R * R.SWEEP_R then
                    return id
                end
            end
        end
        return nil
    end

    -- A sent-out ped sent again (late, came back) only while it is still a customer inside; else let go.
    local function resend(h, s, why)
        local r = M.read_ped(h, P.PLACES[s.place], nil)
        if r ~= nil and r.customer then
            M.send_out(h, s.place, why)
        else
            M.forget(h, "not a customer inside any more (" .. (r and r.who or "not readable") .. ")")
        end
    end

    -- 0.4.1: may a remembered ped (outside now) still be given a task? Read again: it exists, is a ped, not a
    -- player (a handle can be another entity's by now), not excluded at its place. true, or false and why.
    local function may_task(h, place)
        local k = ped_kind(h)
        if k == nil then
            return false, "not readable"
        end
        if not k.ok then
            return false, "not a ped, or a player"
        end
        local w = R.excluded(place, k.rel, M.my_rel, ped_x(h, k))
        if w ~= nil then
            return false, w
        end
        return true
    end

    -- Every second: the thrown-out peds of the place the owner is in or near (outside: wander; back inside
    -- within 10 minutes: out again). Peds of a place he is not near: left alone until their 10 minutes end.
    -- 0.4.1: each counts one of the tick's ped budget; true = some are left for the next tick (this round).
    -- 0.4.2 (N6): only the peds it works on count (near, or forgotten now); the others cost no game call.
    function M.watch_sent(near)
        local hs = {}
        for h, s in pairs(M.sent) do
            if s.round ~= M.watch_round then
                hs[#hs + 1] = h
            end
        end
        for _, h in ipairs(hs) do
            local s = M.sent[h]
            if s ~= nil and M.stop == nil then
                local here = s.place == near
                local old = not R.remembered(M.sent, h, M.clock)
                if old or here then
                    if M.ped_left <= 0 then
                        return true
                    end
                    M.ped_left -= 1
                end
                s.round = M.watch_round
                if old then
                    M.forget(h, "10 minutes passed")
                elseif not here then -- nothing until the owner is near again
                    continue
                elseif not exists(h) then
                    M.forget(h, "gone (no longer exists)", true)
                else
                    local ie = num(pc(h, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32"))
                    local rk = num(pc(h, "INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32"))
                    local place = P.PLACES[s.place]
                    local mt, why = true, nil
                    if ie == 0 and s.state ~= "out" then
                        mt, why = may_task(h, place)
                    end
                    if not mt then
                        M.forget(h, "outside, but not ours to move any more (" .. tostring(why) .. ")")
                    elseif ie == 0 and s.state ~= "out" then
                        local okw = pc(h, "TASK::TASK_WANDER_STANDARD", "h,f32,i32->", 40000.0, 0)
                        log("ped " .. hexh(h) .. " is outside " .. f0(M.clock - s.t_go) .. " s after it was sent: wander " .. okt(okw))
                        s.state = "out"
                        s.t_out = M.clock
                        M.stats.wander += 1
                    elseif s.state == "going" and M.clock - s.t_go > GO_LATE then
                        if s.tries < GO_TRIES then
                            log("ped " .. hexh(h) .. " is still inside " .. f0(GO_LATE) .. " s after it was sent: the walk again")
                            resend(h, s, "late")
                        else
                            s.state = "stuck"
                            log("ped " .. hexh(h) .. " is still inside after " .. s.tries .. " walks: left alone (remembered)")
                        end
                    elseif s.state == "out" and ie == place.iid and rk ~= nil and rk ~= 0 then
                        M.stats.resent += 1
                        s.tries = 0
                        log("ped " .. hexh(h) .. " came back inside " .. f0(M.clock - s.t) .. " s after the throw-out: out again")
                        resend(h, s, "came back")
                    end
                end
            end
        end
        M.watch_round += 1
        return false
    end

    -- Every customer inside place id that is not already sent goes out (the throw-out sequence). Returns how
    -- many, or nil when the peds are not readable; and true when the tick's ped budget left some (0.4.1).
    -- 0.4.2 (N1): a pass (M.pass) goes on in the next call where this one stopped: the peds read in it are
    -- not read again until it ends; while peds are remembered the watch keeps WATCH_KEEP of the budget.
    function M.sweep(id, why)
        local hs = M.nearby()
        if hs == nil then
            return nil
        end
        local place = P.PLACES[id]
        local pass = M.pass
        if pass == nil or pass.id ~= id or M.clock - pass.t > PASS_S then
            pass = { id = id, t = M.clock, seen = {} }
            M.pass = pass
        end
        local n = 0
        for _, h in ipairs(hs) do
            if M.stop ~= nil then
                break
            end
            if M.sent[h] == nil and not pass.seen[h] then
                if M.ped_left <= (M.n_sent > 0 and WATCH_KEEP or 0) then
                    return n, true
                end
                pass.seen[h] = true
                local r = M.read_ped(h, place, nil)
                if r ~= nil and r.customer then
                    M.send_out(h, id, why, true)
                    n += 1
                end
            end
        end
        M.pass = nil
        return n, false
    end

    -- 0.4.2 (N3): a close the tick's budget did not finish goes on (the module's sweep, from the next tick);
    -- each part adds to its count, and when it is done one toast says how many went out in all.
    function M.close_tick(id, n, more)
        local lc = M.last_close
        if lc == nil or lc.done or lc.id ~= id or n == nil then
            return
        end
        lc.sent += n
        lc.ticks += 1
        if not more then
            lc.done, lc.t_done = true, M.clock
            log("closing " .. P.PLACES[id].name .. ": done in " .. lc.ticks .. " ticks, " .. lc.sent .. " customers sent out in all")
            M.toast("Closed for business: " .. lc.sent .. " sent out", 5)
        end
    end

    -- 0.4.1: every remembered ped let go (its two flags back if it exists); none after a stop (no game call).
    function M.release_all(why)
        if M.stop ~= nil then
            if M.n_sent > 0 then
                log(M.n_sent .. " remembered peds keep their two flags: no game call after a stop")
            end
            return 0
        end
        local hs = {}
        for h in pairs(M.sent) do
            hs[#hs + 1] = h
        end
        for _, h in ipairs(hs) do
            M.forget(h, why)
        end
        if #hs > 0 then
            log(#hs .. " remembered peds let go (" .. why .. ")")
        end
        return #hs
    end

    -- Close or open place id for business; returns the toast's first words.
    function M.set_business(id, open)
        M.clock_tick() -- the days so far are settled in the state they ended in
        local e = M.ledger[id]
        local name = P.PLACES[id].name
        if e == nil then
            log("business: no ledger for " .. id)
            return "That is not possible right now"
        end
        if open then
            e.c = nil
            M.stats.openings += 1
            log(name .. " OPEN for business (day " .. f0(e.d) .. "): income from the next day that ends open")
            M.save(id, "open for business")
            local hs = {}
            for h, st in pairs(M.sent) do
                if st.closed and st.place == id then
                    hs[#hs + 1] = h
                end
            end
            for _, h in ipairs(hs) do
                M.forget(h, "open for business")
            end
            log("open for business: " .. #hs .. " peds sent out while closed are let go; single throw-outs stay remembered")
            return "Open for business"
        end
        e.c = true
        M.stats.closings += 1
        log(name .. " CLOSED for business (day " .. f0(e.d) .. "): no income, every customer inside goes out")
        M.save(id, "closed for business")
        M.pass = nil -- a pass of its own
        local n, more = M.sweep(id, "closing")
        M.last_close = { id = id, sent = n or 0, t = M.clock, ticks = 1, done = n ~= nil and not more }
        if n == nil then
            log("closing " .. name .. ": the peds were not readable: the 2 s sweep goes on")
            return "Closed for business"
        end
        M.stats.swept += n
        if more then -- 0.4.2 (N3): the rest in the next ticks (M.close_tick), its toast then
            M.sweep_now = true
            log("closing " .. name .. ": " .. n .. " customers sent out so far; the tick's ped budget is used: the rest from the next tick")
            return "Closed for business: sending customers out"
        end
        M.last_close.t_done = M.clock
        log("closing " .. name .. ": " .. n .. " customers sent out")
        return "Closed for business: " .. n .. " sent out"
    end
end
