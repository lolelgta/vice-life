--@fake_world
-- Vice Life Furniture: paying (furn_pay) against a fake Vice Life core (FVL in tests\fake_world.luau): record first, every
-- reply, every way a waiting payment is settled, records from before a reload, the limits, the F4 rows.

local PAYM = require("vicelife/furn_pay")
local STORE = require("vicelife/furn_store")
local CFG = require("vicelife/furn_config")

local function piece(n)
    return { key = "EDF0F24D868DB247", x = n, y = 2, z = 0, h = 90, lift = 0, tint = 0 }
end

-- A pay module with a saving hook the test controls.
local function make()
    local P = { saved = {}, gone = {}, save_ok = true, logs = {}, toasts = {}, now = 500.0 }
    P.pay = PAYM.new(FVL, {
        log = function(t)
            table.insert(P.logs, t)
        end,
        toast = function(t)
            table.insert(P.toasts, t)
        end,
        clock = function()
            return P.now
        end,
        cfg = CFG, pack = STORE.pack, unpack = STORE.unpack,
        on_paid = function(rec)
            if not P.save_ok then
                return false
            end
            for _, k in ipairs(P.saved) do
                if k == rec.k then
                    return true -- saved before: not twice
                end
            end
            table.insert(P.saved, rec.k)
            return true
        end,
        on_gone = function(rec, code)
            table.insert(P.gone, { k = rec.k, code = code })
        end,
    })
    P.pay.load() -- the records from before (none unless the test put some): purchases are refused until then
    P.results = {}
    P.cb = function(result, _rec, code)
        table.insert(P.results, { result = result, code = code })
    end
    function P.settle(secs)
        P.now += secs or 1.1
        P.pay.upkeep()
    end
    return P
end

local function recs()
    return FVL.data["furn_pending"] or {}
end

local function only_rec()
    local k, v = next(recs())
    return k, v
end

local function count(t)
    local n = 0
    for _ in pairs(t) do
        n += 1
    end
    return n
end

GROUP("record first, then the charge")
do
    FVL.reset()
    local P = make()
    local ok = P.pay.buy({ place = "home", name = "Folding chair 1A", price = 130, piece = piece(1) }, P.cb)
    local k, r = only_rec()
    CHECK(ok and r ~= nil and r.s == "asked" and r.p == 130 and r.pl == "home" and r.n == "Folding chair 1A", "the record is written")
    CHECK(r.k == STORE.pack(piece(1)) and r.w == FVL.bal.clock_ms and r.b == 5000 and r.sid == FVL.session, "it holds the piece, the "
        .. "wallet clock, the total and the session")
    CHECK(#FVL.charges == 1 and FVL.charges[1].amount == 130 and FVL.charges[1].mark.ns == "furn_pending"
        and FVL.charges[1].mark.key == k, "then one charge, marked with the record")
    CHECK(FVL.charges[1].reason == "furniture Folding chair 1A", "the reason: furniture <name>")
    CHECK(P.pay.busy() and P.pay.waiting() == 1 and P.pay.count_at("home") == 1, "busy while in flight")
    local ok2, why2 = P.pay.buy({ place = "home", name = "x", price = 10, piece = piece(2) }, P.cb)
    CHECK(not ok2 and string.find(why2, "still being paid", 1, true) ~= nil and #FVL.charges == 1, "no second purchase in flight")
    FVL.reply(1, { ok = true, code = "ok" })
    CHECK(#P.saved == 1 and count(recs()) == 0 and P.results[1].result == "paid" and not P.pay.busy(), "ok: saved, record gone, told")
    -- a long name: the reason stays within the core's 64 bytes
    P.pay.buy({ place = "home", name = string.rep("Very long piece name ", 5), price = 10, piece = piece(3) }, P.cb)
    CHECK(#FVL.charges[2].reason <= 64, "the reason is cut to 64 bytes (" .. #FVL.charges[2].reason .. ")")
    FVL.reply(2, { ok = true })
end

GROUP("no record, no charge; prices checked")
do
    FVL.reset()
    local P0 = PAYM.new(FVL, { log = function() end, toast = function() end, clock = function() return 1 end, cfg = CFG,
        pack = STORE.pack, unpack = STORE.unpack, on_paid = function() return true end })
    local okn, whyn = P0.buy({ place = "home", name = "Chair", price = 10, piece = piece(1) }, function() end)
    CHECK(not okn and string.find(whyn, "not ready", 1, true) ~= nil and #FVL.charges == 0, "before the records are read: refused")
    local P = make()
    FVL.write_fail = true
    local ok, why = P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(1) }, P.cb)
    CHECK(not ok and why ~= nil and #FVL.charges == 0, "the record cannot be written: no charge (" .. tostring(why) .. ")")
    FVL.write_fail = false
    ok = P.pay.buy({ place = "home", name = "Chair", price = 0, piece = piece(1) }, P.cb)
    CHECK(not ok and #FVL.charges == 0, "no price: refused")
    ok = P.pay.buy({ place = "home", name = "Chair", price = 12.5, piece = piece(1) }, P.cb)
    CHECK(not ok and #FVL.charges == 0, "not whole dollars: refused")
    ok = P.pay.buy({ place = "home", name = "Chair", price = 10, piece = { key = "nothex", x = 0, y = 0, z = 0, h = 0, lift = 0, tint = 0 } }, P.cb)
    CHECK(not ok and #FVL.charges == 0, "a piece that cannot be packed: refused")
end

GROUP("refusals: nothing taken, the piece goes, plain words")
do
    FVL.reset()
    local P = make()
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(1) }, P.cb)
    FVL.reply(1, { ok = false, code = "not_enough_money", total = 45 })
    CHECK(P.results[1].result == "refused" and P.results[1].code == "not_enough_money" and count(recs()) == 0, "not enough: refused, record gone")
    CHECK(P.toasts[#P.toasts] == "Chair costs $130. You need $85 more.", "how much is missing: " .. tostring(P.toasts[#P.toasts]))
    FVL.bal.total = 100
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(1) }, P.cb)
    FVL.reply(2, { ok = false, code = "not_enough_money" })
    CHECK(P.toasts[#P.toasts] == "Chair costs $130. You need $30 more.", "no total in the reply: the balance is read")
    for i, c in ipairs({ { "money_unavailable", "Money is not available right now" }, { "money_changes_off", "paused" },
        { "queue_full", "Nothing was taken" } }) do
        P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(1) }, P.cb)
        FVL.reply(2 + i, { ok = false, code = c[1] })
        CHECK(string.find(P.toasts[#P.toasts], c[2], 1, true) ~= nil and count(recs()) == 0
            and string.find(P.toasts[#P.toasts], c[1], 1, true) == nil, c[1] .. ": " .. P.toasts[#P.toasts] .. " (no code in the words)")
    end
    CHECK(#P.saved == 0, "nothing saved by a refusal")
end

GROUP("paid but not saved: kept paid, saved later, never charged again")
do
    FVL.reset()
    local P = make()
    P.save_ok = false
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(1) }, P.cb)
    FVL.reply(1, { ok = true })
    local _, r = only_rec()
    CHECK(r ~= nil and r.s == "paid" and P.results[1].result == "paid", "kept as paid, told paid")
    CHECK(P.pay.state_of(piece(1)) == nil, "(a different table is not that piece)")
    CHECK(#P.pay.pieces("home") == 1 and P.pay.is_waiting(P.pay.pieces("home")[1]) == false, "a paid piece is listed, not waiting")
    P.settle()
    P.settle()
    CHECK(#FVL.charges == 1 and count(recs()) == 1 and #P.results == 1, "tried again each second; no second charge, no second tell")
    P.save_ok = true
    P.settle()
    CHECK(#P.saved == 1 and count(recs()) == 0, "saved once the store takes it; the record goes")
end

GROUP("not sure: the record waits; the ways it is settled")
do
    -- the late word
    FVL.reset()
    local P = make()
    local pc = piece(1)
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = pc }, P.cb)
    FVL.reply(1, { ok = false, code = "timeout" })
    local _, r = only_rec()
    CHECK(r.s == "pending" and r.r == 1 and P.results[1].result == "waiting" and P.pay.is_waiting(pc), "timeout: waiting")
    CHECK(string.find(P.toasts[#P.toasts], "not confirmed yet", 1, true) ~= nil, "said in plain words")
    P.settle()
    CHECK(count(recs()) == 1 and #FVL.charges == 1, "no word yet: it waits, no second charge")
    FVL.bal.late_id, FVL.bal.late = 1, "applied"
    P.settle()
    CHECK(#P.saved == 1 and count(recs()) == 0, "the late word applied: saved")
    -- the late word: not applied
    FVL.reset()
    P = make()
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(2) }, P.cb)
    FVL.reply(1, { ok = false, code = "result_unknown" })
    FVL.bal.late_id, FVL.bal.late = 1, "not_seen"
    P.settle()
    CHECK(#P.saved == 0 and count(recs()) == 0 and #P.gone == 1, "the late word not applied: the piece goes")
    -- the wallet's outcome table
    for _, case in ipairs({ { "applied", 1, 0 }, { "not_seen", 0, 1 }, { "not_done", 0, 1 } }) do
        FVL.reset()
        P = make()
        P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(3) }, P.cb)
        FVL.reply(1, { ok = false, code = "no_reply" })
        FVL.data["furn_pending"][(next(recs()))].o = nil -- the core's outcome did not come either
        FVL.outcomes[1] = case[1]
        P.settle()
        CHECK(#P.saved == case[2] and #P.gone == case[3] and count(recs()) == 0, "the wallet's record says " .. case[1])
    end
    -- still pending and partly: it waits
    FVL.reset()
    P = make()
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(4) }, P.cb)
    FVL.reply(1, { ok = false, code = "timeout" })
    FVL.outcomes[1] = "partly"
    P.settle()
    P.settle()
    CHECK(count(recs()) == 1 and #P.saved == 0 and #P.gone == 0, "partly: it waits (the player decides)")
    local row = FVL.rows["pay1"]
    CHECK(row ~= nil and string.find(row, "Furniture Chair $130", 1, true) == 1 and string.find(row, "partly paid", 1, true) ~= nil,
        "an F4 row says so: " .. tostring(row))
    -- unknown for good: two buttons; the choice settles it
    FVL.reset()
    P = make()
    local pz = piece(5)
    P.pay.buy({ place = "home", name = "Chair", price = 130, piece = pz }, P.cb)
    FVL.reply(1, { ok = false, code = "timeout" })
    FVL.outcomes[1] = "unknown_for_good"
    P.settle()
    CHECK(FVL.rows["pay1p"] ~= nil and FVL.rows["pay1n"] ~= nil and string.find(FVL.rows["pay1p"], "It was paid", 1, true) ~= nil,
        "unknown for good: the rows 'It was paid' / 'It was not paid'")
    CHECK(count(recs()) == 1, "it waits for the choice")
end

GROUP("the player's choice on the F4 row")
do
    for _, paid in ipairs({ true, false }) do
        FVL.reset()
        local P = make()
        local fns = {}
        FVL.menu.line = function(row, text, _desc, fn)
            FVL.rows[row] = text
            fns[row] = fn
            return true
        end
        P.pay.buy({ place = "home", name = "Chair", price = 130, piece = piece(6) }, P.cb)
        FVL.reply(1, { ok = false, code = "timeout" })
        FVL.outcomes[1] = "unknown_for_good"
        P.settle()
        local fn = fns[paid and "pay1p" or "pay1n"]
        CHECK(fn ~= nil, "the row has a press function")
        fn(true)
        CHECK(count(recs()) == 0 and #P.saved == (paid and 1 or 0) and #P.gone == (paid and 0 or 1),
            "pressed '" .. (paid and "It was paid" or "It was not paid") .. "': settled so")
        fn(true)
        CHECK(#P.saved == (paid and 1 or 0), "a second press does nothing")
        P.settle()
        CHECK(FVL.rows["pay1"] == nil and FVL.rows["pay1p"] == nil, "the rows go")
    end
    FVL.menu.line = function(row, text)
        FVL.rows[row] = text
        return true
    end
end

GROUP("records from before a reload")
do
    local packed = STORE.pack(piece(7))
    local function load_with(rec)
        FVL.reset()
        FVL.data["furn_pending"] = { p1 = rec }
        local P = make() -- make() loads them
        return P, true, P.pay.waiting()
    end
    local P, ok, n = load_with({ s = "asked", r = 4, o = "ok", sid = 3, p = 130, pl = "home", k = packed, n = "Chair", w = 1000 })
    CHECK(ok and n == 1 and #P.pay.pieces("home") == 1 and P.pay.pieces("home")[1].x == 7, "loaded; its piece unpacked for showing")
    P.settle()
    CHECK(#P.saved == 1 and P.saved[1] == packed and count(recs()) == 0, "asked, the core wrote o = ok: paid, no second charge")
    CHECK(#FVL.charges == 0, "nothing charged at a load")
    P = load_with({ s = "asked", r = 4, o = "not_enough_money", sid = 3, p = 130, pl = "home", k = packed, n = "Chair", w = 1000 })
    P.settle()
    CHECK(#P.saved == 0 and count(recs()) == 0 and #P.gone == 1, "asked, o = a refusal: removed")
    P = load_with({ s = "asked", r = 0, sid = 2, p = 130, pl = "home", k = packed, n = "Chair", w = 1000 })
    P.settle()
    CHECK(count(recs()) == 0 and #P.saved == 0, "asked, no request id, another wallet session: never sent, removed")
    P = load_with({ s = "paid", r = 4, sid = 3, p = 130, pl = "home", k = packed, n = "Chair", w = 1000 })
    P.settle()
    CHECK(#P.saved == 1 and count(recs()) == 0, "paid before: saved now")
    P = load_with({ s = "void", r = 4, sid = 3, p = 130, pl = "home", k = packed, n = "Chair", w = 1000 })
    P.settle()
    CHECK(#P.saved == 0 and count(recs()) == 0, "void: only removed")
    P = load_with({ s = "pending", r = 4, sid = 3, p = 130, pl = "home", k = packed, n = "Chair", w = 1000 })
    FVL.outcomes[4] = "applied"
    P.settle()
    CHECK(#P.saved == 1 and count(recs()) == 0, "pending, the wallet's record applied: saved")
end

GROUP("limits and lists")
do
    FVL.reset()
    local P = make()
    local list = {}
    for i = 1, 3 do
        list[i] = piece(10 + i)
        P.pay.buy({ place = "home", name = "Chair " .. i, price = 10, piece = list[i] }, P.cb)
        FVL.reply(i, { ok = false, code = "timeout" })
    end
    CHECK(P.pay.waiting() == 3 and P.pay.count_at("home") == 3 and P.pay.count_at("other") == 0, "three waiting")
    local ok, why = P.pay.buy({ place = "home", name = "Chair 4", price = 10, piece = piece(20) }, P.cb)
    CHECK(not ok and string.find(why, "earlier payments", 1, true) ~= nil and #FVL.charges == 3, "a fourth is refused: " .. tostring(why))
    CHECK(P.pay.state_of(list[2]) == "pending" and P.pay.is_waiting(list[2]), "state_of a waiting piece")
    P.settle()
    local rows = 0
    for k in pairs(FVL.rows) do
        if string.sub(k, 1, 3) == "pay" then
            rows += 1
        end
    end
    CHECK(rows == 3, "one F4 row each (" .. rows .. ")")
    FVL.bal.late_id, FVL.bal.late = 2, "applied"
    P.settle()
    CHECK(P.pay.waiting() == 2 and #P.saved == 1, "one settled, two still wait")
end
