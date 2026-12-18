-- Vice Life Furniture 1.0.1: paying for a piece (scripts\lib\vicelife\furn_pay.luau), 2026-12-17.
-- The framework's money rules (Property's lib\vicelife\property_buy.luau is the pattern, this is the
-- furniture module's own code):
--   * RECORD FIRST: before a charge is asked, its record is written into the core's store (VL.own, namespace
--     "furn_pending", one key per purchase) and passed as the charge's MARK { ns, key }: the core writes the request id r,
--     the wallet's session sid and the outcome o into it, so a reload between the charge and its reply still settles it.
--     No record, no charge.
--   * A purchase becomes a saved piece ONLY with a confirmed charge: the reply ok, the core's o = "ok", the wallet's late
--     word "applied", or the wallet's outcome table "applied". Nothing is charged twice: a record that waits is never
--     asked again.
--   * Not enough money and every other refusal: nothing was taken; the piece goes and a notice says why (how much is
--     missing).
--   * NOT SURE (timeout, no_reply, result_unknown): the record waits ("pending"); its piece stays in the world see-through
--     and cannot be used until the record is settled: applied = the piece is the player's (saved, solid); not_seen /
--     not_done / never sent = removed; partly = it waits (the money may have moved in part); unknown_for_good =
--     lib\vicelife\pay_config.luau UNKNOWN_RULE ("ask": two F4 buttons "It was paid" / "It was not paid").
--     So a failed or uncertain payment never leaves the player without his money AND without the piece.
--   * Paid but the piece could not be saved (the store refused the write): the record is kept "paid" and the save is
--     tried again every second, this session or the next; never refunded, never charged again. A paid record whose
--     exact piece the store already holds is only removed (no second copy).
-- Record fields: s ("asked" | "pending" | "paid" | "void"), r, o, sid (the core's), p (price), pl (place id), k (the packed
-- piece, furn_store's format), n (the name, for the F4 row), t, w (the wallet's clock_ms when asked), b (cash + bank then),
-- c (the code).
--
--   local Pay = require("vicelife/furn_pay").new(VL, h)
--     h = { log(text), toast(text), clock() -> s, cfg, pack(piece) -> s, unpack(s) -> piece,
--           on_paid(rec) -> true when the piece is saved (rec.piece, rec.pl, rec.k),
--           on_gone(rec, code) (a waiting piece not bought: its object goes) }
--   Pay.buy(item, cb) -> true | false, words   item = { place, name, price, piece }; cb(result, rec, code) on the
--                                              module's tick: "paid" | "refused" | "waiting"
--   Pay.upkeep()      every tick (settles once a second, the F4 rows)
--   Pay.load()        once the core is ready: the records from before -> true, n | false, code
--   Pay.busy() -> bool (a charge in flight);  Pay.waiting() -> n (records not settled, the one in flight included)
--   Pay.pieces(place_id) -> { piece, ... }    the pieces of a place's records not settled
--   Pay.state_of(piece) -> "asked" | "pending" | "paid" | nil;  Pay.is_waiting(piece);  Pay.count_at(place_id)

local F = require("vicelife/kit")
local PC = require("vicelife/pay_config")

local NS = "furn_pending"
local SETTLE_EVERY = 1.0
local FOLLOW_S = 150.0 -- the wallet follows a move not sure 120 s, then gives its word

local PAY = {}

function PAY.new(VL, h)
    local Pay = { NS = NS }
    local log, toast, clock, finite = h.log, h.toast, h.clock, F.finite
    local RULE = (PC.UNKNOWN_RULE == "paid" or PC.UNKNOWN_RULE == "not_paid") and PC.UNKNOWN_RULE or "ask"
    local PRows = require("vicelife/pay_rows")(VL, (h.cfg and h.cfg.PAY_ROWS) or 7, log)
    local recs = {} -- key -> rec
    local flight = nil -- the purchase whose reply is awaited: { key, cb }
    local loaded = false -- the records from before are read (Pay.load): no purchase before that
    local next_settle = 0.0
    local serial = 0

    local function money(n)
        return F.dollars(n)
    end

    local function head(e)
        return "buy " .. tostring(e.id) .. " " .. tostring(e.n) .. " " .. money(e.p) .. " at " .. tostring(e.pl)
    end

    local function rec_of(e)
        return { s = e.s, r = e.r, o = e.o, sid = e.sid, p = e.p, pl = e.pl, k = e.k, n = e.n, t = e.t, w = e.w, b = e.b, c = e.c }
    end

    local function session_now()
        local v = VL.wallet_outcome ~= nil and VL.wallet_outcome(nil, 0) or nil
        return (type(v) == "table" and finite(v.session) and v.session > 0) and v.session or nil
    end

    -- The core's r, o, sid from the stored record into e.
    local function refresh(e)
        local v = VL.own.get(NS, e.id)
        if type(v) == "table" then
            e.r = finite(v.r) and v.r or e.r
            e.o = v.o
            e.sid = finite(v.sid) and v.sid or e.sid
        end
    end

    -- True once the record is gone from the store.
    local function clear(e)
        recs[e.id] = nil
        local ok, code = VL.own.remove(NS, e.id)
        if not ok then
            log("pay: the record " .. e.id .. " was NOT removed (" .. tostring(code) .. ")")
        end
        return ok == true
    end

    -- A settled record that could not be removed: kept "paid" (save tried again) or "void" (removed at the next start).
    local function keep(e, s)
        e.s = s
        if s == "paid" then
            recs[e.id] = e
        end
        refresh(e)
        local ok, code = VL.own.set(NS, e.id, rec_of(e))
        log("pay: " .. head(e) .. " kept as " .. s .. (ok and "" or (" (NOT written: " .. tostring(code) .. ")")))
    end

    local function tell(e, result, code)
        if flight ~= nil and flight.key == e.id then
            local cb = flight.cb
            flight = nil
            if type(cb) == "function" then
                local ok, err = pcall(cb, result, e, code)
                if not ok then
                    log("pay: the purchase's callback failed: " .. tostring(err))
                end
            end
        end
    end

    -- Paid: the piece saved, then the record goes. Not saved: kept "paid", tried again each second.
    local function bought(e, how)
        local ok = false
        local okc, res = pcall(h.on_paid, e)
        ok = okc and res == true
        if not ok then
            if e.s ~= "paid" then
                keep(e, "paid")
                log("pay: " .. head(e) .. ": paid (" .. how .. "), the piece not saved yet: tried again each second")
            end
            if e.told == nil then
                e.told = true
                tell(e, "paid")
            end
            return
        end
        if not clear(e) then
            keep(e, "paid") -- the store already holds the piece: the next try only removes the record
        end
        log("pay: " .. head(e) .. ": paid (" .. how .. "), saved")
        if e.told == nil then
            e.told = true
            tell(e, "paid")
        end
    end

    local function not_bought(e, how, words, code)
        if not clear(e) then
            keep(e, "void")
        end
        log("pay: " .. head(e) .. ": not bought (" .. how .. ")")
        if words ~= nil then
            toast(words)
        end
        if flight ~= nil and flight.key == e.id then
            tell(e, "refused", code)
        elseif h.on_gone ~= nil then
            pcall(h.on_gone, e, code)
        end
    end

    local function hold(e, r, code)
        refresh(e)
        local rid = type(r) == "table" and r.id or nil
        if finite(rid) and rid > 0 then
            e.r = rid
        end
        e.s, e.c, e.at = "pending", code, clock()
        local ok, scode = VL.own.set(NS, e.id, rec_of(e))
        log("pay: " .. head(e) .. ": " .. code .. " (request " .. tostring(e.r) .. "): WAITING for the wallet's word"
            .. (ok and "" or ("; the record NOT updated (" .. tostring(scode) .. ")")))
        toast("The payment for " .. e.n .. " is not confirmed yet. The piece waits, see-through, until it is.")
        tell(e, "waiting", code)
    end

    local function on_charge(e, r)
        if type(r) == "table" and r.ok == true then
            bought(e, "the charge's reply")
            return
        end
        local code = tostring(type(r) == "table" and r.code or r)
        if F.unsure(code) then
            hold(e, r, code)
            return
        end
        local words
        if code == "not_enough_money" then
            local total = type(r) == "table" and r.total or nil
            if not finite(total) then
                local b = VL.balance()
                total = b and b.total
            end
            if finite(total) and total < e.p then
                words = e.n .. " costs " .. money(e.p) .. ". You need " .. money(e.p - total) .. " more."
            else
                words = e.n .. " costs " .. money(e.p) .. ". You do not have enough money."
            end
        elseif code == "money_unavailable" then
            words = "Money is not available right now. " .. e.n .. " was not bought."
        elseif code == "money_changes_off" then
            words = "Money changes are paused right now. " .. e.n .. " was not bought."
        else
            words = e.n .. " was not bought. Nothing was taken. Try again in a moment." -- the code is in the log line below
        end
        not_bought(e, "the charge's reply: " .. code, words, code)
    end

    function Pay.busy()
        return flight ~= nil
    end

    function Pay.waiting()
        local n = 0
        for _, e in pairs(recs) do
            if e.s ~= "void" then
                n += 1
            end
        end
        return n
    end

    function Pay.loaded()
        return loaded
    end

    function Pay.buy(item, cb)
        if not loaded then
            return false, "Payments are not ready yet. Try again in a moment."
        end
        if flight ~= nil then
            return false, "Wait: the last purchase is still being paid."
        end
        local cfgw = (h.cfg and h.cfg.MAX_WAITING) or 3
        if Pay.waiting() >= cfgw then
            return false, "Wait until your earlier payments are settled (see F4, Vice Life)."
        end
        if type(item.price) ~= "number" or item.price < 1 or item.price ~= math.floor(item.price) then
            return false, "This piece has no price."
        end
        local packed = h.pack(item.piece)
        if packed == nil then
            return false, "This spot cannot be saved."
        end
        local b = VL.balance()
        local cm = type(b) == "table" and b.clock_ms or nil
        serial += 1
        local id = string.format("p%d_%d", (vise.time and vise.time.now and vise.time.now()) or 0, serial)
        local e = { id = id, s = "asked", r = 0, p = item.price, pl = item.place, k = packed, n = F.short(item.name or "a piece", 40),
            t = math.floor(clock()), w = finite(cm) and cm or 0, b = (type(b) == "table" and finite(b.total)) and b.total or nil,
            c = "asked", sid = session_now(), mine = true, at = clock(), piece = item.piece }
        local okr, rcode = VL.own.set(NS, id, rec_of(e))
        if not okr then
            log("pay: " .. head(e) .. ": NOT asked: the record could not be written (" .. tostring(rcode) .. ")")
            return false, "Could not buy it right now: the payment could not be recorded."
        end
        recs[id] = e
        flight = { key = id, cb = cb }
        log("pay: " .. head(e) .. ": asking (total " .. money(e.b) .. ")")
        local reason = F.short("furniture " .. e.n, 64)
        local sent, scode = VL.charge(item.price, reason, function(r)
            on_charge(e, r)
        end, { ns = NS, key = id })
        if not sent and scode ~= nil then
            log("pay: " .. head(e) .. ": the core refused the request at once (" .. tostring(scode) .. ")")
        end
        return true
    end

    -- Why a waiting record's outcome cannot come any more, or nil.
    local function lost(e, b, now)
        local cm = b.clock_ms
        local clock_ok = finite(cm) and cm > 0
        if e.s == "pending" and e.r <= 0 then
            return "no money request id"
        elseif e.s == "pending" and not clock_ok and not (e.mine and now - e.at <= 30) then
            return "the wallet gives no clock: no late word"
        elseif clock_ok and e.w > 0 and cm < e.w then
            return "a restart (the wallet's clock went back)"
        elseif e.s == "pending" and finite(b.late_id) and b.late_id > e.r then
            return "the late word names a later request"
        elseif now - e.at > FOLLOW_S then
            return (e.s == "asked" and "no outcome from the core" or "no late word") .. " in " .. FOLLOW_S .. " s"
        end
        return nil
    end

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

    -- The wallet's outcome table (wallet 1.1.5). True when it acted (or its table is not readable now).
    local function journal(e, b, now)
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
            log("pay: " .. head(e) .. ": the wallet's record of request " .. e.r .. " says " .. w)
        end
        e.jw = w
        if w == "applied" then
            bought(e, "the wallet's record: applied")
        elseif w == "not_seen" or w == "not_done" then
            not_bought(e, "the wallet's record: " .. w, e.n .. " was not bought: the payment did not go through.")
        elseif w == "unknown_for_good" and RULE ~= "ask" and e.sid ~= nil then
            if RULE == "paid" then
                bought(e, "unknown for good; the rule says paid")
            else
                not_bought(e, "unknown for good; the rule says not paid", e.n .. " was not bought: its payment is unknown.")
            end
        else
            return false
        end
        return true
    end

    local function settle(e, b, now)
        if flight ~= nil and flight.key == e.id then
            return -- its reply decides
        end
        if e.s == "paid" then
            bought(e, "paid before; saving again")
            return
        elseif e.s == "void" then
            if clear(e) then
                log("pay: " .. head(e) .. ": the record kept as void removed now")
            end
            return
        end
        local late = (e.r > 0 and b.late_id == e.r) and tostring(b.late) or nil
        if late == nil then
            refresh(e)
            late = (e.r > 0 and b.late_id == e.r) and tostring(b.late) or nil
        end
        local o = late == nil and e.o or nil
        if o == "ok" then
            bought(e, "the core's outcome in the record: ok")
            return
        elseif o ~= nil and not F.unsure(tostring(o)) then
            not_bought(e, "the core's outcome in the record: " .. tostring(o), e.n .. " was not bought. Nothing was taken.")
            return
        elseif o ~= nil and e.s == "asked" then
            e.s, e.c, e.at = "pending", tostring(o), now
            VL.own.set(NS, e.id, rec_of(e))
            log("pay: " .. head(e) .. ": the core's outcome " .. tostring(o) .. ": WAITING for the wallet's word")
            return
        end
        if late == "applied" then
            bought(e, "the wallet's late word: applied")
        elseif late == "not_seen" then
            not_bought(e, "the wallet's late word: not applied", e.n .. " was not bought: the payment did not go through.")
        elseif e.choice ~= nil then
            if e.choice then
                bought(e, "the player's choice: it was paid")
            else
                not_bought(e, "the player's choice: it was not paid", e.n .. " was not bought (you said its payment did not go through).")
            end
        elseif e.r <= 0 and restarted(e, b) then
            not_bought(e, "never sent (no request id; the game was restarted since)", nil)
        elseif late == nil and journal(e, b, now) then
            return
        elseif late ~= nil then
            if e.said ~= late then
                e.said = late
                log("pay: " .. head(e) .. ": the wallet's late word says " .. late .. ": NOT settled, it waits")
            end
        else
            local why = lost(e, b, now)
            if why ~= nil and e.said ~= why then
                e.said = why
                log("pay: " .. head(e) .. ": " .. string.upper(e.s) .. " cannot be settled: " .. why .. "; it waits (the player decides)")
            end
        end
    end

    local function choose(id, e0, paid)
        local e = recs[id]
        local st = VL.status ~= nil and VL.status() or nil
        if (VL.ready ~= nil and not VL.ready()) or (type(st) == "table" and st.stopped == true) then
            log("pay: the choice for " .. tostring(id) .. " came while the core is not ready: ignored (press it again)")
            return
        end
        if e == nil or e ~= e0 or e.jw ~= "unknown_for_good" or e.choice ~= nil or (flight ~= nil and flight.key == id) then
            log("pay: the choice for " .. tostring(id) .. " came for a payment no longer waiting for it: ignored")
            return
        end
        e.choice = paid
        log("pay: " .. head(e) .. ": the player says " .. (paid and "it was paid" or "it was not paid"))
        if paid then
            bought(e, "the player's choice: it was paid")
        else
            not_bought(e, "the player's choice: it was not paid", e.n .. " was not bought (you said its payment did not go through).")
        end
    end

    local function rows()
        local list = {}
        for id, e in pairs(recs) do
            if (flight == nil or flight.key ~= id) and e.s ~= "void" then
                local short, long, ask = "waiting for the wallet", "Waiting for the wallet's word on the payment; the piece waits, see-through.", false
                if e.s == "paid" then
                    short, long = "being saved", "Paid; the piece is saved as soon as it can be."
                elseif e.jw == "unknown_for_good" then
                    ask = RULE == "ask" or e.sid == nil
                    short, long = "result unknown", "The result is unknown: the game closed during the payment (or the wallet no longer "
                        .. "has its record)." .. (ask and " Choose below what happened." or "")
                elseif e.jw == "partly" or e.said == "partly" then
                    short, long = "partly paid", "The wallet saw part of it applied: the money may have moved in part. It waits."
                elseif e.said ~= nil and e.jw ~= "still_pending" then
                    short, long = "no word from the wallet", "It cannot be settled: " .. tostring(e.said) .. "."
                end
                table.insert(list, { key = id, text = F.short("Furniture " .. e.n .. " " .. money(e.p), 60), short = short, long = long,
                    ask = ask, on_paid = function() choose(id, e, true) end, on_not = function() choose(id, e, false) end })
            end
        end
        table.sort(list, function(a, c)
            return tostring(a.key) < tostring(c.key)
        end)
        PRows.update(list)
    end

    function Pay.upkeep()
        local now = clock()
        if now < next_settle then
            return
        end
        next_settle = now + SETTLE_EVERY
        if next(recs) == nil then
            PRows.update({})
            return
        end
        local b = VL.balance()
        if type(b) ~= "table" then
            rows()
            return
        end
        local keys = {}
        for id in pairs(recs) do
            table.insert(keys, id)
        end
        for _, id in ipairs(keys) do
            local e = recs[id]
            if e ~= nil then
                settle(e, b, now)
            end
        end
        rows()
    end

    function Pay.load()
        local all, code = VL.own.all(NS)
        if all == nil then
            return false, code
        end
        local n = 0
        for id, v in pairs(all) do
            if type(v) == "table" and recs[id] == nil then
                local s = (v.s == "asked" or v.s == "paid" or v.s == "void") and v.s or "pending"
                local e = { id = id, s = s, r = finite(v.r) and v.r or 0, o = v.o, sid = finite(v.sid) and v.sid or nil,
                    p = finite(v.p) and v.p or 0, pl = tostring(v.pl), k = tostring(v.k), n = tostring(v.n or "a piece"), t = v.t,
                    w = finite(v.w) and v.w or 0, b = v.b, c = tostring(v.c), mine = false, at = clock() }
                e.piece = h.unpack(e.k)
                recs[id] = e
                n += 1
                log("pay: record from before: " .. head(e) .. " (" .. e.s .. ", " .. e.c .. ", request " .. e.r .. ")")
            end
        end
        loaded = true
        return true, n
    end

    -- The pieces of a place's records not settled yet (waiting ones are shown see-through, paid-not-saved ones solid).
    function Pay.pieces(place_id)
        local out = {}
        for _, e in pairs(recs) do
            if e.pl == place_id and e.piece ~= nil and e.s ~= "void" then
                table.insert(out, e.piece)
            end
        end
        return out
    end

    -- "asked" | "pending" | "paid" for a record's piece; nil when no record holds it.
    function Pay.state_of(piece)
        for _, e in pairs(recs) do
            if e.piece == piece and e.s ~= "void" then
                return e.s
            end
        end
        return nil
    end

    function Pay.is_waiting(piece)
        local s = Pay.state_of(piece)
        return s == "asked" or s == "pending"
    end

    -- Records of a place not settled (for the per-place count before a purchase).
    function Pay.count_at(place_id)
        local n = 0
        for _, e in pairs(recs) do
            if e.pl == place_id and e.s ~= "void" then
                n += 1
            end
        end
        return n
    end

    function Pay.records()
        return recs
    end

    return Pay
end

return PAY
