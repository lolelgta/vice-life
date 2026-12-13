-- Vice Life Property 0.5.8b, the IN-GAME CHECK OF A PURCHASE'S OUTCOME (scripts\lib\vicelife\property_paycheck.luau),
-- job 38, 2026-12-12. A TEST PART ONLY: run by lib\vicelife\property_runner.luau on the event "vicelife_property:paycheck"
-- (Business's lib\vicelife\pay_check.luau sends it at its end; biz_config PAY_CHECK = true, test copies only), with
-- wallet 1.1.5. Lines "vicelife: property paycheck PASS|FAIL <text>"; END line "paycheck END pass=N fail=M".
--   1 the wallet's table: its session (VL.wallet_outcome(nil, 0)).
--   2 a refund of $1,000 (the money of the test purchase: the total ends where it began); its reply's request id looked
--     up in the table with the session: applied.
--   3 a test place (id test_paycheck, $1,000, no doors, far below the map) bought through the module's own purchase
--     path; its purchase record watched every tick while the charge is out: r and sid (the session) in it; bought.
--   4 the record's (sid, r) looked up: applied; the record gone; the total where it began.
-- Then the test place, its ownership and its map mark removed (a test id: a start removes what a killed window left).

local F = require("vicelife/kit")

local ID = "test_paycheck"
local PRICE = 1000
local NS_PENDING = "property_pending"

return function(I, _part)
    local VL = I.VL
    local finite = F.finite

    local function say(text)
        I.log("paycheck " .. text)
    end
    local T = F.tally(say)
    local check = T.check

    -- every tick (a purchase record lives a frame or more): true once cond() is, nil after seconds
    local function each_tick(cond, seconds)
        local t0 = I.clock()
        local n = 0
        while I.clock() - t0 < seconds and n < 20000 do
            if cond() then
                return true
            end
            n += 1
            vise.wait(0)
        end
        return cond() and true or nil
    end
    local function total()
        local b = VL.balance()
        return (type(b) == "table" and finite(b.total)) and b.total or nil
    end
    local function lookup(sid, r)
        local v = nil
        each_tick(function()
            v = VL.wallet_outcome(sid, r)
            return type(v) == "table" and v.outcome == "applied"
        end, 10)
        return type(v) == "table" and v.outcome or "not read"
    end

    local function run()
        say("START at " .. F.num(I.clock()) .. " s")
        -- 1
        local v1, c1 = VL.wallet_outcome(nil, 0)
        local ses = type(v1) == "table" and finite(v1.session) and v1.session or nil
        if not check(ses ~= nil and ses > 0, "1 the wallet's table: session " .. tostring(ses) .. (ses == nil and (" (" .. tostring(c1) .. ")") or "")) then
            return
        end
        -- 2
        local t0 = total()
        local r2 = nil
        VL.refund(PRICE, "property paycheck", function(r)
            r2 = r
        end)
        each_tick(function() return r2 ~= nil end, 30)
        local id2 = type(r2) == "table" and r2.id or nil
        local w2 = (finite(id2) and id2 > 0) and lookup(ses, id2) or "no request id"
        check(type(r2) == "table" and r2.ok == true and w2 == "applied", "2 refund $1,000: " .. tostring(r2 and r2.code) .. ", request "
            .. tostring(id2) .. "; the wallet's table: " .. w2)
        -- 3
        local place = I.add_place({ id = ID, name = "Test Payment", price = PRICE, x = 0, y = 0, z = -500, radius = 1, kind = "test",
            access = "locked", enabled = true, interiors = {}, doors = {} })
        local seen = { r = nil, sid = nil }
        local result = nil
        local began, why = I.purchase(place, function(ok, code)
            result = { ok = ok, code = code }
        end, "paycheck")
        if not began then
            result = { ok = false, code = why }
        end
        each_tick(function()
            local v = VL.own.get(NS_PENDING, ID)
            if type(v) == "table" and finite(v.r) and v.r > 0 then
                seen.r, seen.sid = v.r, v.sid
            end
            return result ~= nil
        end, 45)
        check(result ~= nil and result.ok == true and I.owned(ID) and seen.r ~= nil and seen.sid == ses, "3 the test purchase: "
            .. tostring(result and result.code) .. "; its record carried request " .. tostring(seen.r) .. ", session " .. tostring(seen.sid))
        -- 4
        local w4 = seen.r ~= nil and lookup(seen.sid, seen.r) or "no request id"
        local t4 = total()
        check(w4 == "applied" and VL.own.get(NS_PENDING, ID) == nil and t0 ~= nil and t4 ~= nil and math.abs(t4 - t0) < 0.5,
            "4 the wallet's table for the purchase: " .. w4 .. "; the record gone; the total " .. F.num(t0) .. " -> " .. F.num(t4))
    end

    local ok, err = pcall(run)
    if not ok then
        check(false, "the check stopped: " .. tostring(err))
    end
    vise.wait(2500) -- the purchase toast goes out 2 s after the charge (core 0.2.3)
    if I.by_id(ID) ~= nil then
        I.remove_place(ID)
    end
    check(I.by_id(ID) == nil and VL.own.get(I.NS_OWNED, ID) == nil and VL.own.get(NS_PENDING, ID) == nil,
        "the test place, its ownership and its record removed")
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end
