-- Vice Life business safe (scripts\lib\vicelife\biz_safe.luau), 2026-12-11: the owner's safe, from Bar 0.3.3,
-- for every kind: its rows come from the kind's switches (R.rows: takings, stash, close). An installer,
-- called once at load after lib\vicelife\biz_base.luau: require("vicelife/biz_safe")(M, VL, R, P, K). Sets
-- M.rows_of, M.close_safe, M.refresh_rows, M.op_check, M.late_tick, M.list_event, M.cam, M.open_safe,
-- M.list_tick.
--   * The safe (within 1.5 m of the place's safe spot; a place without one has no safe): the game's list
--     (list_menu_helpers, stay_open), fixed rows, greyed when they cannot work, the amounts in toasts.
--     Collect / withdraw: the ledger first, then VL.refund (into the bank); deposit: VL.charge, then the
--     ledger. Not sure (timeout, no_reply, ..._result_unknown): the wallet is read 3 times over 15 s; not
--     seen: the ledger is put back (takings never past the cap); for 60 s, wherever the owner is (0.4.1;
--     not while the game has him or he is not readable), one move of exactly that amount (a late one) still
--     makes the ledger follow, once, else one line "unsure: the ledger may differ from the wallet by $X" (no
--     money row, no free goods meanwhile).
--   * 0.4.1: money moves only after the ledger is saved: collect / withdraw save first and pay nothing when
--     the save fails (the ledger back as it was in memory); a deposit charged whose ledger cannot be saved is
--     refunded (the stash back as it was).
--   * 0.4.2 (review N4, N5): a late collect / withdraw whose ledger cannot be saved is taken back (a charge;
--     the ledger as it was), as an unsaved deposit is refunded. A late move must look like the money plugin's
--     own (wallet\src\money.cpp): a refund adds the whole amount to the bank (cash the same) or, wallet 1.1.2+
--     when the bank is full, the whole amount to cash (the bank the same; never split); a charge takes cash
--     first and the rest from the bank (neither rises); a move of the same amount that does not is not taken.
--   * wallet 1.1.3 (review L4): a refund of an unsaved deposit or a take-back that the money side refuses
--     ("money_changes_off": the plugin has changes off after a move it could not confirm; "money_unavailable")
--     is told in a toast, not only in the log.
--   * A list call that fails: a native fault (its error names vise.native.call) closes the list once and
--     stops the module's game calls; a refusal closes the list, says so in a toast, the module carries on.
--   * Business 0.4.9 (job 19, review R1; core 0.3.4 gives the wallet's late word in VL.balance()): a move whose
--     result was not sure could pay out twice: put back after 15 s and 60 s of watching, its refund landing
--     later, the owner collecting again. Now the late word for its money request id settles it during the 3
--     reads (applied: done; not_seen: put back); not seen after them it is PENDING (store "biz_pending", key
--     the place: r = request id, a = the act, m = the amount, w = the wallet's clock_ms) and that place's money
--     rows wait until the late word: applied = the ledger follows (as a late move seen does), not_seen =
--     cleared. Nothing else clears it (the 60 s watch still makes the ledger follow a move seen); a pending
--     move whose late word cannot come (restart, no id, no clock, a later request's word, none 150 s on) stays and is
--     logged: the user decides. The 60 s watch no longer takes a refund seen whole in cash (late_like still
--     calls it the plugin's way, L3): the bank's room is the game's, so a pickup of the same amount looks the
--     same; the late word decides that one (the plugins that pay into cash, 1.1.2+, all give the late word).
--     Review P3 here too: an unsaved deposit's toast says its refund is asked; "went back" only from its ok.
--   * Business 0.4.10 (job 21, review N2, N3, S1; core 0.3.5): (N3) a move's record is written BEFORE its money is
--     asked (s = "asked", led = where the ledger is: "taken" for a collect / withdraw taken off, "back" once put
--     back, "none" for a deposit; not written: nothing moves) and the request carries it as its mark: the core
--     writes r (the request id) at the send and o (its code) at the end, so a reload in between still settles it
--     (o "ok" = done, a refusal = not done, the ledger put back if taken; unsure: the late word; none 150 s on:
--     logged, blocked). (N2) With a wallet that gives the late word (clock_ms > 0) only that word or the core's
--     code decides a move not sure: a spend or an income of the amount no longer counts; the balance reads and
--     the 60 s watch are for wallets before 1.1.2. (S1) A young pending deposit holds the free-goods watch
--     (M.pend_hold, in M.busy): its charge landing late is not goods to refund.
--   * Business 0.4.11 (job 23, review S-1, (a), N-2; core 0.3.6): a store write that fails no longer replays a move.
--     Each move has a number mv (in its record); every ledger change it makes carries a marker in the SAME save
--     (ledger mv = its number, ms = "taken" (off before the money), "back" (put back, pending), "done" (paid,
--     applied), "void" (not paid, applied)), so a record that could not be removed and comes back (this session or
--     after a restart) changes the ledger only if the marker says it was not applied (no second credit of a
--     deposit, no second put-back of a refused collect / withdraw), and led = taken is read from the marker, true
--     after a crash too. A refund / take-back for a ledger that cannot be saved goes only once the record is gone;
--     else the record is kept "paid" (the ledger follows when it can be saved). A settled record that cannot be
--     removed is kept "paid" / "void": a restart settles it from that, not "blocked" without the late word (N-2).
-- 0.4.12 (job 30): a collect or withdraw that went through says "Safe: $X taken" for 4 s; the money
-- machinery (records, markers, pending, late word) is 0.4.11's, unchanged. 0.4.12b (job 31): at a place whose safe is
-- the game's own, M.close_safe puts our prompt back in the same tick when the owner closed the list (Close / back).
-- 0.4.13 (job 36; core 0.3.7, wallet 1.1.5): the record also keeps sid (the wallet's session, the core writes it with r).
-- A pending move the late word and the core's code did not settle is looked up in the wallet's outcome table
-- (VL.wallet_outcome; not readable now: the next tick, nothing done): applied = paid, not_seen / not_done = not paid,
-- partly = as the late word's partly (blocked), still_pending = waits, unknown_for_good = lib\vicelife\pay_config.luau's
-- UNKNOWN_RULE ("ask": the F4 row's two buttons; "paid" / "not_paid": at once). No table (wallet 1.1.3): as 0.4.12e.
-- (Review N-a) a record with no request id whose wallet clock shows a restart since is provably unsent (core 0.3.6 writes
-- r before it sends): settled as not paid (the ledger from its marker). The F4 rows "Payments waiting"
-- (lib\vicelife\pay_rows.luau) list every pending move: the place, what, the amount, its state in plain words.
-- 0.4.13b (job 38, the review of 0.4.13): NOTE-1 the "asked" record is stamped with the wallet's session (when its table
-- is there): an r = 0 record from another session was never sent (a restart even when the new session's wallet clock
-- has passed the record's); without a stamp the clock rule as before. NOTE-2 a record without sid (before core 0.3.7 /
-- wallet 1.1.5) always asks the user, whatever UNKNOWN_RULE says. NOTE-4 a press of the row's buttons while the core is
-- not ready is ignored (logged; press again).

local HOLD_AFTER_OP = 1.5
local REOPEN_GAP = 1.5
local LATE_S = 60.0 -- after an unsure move not seen: a late move of its amount is watched this long
local FOLLOW_S = 150.0 -- 0.4.9: the wallet follows a move not sure 120 s (its kFollowMs), then gives its word
local NS_PEND = "biz_pending" -- 0.4.9 (R1): a move not sure, until the wallet's late word (see the header)
local PC = require("vicelife/pay_config") -- 0.4.13: UNKNOWN_RULE
local PAY_ROWS = 7 -- 0.4.13: rows of the F4 page for the payments waiting (the module's 8, one is the Business switch)
local ROWS_EVERY = 1.0

return function(M, VL, R, P, K)
    local log = M.log
    local fin, money, f0, f1 = R.finite, R.money, M.f0, M.f1
    local rows_cache = {}
    M.LATE_S = LATE_S
    M.pend = {} -- place id -> { s, r, o, a, m, w, led, at } a move in flight or not settled (0.4.10: see the header)
    local pend_read = false
    local RULE = (PC.UNKNOWN_RULE == "paid" or PC.UNKNOWN_RULE == "not_paid") and PC.UNKNOWN_RULE or "ask" -- 0.4.13
    local PRows = require("vicelife/pay_rows")(VL, PAY_ROWS, log) -- 0.4.13
    local rows_next = 0.0

    -- The safe's rows of place id (by its kind).
    function M.rows_of(id)
        local kind = P.PLACES[id].kind
        local rows = rows_cache[kind]
        if rows == nil then
            rows = R.rows(K.KINDS[kind])
            rows_cache[kind] = rows
        end
        return rows
    end

    local function amounts(id, e, prefix)
        return R.amounts_text(e, M.price_of(id), prefix, not K.KINDS[P.PLACES[id].kind].takings)
    end
    M.amounts = amounts

    local function rows_for(rows, e, bal)
        local out, en = {}, {}
        for i, r in ipairs(rows) do
            en[i] = R.safe_check(r, e, bal) ~= nil
            out[i] = { text = r.text, enabled = en[i] }
        end
        return out, en
    end

    local function en_text(en)
        local s = ""
        for i = 1, #en do
            s = s .. (en[i] and "1" or "0")
        end
        return s
    end

    local function list_fault(what, err)
        local e = tostring(err)
        log("safe: the list's " .. what .. " failed: " .. e)
        M.list = nil
        M.reopen_at = M.clock + REOPEN_GAP
        if M.LM ~= nil then
            pcall(M.LM.close)
        end
        if string.find(e, "vise.native.call", 1, true) then
            M.stop_now("a fault in the list menu (" .. what .. ")")
        else
            log("safe: a refusal, not a fault: the list is closed, the module carries on")
            M.toast("The safe can't open right now", 5)
        end
    end

    function M.refresh_rows()
        local L = M.list
        if L == nil or M.stop ~= nil or M.LM == nil then
            return
        end
        local _, en = rows_for(L.rows, M.ledger[L.place], M.balance())
        for i = 1, #en do
            if en[i] ~= L.en[i] then
                local okc, ok, why = pcall(M.LM.set_enabled, i, en[i])
                if not (okc and ok) then
                    list_fault("set_enabled (row " .. i .. ")", okc and why or ok)
                    return
                end
                L.en[i] = en[i]
            end
        end
        log("safe rows " .. en_text(L.en))
    end

    function M.close_safe(why)
        if M.list == nil then
            return
        end
        local pl = P.PLACES[M.list.place]
        M.list = nil
        M.reopen_at = M.clock + REOPEN_GAP
        local ok, err = pcall(M.LM.close)
        log("safe closed (" .. why .. ")" .. (ok and "" or (": the close raised " .. tostring(err))))
        -- 0.4.12b (review SHOULD-2): where the safe is the game's own (its BREAK OPEN on the same button) our prompt is
        -- back in this same tick when the owner closed the list, not at the next look (up to 0.5 s later)
        if pl ~= nil and pl.game_safe and (why == "Close" or why == "back") and M.enabled and M.stop == nil and M.away == nil
            and M.prompt_upkeep ~= nil then
            M.prompt_upkeep()
        end
    end

    -- wallet 1.1.3 (review L4): a compensating move the money side refused, in a toast too.
    local function refused_toast(code, text)
        code = tostring(code)
        if code == "money_changes_off" then
            M.toast(text .. ": money changes are paused right now", 8)
        elseif code == "money_unavailable" then
            M.toast(text .. ": money is not available right now", 8)
        end
    end

    -- 0.4.10 (N3): a move's record in the store ("biz_pending", key the place), written BEFORE its money is asked;
    -- the core writes r (the money request id) at the send and o (its code) at the end into it. 0.4.11: mv.
    local function rec_of(q)
        return { s = q.s, r = q.r, o = q.o, a = q.a, m = q.m, w = q.w, led = q.led, mv = q.mv, sid = q.sid } -- 0.4.13: sid (the core's)
    end

    -- quiet: a move that ended at once (its record told only when it cannot be removed). 0.4.11 (job 23): true once
    -- the record is gone (the move leaves M.pend either way).
    local function pend_clear(id, why, quiet)
        M.pend[id] = nil
        local ok, code = VL.own.remove(NS_PEND, id)
        if not (ok and quiet) then
            log("safe " .. (quiet and "record" or "pending") .. " at " .. id .. " cleared (" .. why .. ")"
                .. (ok and "" or ("; the record NOT removed (" .. tostring(code) .. ")")))
        end
        return ok == true
    end

    -- The core's r and o from the store into q (they are the core's: a write of q keeps them).
    local function rec_read(id, q)
        local v = VL.own.get(NS_PEND, id)
        if type(v) == "table" then
            if (not fin(q.r) or q.r <= 0) and fin(v.r) and v.r > 0 then
                q.r = v.r
            end
            if q.o == nil and v.o ~= nil then
                q.o = tostring(v.o)
            end
            if q.sid == nil and fin(v.sid) then -- 0.4.13: the wallet's session, written by core 0.3.7 with r
                q.sid = v.sid
            end
        end
    end

    -- 0.4.11 (job 23, S-1): where the ledger is for move q by its marker (mv = the move's number, written into the
    -- ledger entry in the same save that changes it): "taken" (off, before its money), "back" (put back, pending),
    -- "done" (paid, applied), "void" (not paid, applied), or nil (not touched by it). A record from before 0.4.11 has
    -- no mv: none (its led counts, as in 0.4.10).
    local function mark_of(id, q)
        local e = M.ledger[id]
        if q.mv == nil or e == nil or e.mv ~= q.mv then
            return nil
        end
        return e.ms
    end

    -- 0.4.11: q's record rewritten as s ("paid": its money moved, the ledger follows when it can be saved, never a
    -- refund or a take-back; "void": not paid, the ledger as before the move, put back if its marker still says
    -- taken) and kept, so a restart settles it from the record and the marker alone (review N-2: not "blocked" for
    -- want of the late word); settle_to reads the marker, so neither applies a ledger change twice.
    local function keep(id, q, s, pend)
        q.s, q.said = s, nil
        if pend then -- (tried again from pend_tick every 5 s)
            q.next = M.clock + 5
            M.pend[id] = q
        end
        rec_read(id, q)
        local ok, code = VL.own.set(NS_PEND, id, rec_of(q))
        log("safe pending at " .. id .. ": kept as " .. s .. (ok and "" or (" (NOT written: " .. tostring(code) .. ")")))
    end

    -- 0.4.11: a settled move's record goes; one that cannot be removed is kept "paid" / "void" (not one from before
    -- 0.4.11: without its marker a restart could not tell an applied ledger change).
    local function close(id, q, paid, why, quiet)
        if not pend_clear(id, why, quiet) and q.mv ~= nil then
            keep(id, q, paid and "paid" or "void", false)
        end
    end

    -- 0.4.11: a paid move whose ledger change cannot be saved: true when it stays as its record "paid" (kept now
    -- because the record cannot be removed, or kept before: then no second try to remove it), tried again every 5 s
    -- from pend_tick, said once, never compensated; false when the record is gone (the caller compensates).
    local function paid_later(id, q, what)
        if q.s ~= "paid" then
            if pend_clear(id, what .. ": not saved") then
                return false
            end
            log("safe " .. what .. ": the ledger could not be saved, its record not removed: no refund or take-back; the ledger "
                .. "follows when it can be saved")
            keep(id, q, "paid", true)
        else
            q.next = M.clock + 5
            M.pend[id] = q
            if q.said ~= "paid" then
                log("safe " .. what .. ": paid, the ledger still not saved: tried again every 5 s")
            end
        end
        q.said = "paid"
        return true
    end

    -- 0.4.1: a deposit that went through goes into the stash, saved; the save failed: the stash back as it was
    -- and the charge refunded. Returns true when it is in the stash. 0.4.11 (job 23, S-1): its marker in the same
    -- save (a record left behind does not credit it again); not saved: the refund only once its record is gone
    -- (q given), else the record is kept "paid" (credited when the ledger can be saved, no refund).
    local function credit_deposit(id, e, amount, why, q)
        local s0, mv0, ms0 = e.s, e.mv, e.ms
        e.s += amount
        if q ~= nil and q.mv ~= nil then
            e.mv, e.ms = q.mv, "done"
        end
        if M.save(id, why) then
            return true
        end
        e.s, e.mv, e.ms = s0, mv0, ms0
        if q ~= nil and paid_later(id, q, "deposit " .. money(amount)) then
            return false, "not saved: credited later"
        end
        local kind = P.PLACES[id].kind
        log("safe deposit " .. money(amount) .. ": the ledger could not be saved: the stash stays " .. money(e.s)
            .. " and the charge is refunded")
        local refused = "The deposit of " .. money(amount) .. " was not saved and could not be refunded"
        local queued, code = VL.refund(amount, kind .. " stash " .. id .. " not saved", function(r)
            local ok = type(r) == "table" and r.ok == true
            log("safe deposit " .. money(amount) .. " refund (not saved): " .. (ok and "ok"
                or ("FAILED: " .. tostring(type(r) == "table" and r.code or r))))
            if ok then -- 0.4.9 (P3, as Property's): "went back" only from the refund's ok result
                M.toast("The deposit of " .. money(amount) .. " went back to you", 6)
            else
                refused_toast(type(r) == "table" and r.code or r, refused)
            end
        end)
        if not queued then -- (the callback still comes, with this code: the toast is there)
            log("safe deposit " .. money(amount) .. " refund (not saved) not queued: " .. tostring(code))
        end
        return false, "not saved: the refund is asked"
    end

    -- The end of a safe move: ok = the money moved. Not ok: the ledger is put back (takings up to the cap). Its
    -- record goes, unless the move is left PENDING (op.pend, op_check: then it says the ledger is put back).
    -- 0.4.11 (job 23, S-1): the put-back carries the move's marker ("void"; "back" when pending) in its save; not
    -- saved, the ledger stays off (in memory too) and the record stays ("void", or pending): pend_tick puts the
    -- ledger back from it every 5 s. A record that cannot be removed is kept "paid" / "void" (close).
    local function op_finish(op, ok, code, total)
        M.op = nil
        M.hold_until = M.clock + HOLD_AFTER_OP
        local e = M.ledger[op.id]
        if e == nil then -- the ledger went away meanwhile (only the real test's clean-up removes one)
            log("safe " .. op.act .. " " .. money(op.amount) .. ": " .. (ok and "done" or "not done") .. "; the ledger of " .. op.id
                .. " is gone, nothing written")
            pend_clear(op.id, "the ledger is gone")
            return
        end
        local q = M.pend[op.id]
        local prefix, kept, unsaved = nil, false, false
        if ok and op.act == "deposit" then
            local got, how = credit_deposit(op.id, e, op.amount, "deposit", q)
            if not got then -- 0.4.9 (P3): "refunded" only from its result; 0.4.11: or its record kept paid
                ok, code, kept = false, how, true
            end
        end
        if ok then
            if op.act == "deposit" then
                M.stats.deposited += op.amount
                prefix = "Deposited " .. money(op.amount)
            elseif op.act == "collect" then
                M.stats.collected += op.amount
                prefix = "Collected " .. money(op.amount)
            else
                M.stats.withdrawn += op.amount
                prefix = "Withdrew " .. money(op.amount)
            end
        else
            M.stats.ops_failed += 1
            if kept then
                -- the stash is as it was (credit_deposit: its refund asked, or its record kept paid)
            elseif op.act ~= "deposit" then
                local t0, s0, mv0, ms0 = e.t, e.s, e.mv, e.ms
                if op.act == "collect" then
                    e.t = R.put_back(e.t, op.amount, M.price_of(op.id))
                else
                    e.s += op.amount
                end
                local marked = q ~= nil and q.mv ~= nil
                if marked then
                    e.mv, e.ms = q.mv, op.pend and "back" or "void"
                end
                if not M.save(op.id, op.act == "collect" and "collect failed: back in the safe, up to its cap"
                    or "withdraw failed: back in the stash") and marked then
                    e.t, e.s, e.mv, e.ms = t0, s0, mv0, ms0 -- 0.4.11: as stored (off); put back from its record
                    unsaved = true
                end
            end
            prefix = code == "not saved: credited later" and ("Paid " .. money(op.amount) .. "; the safe shows it once it can be saved")
                or ("That did not go through (" .. code .. ")")
        end
        log("safe " .. op.act .. " " .. money(op.amount) .. ": " .. (ok and "done" or ("NOT done: " .. code)) .. " in "
            .. f1(M.clock - op.t) .. " s; wallet " .. money(total))
        if kept or q == nil then
            -- (credit_deposit removed its record or kept it paid)
        elseif op.pend then
            q.led = (op.act == "deposit" and "none") or (unsaved and "taken") or "back" -- (put back above, if saved)
            rec_read(op.id, q)
            local okp, pcode = VL.own.set(NS_PEND, op.id, rec_of(q))
            log("safe pending at " .. op.id .. ": " .. q.a .. " " .. money(q.m) .. ", money request id " .. f0(q.r)
                .. (q.led == "none" and ", the stash as it was" or (unsaved and ", the ledger NOT put back (not saved)" or ", the ledger put back"))
                .. (okp and "" or ("; the record NOT updated (" .. tostring(pcode) .. ")")))
        elseif unsaved then
            log("safe " .. op.act .. " " .. money(op.amount) .. ": the ledger could not be saved: put back from its record every 5 s")
            q.at = M.clock
            keep(op.id, q, "void", true)
        else
            close(op.id, q, ok, ok and "done" or "not done", true)
        end
        M.stats.ops += 1
        if ok and op.act ~= "deposit" then
            M.toast("Safe: " .. money(op.amount) .. " taken", 4) -- 0.4.12: the user's words for money taken out (collect, withdraw)
        else
            M.toast(amounts(op.id, e, prefix), 6)
        end
        M.refresh_rows()
    end

    local function op_done(op, res)
        local ok = type(res) == "table" and res.ok == true
        local code = type(res) == "table" and tostring(res.code) or "no_reply"
        if not ok and R.unsure(code) then
            op.checks, op.next, op.code = 0, M.clock, code
            op.rid = type(res) == "table" and res.id or nil -- 0.4.9: the late word names it
            log("safe " .. op.act .. " " .. money(op.amount) .. ": " .. code .. ", not sure: the wallet is read 3 times over 15 s first")
            return
        end
        op_finish(op, ok, code, type(res) == "table" and res.total or nil)
    end

    -- A move whose result was not sure: read at 0, 5 and 15 s. The wallet's late word for its request decides, or
    -- the core's code in its record (a reply that never came: no_reply). 0.4.10 (N2): with a wallet that gives the
    -- late word (1.1.2+: clock_ms) nothing else does (a spend or an income of the amount is not the move); a wallet
    -- without it is read as before (seen = done; else for LATE_S one late move of exactly its amount is taken). Not
    -- decided after the 3 reads: the ledger put back and PENDING (its record stays, see pend_tick).
    function M.op_check()
        local op = M.op
        if op == nil or op.checks == nil or M.clock < op.next then
            return
        end
        op.checks += 1
        local b = M.balance()
        local t = b and b.total
        local q = M.pend[op.id]
        if q ~= nil then
            rec_read(op.id, q)
            if (not fin(op.rid) or op.rid <= 0) and fin(q.r) and q.r > 0 then
                op.rid = q.r -- a reply without the id: the core's record has it
            end
        end
        local lw = (b ~= nil and fin(op.rid) and op.rid > 0 and b.late_id == op.rid) and tostring(b.late) or nil
        if lw == "applied" or lw == "not_seen" then -- 0.4.9: the wallet's late word decides
            log("safe " .. op.act .. " " .. money(op.amount) .. ": the wallet's late word for request " .. f0(op.rid) .. ": " .. lw)
            op_finish(op, lw == "applied", op.code .. (lw == "applied" and "" or ", not applied"), t)
            return
        end
        local o = q and q.o
        if o ~= nil and (o == "ok" or not R.unsure(o)) then -- 0.4.10: the core's code (its reply never came)
            log("safe " .. op.act .. " " .. money(op.amount) .. ": the core's record says " .. o)
            op_finish(op, o == "ok", o == "ok" and op.code or o, t)
            return
        end
        local word = b ~= nil and fin(b.clock_ms) and b.clock_ms > 0 -- N2: its late word will come
        local seen = not word and R.op_seen(op.act, op.amount, op.total0, t, M.away ~= nil)
        log("safe " .. op.act .. " " .. money(op.amount) .. ": read " .. op.checks .. "/3, wallet " .. money(op.total0) .. " -> "
            .. money(t) .. (word and ": the wallet's late word decides" or (seen and ": the money moved" or ": not seen")))
        if seen then
            op_finish(op, true, op.code, t)
        elseif op.checks >= 3 then
            if not word then -- a wallet without the late word: a late move of the amount is watched (late_tick)
                M.late = { id = op.id, act = op.act, amount = op.amount, last = (fin(t) and t > 0 and fin(b.bank)) and b or nil,
                    till = M.clock + LATE_S }
            end
            if q == nil then -- (start_op wrote one; this is only in case it went away)
                q = { s = "pending", r = 0, a = op.act, m = op.amount, w = 0, led = "taken" }
                M.pend[op.id] = q
            end
            q.s, q.at = "pending", M.clock
            q.r = (fin(op.rid) and op.rid > 0) and op.rid or (fin(q.r) and q.r or 0)
            op.pend = true
            log("safe " .. op.act .. " " .. money(op.amount) .. ": PENDING at " .. op.id .. " (money request id " .. f0(q.r) .. "): its money "
                .. "rows wait for the wallet's late word")
            op_finish(op, false, op.code .. (word and ", no late word yet" or ", not seen"), t)
        else
            op.next = M.clock + 5 * op.checks
        end
    end

    -- 0.4.2 (N5): does the move from a to b (two balance reads) look like the plugin's own for act?
    -- wallet 1.1.3 review L3: a refund (collect / withdraw) lands whole in the bank, or whole in cash when the
    -- bank is full (wallet 1.1.2+); never split.
    local function late_like(act, amount, a, b)
        local dc, db = b.cash - a.cash, b.bank - a.bank
        if math.abs((b.total - a.total) - (act == "deposit" and -amount or amount)) >= 0.5 then
            return false
        end
        if act == "deposit" then
            return dc < 0.5 and db < 0.5 and math.abs(dc + db + amount) < 0.5
        end
        return (math.abs(dc) < 0.5 and math.abs(db - amount) < 0.5) or (math.abs(db) < 0.5 and math.abs(dc - amount) < 0.5)
    end
    M.late_like = late_like

    -- 0.4.2 (N4): a late collect / withdraw whose ledger cannot be saved: the money taken back (a charge; the
    -- free-goods watch held off meanwhile), as an unsaved deposit is refunded.
    local function take_back(id, act, amount)
        log("safe " .. act .. " " .. money(amount) .. ": it came late but the ledger could not be saved: the ledger stays and "
            .. "the money is taken back")
        M.hold_until = M.clock + 15
        local refused = "The late " .. act .. " of " .. money(amount) .. " was not saved and could not be taken back"
        local queued, code = VL.charge(amount, P.PLACES[id].kind .. " late " .. act .. " " .. id .. " not saved", function(r)
            M.hold_until = M.clock + HOLD_AFTER_OP
            local ok = type(r) == "table" and r.ok == true
            log("safe " .. act .. " " .. money(amount) .. " taken back (not saved): " .. (ok
                and "ok" or ("FAILED: " .. tostring(type(r) == "table" and r.code or r))))
            if not ok then
                refused_toast(type(r) == "table" and r.code or r, refused)
            end
        end)
        if not queued then -- (the callback still comes, with this code: the toast is there)
            log("safe " .. act .. " " .. money(amount) .. " take-back (not saved) not queued: " .. tostring(code))
        end
    end

    -- The ledger follows a move that came late (a deposit credited, a collect / withdraw taken off): a pair seen
    -- (below) or the wallet's late word (0.4.9). 0.4.11 (job 23): q = its record, if any: the change carries its
    -- marker ("done") in the save and the record goes after it; not saved, a compensation (refund / take-back) only
    -- once the record is gone, else the record is kept "paid" (the ledger follows when it can be saved).
    local function follow(id, act, amount, t, how, q)
        local e = M.ledger[id]
        if e == nil then
            if q ~= nil then
                pend_clear(id, how .. "; the ledger is gone")
            end
            return
        end
        local again = q ~= nil and q.said == "paid" -- 0.4.11: a kept-paid move tried again (said once)
        if not again then
            log("safe " .. act .. " " .. money(amount) .. ": " .. how .. " (to " .. money(t) .. "): the ledger follows")
        end
        if act == "deposit" then
            local got, what = credit_deposit(id, e, amount, "late deposit", q)
            if not got then
                if not again then
                    M.toast(amounts(id, e, what == "not saved: credited later" and "Paid; the safe shows it once it can be saved"
                        or "That did not go through (not saved)"), 6)
                    M.refresh_rows()
                end
                return
            end
        else
            local t0, s0, mv0, ms0 = e.t, e.s, e.mv, e.ms
            if act == "collect" then
                e.t = math.max(0, e.t - amount)
            else
                e.s = math.max(0, e.s - amount)
            end
            if q ~= nil and q.mv ~= nil then
                e.mv, e.ms = q.mv, "done"
            end
            if not M.save(id, "late " .. act) then
                e.t, e.s, e.mv, e.ms = t0, s0, mv0, ms0
                if q ~= nil and paid_later(id, q, act .. " " .. money(amount)) then
                    if not again then
                        M.toast(amounts(id, e, "Paid; the safe shows it once it can be saved"), 6)
                        M.refresh_rows()
                    end
                    return
                end
                take_back(id, act, amount)
                M.toast(amounts(id, e, "That did not go through (not saved)"), 6)
                M.refresh_rows()
                return
            end
        end
        if q ~= nil then
            close(id, q, true, how)
        end
        M.toast(amounts(id, e, "It went through after all"), 6)
        M.refresh_rows()
    end

    -- Why a pending move cannot be settled any more, or nil. 0.4.10: an "asked" one (its money asked; this
    -- session's reply never came, or the module was reloaded meanwhile) waits FOLLOW_S for the core's code.
    local function lost(q, b)
        if q.s == "asked" and q.o == nil then
            if M.clock - q.at > FOLLOW_S then
                return "no outcome from the core " .. f0(FOLLOW_S) .. " s on (a core before 0.3.5 does not write it)"
            end
            return nil
        elseif q.r <= 0 then
            return "no money request id"
        elseif b == nil then
            return nil
        elseif not fin(b.clock_ms) or b.clock_ms <= 0 then
            return "the wallet gives no clock (before 1.1.2): no late word"
        elseif q.w > 0 and b.clock_ms < q.w then
            return "the game was restarted since"
        elseif fin(b.late_id) and b.late_id > q.r then
            return "the late word now names a later request"
        elseif M.clock - q.at > FOLLOW_S then
            return "no late word " .. f0(FOLLOW_S) .. " s on (the wallet follows a move 120 s)"
        end
        return nil
    end

    -- 0.4.10 (N3): a pending move settled: paid = its money moved. led says where its ledger is: "taken" (a
    -- collect / withdraw taken off before its money was asked), "back" (put back), "none" (a deposit).
    -- 0.4.11 (job 23, S-1): with a marker (mv) the ledger's own marker says where it is (so led = taken holds after a
    -- crash too), and a move already applied ("done" / "void": its record could not be removed then) changes
    -- nothing again: its record only goes. Every ledger change carries the marker in its save, before the record goes.
    local function settle_to(id, q, paid, how, total)
        if M.late ~= nil and M.late.id == id then
            M.late = nil
        end
        local e = M.ledger[id]
        local st = mark_of(id, q)
        local led = q.led
        if q.mv ~= nil then
            led = (st == "taken" or st == "done") and "taken" or (q.a == "deposit" and "none" or "back")
        end
        if st == "done" or st == "void" then
            log("safe " .. q.a .. " " .. money(q.m) .. ": " .. how .. ": applied before (the ledger's marker: " .. st .. "), not again")
            close(id, q, st == "done", how)
        elseif q.a == "deposit" then
            if paid then
                follow(id, "deposit", q.m, total, how, q)
            else
                close(id, q, false, how)
            end
        elseif paid and led == "taken" then
            close(id, q, true, how)
            log("safe " .. q.a .. " " .. money(q.m) .. ": " .. how .. ": done (the ledger had it off already)")
            if e ~= nil then
                M.toast(amounts(id, e, "It went through"), 6)
                M.refresh_rows()
            end
        elseif paid then
            follow(id, q.a, q.m, total, how, q)
        elseif led == "taken" and e ~= nil then -- not paid: the ledger back as it was, saved before the record goes
            local t0, s0, mv0, ms0 = e.t, e.s, e.mv, e.ms
            if q.a == "collect" then
                e.t = R.put_back(e.t, q.m, M.price_of(id))
            else
                e.s += q.m
            end
            if q.mv ~= nil then
                e.mv, e.ms = q.mv, "void"
            end
            if not M.save(id, q.a .. " not done: back") then
                e.t, e.s, e.mv, e.ms = t0, s0, mv0, ms0
                q.next = M.clock + 5
                if q.said ~= "unsaved" then
                    q.said = "unsaved"
                    log("safe pending at " .. id .. ": " .. how .. ", but the ledger could not be saved: tried again every 5 s")
                end
                return
            end
            close(id, q, false, how)
            log("safe " .. q.a .. " " .. money(q.m) .. ": " .. how .. ": not done, the ledger is back")
            M.toast(amounts(id, e, "That did not go through"), 6)
            M.refresh_rows()
        else
            close(id, q, false, how)
        end
    end

    -- 0.4.13b (NOTE-1): the wallet's session now (wallet 1.1.5's table through the core), or nil (no table, not readable).
    local function session_now()
        local v = VL.wallet_outcome ~= nil and VL.wallet_outcome(nil, 0) or nil
        return (type(v) == "table" and fin(v.session) and v.session > 0) and v.session or nil
    end

    -- 0.4.13 (review N-a): the wallet's clock below the record's: the game was restarted since it was written. 0.4.13b
    -- (NOTE-1): a record with its session: another session now is a restart (the clock rule when the table is not read).
    local function restarted(q, b)
        if q.sid ~= nil then
            local ses = session_now()
            if ses ~= nil then
                return ses ~= q.sid
            end
        end
        return b ~= nil and fin(b.clock_ms) and b.clock_ms > 0 and fin(q.w) and q.w > 0 and b.clock_ms < q.w
    end

    -- 0.4.13 (job 36): the wallet's outcome table for pending move q (wallet 1.1.5, core 0.3.7). True when it acted
    -- (settled it, or its table is not readable this tick: nothing done, read again next tick); false: no word from it
    -- (no request id, no table: as 0.4.12e; still_pending; partly; unknown_for_good under "ask": the F4 row's buttons).
    -- q.jw keeps its last word (the F4 row's state). A record without sid (written by a core before 0.3.7, or sent while
    -- the table could not be read) is looked up only once the old rules say its late word cannot come (lost): before
    -- that its word may still come in this session.
    local function journal(id, q, b)
        if q.r <= 0 or VL.wallet_outcome == nil or (q.sid == nil and lost(q, b) == nil) then
            return false
        end
        local v, code = VL.wallet_outcome(q.sid, q.r)
        if type(v) ~= "table" then
            if code == "not_readable" then
                return true -- the wallet showed its table before: read again on the next tick before acting
            end
            q.jw = nil
            return false
        end
        local w = tostring(v.outcome)
        if q.jw ~= w then
            log("safe pending at " .. id .. " (" .. q.a .. " " .. money(q.m) .. ", money request id " .. f0(q.r) .. "): the wallet's record says " .. w)
        end
        q.jw = w
        local total = (VL.balance() or {}).total
        if w == "applied" then
            settle_to(id, q, true, "the wallet's record: applied", total)
        elseif w == "not_seen" or w == "not_done" then
            settle_to(id, q, false, "the wallet's record: " .. w, total)
        elseif w == "unknown_for_good" and RULE ~= "ask" and q.sid ~= nil then -- 0.4.13b (NOTE-2): no sid: always asked
            settle_to(id, q, RULE == "paid", "the wallet's record: unknown for good; the rule says " .. RULE, total)
        else
            return false
        end
        return true
    end

    -- 0.4.13: the user's choice on the F4 row (unknown_for_good, UNKNOWN_RULE "ask"): only for the move still waiting.
    local function choose(id, q0, paid)
        local q = M.pend[id]
        if not VL.ready() then -- 0.4.13b (NOTE-4): nothing settled while the core is not ready
            log("safe pending at " .. id .. ": the choice came while the core is not ready: ignored (press it again)")
            return
        end
        if q == nil or q ~= q0 or q.jw ~= "unknown_for_good" or q.choice ~= nil or (M.op ~= nil and M.op.id == id) then
            log("safe pending at " .. id .. ": the choice \"" .. (paid and "it was paid" or "it was not paid") .. "\" came for a move no longer waiting "
                .. "for it: ignored")
            return
        end
        q.choice = paid
        log("safe pending at " .. id .. " (" .. q.a .. " " .. money(q.m) .. "): the user says " .. (paid and "it was paid" or "it was not paid")
            .. " (the wallet can never know)")
        settle_to(id, q, paid, "the user's choice: " .. (paid and "paid" or "not paid"), (VL.balance() or {}).total)
    end

    -- 0.4.13: for the in-game check (lib\vicelife\pay_check.luau): the F4 row's choice for the move now waiting at id.
    function M.pay_choose(id, paid)
        choose(id, M.pend[id], paid)
    end

    -- 0.4.13: the F4 rows "Payments waiting", once a second.
    local function rows_tick()
        if M.clock < rows_next then
            return
        end
        rows_next = M.clock + ROWS_EVERY
        local list = {}
        for id, q in pairs(M.pend) do
            if M.op == nil or M.op.id ~= id then
                local name = P.PLACES[id] and P.PLACES[id].name or id
                local what = q.a == "deposit" and "safe deposit" or "safe take"
                local short, long, ask = "waiting for the wallet", "Waiting for the wallet's word on it; its money rows wait.", false
                if q.s == "paid" or q.s == "void" or q.choice ~= nil then
                    short, long = "being settled", "Settled; the ledger is saved as soon as it can be."
                elseif q.jw == "unknown_for_good" then
                    ask = RULE == "ask" or q.sid == nil -- 0.4.13b (NOTE-2)
                    short, long = "result unknown", (q.sid == nil and "The result is unknown: the payment was made before the wallet "
                        .. "kept its outcomes." or "The result is unknown: the game closed during the payment (or the wallet no longer "
                        .. "has its record).") .. (ask and " Choose below what happened." or "")
                elseif q.jw == "partly" or q.said ~= nil and string.find(q.said, "partly", 1, true) then
                    short, long = "partly paid", "The wallet saw part of it applied: the money may have moved in part. It stays waiting."
                elseif q.said ~= nil and q.jw ~= "still_pending" then
                    short, long = "no word from the wallet", "It cannot be settled: " .. q.said .. "."
                end
                list[#list + 1] = { key = id, text = name .. ": " .. what .. " " .. money(q.m), short = short, long = long, ask = ask,
                    on_paid = function() choose(id, q, true) end, on_not = function() choose(id, q, false) end }
            end
        end
        table.sort(list, function(a, c) return a.key < c.key end)
        PRows.update(list)
    end

    -- 0.4.9 (R1): the pending moves (read from the store once the ledger is), settled by the wallet's late word
    -- or (0.4.10, N3) by the core's code in the record (ok: done; a refusal: not done); the move in flight waits.
    local function pend_tick()
        if not pend_read then
            local all = M.ledger_loaded and VL.own.all(NS_PEND) or nil
            if type(all) ~= "table" then
                return
            end
            pend_read = true
            for id, v in pairs(all) do
                if type(v) == "table" and P.PLACES[id] ~= nil and M.pend[id] == nil then
                    local a = tostring(v.a)
                    local led = (v.led == "taken" or v.led == "back" or v.led == "none") and v.led
                        or (a == "deposit" and "none" or "back") -- (0.4.9 put the ledger back before it wrote one)
                    local s = (v.s == "asked" or v.s == "paid" or v.s == "void") and v.s or "pending" -- 0.4.11: paid, void, mv
                    M.pend[id] = { s = s, r = fin(v.r) and v.r or 0, o = v.o ~= nil and tostring(v.o) or nil,
                        a = a, m = fin(v.m) and v.m or 0, w = fin(v.w) and v.w or 0, led = led, at = M.clock, mv = fin(v.mv) and v.mv or nil,
                        sid = fin(v.sid) and v.sid or nil }
                    log("safe pending at " .. id .. " from before (" .. M.pend[id].s .. ", " .. a .. " " .. money(v.m) .. ", money request id "
                        .. f0(M.pend[id].r) .. ", the ledger " .. led .. "): its money rows wait for its outcome")
                end
            end
        end
        if next(M.pend) == nil then
            return
        end
        local b = VL.balance()
        if type(b) ~= "table" then
            b = nil
        end
        for id, q in pairs(M.pend) do
            if (M.op == nil or M.op.id ~= id) and M.clock >= (q.next or 0) then
                rec_read(id, q)
                local late = (b ~= nil and q.r > 0 and b.late_id == q.r) and tostring(b.late) or nil
                local st = mark_of(id, q)
                if q.s == "paid" or q.s == "void" or st == "done" or st == "void" then -- 0.4.11: settled before
                    local by = (q.s == "paid" or q.s == "void") and ("its record: " .. q.s) or ("the ledger's marker: " .. tostring(st))
                    settle_to(id, q, q.s == "paid" or (q.s ~= "void" and st == "done"), "settled before (" .. by .. ")", b and b.total)
                elseif late == "applied" or late == "not_seen" then
                    settle_to(id, q, late == "applied", "the wallet's late word: " .. late, b and b.total)
                elseif q.o == "ok" then
                    settle_to(id, q, true, "the core's code: ok", b and b.total)
                elseif q.o ~= nil and not R.unsure(q.o) then
                    settle_to(id, q, false, "the core's code: " .. q.o, b and b.total)
                elseif q.choice ~= nil then -- 0.4.13: the user's choice, settled again (its ledger could not be saved before)
                    settle_to(id, q, q.choice, "the user's choice: " .. (q.choice and "paid" or "not paid"), b and b.total)
                elseif q.r <= 0 and restarted(q, b) then -- 0.4.13 (review N-a): provably never sent
                    settle_to(id, q, false, "never sent (no request id; the game was restarted since)", b and b.total)
                elseif late == nil and journal(id, q, b) then -- 0.4.13: the wallet's outcome table settled it (or reads next tick)
                    -- (journal() did it)
                else
                    local why = late and ("the late word says " .. late .. ": the money may have moved in part") or lost(q, b)
                    if why ~= nil and q.said ~= why then
                        q.said = why
                        log("safe pending at " .. id .. " (" .. q.a .. " " .. money(q.m) .. ", " .. q.s .. "): cannot be settled: " .. why
                            .. "; its money rows stay blocked (the user decides)")
                    end
                end
            end
        end
    end

    -- 0.4.10 (review S1): a deposit pending and young: its charge may still land, and the free-goods watch must
    -- not take that fall for goods (and refund it) while the late word may still credit it.
    function M.pend_hold()
        for _, q in pairs(M.pend) do
            if q.a == "deposit" and q.said == nil and M.clock - q.at <= FOLLOW_S then
                return true
            end
        end
        return false
    end

    -- After that: one wallet move of exactly the amount between two reads one second apart (0.4.2: in the
    -- plugin's own way, late_like), both taken while the owner is readable and the game does not have him
    -- (anything else breaks the pair), makes the ledger follow. Not seen in LATE_S: the ledger stays as put
    -- back and one line says by how much it may differ from the wallet (0.4.9: still pending, see pend_tick).
    function M.late_tick()
        pend_tick()
        rows_tick() -- 0.4.13
        local L = M.late
        if L == nil then
            return
        end
        if M.clock > L.till then
            M.late = nil
            log("safe " .. L.act .. " " .. money(L.amount) .. ": unsure: the ledger may differ from the wallet by " .. money(L.amount)
                .. " (no late move of it seen in " .. f0(LATE_S) .. " s)" .. (M.pend[L.id] and "; pending until the wallet's late word" or ""))
            return
        end
        local b = (M.me ~= nil and M.away == nil) and M.balance() or nil -- 0.4.1: inside or not
        local t = b and b.total
        if not fin(t) or t <= 0 or not fin(b.bank) then
            L.last = nil -- the game has him or not readable: no pair across this gap
            return
        end
        local a = L.last
        L.last = b
        if a == nil or not late_like(L.act, L.amount, a, b) then
            if a ~= nil and math.abs(math.abs(t - a.total) - L.amount) < 0.5 then
                log("safe " .. L.act .. " " .. money(L.amount) .. ": the wallet moved by that much, but not the money plugin's way (cash "
                    .. money(a.cash) .. " -> " .. money(b.cash) .. ", bank " .. money(a.bank) .. " -> " .. money(b.bank) .. "): not taken")
            end
            return
        end
        -- 0.4.9: a refund whole in cash is the plugin's way only when the bank is full (L3), and the bank's room is the
        -- game's, not readable here; a pickup of the same amount looks the same. The late word decides that one.
        if L.act ~= "deposit" and math.abs(b.bank - a.bank) < 0.5 then
            log("safe " .. L.act .. " " .. money(L.amount) .. ": the cash rose by that much (cash " .. money(a.cash) .. " -> "
                .. money(b.cash) .. ", the bank the same): the bank full or a pickup: not taken; the late word decides")
            return
        end
        M.late = nil
        follow(L.id, L.act, L.amount, t, "the wallet moved by it late", M.pend[L.id]) -- 0.4.11: its record goes after the ledger
    end

    -- 0.4.10 (N3): the move's record first ("asked"; not written: nothing moves), then the ledger (collect /
    -- withdraw: taken off and saved; not saved: the record goes, nothing paid), then the money, marked with the
    -- record so the core writes its request id and code into it. 0.4.11 (job 23): the move's number mv (one above
    -- the ledger's last marker: never one a ledger change of this place already carries) in the record; a collect /
    -- withdraw's take-off saves it in the ledger ("taken") in the same write.
    local function start_op(id, r, amount)
        local e = M.ledger[id]
        local kind = P.PLACES[id].kind
        local b0 = M.balance()
        local q = { s = "asked", r = 0, a = r.act, m = amount, w = (b0 and fin(b0.clock_ms)) and b0.clock_ms or 0,
            led = r.act == "deposit" and "none" or "taken", at = M.clock, mv = (fin(e.mv) and math.floor(e.mv) or 0) + 1,
            sid = session_now() } -- 0.4.13b (NOTE-1): the session it was asked in (the core writes the same with r)
        local okp, pcode = VL.own.set(NS_PEND, id, rec_of(q))
        if not okp then
            M.stats.ops_failed += 1
            log("safe " .. r.act .. " " .. money(amount) .. ": NOT done: its record could not be written (" .. tostring(pcode) .. "); nothing moved")
            M.toast(amounts(id, e, "That did not go through (not saved)"), 6)
            M.refresh_rows()
            return
        end
        M.pend[id] = q
        local op = { id = id, act = r.act, amount = amount, t = M.clock, total0 = b0 and b0.total or nil }
        M.op = op
        log("safe " .. r.act .. " " .. money(amount) .. " at " .. id .. " (takings " .. money(e.t) .. ", stash " .. money(e.s)
            .. ", wallet " .. money(op.total0) .. ")")
        local function cb(res)
            op_done(op, res)
        end
        local mark = { ns = NS_PEND, key = id }
        if r.act == "collect" or r.act == "withdraw" then
            local t0, s0, mv0, ms0 = e.t, e.s, e.mv, e.ms
            if r.act == "collect" then
                e.t = math.max(0, e.t - amount)
            else
                e.s = math.max(0, e.s - amount)
            end
            e.mv, e.ms = q.mv, "taken"
            if not M.save(id, r.act .. ", before the money moves") then -- 0.4.1: nothing paid, the ledger as it was
                e.t, e.s, e.mv, e.ms = t0, s0, mv0, ms0
                M.op = nil
                M.stats.ops_failed += 1
                log("safe " .. r.act .. " " .. money(amount) .. ": NOT done: the ledger could not be saved; nothing paid")
                pend_clear(id, "nothing asked", true)
                M.toast(amounts(id, e, "That did not go through (not saved)"), 6)
                M.refresh_rows()
                return
            end
            VL.refund(amount, kind .. (r.act == "collect" and " takings " or " stash ") .. id, cb, mark)
        else
            VL.charge(amount, kind .. " stash " .. id, cb, mark)
        end
    end

    -- A list event: "picked" / "blocked" / "back" and the row (ListMenu.update, or the real test).
    function M.list_event(ev, row)
        local L = M.list
        if L == nil then
            return
        end
        local r = L.rows[row]
        log("safe " .. tostring(ev) .. " row " .. tostring(row) .. " (" .. (r and r.text or "?") .. ")")
        if ev == "back" then
            M.close_safe("back")
            return
        end
        if r == nil or (ev ~= "picked" and ev ~= "blocked") then
            return
        end
        local e = M.ledger[L.place]
        if ev == "picked" and r.act == "close" then
            M.close_safe("Close")
            return
        end
        if r.act == "close_biz" or r.act == "open_biz" then
            local ok, why = R.safe_check(r, e, nil)
            if ev == "blocked" or ok == nil then
                M.toast(amounts(L.place, e, why or "That is not possible right now"), 6)
                M.refresh_rows()
                return
            end
            local text = M.set_business(L.place, r.act == "open_biz")
            M.toast(amounts(L.place, M.ledger[L.place], text), 6)
            M.refresh_rows()
            return
        end
        if M.op ~= nil or M.late ~= nil then
            M.toast(amounts(L.place, e, "One moment: the last one is still going through"), 5)
            return
        end
        if M.pend[L.place] ~= nil then -- 0.4.9 (R1)
            M.toast(amounts(L.place, e, "The last money move here is not confirmed yet"), 6)
            return
        end
        local amount, why = R.safe_check(r, e, M.balance())
        if ev == "blocked" or amount == nil then
            M.toast(amounts(L.place, e, why or "That is not possible right now"), 6)
            M.refresh_rows()
            return
        end
        start_op(L.place, r, amount)
    end

    function M.cam(label)
        local ok, v = M.call("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b")
        log("camera " .. label .. ": IS_CINEMATIC_IDLE_CAM_RENDERING " .. (ok and tostring(v) or "not read"))
        return ok, v
    end

    function M.open_safe(how)
        if M.away ~= nil then
            log("safe: not opened, the game has the player (" .. M.away .. ")")
            return false
        end
        local id = M.inside
        if id == nil then
            log("safe: the owner is not inside an owned place")
            return false
        end
        if M.list ~= nil then
            return true
        end
        local pl = P.PLACES[id]
        if pl.safe == nil then
            log("safe: " .. pl.name .. " has no safe (off until a customer-side spot is read)")
            return false
        end
        if M.LM == nil then
            log("safe: list_menu_helpers is missing (" .. tostring(M.LM_ERR) .. ")")
            M.toast("The safe cannot open right now", 5)
            return false
        end
        local e = M.ledger[id]
        if e == nil then
            log("safe: no ledger for " .. id .. " yet")
            M.toast("The safe cannot open right now", 5)
            return false
        end
        local spec = M.rows_of(id)
        local rows, en = rows_for(spec, e, M.balance())
        if M.cam_log then
            M.cam("before the open")
        end
        local okc, opened, why = pcall(M.LM.open, rows, { stay_open = true })
        if not okc or opened ~= true then
            list_fault("open", okc and why or opened)
            return false
        end
        M.list = { place = id, t = M.clock, en = en, rows = spec, how = how }
        if M.prompt ~= nil then
            VL.prompt.hide(M.PROMPT_ID)
            M.prompt = nil
        end
        M.stats.opens += 1
        log("safe opened at " .. pl.name .. " (" .. tostring(how) .. "): rows " .. en_text(en) .. "; " .. amounts(id, e))
        M.toast(amounts(id, e), 6)
        return true
    end

    function M.list_tick()
        local L = M.list
        if L == nil then
            return
        end
        if M.inside ~= L.place or M.owned[L.place] == nil then
            M.close_safe("the owner is no longer in his place")
            return
        end
        local ok, ev, row = pcall(M.LM.update)
        if not ok then
            list_fault("update", ev)
            return
        end
        if ev ~= nil then
            if (ev ~= "picked" and ev ~= "blocked" and ev ~= "back") or L.rows[row] == nil then
                list_fault("update", "an event that cannot be: " .. tostring(ev) .. " row " .. tostring(row))
                return
            end
            M.list_event(ev, row)
        end
    end
end
