-- Vice Life Business 0.4.13b, the IN-GAME CHECK OF THE PAYMENT OUTCOMES (scripts\lib\vicelife\pay_check.luau), job 36,
-- 2026-12-12. A TEST PART ONLY: loaded by scripts\vicelife_business.luau when lib\vicelife\biz_config.luau says
-- PAY_CHECK = true (REAL_TEST, SURVEY, CHECK off). ONE window with wallet 1.1.5 and copies of the save and the store; no
-- pad press needed (the safe's list is opened by the check). Lines "vicelife: biz pcheck PASS|FAIL <n> ..."; END line
-- "pcheck END pass=N fail=M".
--   1 the wallet's table: VL.wallet_outcome(nil, 1) answers (a request without a session is unknown_for_good): the
--     table's session and its journal bits (0: on).
--   2 the Tavern owned (written to the store copy when missing, taken out at the end), the owner at its office stand.
--     Job 37 (run 1195): then its ledger and the game day waited for, up to 90 s (a place owned this session gets its
--     ledger from the module's day read, every 5 s): one more PASS line (with 7b: pass=11 in all).
--   3-4 a deposit of $1,000 through the safe's list: its record carries r and sid (the table's session) while it is out;
--     the stash and the wallet move; the table then says "applied" for (sid, r).
--   5-6 a withdraw of $1,000 back: the same; the money as before the check.
--   7 (review N-a) a record with no request id written as if before a restart (its wallet clock far above the wallet's):
--     cleared as never sent, nothing moved. 7b (job 38, NOTE-1): one stamped with another session (sid 1, its wallet
--     clock 0, so the clock rule cannot tell): cleared as never sent too.
--   8 unknown_for_good, forced SAFELY: a $1 deposit record naming a session the wallet never had (sid 1): the table says
--     unknown_for_good; with UNKNOWN_RULE "ask" the F4 rows show it with its two buttons (their lines in the log); the
--     check presses "It was not paid" (M.pay_choose): settled, nothing moved, the rows go.
-- Then the store copy as it was (the ownership written here removed), Property let go, back to the start. Job 38: after
-- the END line the event "vicelife_property:paycheck": Property's own part (lib\vicelife\property_paycheck.luau, its
-- lines "property paycheck ..."; its END line comes last: the window's done pattern).

local F = require("vicelife/kit")

local NS_PEND, NS_OWNED, ID = "biz_pending", "property", "jacobs_tavern"
local LEDGER_WAIT = 90 -- job 37: s for the Tavern's ledger and the game day before the list

return function(M, VL, R, P, K, _arg)
    local f0, xyz, money = M.f0, M.xyz, R.money
    local T = F.counter()
    local S = { added = false, start = nil }

    local function say(t) M.log("pcheck " .. t) end
    local function check(ok, what)
        T.check(ok, what)
        M.log("pcheck " .. (ok and "PASS " or "FAIL ") .. what)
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
            vise.wait(0)
        end
        return nil
    end
    local function total()
        local b = M.balance()
        return b and b.total or nil
    end

    -- A safe move through the list, its record watched every tick while it is out: { r, sid } as the core wrote them.
    local function move(row, what)
        local seen = { r = nil, sid = nil }
        M.list_event("picked", row)
        wait_for(20, function()
            local v = VL.own.get(NS_PEND, ID)
            if type(v) == "table" and R.finite(v.r) and v.r > 0 then
                seen.r, seen.sid = v.r, v.sid
            end
            return M.op == nil and seen.r ~= nil
        end)
        wait_for(20, function() return M.op == nil end)
        wait_s(0.5)
        say(what .. ": its record carried request " .. tostring(seen.r) .. ", session " .. tostring(seen.sid))
        return seen
    end

    local function lookup(seen, want)
        return wait_for(10, function()
            local v = VL.wallet_outcome(seen.sid, seen.r)
            return type(v) == "table" and v.outcome == want and v or nil
        end)
    end

    local function run()
        local n = 0
        while M.selftest == nil and n < 3000 do
            n += 1
            vise.wait(100)
        end
        local x, y, z = F.position(VL)
        S.start = x and { x = x, y = y, z = z } or nil
        say("START at " .. f0(M.clock) .. " s; Business " .. M.version .. "; start " .. (x and xyz(x, y, z) or "?"))
        -- 1
        local v1, c1 = VL.wallet_outcome(nil, 1)
        local session = type(v1) == "table" and v1.session or nil
        check(type(v1) == "table" and v1.outcome == "unknown_for_good" and R.finite(session) and session > 0,
            "1 the wallet's table: " .. (type(v1) == "table" and ("session " .. tostring(v1.session) .. ", journal bits " .. tostring(v1.journal))
                or ("none (" .. tostring(c1) .. ")")))
        -- 2
        local v, code = VL.own.get(NS_OWNED, ID)
        if v == nil and code == nil then
            S.added = VL.own.set(NS_OWNED, ID, { p = P.PLACES[ID].price, biz_test = true }) == true
        end
        M.own_dirty = true
        pcall(vise.events.emit, "vicelife_property:test_hold", { id = ID, on = true })
        wait_for(15, function() return M.owned[ID] ~= nil and M.ledger_loaded end)
        local stand = P.PLACES[ID].stand or P.PLACES[ID].safe
        local okt, why = M.tp(stand.x, stand.y, stand.z)
        F.ground_wait(VL, wait_s, function() return M.clock end, 3.0, 0.5, 0.15)
        wait_s(0.6)
        local inside = wait_for(5, function() return M.inside == ID end) ~= nil
        if not check(M.owned[ID] ~= nil and okt and inside, "2 the Tavern owned (written here: " .. tostring(S.added) .. "), the owner at its office stand ("
            .. tostring(why) .. ")") then
            return
        end
        -- job 37 (run 1195): a place owned this session gets its ledger from the module's day read (every 5 s, the
        -- first one 5 s after the ledger load): the ledger and the game day waited for before the list (LEDGER_WAIT s)
        local t_w = M.clock
        local function state()
            return "ledger " .. (M.ledger[ID] ~= nil and "there" or "not yet") .. ", game day " .. tostring(M.day) .. ", ledger loaded "
                .. tostring(M.ledger_loaded) .. ", away " .. tostring(M.away)
        end
        say("waiting for the Tavern's ledger and the game day (the day read comes every 5 s): " .. state())
        local next_say = M.clock + 10
        local ready = wait_for(LEDGER_WAIT, function()
            if M.clock >= next_say then
                next_say = M.clock + 10
                say("still waiting for the ledger (" .. f0(M.clock - t_w) .. " s): " .. state())
            end
            return M.ledger[ID] ~= nil and M.day ~= nil
        end)
        if not check(ready ~= nil, "3 the Tavern's ledger and the game day: " .. (ready ~= nil
            and ("there after " .. f0(M.clock - t_w) .. " s (day " .. tostring(M.day) .. ", stash " .. money(M.ledger[ID].s) .. ")")
            or ("NOT there in " .. LEDGER_WAIT .. " s (" .. state() .. "): the safe cannot open without its ledger"))) then
            return
        end
        -- 3-6
        local opened = M.open_safe("pcheck")
        local rows = M.rows_of(ID)
        local dep, wd, cl = R.row("deposit", 1000, rows), R.row("withdraw", 1000, rows), R.row("close", nil, rows)
        local e0, w0 = M.ledger[ID], total()
        local s0 = e0 and e0.s
        if not check(opened == true and dep ~= nil and wd ~= nil, "3 the safe's list open (by the check)") then
            return
        end
        local d = move(dep, "deposit $1,000")
        local e1, w1 = M.ledger[ID], total()
        check(R.finite(d.r) and d.sid ~= nil and d.sid == session and e1 ~= nil and e1.s == s0 + 1000 and w0 ~= nil and w1 ~= nil
            and math.abs(w0 - w1 - 1000) < 0.5, "3 deposit $1,000: request " .. tostring(d.r) .. " with the session " .. tostring(d.sid)
            .. " in its record; the stash " .. money(s0) .. " -> " .. money(e1 and e1.s) .. ", the wallet " .. money(w0) .. " -> " .. money(w1))
        local a1 = lookup(d, "applied")
        check(a1 ~= nil, "4 the wallet's table for the deposit: " .. (a1 and a1.outcome or "not applied in 10 s"))
        local w = move(wd, "withdraw $1,000")
        local e2, w2 = M.ledger[ID], total()
        check(R.finite(w.r) and w.sid == session and e2 ~= nil and e2.s == s0 and w2 ~= nil and math.abs(w2 - w0) < 0.5,
            "5 withdraw $1,000: request " .. tostring(w.r) .. " with the session " .. tostring(w.sid) .. "; the stash back to " .. money(e2 and e2.s)
            .. ", the wallet " .. money(w2))
        local a2 = lookup(w, "applied")
        check(a2 ~= nil, "6 the wallet's table for the withdraw: " .. (a2 and a2.outcome or "not applied in 10 s"))
        M.list_event("picked", cl)
        wait_for(5, function() return M.list == nil end)
        -- 7 (N-a): r = 0, its wallet clock far above the wallet's (a restart since)
        local st7 = M.ledger[ID] and M.ledger[ID].s
        local rec7 = { s = "asked", r = 0, a = "deposit", m = 1, w = 9e15, led = "none" }
        VL.own.set(NS_PEND, ID, rec7)
        M.pend[ID] = { s = "asked", r = 0, a = "deposit", m = 1, w = 9e15, led = "none", at = M.clock }
        local gone7 = wait_for(8, function() return M.pend[ID] == nil and VL.own.get(NS_PEND, ID) == nil end)
        check(gone7 ~= nil and M.ledger[ID].s == st7, "7 (N-a) a record with no request id after a restart: cleared as never sent, the stash "
            .. money(M.ledger[ID].s))
        -- 7b (job 38, NOTE-1): r = 0 and another session (sid 1), its wallet clock 0 (the clock rule cannot tell)
        VL.own.set(NS_PEND, ID, { s = "asked", r = 0, sid = 1, a = "deposit", m = 1, w = 0, led = "none" })
        M.pend[ID] = { s = "asked", r = 0, sid = 1, a = "deposit", m = 1, w = 0, led = "none", at = M.clock }
        local gone7b = wait_for(8, function() return M.pend[ID] == nil and VL.own.get(NS_PEND, ID) == nil end)
        check(gone7b ~= nil and M.ledger[ID].s == st7, "7b (NOTE-1) a record with no request id from another session (sid 1, no wallet clock): "
            .. "cleared as never sent, the stash " .. money(M.ledger[ID].s))
        -- 8: unknown_for_good, a session the wallet never had
        local w8 = total()
        local rec8 = { s = "pending", r = 4242, sid = 1, a = "deposit", m = 1, w = 0, led = "none" }
        VL.own.set(NS_PEND, ID, rec8)
        M.pend[ID] = { s = "pending", r = 4242, sid = 1, a = "deposit", m = 1, w = 0, led = "none", at = M.clock }
        local q8 = wait_for(8, function() local q = M.pend[ID]; return q ~= nil and q.jw == "unknown_for_good" and q end)
        wait_s(1.5) -- the F4 rows (their lines in the log)
        say("unknown for good: the F4 rows are up (see the \"F4 row\" lines); the check presses \"It was not paid\"")
        if q8 then
            M.pay_choose(ID, false)
        end
        local gone8 = wait_for(8, function() return M.pend[ID] == nil and VL.own.get(NS_PEND, ID) == nil end)
        wait_s(1.5)
        check(q8 ~= nil and gone8 ~= nil and M.ledger[ID].s == st7 and math.abs((total() or 0) - (w8 or -1)) < 0.5,
            "8 unknown for good (a session the wallet never had): the F4 row and its buttons; \"It was not paid\": settled, nothing moved")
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
        if M.list ~= nil then
            pcall(M.close_safe, "the check's end")
        end
        if S.added then
            say("the end: " .. ID .. " taken out of the store copy: " .. M.okt(VL.own.remove(NS_OWNED, ID)))
        end
        M.own_dirty = true
        pcall(vise.events.emit, "vicelife_property:test_hold", { id = ID, on = false })
        if S.start ~= nil and M.away == nil and M.stop == nil then
            M.tp(S.start.x, S.start.y, S.start.z)
        end
        M.log("pcheck END pass=" .. T.pass .. " fail=" .. T.fail)
        for _, l in ipairs(T.lines) do
            M.log("pcheck END FAIL " .. l)
        end
        local oke = pcall(vise.events.emit, "vicelife_property:paycheck", {}) -- job 38: Property's own part (its END line last)
        M.log("pcheck the event for Property's part: " .. (oke and "sent" or "NOT sent"))
    end)
end
