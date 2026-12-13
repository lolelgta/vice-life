-- Vice Life Property: BUYING (scripts\lib\vicelife\property_buy.luau), Property 0.5.7 (job 23, 2026-12-12; 0.5.6:
-- job 21; 0.5.5: job 19). Moved out of scripts\vicelife_property.luau (the module stays under 61 KB; VISE's cap is 64 KiB) and
-- loaded once by it: local B = require("vicelife/property_buy")(H), H = { VL, log, toast, money, finite, clock(),
-- owned (the module's table), by_id(id), NS_OWNED, bought(place) (the doors, the map mark, the prompt and the menu
-- of a place just owned), is_test_id(id) }. B.start(place, done, via) buys (false, "busy" / "owned" / "pending" /
-- a store code when it cannot), B.upkeep() every tick, B.load() once at start, B.purchase (in flight), B.last,
-- B.pending.
--   * One charge of the price (VL.charge). Paid: ownership recorded (RECORD_TRIES tries a second apart), then the
--     place handed over. Not recorded: the money goes back (VL.refund); the "went back to you" toast only once the
--     refund's result is ok (review P3), a refused refund says why (wallet 1.1.3 review L4), an unclear one says so.
--   * wallet 1.1.3: money_changes_off (refused, nothing taken), money_unavailable.
--   * THE PURCHASE RECORD (0.5.6, review N3; 0.5.5 wrote it only after an unsure result). Namespace
--     "property_pending", key the place id, written BEFORE the charge is asked: { s = "asked" | "pending", r = the
--     money request id (0: not known), o = the outcome (written by the core 0.3.5 through the charge's mark), p =
--     the price, t = the module clock, w = the wallet's clock_ms then, b = the total before, c = the code }. No
--     record, no charge (a refused write refuses the purchase). While it is there the place is not for sale (no
--     prompt; a press or a test's purchase refused "pending"). The reply settles it in this session: ok = bought
--     and removed; refused = removed; not sure = "pending". A record "asked" from before a reload settles from the
--     core's o: ok = bought (no second charge), refused = removed, not sure = "pending".
--   * PENDING (review R1): two rules, never charge twice and never hand over a place without a confirmed charge.
--     Looked at once a second, settled by the wallet's late word for that request id (core 0.3.4 passes it in
--     VL.balance() as late_id, late): "applied" = bought (no second charge); "not_seen" = removed, told, for sale
--     again; "partly" (the money may have moved in part) = NOT settled. Only a wallet without the late word (before
--     1.1.2: clock_ms 0) is settled by the balances instead: this session, within BAL_WINDOW s, the total exactly
--     the price lower (0.5.6: with the late word a spend of the same amount must not hand a place over). Nothing
--     else settles it. One whose word cannot come (a restart: the wallet's clock below the record's; no request id;
--     no wallet clock; a later request's word; none FOLLOW_S s on, as the wallet follows a move 120 s) stays and
--     the place unbuyable, said in the log once a session; what to do with those is the user's decision.
--   * 0.5.7 (job 23, review S-1 (ii), N-2): a record goes before any refund. Paid but not recorded (5 tries): the
--     record is removed first and only then the money goes back; one that cannot be removed is kept "paid" (no
--     refund): the place is handed over once ownership can be recorded, this session or at the next start (a
--     record left with o = "ok" next to a refund would hand a refunded place over free). Settled as not bought but
--     not removable: kept "void" (removed at the next start, never "blocked" for want of the late word). A paid
--     place recorded but its record not removed: removed at the next start (owned). The request ids that cross
--     a reload are vicelife_api's (core 0.3.6, N-1): a stale reply cannot reach this load's charge.
--   * 0.5.8 (job 36; core 0.3.7, wallet 1.1.5): the record also keeps sid (the wallet's session; the core writes it with
--     r). A record the late word and the core's outcome did not settle is looked up in the wallet's outcome table
--     (VL.wallet_outcome; not readable now: the next look, nothing done): applied = bought (no second charge), not_seen /
--     not_done = not bought (for sale again), partly = as the late word's partly (blocked), still_pending = waits,
--     unknown_for_good = lib\vicelife\pay_config.luau's UNKNOWN_RULE ("ask": the F4 row's two buttons; "paid" /
--     "not_paid": at once). A record without sid is looked up only once its late word cannot come (lost). No table
--     (wallet 1.1.3): as 0.5.7. (Review N-a) a record with no request id whose wallet clock shows a restart since was
--     provably never sent (core 0.3.6 writes r before it sends): removed, for sale again. The F4 rows "Payments
--     waiting" (lib\vicelife\pay_rows.luau) list every purchase record: the place, the price, its state in plain words.
--   * 0.5.8b (job 38, the review of 0.5.8): MUST-1 an unsure reply keeps the record's sid (hold() read r and o only: the
--     lookup then had no session and always read unknown_for_good). NOTE-1 the "asked" record is stamped with the
--     wallet's session (when its table is there): an r = 0 record from another session was never sent (a restart even
--     when the new session's wallet clock has passed the record's); without a stamp the clock rule as before. NOTE-2 a
--     record without sid (before core 0.3.7 / wallet 1.1.5) always asks the user, whatever UNKNOWN_RULE says. NOTE-4 a
--     press of the row's buttons while Property is stopped or the core is not ready is ignored (logged; press again).

local F = require("vicelife/kit")

local NS_PENDING = "property_pending"
local SETTLE_EVERY = 1.0 -- s between two looks at the purchase records
local BAL_WINDOW = 30.0 -- s after the unsure result: a total exactly the price lower confirms it (wallets before 1.1.2)
local RECORD_TRIES = 5
local FOLLOW_S = 150.0 -- the wallet follows a move not sure 120 s (its kFollowMs), then gives its word
local PC = require("vicelife/pay_config") -- 0.5.8: UNKNOWN_RULE
local PAY_ROWS = 6 -- 0.5.8: rows of the F4 page for the purchases waiting (the module's 8; "locks" and "owned" take two)
local okD, DOORS = pcall(require, "vicelife/property_doors") -- 0.5.8b (NOTE-4): its halted flag (the module's own table)

return function(H)
    local VL, log, toast, money, finite = H.VL, H.log, H.toast, H.money, H.finite
    local B = { purchase = nil, last = nil, pending = {}, NS_PENDING = NS_PENDING, BAL_WINDOW = BAL_WINDOW }
    local next_settle = 0.0
    local RULE = (PC.UNKNOWN_RULE == "paid" or PC.UNKNOWN_RULE == "not_paid") and PC.UNKNOWN_RULE or "ask" -- 0.5.8
    local PRows = require("vicelife/pay_rows")(VL, PAY_ROWS, log) -- 0.5.8

    local function head(place)
        return "buy " .. place.id .. " $" .. money(place.price)
    end

    -- 0.5.8b (NOTE-1): the wallet's session now (wallet 1.1.5's table through the core), or nil (no table, not readable).
    local function session_now()
        local v = VL.wallet_outcome ~= nil and VL.wallet_outcome(nil, 0) or nil
        return (type(v) == "table" and finite(v.session) and v.session > 0) and v.session or nil
    end

    local function finish(ok, code)
        local p = B.purchase
        B.purchase = nil
        if p ~= nil then
            B.last = { id = p.place.id, ok = ok, code = code, via = p.via, t = H.clock() }
            if type(p.done) == "function" then
                pcall(p.done, ok, code)
            end
        end
    end

    local function rec_of(e)
        return { s = e.s, r = e.r, o = e.o, p = e.p, t = e.t, w = e.w, b = e.b, c = e.c, sid = e.sid } -- 0.5.8: sid (the core's)
    end

    -- 0.5.7 (job 23): true once the record is gone. Not removed: false (the caller keeps it "paid" or "void").
    local function clear(id)
        B.pending[id] = nil
        local ok, code = VL.own.remove(NS_PENDING, id)
        if not ok then
            log("pending " .. id .. ": the record NOT removed (" .. tostring(code) .. ")")
        end
        return ok == true
    end

    -- 0.5.7 (job 23, S-1 / N-2): a settled record that could not be removed, rewritten as s: "paid" (the money
    -- moved: the place is handed over once it can be recorded, never refunded; it stays pending) or "void"
    -- (nothing taken: removed at the next start; for sale again now, a purchase writes its record anew).
    local function keep(id, e, s)
        e.s, e.tries, e.said = s, nil, nil
        if s == "paid" then
            B.pending[id] = e
        end
        local v = VL.own.get(NS_PENDING, id)
        if type(v) == "table" then
            e.r = finite(v.r) and v.r or e.r
            e.o = v.o
            e.sid = finite(v.sid) and v.sid or e.sid -- 0.5.8
        end
        local ok, code = VL.own.set(NS_PENDING, id, rec_of(e))
        log("pending " .. id .. ": kept as " .. s .. (s == "paid" and " (handed over once recorded, no refund)" or " (nothing taken)")
            .. (ok and "" or ("; NOT written (" .. tostring(code) .. ")")))
    end

    -- P3: the money of a paid place whose ownership could not be recorded goes back; told from the result only.
    local function refund(place, amount)
        VL.refund(amount, "property " .. place.id .. " not recorded", function(r)
            local ok = type(r) == "table" and r.ok == true
            local rcode = tostring(type(r) == "table" and r.code or r)
            log("refund " .. place.id .. " $" .. money(amount) .. ": " .. rcode)
            local what = "The $" .. money(amount) .. " for " .. place.name
            if ok then
                toast("Your $" .. money(amount) .. " for " .. place.name .. " went back to you.")
            elseif rcode == "money_changes_off" then
                toast(what .. " could not go back to you: money changes are paused right now.")
            elseif rcode == "money_unavailable" then
                toast(what .. " could not go back to you: money is not available right now.")
            elseif F.unsure(rcode) then
                toast(what .. ": giving it back is not confirmed. Check your money.")
            else
                toast(what .. " could not go back to you (" .. rcode .. ").")
            end
        end)
    end

    -- A confirmed charge: ownership recorded and the place handed over; false, code, detail when not recorded.
    local function own(place, price)
        local ok, code, detail = VL.own.set(H.NS_OWNED, place.id, { p = price })
        if not ok then
            return false, code, detail
        end
        H.owned[place.id] = true
        H.bought(place)
        return true
    end

    -- Paid (the charge's result ok): record it, hand it over, say so; the purchase record goes.
    local function complete()
        local p = B.purchase
        local place = p.place
        local ok, code, detail = own(place, place.price)
        if not ok then
            p.record_tries = (p.record_tries or 0) + 1
            if p.record_tries < RECORD_TRIES then
                p.state, p.next_step = "record", H.clock() + 1.0
                return
            end
            log(head(place) .. ": paid, but ownership could not be recorded (" .. tostring(code) .. " " .. tostring(detail)
                .. "); the money goes back once the record is gone")
            if not clear(place.id) then -- 0.5.7 (S-1 ii): no refund next to a record that says paid
                keep(place.id, p.e, "paid")
                toast("Your payment for " .. place.name .. " went through. It is yours as soon as it can be recorded.")
                finish(false, "record_later")
                return
            end
            toast("Could not record " .. place.name .. ".")
            refund(place, place.price)
            finish(false, "record_failed")
            return
        end
        clear(place.id)
        toast("You bought " .. place.name .. " for $" .. money(place.price))
        log(head(place) .. ": bought")
        finish(true, "ok")
    end

    -- R1: the charge's result not sure: the record becomes PENDING (the place stays not for sale). The core's r
    -- and o in it are kept (o may still come: a reply without the core, no_reply).
    local function hold(place, r, code)
        local e = B.pending[place.id]
        local v = VL.own.get(NS_PENDING, place.id)
        if type(v) == "table" then
            e.r = finite(v.r) and v.r or e.r
            e.o = v.o
            e.sid = finite(v.sid) and v.sid or e.sid -- 0.5.8b (review MUST-1): kept, as keep() and settle() do
        end
        local rid = type(r) == "table" and r.id or nil
        if finite(rid) and rid > 0 then
            e.r = rid
        end
        e.s, e.c, e.at = "pending", code, H.clock()
        local ok, scode = VL.own.set(NS_PENDING, place.id, rec_of(e))
        log(head(place) .. ": " .. code .. " (money request id " .. e.r .. "): PENDING, not for sale until the wallet settles it"
            .. (ok and "" or ("; the record NOT updated (" .. tostring(scode) .. "): it still says asked")))
    end

    local function on_charge(r)
        local p = B.purchase
        if p == nil then
            return
        end
        local place = p.place
        if type(r) == "table" and r.ok == true then
            complete()
            return
        end
        local code = tostring(type(r) == "table" and r.code or r)
        if F.unsure(code) then -- the kit's: timeout, no_reply or *result_unknown*; never charged again (R1)
            hold(place, r, code)
            toast("The payment for " .. place.name .. " is not confirmed yet. It is not for sale until it is.")
            finish(false, "pending")
            return
        end
        if not clear(place.id) then -- refused: nothing was taken
            keep(place.id, p.e, "void")
        end
        if code == "not_enough_money" then
            local total = type(r) == "table" and r.total or nil
            if not finite(total) then
                local b = VL.balance()
                total = b and b.total
            end
            toast(place.name .. " costs $" .. money(place.price) .. ". You have $" .. money(total) .. ".")
            log(head(place) .. ": not enough money (total " .. money(total) .. ")")
        elseif code == "money_unavailable" then
            toast("Money is not available right now. " .. place.name .. " was not bought.")
            log(head(place) .. ": money unavailable")
        elseif code == "money_changes_off" then -- wallet 1.1.3: refused, nothing was taken
            toast("Money changes are paused right now. " .. place.name .. " was not bought.")
            log(head(place) .. ": money changes are off (the money plugin refused it; nothing was taken)")
        else
            toast("Could not buy " .. place.name .. " (" .. code .. ").")
            log(head(place) .. ": " .. code)
        end
        finish(false, code)
    end

    -- The purchase path; a press and the tests come here. done(ok, code) is optional; via says who.
    function B.start(place, done, via)
        if B.purchase ~= nil then
            return false, "busy"
        end
        if H.owned[place.id] then
            return false, "owned"
        end
        if B.pending[place.id] ~= nil then
            return false, "pending"
        end
        local b = VL.balance()
        local cm = type(b) == "table" and b.clock_ms or nil
        local e = { s = "asked", r = 0, p = place.price, t = math.floor(H.clock()), w = finite(cm) and cm or 0,
            b = (type(b) == "table" and finite(b.total)) and b.total or nil, c = "asked", mine = true, at = H.clock(),
            sid = session_now() } -- 0.5.8b (NOTE-1): the session it was asked in (the core writes the same with r)
        local okr, rcode = VL.own.set(NS_PENDING, place.id, rec_of(e)) -- N3: the record first, then the charge
        if not okr then
            log(head(place) .. ": NOT asked: the purchase record could not be written (" .. tostring(rcode) .. ")")
            toast("Could not buy " .. place.name .. " right now (it could not be recorded).")
            return false, tostring(rcode)
        end
        B.pending[place.id] = e
        B.purchase = { place = place, before = e.b, state = "charge", done = done, via = via or "press", e = e }
        log(head(place) .. ": asking (total " .. money(e.b) .. ", " .. tostring(via or "press") .. ")")
        VL.charge(place.price, "property " .. place.id, on_charge, { ns = NS_PENDING, key = place.id })
        return true
    end

    -- Why a record's outcome cannot come any more, or nil.
    local function lost(e, b, now)
        local cm = b.clock_ms
        local clock_ok = finite(cm) and cm > 0
        if e.s == "pending" and e.r <= 0 then
            return "no money request id"
        elseif e.s == "pending" and not clock_ok and not (e.mine and now - e.at <= BAL_WINDOW) then
            return "the wallet gives no clock (before 1.1.2): no late word"
        elseif clock_ok and e.w > 0 and cm < e.w then
            return "a restart (the wallet's clock " .. money(cm) .. " ms, then " .. money(e.w) .. " ms)"
        elseif e.s == "pending" and finite(b.late_id) and b.late_id > e.r then
            return "the late word names a later request (" .. money(b.late_id) .. ")"
        elseif now - e.at > FOLLOW_S then
            return (e.s == "asked" and "no outcome from the core" or "no late word") .. " in " .. money(FOLLOW_S)
                .. " s (the wallet follows 120 s)"
        end
        return nil
    end

    -- A confirmed charge found by the settling (the late word, the core's outcome, the old wallet's balances).
    local function bought(id, place, e, how, now)
        local ok, code = own(place, e.p)
        if not ok then
            if e.s == "paid" then -- 0.5.7: kept paid: tried again each second, never refunded; said once
                if e.said ~= "paid" then
                    e.said = "paid"
                    log(head(place) .. ": paid (" .. how .. "), ownership not recorded yet (" .. tostring(code) .. "): tried again each second")
                end
                return
            end
            e.tries = (e.tries or 0) + 1
            log(head(place) .. ": charged (" .. how .. "), but ownership not recorded (" .. tostring(code) .. ", try " .. e.tries .. ")")
            if e.tries >= RECORD_TRIES then
                if not clear(id) then -- 0.5.7 (S-1 ii): the record first; not removable: kept paid, no refund
                    keep(id, e, "paid")
                    toast("Your payment for " .. place.name .. " went through. It is yours as soon as it can be recorded.")
                    B.last = { id = id, ok = false, code = "record_later", via = "pending", t = now }
                    return
                end
                toast("Could not record " .. place.name .. ".")
                refund(place, e.p)
                B.last = { id = id, ok = false, code = "record_failed", via = "pending", t = now }
            end
            return
        end
        clear(id)
        toast("The payment for " .. place.name .. " went through. You bought " .. place.name .. " for $" .. money(e.p))
        log(head(place) .. ": settled: " .. how .. "; bought, no second charge")
        B.last = { id = id, ok = true, code = "settled", via = "pending", t = now }
    end

    -- 0.5.8: settled as not bought (the late word not_seen, the wallet's record, the user's choice, never sent).
    local function not_bought(id, place, e, how, words, now)
        if not clear(id) then -- N-2: a restart would find it "pending" without the late word: blocked
            keep(id, e, "void")
        end
        toast(place.name .. " was not bought: " .. words)
        log(head(place) .. ": settled: " .. how .. "; not bought, for sale again")
        B.last = { id = id, ok = false, code = "not_charged", via = "pending", t = now }
    end

    -- 0.5.8 (review N-a): the wallet's clock below the record's: the game was restarted since it was written. 0.5.8b
    -- (NOTE-1): a record with its session: another session now is a restart (the clock rule when the table is not read).
    local function restarted(e, b)
        if e.sid ~= nil then
            local ses = session_now()
            if ses ~= nil then
                return ses ~= e.sid
            end
        end
        local cm = b.clock_ms
        return finite(cm) and cm > 0 and finite(e.w) and e.w > 0 and cm < e.w
    end

    -- 0.5.8 (job 36): the wallet's outcome table for record e (see the header). True when it acted (settled, or the
    -- table not readable now: nothing done, the next look); false: no word from it. e.jw keeps its last word.
    local function journal(id, place, e, b, now)
        if e.r <= 0 or VL.wallet_outcome == nil or (e.sid == nil and lost(e, b, now) == nil) then
            return false
        end
        local v, code = VL.wallet_outcome(e.sid, e.r)
        if type(v) ~= "table" then
            if code == "not_readable" then
                return true
            end
            e.jw = nil
            return false
        end
        local w = tostring(v.outcome)
        if e.jw ~= w then
            log(head(place) .. ": the wallet's record for request " .. e.r .. " says " .. w)
        end
        e.jw = w
        if w == "applied" then
            bought(id, place, e, "the wallet's record: applied", now)
        elseif w == "not_seen" or w == "not_done" then
            not_bought(id, place, e, "the wallet's record: " .. w, "the payment did not go through.", now)
        elseif w == "unknown_for_good" and RULE ~= "ask" and e.sid ~= nil then -- 0.5.8b (NOTE-2): no sid: always asked
            if RULE == "paid" then
                bought(id, place, e, "the wallet's record: unknown for good; the rule says paid", now)
            else
                not_bought(id, place, e, "the wallet's record: unknown for good; the rule says not paid", "its payment is unknown (counted as not paid).", now)
            end
        else
            return false
        end
        return true
    end

    local function settle(id, e, b, now)
        if B.purchase ~= nil and B.purchase.place.id == id then
            return -- in flight: its reply decides
        end
        local place = H.by_id(id)
        if place == nil then
            if not e.said then
                e.said = true
                log("pending " .. id .. ": no such place in the data: stays pending")
            end
            return
        end
        if H.owned[id] then
            clear(id)
            log(head(place) .. ": the purchase record removed: the place is owned (recorded before)")
            return
        end
        if e.s == "paid" then -- 0.5.7 (S-1 ii): kept paid (its refund never asked): handed over once recorded
            bought(id, place, e, "paid, kept so (its record could not be removed)", now)
            return
        elseif e.s == "void" then -- 0.5.7 (N-2): settled as not bought before: only removed
            if clear(id) then
                log(head(place) .. ": the record kept as void (nothing taken) removed now; for sale")
            end
            return
        end
        local late = (e.r > 0 and b.late_id == e.r) and tostring(b.late) or nil
        if late == nil then -- N3: the core writes r and o into the record (a reload before the reply; no_reply)
            local v = VL.own.get(NS_PENDING, id)
            if type(v) == "table" then
                e.r = finite(v.r) and v.r or e.r
                e.o = v.o
                e.sid = finite(v.sid) and v.sid or e.sid -- 0.5.8: the wallet's session (core 0.3.7)
                late = (e.r > 0 and b.late_id == e.r) and tostring(b.late) or nil
            end
        end
        local o = late == nil and e.o or nil
        if o == "ok" then
            bought(id, place, e, "the core's outcome in the record: ok (its reply did not come)", now)
            return
        elseif o ~= nil and not F.unsure(tostring(o)) then
            if not clear(id) then
                keep(id, e, "void")
            end
            toast(place.name .. " was not bought (" .. tostring(o) .. ").")
            log(head(place) .. ": the core's outcome in the record: " .. tostring(o) .. ": nothing taken; removed, for sale again")
            B.last = { id = id, ok = false, code = tostring(o), via = "pending", t = now }
            return
        elseif o ~= nil and e.s == "asked" then
            e.s, e.c, e.at = "pending", tostring(o), now
            VL.own.set(NS_PENDING, id, rec_of(e))
            log(head(place) .. ": the core's outcome in the record: " .. tostring(o) .. " (money request id " .. e.r
                .. "): PENDING, not for sale until the wallet settles it")
            return
        end
        local cm = b.clock_ms
        local seen = late == nil and e.s == "pending" and e.mine and (not finite(cm) or cm <= 0) and now - e.at <= BAL_WINDOW
            and finite(e.b) and finite(b.total) and b.total == e.b - e.p
        if late == "applied" or seen then
            bought(id, place, e, seen and ("the balance shows the payment (total " .. money(e.b) .. " -> " .. money(b.total)
                .. "; a wallet without the late word)") or "the wallet's late word: applied", now)
        elseif late == "not_seen" then
            not_bought(id, place, e, "the wallet's late word: not applied", "the payment did not go through.", now)
        elseif e.choice ~= nil then -- 0.5.8: the user's choice, again (its ownership could not be recorded before)
            if e.choice then
                bought(id, place, e, "the user's choice: it was paid", now)
            else
                not_bought(id, place, e, "the user's choice: it was not paid", "you said its payment did not go through.", now)
            end
        elseif e.r <= 0 and e.s ~= "paid" and restarted(e, b) then -- 0.5.8 (review N-a): provably never sent
            not_bought(id, place, e, "never sent (no request id; the game was restarted since)", "its payment never went out.", now)
        elseif late == nil and journal(id, place, e, b, now) then
            return -- 0.5.8: settled by the wallet's record (or its table read again at the next look)
        elseif late ~= nil then
            if e.said ~= late then
                e.said = late
                log(head(place) .. ": PENDING: the wallet's late word says " .. late .. " (the money may have moved in part): NOT "
                    .. "settled; stays pending, not for sale (the user decides)")
            end
        else
            local why = lost(e, b, now)
            if why ~= nil and e.said ~= why then
                e.said = why
                log(head(place) .. ": " .. string.upper(e.s) .. " (" .. e.c .. ", request " .. e.r .. "): cannot be settled: " .. why
                    .. "; stays blocked (the user decides)") -- (the line within the log's 240)
            end
        end
    end

    -- 0.5.8: the user's choice on the F4 row (unknown_for_good, UNKNOWN_RULE "ask"): only for the record still waiting.
    local function choose(id, e0, paid)
        local e = B.pending[id]
        local place = H.by_id(id)
        local st = VL.status ~= nil and VL.status() or nil
        if (VL.ready ~= nil and not VL.ready()) or (type(st) == "table" and st.stopped == true) or (okD and type(DOORS) == "table"
            and DOORS.halted == true) then -- 0.5.8b (NOTE-4): nothing settled while Property is stopped or the core not ready
            log("pending " .. tostring(id) .. ": the choice came while Property is stopped or the core is not ready: ignored (press it again)")
            return
        end
        if e == nil or e ~= e0 or e.jw ~= "unknown_for_good" or e.choice ~= nil or place == nil
            or (B.purchase ~= nil and B.purchase.place.id == id) then
            log("pending " .. tostring(id) .. ": the choice \"" .. (paid and "it was paid" or "it was not paid") .. "\" came for a purchase no "
                .. "longer waiting for it: ignored")
            return
        end
        e.choice = paid
        log(head(place) .. ": the user says " .. (paid and "it was paid" or "it was not paid") .. " (the wallet can never know)")
        if paid then
            bought(id, place, e, "the user's choice: it was paid", H.clock())
        else
            not_bought(id, place, e, "the user's choice: it was not paid", "you said its payment did not go through.", H.clock())
        end
    end

    -- 0.5.8: the F4 rows "Payments waiting" (every purchase record), with the settling once a second.
    local function rows()
        local list = {}
        for id, e in pairs(B.pending) do
            if B.purchase == nil or B.purchase.place.id ~= id then
                local place = H.by_id(id)
                local short, long, ask = "waiting for the wallet", "Waiting for the wallet's word on the payment; not for sale meanwhile.", false
                if e.s == "paid" or e.choice ~= nil then
                    short, long = "being recorded", "Paid; the place is recorded as yours as soon as it can be."
                elseif e.jw == "unknown_for_good" then
                    ask = RULE == "ask" or e.sid == nil -- 0.5.8b (NOTE-2)
                    short, long = "result unknown", (e.sid == nil and "The result is unknown: the payment was made before the wallet "
                        .. "kept its outcomes." or "The result is unknown: the game closed during the payment (or the wallet no longer "
                        .. "has its record).") .. (ask and " Choose below what happened." or "")
                elseif e.jw == "partly" or e.said == "partly" then
                    short, long = "partly paid", "The wallet saw part of it applied: the money may have moved in part. It stays waiting."
                elseif e.said ~= nil and e.said ~= true and e.jw ~= "still_pending" then
                    short, long = "no word from the wallet", "It cannot be settled: " .. tostring(e.said) .. "."
                end
                list[#list + 1] = { key = id, text = (place and place.name or tostring(id)) .. ": buy $" .. money(e.p), short = short, long = long,
                    ask = ask, on_paid = function() choose(id, e, true) end, on_not = function() choose(id, e, false) end }
            end
        end
        table.sort(list, function(a, c) return tostring(a.key) < tostring(c.key) end)
        PRows.update(list)
    end

    -- Every tick: a record to try again; once a second the purchase records.
    function B.upkeep()
        local now = H.clock()
        local p = B.purchase
        if p ~= nil and p.state == "record" and p.next_step ~= nil and now >= p.next_step then
            p.next_step = nil
            complete()
        end
        if now < next_settle then
            return
        end
        next_settle = now + SETTLE_EVERY
        if next(B.pending) == nil then
            PRows.update({}) -- 0.5.8: rows left from a record settled meanwhile go (nothing sent when none shows)
            return
        end
        local b = VL.balance()
        if type(b) ~= "table" then
            rows()
            return
        end
        for id, e in pairs(B.pending) do
            settle(id, e, b, now)
        end
        rows() -- 0.5.8
    end

    -- At start: the purchase records from before (a self-test's are removed). True, n; or false, code.
    function B.load()
        local all, code = VL.own.all(NS_PENDING)
        if all == nil then
            return false, code
        end
        local n = 0
        for id, v in pairs(all) do
            if H.is_test_id(id) then
                VL.own.remove(NS_PENDING, id)
            elseif type(v) == "table" and B.pending[id] == nil then
                local s = (v.s == "asked" or v.s == "paid" or v.s == "void") and v.s or "pending" -- 0.5.7: paid, void
                local e = { s = s, r = finite(v.r) and v.r or 0, o = v.o,
                    p = finite(v.p) and v.p or 0, t = v.t, w = finite(v.w) and v.w or 0, b = v.b, c = tostring(v.c),
                    mine = false, at = H.clock(), sid = finite(v.sid) and v.sid or nil } -- 0.5.8: sid
                B.pending[id] = e
                n += 1
                log("purchase record of " .. tostring(id) .. " from before (" .. e.s .. ", " .. e.c .. ", money request id " .. e.r
                    .. ", $" .. money(e.p) .. "): not for sale until it is settled")
            end
        end
        return true, n
    end

    return B
end
